//! Reports module-scoped collections whose contents or binding a function writes.
//! Adapters decide what syntax declares a collection, what counts as a write, and which local
//! declarations shadow the module name. No proof crosses files, aliases, or object members.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const check = @import("check.zig");
const File = check.File;
const ModuleWriter = @import("constructs.zig").ModuleWriter;

const rule = "module-level-mutable-state";

const Kinds = struct {
    binding: captures.Id,
    write: captures.Id,
    receiver: ?captures.Id,
    method: ?captures.Id,
    scope: ?captures.Id,
    shadow: ?captures.Id,
    ordered_shadow: ?captures.Id,
    function_shadow: ?captures.Id,
    parent_shadow: ?captures.Id,
    nonlexical: ?captures.Id,
    global: ?captures.Id,
    rebind: ?captures.Id,
    owner: ?captures.Id,
    function_outer: captures.Id,
    function_name: captures.Id,

    fn fromQuery(c: captures.Compiled) ?Kinds {
        if (c.names.len == 0) assert.panic("looking up module-state syntax in an empty query", .{});
        const found: Kinds = .{
            .binding = c.id("state.binding") orelse return null,
            .write = c.id("state.write") orelse return null,
            .receiver = c.id("state.receiver"),
            .method = c.id("state.method"),
            .scope = c.id("state.scope"),
            .shadow = c.id("state.shadow"),
            .ordered_shadow = c.id("state.ordered-shadow"),
            .function_shadow = c.id("state.function-shadow"),
            .parent_shadow = c.id("state.parent-shadow"),
            .nonlexical = c.id("state.nonlexical"),
            .global = c.id("state.global"),
            .rebind = c.id("state.rebind"),
            .owner = c.id("state.owner"),
            .function_outer = c.id("function.outer") orelse return null,
            .function_name = c.id("function.name") orelse return null,
        };
        if (found.receiver != null and found.method == null) assert.panic("@state.receiver is capture {d} but @state.method is missing; capture both the collection and its mutation selector", .{found.receiver.?});
        return found;
    }
};

pub fn checkState(file: *File) !void {
    if (!file.checker.enabled.enabled(rule) or file.inTestFile()) return;
    const k = Kinds.fromQuery(file.checker.compiled) orelse assert.panic("{s} is enabled without its required captures", .{rule});
    if (k.binding == k.write) assert.panic("capture {d} marks both the binding and the write; use distinct captures", .{k.binding});
    if (k.function_name == k.binding) assert.panic("capture {d} marks both the binding and a function name; use distinct captures", .{k.function_name});
    for (file.index.triples) |entry| {
        if (entry.id != k.binding) continue;
        const name = entry.node.text(file.source);
        if (std.mem.eql(u8, name, "__all__")) continue;
        const writers = try recordWriters(file, k, entry.node, name);
        if (writers.len == 0) continue;
        try reportSharedCollection(file, entry.node, name, writers);
    }
}

fn reportSharedCollection(file: *File, declaration: ts.Node, name: []const u8, writers: []const ModuleWriter) !void {
    if (name.len == 0) assert.panic("module binding {f} needs its collection name", .{declaration.where()});
    if (writers.len == 0) assert.panic("cannot explain how '{s}' is shared without a proven write", .{name});
    const message = try file.say("'{s}' is shared across calls: {f}. That can carry state from one call or test into the next.", .{ name, WriterNames{ .items = writers } });
    if (!try file.report(declaration, rule, message)) return;
    const diagnostics = &file.s.diagnostics;
    const callback: ?ModuleWriter = for (writers) |writer| {
        if (writer.callback) break writer;
    } else null;
    diagnostics.last().?.fix = if (callback) |writer|
        if (writer.name.len != 0)
            try file.say("Create '{s}' inside '{s}' and let its callbacks capture that collection, including the write at line {d}. Pass that same instance to any other writers above. Each registration can then start with its own state. If it must be process-wide, keep one named owner with an explicit lifetime.", .{ name, writer.name, writer.line })
        else
            try file.say("Create '{s}' where you register the callback that writes it at line {d}, then close over that collection. Pass it to any other writers above. Each registration can then start with its own state. If it must be process-wide, keep one named owner with an explicit lifetime.", .{ name, writer.line })
    else
        try file.say("Create '{s}' at the start of the operation and pass that collection to the writer at line {d}. If it must persist between calls, give it an instance field on the component that owns it. A new instance or test can then start fresh; a deliberate process-wide cache should have an explicit owner and reset policy.", .{ name, writers[0].line });
}

