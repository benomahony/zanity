//! Finds literal file outputs with no static consumer in a repository check.
const std = @import("std");
const assert = @import("assert.zig");
const artifact_paths = @import("artifact_paths.zig");
const captures = @import("captures.zig");
const language = @import("language.zig");
const memory = @import("memory.zig");
const suppress = @import("suppress.zig");
const rules = @import("rules.zig");
const ts = @import("ts.zig");
const Workspace = @import("workspace.zig").Workspace;
const Io = std.Io;

pub const rule = "orphan-artifact";

const Write = struct {
    path: []const u8,
    target: []const u8,
    at: ts.Point,
    offset: u32,
    referenced: bool = false,
};
const Scan = struct {
    parser: *ts.Parser,
    scratch: captures.CaptureScratch,
    options: [language.count]?captures.Compiled = @splat(null),
    writes: memory.Bounded(Write),

    fn initScan(arena: std.mem.Allocator, limits: memory.Limits) !Scan {
        if (limits.file_bytes == 0) assert.panic("orphan-artifact received a zero source size", .{});
        if (limits.findings == 0) assert.panic("orphan-artifact cannot retain any write sites", .{});
        const parser = ts.ts_parser_new() orelse return error.OutOfMemory;
        errdefer ts.ts_parser_delete(parser);
        return .{
            .parser = parser,
            .scratch = try .initCaptureScratch(arena, limits),
            .writes = try .initBounded(arena, limits.findings, "literal artifact outputs"),
        };
    }

    fn closeScan(self: *Scan) void {
        if (self.writes.len > self.writes.capacity()) assert.panic("closing a scan with {d} writes in a buffer of {d}", .{ self.writes.len, self.writes.capacity() });
        for (self.options) |compiled| if (compiled) |c| {
            if (ts.ts_query_pattern_count(c.query) == 0) assert.panic("closing a compiled artifact query that has no patterns; its input was empty", .{});
            ts.ts_query_delete(@constCast(c.query));
        };
        ts.ts_parser_delete(self.parser);
    }

    fn initQuery(self: *Scan, arena: std.mem.Allocator, adapter: *const language.Adapter) !captures.Compiled {
        if (adapter.artifact_query.len == 0) assert.panic("asked for an artifact query {s} does not supply", .{adapter.name});
        if (adapter.artifact_query.len > std.math.maxInt(u32)) assert.panic("{s}'s artifact query exceeds the parser's input size", .{adapter.name});
        const slot = &self.options[language.indexOf(adapter)];
        if (slot.*) |compiled| return compiled;
        var offset: u32 = 0;
        var status: ts.QueryError = .none;
        const query = ts.ts_query_new(@ptrCast(adapter.grammar()), adapter.artifact_query.ptr, @intCast(adapter.artifact_query.len), &offset, &status) orelse {
            std.log.err("{s} artifact queries: {t} at byte {d}", .{ adapter.name, status, offset });
            return error.InvalidQuery;
        };
        errdefer ts.ts_query_delete(query);
        slot.* = try .initCompiled(arena, query);
        return slot.*.?;
    }
};

pub fn isDocument(path: []const u8) bool {
    if (path.len == 0) assert.panic("checking the extension of a document with no path", .{});
    const extension = std.fs.path.extension(path);
    if (extension.len > path.len) assert.panic("a {d}-byte extension is longer than its {d}-byte document path", .{ extension.len, path.len });
    return std.ascii.eqlIgnoreCase(extension, ".md") or std.ascii.eqlIgnoreCase(extension, ".html");
}

pub fn select(ws: *Workspace, selected: rules.RuleSet, paths: []const []const u8) void {
    if (paths.len == 0) assert.panic("selecting artifact checks for an empty list of project paths", .{});
    if (selected.len == 0) assert.panic("selecting artifact checks when zanity has no rules selected", .{});
    ws.collect_artifact_docs = selected.enabled(rule) and paths.len == 1 and std.mem.eql(u8, paths[0], ".");
}

