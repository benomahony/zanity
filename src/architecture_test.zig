const std = @import("std");
const assert = @import("assert.zig");
const Io = std.Io;
const adapters = @import("adapters");
const ts = @import("ts.zig");
const language = @import("language.zig");
const captures = @import("captures.zig");
const unread = @import("unread.zig");
const rules = @import("rules.zig");

const Knowledge = struct {
    languages: std.StringHashMapUnmanaged(void) = .empty,
    kinds: std.StringHashMapUnmanaged(void) = .empty,
    vocabulary: std.StringHashMapUnmanaged(void) = .empty,
};

fn learn(arena: std.mem.Allocator) !Knowledge {
    var k: Knowledge = .{};
    for (adapters.all) |*adapter| {
        try k.languages.put(arena, adapter.name, {});
        const grammar: *const ts.Language = @ptrCast(adapter.grammar());
        for (0..ts.ts_language_symbol_count(grammar)) |i| {
            const symbol: u16 = @intCast(i);
            if (ts.ts_language_symbol_type(grammar, symbol) != .regular) continue;
            try k.kinds.put(arena, std.mem.span(ts.ts_language_symbol_name(grammar, symbol)), {});
        }
        const loaded = try language.loadedOnce(adapter);
        const compiled = try captures.Compiled.initCompiled(arena, loaded.query);
        for (compiled.names) |n| {
            try k.vocabulary.put(arena, try arena.dupe(u8, n.family), {});
            try k.vocabulary.put(arena, try arena.dupe(u8, n.part), {});
        }
    }
    if (k.languages.count() != adapters.all.len) assert.panic("learned {d} language names from {d} adapters; two adapters share a name in languages/manifest.zon", .{ k.languages.count(), adapters.all.len });
    if (k.kinds.count() == 0) @panic("learned no grammar node kinds, so the architecture test would pass vacuously; check the grammars load");
    return k;
}

fn countLanguageMentions(arena: std.mem.Allocator, checker: Probe, path: []const u8, source: []const u8) !usize {
    const k = checker.knowledge;
    if (path.len == 0) assert.panic("asked to scan a file with an empty path ({d} bytes); the walk must pass each file's path relative to its root", .{source.len});
    const parser = ts.ts_parser_new() orelse return error.OutOfMemory;
    defer ts.ts_parser_delete(parser);
    _ = ts.ts_parser_set_language(parser, @ptrCast(checker.adapter.grammar()));
    const tree = ts.ts_parser_parse_string(parser, null, source.ptr, @intCast(source.len)) orelse return error.ParseFailed;
    defer ts.ts_tree_delete(tree);
    var scratch = try captures.CaptureScratch.initCaptureScratch(arena, .{ .captures = 1 << 18, .per_file = 1 << 12 });
    const index = try captures.index(&scratch, checker.compiled, ts.ts_tree_root_node(tree), source);
    var found: usize = 0;
    for (index.triples, 0..) |entry, i| {
        if (i > 0 and index.triples[i - 1].key.start == entry.key.start and index.triples[i - 1].key.id == entry.key.id) continue;
        const text = entry.node.text(source);
        const is_string = index.marks(entry.node, checker.constant) and text.len >= 2 and text[0] == '"';
        const is_name = index.marks(entry.node, checker.path) and std.mem.indexOfScalar(u8, text, '.') == null;
        const word = if (is_string) text[1 .. text.len - 1] else if (is_name) text else continue;
        const names_language = k.languages.contains(word);
        const names_kind = is_string and namesKind(k, word, entry.node, source);
        if (!names_language and !names_kind) continue;
        found += 1;
        const at = ts.ts_node_start_point(entry.node);
        std.debug.print("\n{s}:{d}:{d}: '{s}' is {s}; move it into the language's queries or name tables", .{ path, at.row + 1, at.column + 1, word, if (names_language) "a language name" else "a grammar node kind" });
    }
    if (found > index.triples.len) assert.panic("{s}: counted {d} mentions from {d} captured nodes; count at most one mention per captured node, so check the loop's continue", .{ path, found, index.triples.len });
    return found;
}

