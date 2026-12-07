//! Raw SQL inputs assembled by formatting caller values before handing them to a database.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const File = check.File;
const Context = check.Context;

pub fn checkRawSql(self: *File, ctx: Context, name: []const u8) !void {
    if (self.tables.raw_sql_second_calls.len == 0 or !self.checker.enabled.enabled("sql-built-from-strings")) return;
    if (ctx.family != .call) assert.panic("{s}: SQL input {f} belongs to a {t}, not a call", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: SQL call {f} has no callee name; capture the raw query function", .{ self.work.facts.path, ctx.node.where() });
    if (self.calleeIn(ctx, name, self.tables.raw_sql_second_calls) == null) return;
    const sql = ctx.arguments[1] orelse return;
    if (!composedText(self, sql) and !try formattedBinding(self, sql)) return;
    _ = try self.report(sql, "sql-built-from-strings", try self.say("'{s}' supplies SQL assembled from values. Bind the values to placeholders instead.", .{check.header(sql.text(self.source))}));
}

/// Direct formatting, or the same formatting wrapped in a try that propagates allocation failure.
fn composedText(self: *const File, value: ts.Node) bool {
    const format = self.checker.compiled.id("sql.format") orelse return false;
    if (ts.ts_node_end_byte(value) > self.source.len) assert.panic("{s}: SQL value {f} runs outside the {d}-byte source", .{ self.work.facts.path, value.where(), self.source.len });
    const built = self.index.within(value, format) orelse return false;
    if (ts.ts_node_end_byte(built) > ts.ts_node_end_byte(value)) assert.panic("{s}: SQL formatting {f} ends after the value {f}", .{ self.work.facts.path, built.where(), value.where() });
    if (built.eql(value)) return true;
    if (!self.index.marks(value, self.v.string_built)) return false;
    return if (built.parent()) |parent| parent.eql(value) else false;
}

/// Follows a bare reference to a constant in an enclosing scope, not a same-named binding in
/// a sibling block. The constant's initializer must itself perform the formatting.
fn formattedBinding(self: *File, reference: ts.Node) !bool {
    const binding = self.checker.compiled.id("sql.binding") orelse return false;
    const initializer = self.checker.compiled.id("sql.initializer") orelse return false;
    const name = reference.text(self.source);
    if (name.len == 0) assert.panic("{s}: SQL reference {f} is empty; capture the argument expression", .{ self.work.facts.path, reference.where() });
    if (std.mem.indexOfAny(u8, name, " .()") != null) return false;
    const chain = try self.ancestorsOf(reference);
    if (chain.len == 0) assert.panic("{s}: SQL reference {f} has no ancestor scope; pass the argument from a call", .{ self.work.facts.path, reference.where() });
    for (self.index.triples) |candidate| {
        if (candidate.key.start >= ts.ts_node_start_byte(reference)) break;
        if (candidate.id != binding or !std.mem.eql(u8, name, candidate.node.text(self.source))) continue;
        const declaration = candidate.node.parent() orelse continue;
        const scope = declaration.parent() orelse continue;
        for (chain) |ancestor| {
            if (!scope.eql(ancestor)) continue;
            const value = self.index.within(declaration, initializer) orelse return false;
            return composedText(self, value);
        }
    }
    return false;
}
