//! Checks futures returned by I/O calls and critical sections opened and closed by library locks.
const assert = @import("assert.zig");
const captures = @import("captures.zig");
const ts = @import("ts.zig");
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

const ParallelIds = struct {
    group: captures.Id,
    inputs: captures.Id,
    awaited: captures.Id,
    name: ?captures.Id,
    safe_use: ?captures.Id,
    scope: ?captures.Id,
    parent_binding: ?captures.Id,
    write: ?captures.Id,

    fn parallelCaptureIds(compiled: captures.Compiled) ?ParallelIds {
        const group = compiled.id("parallel.group") orelse return null;
        const inputs = compiled.id("parallel.inputs") orelse return null;
        const awaited = compiled.id("parallel.awaited") orelse return null;
        if (awaited >= compiled.names.len) assert.panic("parallel capture {d} is outside {d} query captures", .{ awaited, compiled.names.len });
        const scope = compiled.id("parallel.scope") orelse return null;
        if (scope == awaited or group == inputs) assert.panic("parallel wait, group, array and scope need distinct captures, got {d}/{d}/{d}/{d}", .{ awaited, group, inputs, scope });
        return .{
            .group = group,
            .inputs = inputs,
            .awaited = awaited,
            .name = compiled.id("parallel.name"),
            .safe_use = compiled.id("parallel.use"),
            .scope = scope,
            .parent_binding = compiled.id("parallel.parent_binding"),
            .write = compiled.id("parallel.write"),
        };
    }
};

/// Checks direct serial awaits before a builtin parallel group. Unknown binding evidence is quiet.
pub fn checkParallelGroups(self: *File) !void {
    const rule = "await-in-parallel-group";
    const checker = self.checker;
    if (!checker.enabled.enabled(rule)) return;
    const ids = ParallelIds.parallelCaptureIds(checker.compiled) orelse return;
    if (self.s.contexts.len != 0) assert.panic("checking parallel groups with {d} constructs still open; run after the walk", .{self.s.contexts.len});
    if (self.source.len == 0 and self.index.triples.len != 0) assert.panic("parallel checker has {d} captures in an empty file", .{self.index.triples.len});
    for (self.index.triples) |candidate| {
        if (candidate.id != ids.group) continue;
        if (!hasDirectAwaits(self, ids, candidate.node)) continue;
        if (try hasOtherPromise(self, ids, candidate.node)) continue;
        _ = try self.report(candidate.node, rule, "The awaits run in order while building the array, before Promise.all receives it.");
    }
}

fn hasDirectAwaits(self: *File, ids: ParallelIds, call: ts.Node) bool {
    const array = self.index.within(call, ids.inputs) orelse return false;
    const args = self.parentOf(array) orelse return false;
    const owner = self.parentOf(args) orelse return false;
    if (!owner.eql(call)) return false;
    if (ts.ts_node_start_byte(array) <= ts.ts_node_start_byte(call)) assert.panic("parallel inputs {f} do not begin inside the call {f}", .{ array.where(), call.where() });
    if (ts.ts_node_end_byte(array) > ts.ts_node_end_byte(call)) assert.panic("parallel inputs {f} end after the call {f}", .{ array.where(), call.where() });
    var directly_awaited: usize = 0;
    for (self.index.capturesWithin(array)) |entry| {
        if (entry.id != ids.awaited) continue;
        const parent = self.parentOf(entry.node) orelse continue;
        if (!parent.eql(array)) continue;
        directly_awaited += 1;
        if (directly_awaited == 2) return true;
    }
    return false;
}

fn hasOtherPromise(self: *File, ids: ParallelIds, call: ts.Node) !bool {
    if (call.id == null) assert.panic("checking the Promise binding of a null node", .{});
    const at = ts.ts_node_start_byte(call);
    if (at >= self.source.len) assert.panic("checking Promise at byte {d} of {d}", .{ at, self.source.len });
    for (self.index.triples) |entry| {
        if (entry.id == ids.write) return true;
        if (entry.id != ids.name or self.index.marks(entry.node, ids.safe_use)) continue;
        const owner = (try promiseOwner(self, ids, entry.node)) orelse return true;
        if (ts.ts_node_start_byte(owner) <= at and at < ts.ts_node_end_byte(owner)) return true;
    }
    return false;
}

fn promiseOwner(self: *File, ids: ParallelIds, name: ts.Node) !?ts.Node {
    if (name.id == null) assert.panic("looking for the scope of a null Promise name", .{});
    const chain = try self.ancestorsOf(name);
    if (chain.len == 0) assert.panic("a Promise name at byte {d} is the entire syntax tree; capture the identifier, not the program", .{ts.ts_node_start_byte(name)});
    var skip_first = self.index.marks(name, ids.parent_binding);
    var i = chain.len;
    while (i > 0) {
        i -= 1;
        const candidate = chain[i];
        if (!self.index.marks(candidate, ids.scope)) continue;
        if (!skip_first) return candidate;
        skip_first = false;
    }
    return null;
}
