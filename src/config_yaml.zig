//! Read YAML syntax through LibYAML. This adapter hands values to the same
//! semantic reader as TOML, with diagnostics anchored to YAML source lines.
const std = @import("std");
const assert = @import("assert.zig");
const config = @import("config.zig");
const Reader = @import("config_toml.zig").TomlReader;
const Scalar = @import("toml_values.zig").Scalar;
const Decoded = @import("toml_values.zig").Decoded;
const Allocator = std.mem.Allocator;

const EventInfo = extern struct { kind: c_int, text: ?[*]const u8, length: usize, line: usize, plain: c_int };
extern fn zanity_yaml_events(source: [*]const u8, length: usize, context: *Tree, event: *const fn (*Tree, *const EventInfo) callconv(.c) c_int, problem: *const fn (*Tree, usize, [*:0]const u8) callconv(.c) void) c_int;

const Event = enum(c_int) { mapping = 1, end_mapping, sequence, end_sequence, scalar };
const max_depth = 6;
const max_nodes = 32 * 1024;

const Node = struct {
    const Kind = enum { mapping, sequence, scalar };
    kind: Kind,
    line: u32,
    scalar: Scalar = .{ .text = "", .plain = false },
    outer: ?*Node,
    first: ?*Node = null,
    tail: ?*Node = null,
    next: ?*Node = null,
};

const Tree = struct {
    nodes: []Node,
    text: []u8,
    written: usize = 0,
    file: []const u8,
    root: ?*Node = null,
    open: ?*Node = null,
    depth: usize = 0,
    count: usize = 0,
    failure: ?(Allocator.Error || config.Error) = null,

    fn event(self: *Tree, info: *const EventInfo) callconv(.c) c_int {
        if (info.line == 0 or info.line > config.max_file_bytes + 1) assert.panic("YAML reported a line outside the input: {d}", .{info.line});
        if (info.length > config.max_file_bytes) assert.panic("YAML returned an oversized scalar of {d} bytes", .{info.length});
        const value = if (info.text) |p| p[0..info.length] else "";
        self.consume(@fromBackingInt(@intCast(info.kind)), .{ .text = value, .plain = info.plain != 0 }, @intCast(info.line)) catch |err| {
            self.failure = err;
            return 0;
        };
        return 1;
    }

    fn problem(self: *Tree, line: usize, message: [*:0]const u8) callconv(.c) void {
        if (line == 0) assert.panic("YAML problems must use one-based lines", .{});
        const detail = std.mem.span(message);
        if (detail.len == 0) assert.panic("YAML gave an empty problem on line {d}", .{line});
        _ = config.reportConfigProblem("{s}:{d}: {s}.", .{ self.file, line, detail });
        self.failure = error.InvalidConfig;
    }

    fn consume(self: *Tree, kind: Event, scalar: Scalar, line: u32) !void {
        if (self.depth > max_depth) assert.panic("YAML tree reached depth {d} past its limit", .{self.depth});
        if (self.count > max_nodes) assert.panic("YAML tree holds {d} nodes past its limit", .{self.count});
        switch (kind) {
            .end_mapping, .end_sequence => {
                const outer = self.open orelse return self.reject(line, "unexpected end of YAML collection", .{});
                self.open = outer.outer;
                self.depth -= 1;
            },
            .mapping => try self.add(.mapping, .{ .text = "", .plain = false }, line),
            .sequence => try self.add(.sequence, .{ .text = "", .plain = false }, line),
            .scalar => try self.add(.scalar, scalar, line),
        }
    }

    fn add(self: *Tree, kind: Node.Kind, scalar: Scalar, line: u32) !void {
        if (self.count > self.nodes.len) assert.panic("YAML node count {d} already exceeds storage", .{self.count});
        if (self.written > self.text.len) assert.panic("YAML scalar storage used {d} bytes beyond its limit", .{self.written});
        if (self.count == self.nodes.len) return self.reject(line, "too many YAML configuration nodes; use at most {d}", .{self.nodes.len});
        if (self.depth == max_depth) return self.reject(line, "YAML configuration is nested more than {d} levels", .{max_depth});
        if (scalar.text.len > self.text.len - self.written) return self.reject(line, "YAML scalar text exceeds the config size limit", .{});
        const value = self.text[self.written..][0..scalar.text.len];
        @memcpy(value, scalar.text);
        self.written += value.len;
        const node = &self.nodes[self.count];
        node.* = .{ .kind = kind, .line = line, .scalar = .{ .text = value, .plain = scalar.plain }, .outer = self.open };
        self.count += 1;
        if (self.open) |parent| {
            if (parent.tail) |tail| tail.next = node else parent.first = node;
            parent.tail = node;
        } else {
            if (self.root != null) return self.reject(line, "expected one YAML mapping", .{});
            self.root = node;
        }
        if (kind != .scalar) {
            self.depth += 1;
            self.open = node;
        }
    }

    fn reject(self: *const Tree, line: u32, comptime message: []const u8, args: anytype) config.Error {
        if (line == 0) assert.panic("YAML config errors must use one-based lines", .{});
        if (message.len == 0) assert.panic("missing YAML configuration error description at line {d}", .{line});
        _ = config.reportConfigProblem("{s}:{d}: " ++ message ++ ".", .{ self.file, line } ++ args);
        return error.InvalidConfig;
    }
};

