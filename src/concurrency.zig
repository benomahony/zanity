//! Checks futures returned by I/O calls and critical sections opened and closed by library locks.
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const scope = @import("scope.zig");
const parameter_sinks = @import("parameter_sinks.zig");
const check = @import("check.zig");
const File = check.File;
const Context = check.Context;

/// Checks resource ownership and lock coverage for one call.
pub fn checkCall(self: *File, ctx: Context, name: []const u8, at: ts.Node) !void {
    if (self.tables.lock_acquires.len == 0 and self.tables.future_calls.len == 0) return;
    if (ctx.family != .call) assert.panic("{s}: checking {f} for concurrency mistakes, but it is a {t}; check only calls", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: concurrency call {f} has no callee name; capture the name of the method or function", .{ self.work.facts.path, ctx.node.where() });
    try checkDiscardedFuture(self, ctx, name, at);
    try checkEmptyLock(self, ctx, name);
}

/// In languages with library locks, the syntax shows an empty pair but the receiver type
/// establishes that the calls actually acquire and release a lock.
fn checkEmptyLock(self: *File, ctx: Context, name: []const u8) !void {
    if (self.tables.lock_acquires.len == 0 or !self.checker.enabled.enabled("empty-synchronized")) return;
    if (ctx.family != .call) assert.panic("{s}: checking {f} for an empty critical section, but it is a {t}; check only library calls", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: lock acquisition {f} has no callee name; capture the lock method", .{ self.work.facts.path, ctx.node.where() });
    if (!self.index.marks(ctx.node, self.checker.compiled.id("finding.empty-synchronized"))) return;
    if (!parameter_sinks.typedReceiverCall(self, ctx, name, self.tables.lock_acquires)) return;
    _ = try self.report(ctx.node, "empty-synchronized", try self.say("'{s}' acquires a lock, but no operation takes place before it is released.", .{ctx.callee.?.text(self.source)}));
}

/// A future handle deliberately discarded rather than kept, awaited or cancelled.
fn checkDiscardedFuture(self: *File, ctx: Context, name: []const u8, at: ts.Node) !void {
    const targets = self.tables.future_calls;
    if (targets.len == 0 or !self.checker.enabled.enabled("unawaited-call")) return;
    if (ctx.family != .call) assert.panic("{s}: checking {f} for a dropped future, but it is a {t}; check only calls", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: future call {f} has no callee name; capture the name of the method or function", .{ self.work.facts.path, ctx.node.where() });
    if (!self.index.marks(at, self.v.statement_call)) return;
    if (self.calleeIn(ctx, name, targets) == null and !parameter_sinks.typedReceiverCall(self, ctx, name, targets)) return;
    _ = try self.report(at, "unawaited-call", try self.say("'{s}' returns a future that is discarded here. Keep it and await or cancel it.", .{at.text(self.source)}));
}

/// Accept a direct forward only after the adapter establishes both package imports and
/// neither use of the package name resolves to a local definition instead.
pub fn hasForwardingOrigin(self: *File, node: ts.Node) !bool {
    const start = ts.ts_node_start_byte(node);
    const end = ts.ts_node_end_byte(node);
    if (start >= end) assert.panic("forwarding finding covers bytes {d}..{d}; pass a captured expression", .{ start, end });
    if (end > self.source.len) assert.panic("forwarding finding ends at {d}, past the {d} source bytes; use a node from this file", .{ end, self.source.len });
    const tree = node.tree orelse assert.panic("forwarding finding at byte {d} has no live tree; only report a node from this file", .{start});
    const root = ts.ts_tree_root_node(tree);
    const compiled = self.checker.compiled;
    if (self.index.within(root, compiled.id("forward.http-module")) == null) return false;
    if (self.index.within(root, compiled.id("forward.context-module")) == null) return false;
    const http = self.index.within(node, compiled.id("forward.http-qualifier")) orelse assert.panic("forwarding finding at byte {d} has no HTTP qualifier; capture its package receiver", .{start});
    const context = self.index.within(node, compiled.id("forward.context-qualifier")) orelse assert.panic("forwarding finding at byte {d} has no context qualifier; capture its package receiver", .{start});
    return !try scope.definedLocally(self, http) and !try scope.definedLocally(self, context);
}
