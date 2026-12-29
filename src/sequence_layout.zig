//! Proves pointer traversal in languages whose fields may instead be stored inline.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const captures = @import("captures.zig");
const File = check.File;
const Context = check.Context;

pub fn followsPointer(self: *File, loop: *const Context, chain: ts.Node, root: []const u8) !bool {
    const query = self.checker.compiled;
    const binds = query.id("layout.loop_binding") orelse return true;
    if (root.len == 0) assert.panic("{s}: pointer traversal starts with an empty name at {f}", .{ self.work.facts.path, chain.where() });
    if (ts.ts_node_end_byte(chain) > ts.ts_node_end_byte(loop.node)) assert.panic("{s}: chain {f} ends outside its loop {f}", .{ self.work.facts.path, chain.where(), loop.node.where() });
    const bound = self.index.within(loop.node, binds) orelse return false;
    if (!std.mem.eql(u8, bound.text(self.source), root)) return false;
    const collection = loop.iterable orelse return false;
    const scopes = try self.ancestorsOf(collection);
    const element = declaredElement(self, collection, scopes) orelse return false;
    // A grammar that keeps the whole chain in one node lists its names side by side.
    const flat = self.index.marks(chain, self.v.chain_names);
    const base = if (flat) chain else ts.ts_node_named_child(chain, 0);
    if (ts.ts_node_is_null(base) or ts.ts_node_named_child_count(base) != @as(u32, if (flat) 3 else 2)) return false;
    const field = ts.ts_node_named_child(base, 1);
    return pointedField(self, element, field, scopes);
}

/// Finds the known element type of a local immutable sequence or function parameter.
fn declaredElement(self: *const File, collection: ts.Node, scopes: []const ts.Node) ?ts.Node {
    const query = self.checker.compiled;
    const parameter_id = query.id("layout.sequence_parameter") orelse return null;
    const local_id = query.id("layout.sequence_local") orelse return null;
    if (parameter_id == local_id) assert.panic("array parameters and locals cannot share capture {d}; give each its own declaration capture", .{parameter_id});
    const name = collection.text(self.source);
    if (name.len == 0) assert.panic("{s}: iterated sequence {f} has no name", .{ self.work.facts.path, collection.where() });
    for (self.index.triples) |candidate| {
        if (candidate.key.start >= ts.ts_node_start_byte(collection)) break;
        if (candidate.id != parameter_id and candidate.id != local_id) continue;
        if (!std.mem.eql(u8, candidate.node.text(self.source), name)) continue;
        const declaration = candidate.node.parent() orelse continue;
        const group = declaration.parent() orelse continue;
        const owner = if (candidate.id == parameter_id or wrapsStatement(self, group, declaration)) group.parent() orelse continue else group;
        if (ownsScope(owner, scopes)) return self.index.within(declaration, query.id("layout.element_type"));
    }
    return null;
}

/// Whether `group` is only the statement node a grammar puts around `declaration`, so the block
/// that owns the declaration is one step further out.
fn wrapsStatement(self: *const File, group: ts.Node, declaration: ts.Node) bool {
    if (ts.ts_node_start_byte(group) > ts.ts_node_start_byte(declaration)) assert.panic("{s}: {f} starts after the declaration {f} it holds", .{ self.work.facts.path, group.where(), declaration.where() });
    if (ts.ts_node_end_byte(group) < ts.ts_node_end_byte(declaration)) assert.panic("{s}: {f} ends before the declaration {f} it holds", .{ self.work.facts.path, group.where(), declaration.where() });
    return ts.ts_node_named_child_count(group) == 1 and self.index.marks(group, self.checker.compiled.id("statement.outer"));
}

/// Only a pointer declaration on this exact aggregate, not an unrelated field with the same name.
fn pointedField(self: *const File, element: ts.Node, member: ts.Node, scopes: []const ts.Node) bool {
    const query = self.checker.compiled;
    const type_id = query.id("layout.named_aggregate") orelse return false;
    const field_id = query.id("layout.pointer_field") orelse return false;
    const type_name = element.text(self.source);
    const field_name = member.text(self.source);
    if (type_name.len == 0) assert.panic("{s}: element type {f} has no name", .{ self.work.facts.path, element.where() });
    if (field_name.len == 0) assert.panic("{s}: field {f} has no name", .{ self.work.facts.path, member.where() });
    for (self.index.triples) |candidate| {
        if (candidate.id != type_id or !std.mem.eql(u8, candidate.node.text(self.source), type_name)) continue;
        const declaration = candidate.node.parent() orelse continue;
        const owner = declaration.parent() orelse continue;
        if (!ownsScope(owner, scopes)) continue;
        const aggregate = self.index.within(declaration, query.id("layout.aggregate")) orelse continue;
        return hasPointerMember(self, aggregate, field_name, field_id);
    }
    return false;
}

fn hasPointerMember(self: *const File, aggregate: ts.Node, name: []const u8, field_id: captures.Id) bool {
    if (name.len == 0) assert.panic("{s}: finding an unnamed member in aggregate {f}", .{ self.work.facts.path, aggregate.where() });
    if (ts.ts_node_end_byte(aggregate) > self.source.len) assert.panic("{s}: aggregate {f} ends past the {d}-byte source", .{ self.work.facts.path, aggregate.where(), self.source.len });
    for (self.index.capturesWithin(aggregate)) |field| {
        if (field.id != field_id or !std.mem.eql(u8, field.node.text(self.source), name)) continue;
        const declaration = field.node.parent() orelse continue;
        const owner = declaration.parent() orelse continue;
        if (aggregate.eql(owner)) return true;
    }
    return false;
}

fn ownsScope(owner: ts.Node, scopes: []const ts.Node) bool {
    if (scopes.len == 0) assert.panic("no lexical scopes provided while resolving the owner {f}", .{owner.where()});
    if (owner.id == null) assert.panic("scope owner has node address 0x{x}; pass an owner from the source tree being checked", .{@intFromPtr(owner.id)});
    for (scopes) |scope| if (owner.eql(scope)) return true;
    return false;
}