fn recordWriters(file: *File, k: Kinds, declaration: ts.Node, name: []const u8) ![]const ModuleWriter {
    if (name.len == 0) assert.panic("module binding {f} has no name to match to writes", .{declaration.where()});
    const writers = &file.s.module_writers;
    writers.clear();
    const owner = nearest(file, declaration, k.owner);
    const triples = file.index.triples;
    for (triples) |entry| {
        if (entry.id != k.write and entry.id != k.receiver and entry.id != k.rebind) continue;
        if (!std.mem.eql(u8, entry.node.text(file.source), name)) continue;
        if (file.index.marks(entry.node, k.ordered_shadow)) continue;
        const writer = nearest(file, entry.node, k.function_outer) orelse continue;
        if (!sameOwner(owner, nearest(file, writer, k.owner))) continue;
        const operation = if (entry.id == k.receiver) mutatingMethod(file, k, entry.node) orelse continue else if (entry.id == k.rebind) "rebinds" else "writes";
        if (!resolves(file, k, entry.node, entry.id == k.rebind)) continue;
        const at = ts.ts_node_start_byte(writer);
        for (writers.items()) |seen| {
            if (seen.owner == at) break;
        } else {
            const label = writerLabel(file, k, writer, entry.node);
            try writers.add(.{ .owner = at, .line = entry.node.where().line, .name = label.name, .operation = operation, .callback = label.callback });
        }
    }
    if (writers.len > triples.len) assert.panic("{d} writers from {d} captures; each write needs one capture", .{ writers.len, triples.len });
    return writers.items();
}

const WriterLabel = struct { name: []const u8 = "", callback: bool = true };

fn writerLabel(file: *const File, k: Kinds, writer: ts.Node, write: ts.Node) WriterLabel {
    const start = ts.ts_node_start_byte(write);
    if (ts.ts_node_start_byte(writer) > start) assert.panic("writer {f} starts after mutation {f}", .{ writer.where(), write.where() });
    if (ts.ts_node_end_byte(writer) < ts.ts_node_end_byte(write)) assert.panic("writer {f} ends before mutation {f}", .{ writer.where(), write.where() });
    if (file.index.within(writer, k.function_name)) |label| {
        if (ts.ts_node_end_byte(label) <= start and sameOwner(writer, nearest(file, label, k.function_outer)))
            return .{ .name = label.text(file.source), .callback = false };
    }
    const outer = nearest(file, writer, k.function_outer) orelse return .{};
    const label = file.index.within(outer, k.function_name) orelse return .{};
    if (ts.ts_node_end_byte(label) > ts.ts_node_start_byte(writer) or !sameOwner(outer, nearest(file, label, k.function_outer))) return .{};
    return .{ .name = label.text(file.source) };
}

/// Name only a method explicitly configured as a mutator by this adapter.
fn mutatingMethod(file: *const File, k: Kinds, receiver: ts.Node) ?[]const u8 {
    if (ts.ts_node_is_null(receiver)) assert.panic("looking up the mutation receiver with a missing node ID flag of {d}; pass a captured node", .{@intFromBool(receiver.id == null)});
    const parent = file.parentOf(receiver) orelse return null;
    const method = file.index.within(parent, k.method) orelse blk: {
        const call = file.parentOf(parent) orelse return null;
        break :blk file.index.within(call, k.method) orelse return null;
    };
    if (ts.ts_node_start_byte(method) < ts.ts_node_end_byte(receiver)) assert.panic("mutation selector {f} does not follow its receiver {f}", .{ method.where(), receiver.where() });
    const name = method.text(file.source);
    for (file.tables.mutating_calls) |call| {
        if (std.mem.eql(u8, call, name)) return name;
    }
    return null;
}

/// Search enclosing lexical scopes outward. An explicit global declaration overrides other
/// definitions within the same scope. Python uses it for rebinding, but not for item writes.
fn resolves(file: *const File, k: Kinds, write: ts.Node, needs_global: bool) bool {
    if (ts.ts_node_end_byte(write) > file.source.len) assert.panic("mutation target {f} ends outside the {d}-byte file", .{ write.where(), file.source.len });
    const ref: Reference = .{ .at = ts.ts_node_start_byte(write), .name = write.text(file.source) };
    if (ref.name.len == 0) assert.panic("mutation target {f} is missing a name", .{write.where()});
    var node = write;
    while (file.parentOf(node)) |parent| {
        node = parent;
        if (!file.index.marks(node, k.scope) and !file.index.marks(node, k.function_outer)) continue;
        if (file.index.marks(node, k.nonlexical)) continue;
        switch (scopeBinding(file, k, node, ref)) {
            .module => return true,
            .local => return false,
            .absent => {},
        }
    }
    return !needs_global;
}