pub fn parse(gpa: Allocator, bytes: []const u8, file: []const u8) !config.Config {
    if (file.len == 0) assert.panic("a YAML config needs its file name for diagnostics", .{});
    if (bytes.len > config.max_file_bytes) assert.panic("YAML config of {d} bytes exceeds the caller's read limit", .{bytes.len});
    var tree = try initTree(gpa, bytes.len, file);
    if (zanity_yaml_events(bytes.ptr, bytes.len, &tree, Tree.event, Tree.problem) == 0) return tree.failure orelse error.InvalidConfig;
    const root = tree.root orelse return .{};
    if (root.kind != .mapping) return tree.reject(root.line, "write configuration as a YAML mapping", .{});
    var output: config.Config = .{};
    var reader: Reader = .{ .cursor = .{ .bytes = &.{}, .input_name = file } };
    try applyMappings(gpa, .{ .tree = &tree, .reader = &reader, .output = &output }, root);
    try reader.finishQuestion(&output);
    return output;
}

fn initTree(gpa: Allocator, input_size: usize, file: []const u8) !Tree {
    if (input_size > config.max_file_bytes) assert.panic("YAML input size {d} exceeds the config limit", .{input_size});
    if (file.len == 0) assert.panic("YAML tree needs a diagnostic filename", .{});
    return .{
        .nodes = try gpa.alloc(Node, @min(max_nodes, 2 * input_size + 2)),
        .text = try gpa.alloc(u8, @min(config.max_file_bytes, 2 * input_size)),
        .file = file,
    };
}

const Apply = struct { tree: *Tree, reader: *Reader, output: *config.Config };

fn applyMappings(gpa: Allocator, apply: Apply, root: *const Node) !void {
    if (root.kind != .mapping) assert.panic("YAML root at line {d} is not a mapping", .{root.line});
    if (max_depth == 0) assert.panic("YAML traversal requires at least one stack frame", .{});
    var frames: [max_depth]Frame = undefined;
    var paths: [max_depth][]const u8 = undefined;
    var keys = try initKeys(gpa, apply.tree.count);
    defer keys.deinit();
    frames[0] = .{ .next = root.first };
    try applyValues(gpa, apply, .{ .node = root, .path = &.{}, .keys = &keys });
    var depth: usize = 0;
    for (0..max_nodes * 2) |_| {
        const key = frames[depth].next orelse {
            if (depth == 0) return;
            depth -= 1;
            continue;
        };
        const value = key.next orelse return apply.tree.reject(key.line, "mapping key needs a value", .{});
        frames[depth].next = value.next;
        if (value.kind != .mapping) continue;
        if (depth + 1 == max_depth) return apply.tree.reject(key.line, "too many nested YAML mapping keys", .{});
        paths[depth] = key.scalar.text;
        depth += 1;
        frames[depth] = .{ .next = value.first };
        keys.clearRetainingCapacity();
        try applyValues(gpa, apply, .{ .node = value, .path = paths[0..depth], .keys = &keys });
    }
    return apply.tree.reject(root.line, "YAML configuration exceeded the traversal limit", .{});
}

