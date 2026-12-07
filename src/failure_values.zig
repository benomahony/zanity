//! Proves whether a returned collection is empty or made entirely of ordinary static data.
//! The language query proves the failure path; the project contract controls publication.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const File = @import("check.zig").File;

const FallbackSyntax = struct { atom: ?captures.Id, group: ?captures.Id };
const max_fallback_nodes = 128;

/// A fallback finding needs an entirely literal, visibly ordinary result. Its adapter has
/// already proved the expression is returned from a failure handler. Config gates publication.
pub fn matchesFallback(self: *const File, statement: ts.Node, name: []const u8) bool {
    if (!self.checker.enabled.enabled(name)) return false;
    const query = self.checker.compiled;
    const value = self.index.within(statement, query.id("fallback.value")) orelse return false;
    if (ts.ts_node_start_byte(value) <= ts.ts_node_start_byte(statement)) assert.panic("fallback value {f} starts before its return {f}; capture the literal separately", .{ value.where(), statement.where() });
    if (ts.ts_node_end_byte(value) > ts.ts_node_end_byte(statement)) assert.panic("fallback value {f} ends outside its return {f}", .{ value.where(), statement.where() });
    if (self.index.within(value, query.id("fallback.degraded")) != null or self.index.within(value, query.id("fallback.dynamic")) != null) return false;
    const empty = emptyCollection(self, value);
    if (std.mem.eql(u8, name, "ambiguous-failure-value")) return empty;
    if (!std.mem.eql(u8, name, "fallback-masks-failure") or empty) return false;
    const syntax: FallbackSyntax = .{ .atom = query.id("fallback.atom"), .group = query.id("fallback.group") };
    return literalData(self, syntax, value);
}

fn emptyCollection(self: *const File, value: ts.Node) bool {
    if (ts.ts_node_end_byte(value) > self.source.len) assert.panic("collection {f} ends outside its {d}-byte file", .{ value.where(), self.source.len });
    const count = ts.ts_node_child_count(value);
    if (count == 0) assert.panic("fallback collection {f} has no delimiters; capture its literal syntax", .{value.where()});
    for (0..count) |i| {
        const child = ts.ts_node_child(value, @intCast(i));
        if (self.index.marks(child, self.v.comment)) continue;
        // A comma without a value can still mean an array hole, not an empty collection.
        if (ts.ts_node_is_named(child) or std.mem.eql(u8, child.text(self.source), ",")) return false;
    }
    return true;
}

fn literalData(self: *const File, syntax: FallbackSyntax, top: ts.Node) bool {
    if (ts.ts_node_end_byte(top) > self.source.len) assert.panic("literal {f} ends outside its {d}-byte file", .{ top.where(), self.source.len });
    var pending: [max_fallback_nodes]ts.Node = undefined;
    pending[0] = top;
    var next: usize = 0;
    var end: usize = 1;
    while (next < end) : (next += 1) {
        const value = pending[next];
        if (self.index.marks(value, syntax.atom)) continue;
        if (!self.index.marks(value, syntax.group)) return false;
        for (0..ts.ts_node_named_child_count(value)) |i| {
            const child = ts.ts_node_named_child(value, @intCast(i));
            if (ts.ts_node_end_byte(child) > ts.ts_node_end_byte(value)) assert.panic("literal child {f} ends outside {f}", .{ child.where(), value.where() });
            if (self.index.marks(child, self.v.comment)) continue;
            if (end == pending.len) return false;
            pending[end] = child;
            end += 1;
        }
    }
    return true;
}