/// Only called for a whole-project check from its working directory. Kept outside the run cache
/// because document contents can change without any source file changing.
pub fn checkProject(ws: *Workspace) !void {
    if (!ws.collect_artifact_docs) return;
    if (ws.source.len < 2) assert.panic("orphan-artifact needs at least 2 bytes of source scratch, has {d}", .{ws.source.len});
    if (ws.files.len == 0) return;
    var arena_state = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var scan = try Scan.initScan(arena, ws.limits);
    defer scan.closeScan();
    for (ws.files.items()) |path| try noteSource(&scan, ws, arena, path);
    if (scan.writes.len == 0) return;
    const writes = scan.writes.items();
    for (ws.artifact_docs.items()) |document| try noteDocument(writes, ws, document);
    for (ws.files.items()) |path| try noteCode(writes, ws, path);
    for (writes) |write| {
        if (write.referenced) continue;
        try ws.findings.add(.{
            .path = write.path,
            .line = write.at.row,
            .column = write.at.column,
            .rule = rule,
            .message = try ws.text.format("The output '{s}' has no static consumer in the checked project.", .{write.target}),
        });
    }
    if (scan.writes.len > scan.writes.capacity()) assert.panic("orphan-artifact kept {d} writes in a buffer of {d}", .{ scan.writes.len, scan.writes.capacity() });
}

fn noteSource(scan: *Scan, ws: *Workspace, arena: std.mem.Allocator, path: []const u8) !void {
    if (path.len == 0) assert.panic("orphan-artifact received an unnamed source", .{});
    const adapter = language.forPath(path) orelse return;
    if (adapter.artifact_query.len == 0) return;
    const source = try readCompleteArtifactSource(ws, path);
    if (std.mem.indexOf(u8, source, "write") == null and std.mem.indexOf(u8, source, "Write") == null and
        std.mem.indexOf(u8, source, "createFile") == null and std.mem.indexOf(u8, source, "io.open") == null) return;
    if (source.len >= std.math.maxInt(u32)) assert.panic("orphan-artifact source {s} does not fit Tree-sitter", .{path});
    if (!ts.ts_parser_set_language(scan.parser, @ptrCast(adapter.grammar()))) return error.ParseFailed;
    const tree = ts.ts_parser_parse_string(scan.parser, null, source.ptr, @intCast(source.len)) orelse return error.ParseFailed;
    defer ts.ts_tree_delete(tree);
    const root = ts.ts_tree_root_node(tree);
    if (ts.ts_node_has_error(root)) return;
    const query = try scan.initQuery(arena, adapter);
    const index = try captures.index(&scan.scratch, query, root, source);
    const input: Source = .{ .path = path, .text = source, .query = query, .index = index };
    try noteWrites(scan, ws, input);
}

const Source = struct {
    path: []const u8,
    text: []const u8,
    query: captures.Compiled,
    index: captures.Index,
};

fn noteWrites(scan: *Scan, ws: *Workspace, input: Source) !void {
    if (input.path.len == 0) assert.panic("collecting writes without their source file name", .{});
    if (input.query.captureCount() == 0) assert.panic("matching a file with no artifact query captures", .{});
    const binding = input.query.id("artifact.binding");
    const imported = input.query.id("artifact.import");
    if (imported != null and !hasImport(input, imported, input.query.id("artifact.shadow"))) return;
    const direct = input.query.id("artifact.target");
    const call = input.query.id("artifact.call");
    for (input.index.triples) |triple| {
        if (direct == triple.id) try addWrite(scan, ws, input, triple.node);
        if (call != triple.id) continue;
        const callee = input.index.within(triple.node, input.query.id("artifact.callee")) orelse continue;
        if (!wrapperFor(input, callee.text(input.text), binding)) continue;
        const target = input.index.within(triple.node, input.query.id("artifact.argument")) orelse continue;
        try addWrite(scan, ws, input, target);
    }
}

fn hasImport(input: Source, imported: ?captures.Id, shadow: ?captures.Id) bool {
    if (imported == null) assert.panic("checking an import when the adapter does not require one", .{});
    if (input.query.captureCount() == 0) assert.panic("checking import bindings without compiled captures", .{});
    var found = false;
    for (input.index.triples) |triple| {
        if (triple.id == imported) found = true;
        if (triple.id == shadow) return false;
    }
    return found;
}

fn wrapperFor(input: Source, name: []const u8, binding: ?captures.Id) bool {
    if (name.len == 0) assert.panic("looked up a writer wrapper with an empty name", .{});
    if (binding == null) return false;
    const id = input.query.id("artifact.wrapper") orelse return false;
    if (id == binding) assert.panic("wrappers and potentially shadowing bindings must be separate query captures", .{});
    var exact = false;
    var binds: usize = 0;
    for (input.index.triples) |triple| {
        if (triple.id != id and triple.id != binding) continue;
        if (!std.mem.eql(u8, triple.node.text(input.text), name)) continue;
        if (triple.id == id) exact = true else binds += 1;
    }
    return exact and binds == 1;
}