const Frame = struct { next: ?*const Node };
const Mapping = struct { node: *const Node, path: []const []const u8, keys: *std.StringHashMap(void) };

fn initKeys(gpa: Allocator, nodes: usize) !std.StringHashMap(void) {
    if (nodes == 0 or nodes > max_nodes) assert.panic("cannot size YAML key storage for {d} nodes", .{nodes});
    var keys: std.StringHashMap(void) = .init(gpa);
    errdefer keys.deinit();
    try keys.ensureTotalCapacity(@intCast(nodes / 2));
    if (keys.capacity() < nodes / 2) assert.panic("YAML key storage holds {d} keys for {d} nodes", .{ keys.capacity(), nodes });
    return keys;
}

fn isContainer(path: []const []const u8) bool {
    if (path.len > max_depth) assert.panic("configuration path has {d} components, outside the depth limit", .{path.len});
    if (path.len == 0) return false;
    if (path[0].len == 0) assert.panic("configuration path has an empty first component", .{});
    if (path.len == 1) {
        for ([_][]const u8{ "paths", "domains", "contexts", "questions" }) |name| {
            if (std.mem.eql(u8, path[0], name)) return true;
        }
    }
    return path.len == 2 and std.mem.eql(u8, path[0], "vocabulary") and std.mem.eql(u8, path[1], "terms");
}

fn applyValues(gpa: Allocator, apply: Apply, mapping: Mapping) !void {
    const node = mapping.node;
    const keys = mapping.keys;
    if (node.kind != .mapping) assert.panic("YAML values at {d} do not belong to a mapping", .{node.line});
    if (keys.count() != 0) assert.panic("expected an empty mapping key set, found {d} keys", .{keys.count()});
    const map_only = isContainer(mapping.path);
    if (mapping.path.len > 0 and !map_only) try openTable(gpa, apply, mapping.path, node.line);
    var pair = node.first;
    while (pair) |key| {
        const name = key.scalar.text;
        if (key.kind != .scalar or name.len == 0) return apply.tree.reject(key.line, "setting names must be non-empty strings", .{});
        if (keys.getOrPutAssumeCapacity(name).found_existing) return apply.tree.reject(key.line, "setting '{s}' appears twice", .{name});
        const value = key.next orelse return apply.tree.reject(key.line, "mapping key needs a value", .{});
        pair = value.next;
        if (value.kind == .mapping) continue;
        if (map_only) return apply.tree.reject(key.line, "'{s}' needs a mapping", .{name});
        try applyValue(apply, name, key.line, value);
    }
}

/// Route the decoded table through the existing TOML table dispatcher without
/// serializing the document or its values into TOML.
fn openTable(gpa: Allocator, apply: Apply, path: []const []const u8, line: u32) !void {
    if (line == 0) assert.panic("YAML tables need one-based source lines", .{});
    if (path.len == 0) assert.panic("an unnamed YAML table cannot be opened", .{});
    const header = try initHeader(gpa, apply.tree, .{ .path = path, .line = line });
    try apply.reader.openDecodedTable(apply.output, .{ .header = header, .line = line });
}

