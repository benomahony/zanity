//! Checks futures returned by I/O calls and critical sections opened and closed by library locks.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const scope = @import("scope.zig");
const parameter_sinks = @import("parameter_sinks.zig");
const check = @import("check.zig");
const File = check.File;
const Context = check.Context;
const contains = check.contains;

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

/// Calls made as a statement to something asynchronous: this file's async functions, called bare
/// or on `self`, or the language's own awaitables. Their result is dropped, so the work may never run.
pub fn checkUnawaited(self: *File) !void {
    const names = self.s.async_names.items();
    if (names.len > self.s.async_names.capacity()) assert.panic("{s}: {d} async names in room for {d}; raise memory.Limits.per_file, or split the file", .{ self.work.facts.path, names.len, self.s.async_names.capacity() });
    const inert = self.checker.compiled.id("async.inert");
    for (self.s.statement_calls.items()) |callee| {
        if (self.index.marks(callee, inert)) {
            _ = try self.report(callee, "unawaited-call", "This async block's future is discarded without being polled, so its body never runs.");
            continue;
        }
        const text = callee.text(self.source);
        const dot = std.mem.lastIndexOfScalar(u8, text, '.');
        const own = if (dot) |d| contains(self.tables.self_receivers, text[0..d]) else true;
        const last = text[if (dot) |d| d + 1 else 0..];
        if (!(own and contains(names, last)) and !contains(self.tables.async_calls, text)) continue;
        const coroutine_fix: ?[]const u8 = if (std.mem.eql(u8, text, "coroutine.create"))
            "Keep the thread, resume it with coroutine.resume(thread), and check its success flag."
        else if (std.mem.eql(u8, text, "coroutine.wrap"))
            "Keep and call the returned function to resume the coroutine."
        else
            null;
        if (coroutine_fix != null and try reboundLuaCoroutine(self, callee)) continue;
        const reported = try self.report(callee, "unawaited-call", try self.say("'{s}' is asynchronous and its result is dropped here, so the work may never run and its errors go unseen.", .{text}));
        if (reported) if (coroutine_fix) |fix| {
            self.s.diagnostics.last().?.fix = fix;
        };
    }
    if (self.s.contexts.len != 0) assert.panic("{s}: checking unawaited calls with {d} constructs still open; call checkUnawaited() after walk() has closed every construct", .{ self.work.facts.path, self.s.contexts.len });
}

/// Calls on a local coroutine table do not use Lua's standard coroutine library.
fn reboundLuaCoroutine(self: *File, callee: ts.Node) !bool {
    const receiver = self.index.within(callee, self.checker.compiled.id("call.receiver")) orelse return false;
    if (receiver.eql(callee)) assert.panic("Lua coroutine call {f} has no separate receiver; capture the table it calls", .{callee.where()});
    if (!std.mem.eql(u8, receiver.text(self.source), "coroutine")) assert.panic("the Lua coroutine call captured receiver '{s}' instead of 'coroutine'", .{receiver.text(self.source)});
    return scope.definedLocally(self, receiver);
}