fn addWrite(scan: *Scan, ws: *Workspace, input: Source, node: ts.Node) !void {
    if (input.path.len == 0) assert.panic("recording the output of an unnamed source", .{});
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const literal = literalPath(node.text(input.text)) orelse return;
    const target = artifact_paths.resolveArtifactPath(&buffer, "", literal) orelse return;
    if (std.fs.path.extension(target).len == 0) return;
    const position = ts.ts_node_start_point(node);
    if (position.row == std.math.maxInt(u32)) assert.panic("a write site has an unrepresentable line number", .{});
    if (try ignored(input, position.row)) return;
    const offset = ts.ts_node_start_byte(node);
    for (scan.writes.items()) |existing| {
        if (existing.offset == offset and std.mem.eql(u8, existing.path, input.path)) return;
    }
    try scan.writes.add(.{
        .path = input.path,
        .target = try ws.text.copy(target),
        .at = position,
        .offset = offset,
    });
}

fn ignored(input: Source, row: u32) !bool {
    if (input.path.len == 0) assert.panic("checking suppressions without an artifact source path", .{});
    if (row == std.math.maxInt(u32)) assert.panic("an artifact suppression has an unrepresentable source line", .{});
    const id = input.query.id("artifact.comment") orelse return false;
    for (input.index.triples) |t| {
        if (t.id != id or ts.ts_node_start_point(t.node).row != row) continue;
        var slots: [16][]const u8 = undefined;
        var codes: memory.Bounded([]const u8) = .{ .buffer = &slots, .what = "artifact suppression rules" };
        if (!try suppress.parseIgnore(&codes, t.node.text(input.text))) continue;
        if (codes.len == 0) return true;
        for (codes.items()) |code| if (std.mem.eql(u8, code, rule)) return true;
    }
    return false;
}

fn literalPath(text: []const u8) ?[]const u8 {
    if (text.len == 0) assert.panic("a literal has no source bytes", .{});
    if (text.len < 3 or (text[0] != '"' and text[0] != '\'') or text[0] != text[text.len - 1]) return null;
    const value = text[1 .. text.len - 1];
    if (std.mem.indexOfAny(u8, value, "\\\"'\r\n\x00") != null) return null;
    if (value.len >= text.len) assert.panic("a {d}-byte path includes part of the quotes of its {d}-byte literal", .{ value.len, text.len });
    return value;
}

fn noteDocument(writes: []Write, ws: *Workspace, path: []const u8) !void {
    if (!isDocument(path)) assert.panic("orphan-artifact received a non-document path: '{s}'", .{path});
    if (writes.len == 0) assert.panic("orphan-artifact opened documents despite having no writes to match", .{});
    const source = try readCompleteArtifactSource(ws, path);
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    for (writes) |*write| {
        if (write.referenced) continue;
        write.referenced = artifact_paths.documentReferences(&buffer, path, source, write.target);
    }
}

// A literal path seen elsewhere in code is conservative evidence of a consumer. Never
// count any of the recognized write arguments towards proving that the output is consumed.
fn noteCode(writes: []Write, ws: *Workspace, path: []const u8) !void {
    if (writes.len == 0) assert.panic("checking for artifact references without any known outputs", .{});
    if (path.len == 0) assert.panic("checking for artifact references in unnamed code", .{});
    const source = try readCompleteArtifactSource(ws, path);
    for (writes) |*write| {
        if (write.referenced) continue;
        var start: usize = 0;
        while (std.mem.indexOfPos(u8, source, start, write.target)) |at| {
            const end = at + write.target.len;
            start = end;
            if (at == 0 or end == source.len) continue;
            const quote = source[at - 1];
            if (quote != '"' and quote != '\'') continue;
            if (source[end] != quote) continue;
            const is_writer = for (writes) |site| {
                if (site.offset == at - 1 and std.mem.eql(u8, site.path, path)) break true;
            } else false;
            if (is_writer) continue;
            write.referenced = true;
            break;
        }
    }
}

/// Return the project file bytes in the scratch buffer, or fail if the read fills it.
fn readCompleteArtifactSource(ws: *Workspace, path: []const u8) ![]const u8 {
    if (path.len == 0) assert.panic("orphan-artifact opened an unnamed project file", .{});
    if (ws.source.len == 0) assert.panic("orphan-artifact opened a project file with no read buffer", .{});
    const source = try Io.Dir.cwd().readFile(ws.io, path, ws.source);
    if (source.len == ws.source.len) {
        memory.setExceededLimit("bytes in an artifact reference file");
        return error.LimitExceeded;
    }
    return source;
}