fn initHeader(gpa: Allocator, tree: *const Tree, entry: struct { path: []const []const u8, line: u32 }) ![]u8 {
    const path = entry.path;
    if (path.len == 0) assert.panic("the table header needs at least one key", .{});
    if (entry.line == 0) assert.panic("the table header has no source line", .{});
    var header: std.Io.Writer.Allocating = .init(gpa);
    errdefer header.deinit();
    try header.writer.writeByte('[');
    for (path, 0..) |part, i| {
        if (i > 0) try header.writer.writeByte('.');
        if (part.len == 0 or std.mem.findAny(u8, part, "\n\r\t\x00") != null) return tree.reject(entry.line, "a table name needs a non-empty single-line key", .{});
        if (isNamedKey(path[0..i])) {
            try std.json.Stringify.value(part, .{}, &header.writer);
        } else {
            if (std.mem.findNone(u8, part, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-") != null) return tree.reject(entry.line, "'{s}' is not a supported table name", .{part});
            try header.writer.writeAll(part);
        }
    }
    try header.writer.writeByte(']');
    return header.toOwnedSlice();
}

fn isNamedKey(parent: []const []const u8) bool {
    if (parent.len == 0) return false;
    if (parent.len >= max_depth) assert.panic("a YAML table path has {d} parent levels", .{parent.len});
    if (parent[0].len == 0) assert.panic("an unnamed YAML parent cannot have an entry key", .{});
    return parent.len == 1 and isContainer(parent);
}

fn applyValue(apply: Apply, key: []const u8, line: u32, value: *Node) !void {
    if (value.kind == .mapping) assert.panic("YAML key '{s}' at {d} is a table, not a value", .{ key, line });
    if (key.len == 0) assert.panic("YAML key on line {d} is empty", .{line});
    var items: [config.max_excludes]Scalar = undefined;
    const decoded: Decoded = if (value.kind == .scalar) .{ .scalar = value.scalar } else .{ .list = try strings(apply.tree, value, &items) };
    try apply.reader.applyDecoded(apply.output, .{ .key = key, .value = decoded, .line = line });
}

fn strings(tree: *const Tree, list: *const Node, values: *[config.max_excludes]Scalar) ![]Scalar {
    if (list.kind != .sequence) assert.panic("read YAML strings from a {t} on line {d}, not a list", .{ list.kind, list.line });
    if (values.len == 0) assert.panic("YAML list storage must hold at least one item", .{});
    var count: usize = 0;
    var next = list.first;
    while (next) |entry| : (next = entry.next) {
        if (entry.kind != .scalar) return tree.reject(entry.line, "list items must be strings, not collections", .{});
        if (count >= values.len) return tree.reject(entry.line, "a list has more than {d} items", .{values.len});
        values[count] = entry.scalar;
        count += 1;
    }
    return values[0..count];
}

test "YAML and TOML share validation of rules, path sections and inference thresholds" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const settings = try parse(arena.allocator(),
        \\exclude:
        \\  - vendor/
        \\rules: {select: [long-file], disable: []}
        \\infer:
        \\  threshold: 0.0000001
        \\paths:
        \\  "tests/**":
        \\    disable: [process-in-test]
        \\vocabulary:
        \\  terms:
        \\    customer:
        \\      description: A customer
        \\  forbidden: [manager]
        \\contexts:
        \\  billing:
        \\    synonyms: {invoice: [bill]}
        \\    include: ["src/billing/**"]
    , config.yaml_file_name);
    try std.testing.expectEqualStrings("vendor/", settings.exclude[0]);
    try std.testing.expectEqual(@as(f64, 1e-7), settings.threshold.?);
    try std.testing.expectEqualStrings("tests/**", settings.paths[0].glob);
    try std.testing.expectEqualStrings("billing", settings.scopes[0].name);
    try std.testing.expectEqualStrings("src/billing/**", settings.scopes[0].include[0]);
}

test "YAML diagnostics use source lines and reject duplicate settings" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectError(error.InvalidConfig, parse(arena.allocator(), "infer:\n  threshold: 2\n", config.yml_file_name));
    try std.testing.expect(std.mem.startsWith(u8, config.lastConfigProblem(), "zanity.yml:2: threshold"));
    try std.testing.expectError(error.InvalidConfig, parse(arena.allocator(), "rules:\n  select: [all]\n  select: [long-file]\n", config.yaml_file_name));
    try std.testing.expect(std.mem.startsWith(u8, config.lastConfigProblem(), "zanity.yaml:3: setting 'select' appears twice"));
    try std.testing.expectError(error.InvalidConfig, parse(arena.allocator(), "infer: {threshold: 1e-07}\n", config.yaml_file_name));
    try std.testing.expect(std.mem.find(u8, config.lastConfigProblem(), "needs a plain decimal number") != null);
}

test "YAML refuses advanced syntax outside the configuration data model" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectError(error.InvalidConfig, parse(arena.allocator(), "exclude: &list [vendor/]\n", config.yaml_file_name));
    try std.testing.expectError(error.InvalidConfig, parse(arena.allocator(), "rules: {select: [all]}\n---\nexclude: [vendor/]\n", config.yaml_file_name));
    try std.testing.expectError(error.InvalidConfig, parse(arena.allocator(), "infer: {enabled: 'true'}\n", config.yaml_file_name));
    try std.testing.expectError(error.InvalidConfig, parse(arena.allocator(), "paths: {disable: [long-file]}\n", config.yaml_file_name));
}