const Reference = struct { at: u32, name: []const u8 };
const Binding = enum { module, local, absent };

/// What this scope binds at the write: global declarations take precedence over locals.
fn scopeBinding(file: *const File, k: Kinds, scope: ts.Node, ref: Reference) Binding {
    if (ref.name.len == 0) assert.panic("looking for an empty name at byte {d}; pass its captured spelling", .{ref.at});
    if (ts.ts_node_end_byte(scope) <= ref.at) assert.panic("scope {f} ends before the write at byte {d}", .{ scope.where(), ref.at });
    var binding: Binding = .absent;
    for (file.index.capturesWithin(scope)) |entry| {
        if (entry.id != k.shadow and entry.id != k.ordered_shadow and entry.id != k.function_shadow and entry.id != k.parent_shadow and entry.id != k.global) continue;
        if (entry.id == k.ordered_shadow and entry.key.start >= ref.at) continue;
        if (!std.mem.eql(u8, entry.node.text(file.source), ref.name)) continue;
        const scoped = if (entry.id == k.parent_shadow) file.parentOf(entry.node) orelse continue else entry.node;
        const defining_scope = if (entry.id == k.function_shadow) nearest(file, scoped, k.function_outer) else nearestScope(file, k, scoped);
        if (!sameOwner(scope, defining_scope)) continue;
        if (entry.id == k.global) return .module;
        binding = .local;
    }
    return binding;
}

fn nearestScope(file: *const File, k: Kinds, child: ts.Node) ?ts.Node {
    if (ts.ts_node_is_null(child)) assert.panic("looking up the lexical scope with a missing node ID flag of {d}; pass a captured node", .{@intFromBool(child.id == null)});
    var node = child;
    while (file.parentOf(node)) |parent| {
        if (ts.ts_node_end_byte(parent) < ts.ts_node_end_byte(node)) assert.panic("node {f} ends outside its parent {f}", .{ node.where(), parent.where() });
        if (file.index.marks(parent, k.scope) or file.index.marks(parent, k.function_outer)) return parent;
        node = parent;
    }
    return null;
}

fn nearest(file: *const File, child: ts.Node, capture: ?captures.Id) ?ts.Node {
    const id = capture orelse return null;
    if (ts.ts_node_is_null(child)) assert.panic("looking up the container with a missing node ID flag of {d}; pass a captured node", .{@intFromBool(child.id == null)});
    var node = child;
    while (file.parentOf(node)) |parent| {
        if (ts.ts_node_end_byte(parent) < ts.ts_node_end_byte(node)) assert.panic("node {f} ends outside its parent {f}", .{ node.where(), parent.where() });
        if (file.index.marks(parent, id)) return parent;
        node = parent;
    }
    return null;
}

fn sameOwner(a: ?ts.Node, b: ?ts.Node) bool {
    if (a) |left| if (ts.ts_node_is_null(left)) assert.panic("comparing the first scope with a missing node ID flag of {d}; pass a captured node", .{@intFromBool(left.id == null)});
    if (b) |right| if (ts.ts_node_is_null(right)) assert.panic("comparing the second scope with a missing node ID flag of {d}; pass a captured node", .{@intFromBool(right.id == null)});
    if (a) |left| return if (b) |right| left.eql(right) else false;
    return b == null;
}

const WriterNames = struct {
    items: []const ModuleWriter,

    pub fn format(self: WriterNames, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        if (self.items.len == 0) assert.panic("formatting module writers with no writers", .{});
        for (self.items, 0..) |item, i| {
            if (item.line == 0) assert.panic("writer {d} has no source line", .{i});
            if (item.operation.len == 0) assert.panic("writer {d} has no captured operation", .{i});
            if (i != 0) try writer.writeAll("; ");
            if (item.callback) {
                if (item.name.len == 0) try writer.writeAll("callback") else try writer.print("callback in '{s}'", .{item.name});
            } else try writer.print("'{s}'", .{item.name});
            try writer.print(" ({s}, line {d})", .{ item.operation, item.line });
        }
    }
};