/// Imports that hand a file syntax trees; a file with none of them compares its strings to text.
const tree_imports = [_][]const u8{ "@import(\"ts.zig\")", "@import(\"captures.zig\")", "@import(\"language.zig\")", "@import(\"adapters\")" };

/// Whether the string `word` at `node` names a grammar node kind that a tree-reading file could
/// compare against: one zanity's queries don't also use as a capture name.
fn namesKind(k: Knowledge, word: []const u8, node: ts.Node, source: []const u8) bool {
    if (word.len == 0) return false;
    if (word.len + 2 > source.len) assert.panic("a {d}-byte string in a {d}-byte file; pass the file the string was read from", .{ word.len, source.len });
    if (k.kinds.count() == 0) @panic("checking a string against no grammar node kinds; learn them from the grammars first");
    if (!k.kinds.contains(word) or k.vocabulary.contains(word)) return false;
    for (tree_imports) |import| if (std.mem.indexOf(u8, source, import) != null) return true;
    return !private(node, source);
}

/// Whether `node` sits in a declaration its file keeps to itself, so no tree-reading file can
/// compare a node's kind against it.
fn private(node: ts.Node, source: []const u8) bool {
    if (ts.ts_node_end_byte(node) > source.len) assert.panic("string ends at byte {d} of a {d}-byte file; pass the source the tree was parsed from", .{ ts.ts_node_end_byte(node), source.len });
    var top = node;
    var depth: usize = 0;
    while (top.parent()) |up| : (depth += 1) {
        if (depth > 1 << 10) assert.panic("climbed {d} parents from a string without reaching the file; the tree has a cycle", .{depth});
        if (up.parent() == null) break;
        top = up;
    }
    var lines = std.mem.tokenizeScalar(u8, top.text(source), '\n');
    while (lines.next()) |line| {
        const code = std.mem.trimStart(u8, line, " \t");
        if (!std.mem.startsWith(u8, code, "//")) return !std.mem.startsWith(u8, code, "pub ");
    }
    return true;
}

const Probe = struct {
    knowledge: Knowledge,
    adapter: *const language.Adapter,
    compiled: captures.Compiled,
    constant: ?captures.Id,
    path: ?captures.Id,
};

test "no Zig source names a language or a grammar node kind" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    const k = try learn(arena);
    const adapter = language.forPath("build.zig") orelse return error.NoAdapterForZigSource;
    const loaded = try language.loadedOnce(adapter);
    const compiled = try captures.Compiled.initCompiled(arena, loaded.query);
    const probe: Probe = .{ .knowledge = k, .adapter = adapter, .compiled = compiled, .constant = compiled.id("literal.constant"), .path = compiled.id("expression.path") };
    var total: usize = 0;
    for ([_][]const u8{ "build.zig", "src", "languages" }) |root| {
        var dir = Io.Dir.cwd().openDir(io, root, .{ .iterate = true }) catch {
            total += try countLanguageMentions(arena, probe, root, try Io.Dir.cwd().readFileAlloc(io, root, arena, .unlimited));
            continue;
        };
        defer dir.close(io);
        var walker = try dir.walk(arena);
        defer walker.deinit();
        while (try walker.next(io)) |entry| {
            if (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".zig")) continue;
            const path = try std.fs.path.join(arena, &.{ root, entry.path });
            total += try countLanguageMentions(arena, probe, path, try dir.readFileAlloc(io, entry.path, arena, .unlimited));
        }
    }
    try std.testing.expectEqual(@as(usize, 0), total);
}

test "every capture the code looks up is one the query keeps" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var missing: usize = 0;
    for (rules.all) |rule| {
        for (rule.needs) |need| missing += reportUnread("src/rules.zig", need);
    }
    var dir = try Io.Dir.cwd().openDir(io, "src", .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(arena);
    defer walker.deinit();
    var seen: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".zig")) continue;
        const path = try std.fs.path.join(arena, &.{ "src", entry.path });
        const source = try dir.readFileAlloc(io, entry.path, arena, .unlimited);
        // Names looked up whole, `.id("literal.true")`, and names built from a family, `"unless.{s}"`.
        var at: usize = 0;
        while (std.mem.indexOfPos(u8, source, at, ".id(\"")) |start| {
            const begin = start + ".id(\"".len;
            const end = std.mem.indexOfScalarPos(u8, source, begin, '"') orelse break;
            at = end;
            seen += 1;
            missing += reportUnread(path, source[begin..end]);
        }
        at = 0;
        while (std.mem.indexOfPos(u8, source, at, ".{s}\"")) |end| {
            at = end + 1;
            const begin = (std.mem.lastIndexOfScalar(u8, source[0..end], '"') orelse continue) + 1;
            const family = source[begin..end];
            if (family.len == 0 or std.mem.indexOfAny(u8, family, " {}") != null) continue;
            seen += 1;
            missing += reportUnread(path, try std.fmt.allocPrint(arena, "{s}.any", .{family}));
        }
    }
    try std.testing.expect(seen > 0);
    try std.testing.expectEqual(@as(usize, 0), missing);
}

fn reportUnread(path: []const u8, full: []const u8) usize {
    if (path.len == 0) assert.panic("checking @{s} from a file with no path; pass the file that reads it", .{full});
    if (full.len == 0) assert.panic("{s}: checking a capture with an empty name; the scan must skip empty names", .{path});
    if (unread.reads(captures.nameOf(full))) return 0;
    std.debug.print("\n{s}: reads @{s}, but unread.reads() says no check does, so the patterns capturing it are disabled; add it to unread.looked_up or unread.read_families", .{ path, full });
    return 1;
}

/// How many fields of a format string pad to a width, `{s:<32}`, `{d:>9.3}` or the escaped
/// `{{s:<{d}}}` a comptimePrint builds, which line columns up by hand.
fn paddedFields(literal: []const u8) usize {
    var count: usize = 0;
    var at: usize = 0;
    while (std.mem.indexOfScalarPos(u8, literal, at, ':')) |colon| {
        at = colon + 1;
        const open = std.mem.lastIndexOfScalar(u8, literal[0..colon], '{') orelse continue;
        if (std.mem.indexOfAny(u8, literal[open..colon], "} ") != null) continue;
        var spec = colon + 1;
        if (spec + 1 < literal.len and std.mem.indexOfScalar(u8, "<>^", literal[spec + 1]) != null) spec += 1;
        if (spec + 1 >= literal.len or std.mem.indexOfScalar(u8, "<>^", literal[spec]) == null) continue;
        if (std.ascii.isDigit(literal[spec + 1]) or literal[spec + 1] == '{') count += 1;
    }
    return count;
}

test "a format string that pads two or more columns counts each" {
    try std.testing.expectEqual(@as(usize, 4), paddedFields("{s:<32} {d:>9} {d:>9} {d:>9}\n"));
    try std.testing.expectEqual(@as(usize, 4), paddedFields("{{s:<{d}}}  {{s:<8}}  {{s:>8}}  {{s:>5}}\n"));
    try std.testing.expectEqual(@as(usize, 1), paddedFields("read     {d:>7.3} s\n"));
    try std.testing.expectEqual(@as(usize, 0), paddedFields("{s}:{d}:{d}: {s}"));
}

test "every table for a person is drawn by zrich's console.table, never padded by hand" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var dir = try Io.Dir.cwd().openDir(io, "src", .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(arena);
    defer walker.deinit();
    var hand_drawn: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".zig")) continue;
        if (std.mem.endsWith(u8, entry.basename, "_test.zig")) continue;
        const source = try dir.readFileAlloc(io, entry.path, arena, .unlimited);
        var lines = std.mem.splitScalar(u8, source, '\n');
        var number: usize = 0;
        while (lines.next()) |line| {
            number += 1;
            var at: usize = 0;
            while (std.mem.indexOfScalarPos(u8, line, at, '"')) |open| {
                var close = open + 1;
                while (close < line.len and line[close] != '"') close += if (line[close] == '\\') 2 else 1;
                if (close >= line.len) break;
                at = close + 1;
                if (paddedFields(line[open + 1 .. close]) < 2) continue;
                std.debug.print("\nsrc/{s}:{d}: lines up columns by hand; draw the table with console.table for an interactive terminal, and write one record per row otherwise", .{ entry.path, number });
                hand_drawn += 1;
            }
        }
    }
    try std.testing.expectEqual(@as(usize, 0), hand_drawn);
}
