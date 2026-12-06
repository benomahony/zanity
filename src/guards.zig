//! Assertions an earlier check already settles (NASA05-M6): after `if C` with a body that always
//! leaves, C is false for the rest of the block, and after `assert(C)` it is true, so asserting
//! what follows from either can never fail. What they settle stays in force across the assertions
//! and harmless assignments after them, and ends at any statement that could change what it read.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const scope = @import("scope.zig");
const weak = @import("weak.zig");
const File = check.File;
const Context = check.Context;
const Guards = check.Guards;
const Known = check.Known;
const Assertion = check.Assertion;
const sameText = check.sameText;

/// The most facts or goals one guard or assertion breaks into; past it the rest are not used.
const max_literals = 32;

/// Comparison operators that are true exactly when the other is false, in the languages that
/// have them: Lua writes not-equal `~=`, Python tests membership with `in` and `not in`.
const complements = [_][2][]const u8{
    .{ "==", "!=" },
    .{ "===", "!==" },
    .{ "==", "~=" },
    .{ "is", "is not" },
    .{ "in", "not in" },
};

/// An expression known, or required, to have a truth value.
const Literal = struct { node: ts.Node, value: bool };

const Literals = struct {
    items: [max_literals]Literal = undefined,
    len: usize = 0,
    /// Whether some part was dropped for want of room, so the list is not the whole expression.
    overflowed: bool = false,

    fn add(self: *Literals, literal: Literal) void {
        if (self.len > max_literals) assert.panic("{d} literals held in room for {d}; add() stops at the limit", .{ self.len, max_literals });
        if (ts.ts_node_is_null(literal.node)) assert.panic("adding a null node as literal {d}; pass a node the query captured", .{self.len});
        if (self.len == max_literals) {
            self.overflowed = true;
            return;
        }
        self.items[self.len] = literal;
        self.len += 1;
    }
};

/// The guards in force after statement `ctx` closes: its own condition added when it is a guard,
/// those before it kept when it can't change what they read, and none otherwise.
pub fn after(self: *File, ctx: Context) Guards {
    if (ctx.family != .statement) assert.panic("{s}: working out the guards after the {t} {f}, which is not a statement; call after() only from recordPreviousStatement()", .{ self.work.facts.path, ctx.family, ctx.node.where() });
    if (ctx.guards.len > Guards.capacity) assert.panic("{s}: the statement {f} starts with {d} guards in room for {d}; Guards.add() drops the oldest", .{ self.work.facts.path, ctx.node.where(), ctx.guards.len, Guards.capacity });
    var guards = ctx.guards;
    if (self.index.marks(ctx.node, self.v.guard_outer)) {
        if (self.index.within(ctx.node, self.v.guard_condition)) |condition| {
            if (self.index.within(condition, self.v.proof_unstable) != null) return .{};
            guards.add(.{ .condition = condition, .holds = false });
        }
        return guards;
    }
    switch (ctx.summary) {
        .assertion => |a| {
            const restricted = self.v.proof_assert != null;
            const panic = self.index.marks(a.node, self.v.logic_failure);
            if (restricted and !self.index.marks(a.node, if (panic) self.v.proof_panic else self.v.proof_assert)) return .{};
            if (self.index.within(a.condition, self.v.proof_unstable) != null) return .{};
            guards.add(.{ .condition = a.condition, .holds = !panic, .only_in_assertions = restricted and !panic });
            return guards;
        },
        .assignment => |a| if (leavesSettled(self, ctx, a.lhs, a.rhs)) return guards,
        .none => {},
    }
    return .{};
}

/// Whether the statement `ctx`, assigning `rhs` to `lhs`, leaves everything settled before it as
/// it was: the value calls nothing that could change state, and the target is a name none reads.
fn leavesSettled(self: *File, ctx: Context, lhs: ts.Node, rhs: ts.Node) bool {
    const statement = ctx.node;
    const guards = ctx.guards.items();
    if (ts.ts_node_start_byte(lhs) < ts.ts_node_start_byte(statement)) assert.panic("{s}: the assignment target {f} starts before its statement {f}; capture @assignment.lhs inside the statement", .{ self.work.facts.path, lhs.where(), statement.where() });
    if (ts.ts_node_end_byte(rhs) > ts.ts_node_end_byte(statement)) assert.panic("{s}: the assigned value {f} ends after its statement {f}; capture @assignment.rhs inside the statement", .{ self.work.facts.path, rhs.where(), statement.where() });
    if (guards.len == 0) return false;
    if (self.index.within(rhs, self.v.proof_unstable) != null or self.index.within(lhs, self.v.proof_unstable) != null) return false;
    const calls = self.s.calls.items();
    var i = calls.len;
    while (i > 0) {
        i -= 1;
        const at = calls[i].key.start;
        if (at < ts.ts_node_start_byte(statement)) break;
        if (at >= ts.ts_node_start_byte(rhs) and at < ts.ts_node_end_byte(rhs)) return false;
    }
    const target = rootName(lhs.text(self.source));
    if (target.len == 0) return false;
    for (guards) |known| if (scope.containsWord(known.condition.text(self.source), target)) return false;
    return true;
}

/// The name an assignment target starts from: `forwarded` in `forwarded[name]`.
fn rootName(target: []const u8) []const u8 {
    const end = std.mem.indexOfNone(u8, target, name_bytes) orelse target.len;
    if (end > target.len) assert.panic("the root of '{s}' ran to byte {d}, past its end; indexOfNone() stops at the end", .{ target, end });
    if (end < target.len and std.mem.indexOfScalar(u8, name_bytes, target[end]) != null) assert.panic("the root of '{s}' stops at '{c}', which is part of a name", .{ target, target[end] });
    return target[0..end];
}

const name_bytes = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_$";

/// Reports `here` when the guards and assertions before its statement already make it hold.
pub fn checkGuarded(self: *File, here: Assertion, guards: []const Known) !void {
    if (guards.len > Guards.capacity) assert.panic("{s}: checking {f} against {d} guards, more than the {d} a statement holds", .{ self.work.facts.path, here.node.where(), guards.len, Guards.capacity });
    if (ts.ts_node_start_byte(here.condition) < ts.ts_node_start_byte(here.node)) assert.panic("{s}: the condition {f} starts before its assertion {f}; capture @assertion.condition inside @assertion.outer", .{ self.work.facts.path, here.condition.where(), here.node.where() });
    if (guards.len == 0 or self.index.within(here.condition, self.v.proof_unstable) != null) return;
    const panic = self.index.marks(here.node, self.v.logic_failure);
    if (self.v.proof_assert != null and !self.index.marks(here.node, self.v.proof_panic) and
        !self.index.marks(here.node, self.v.proof_assert)) return;
    var facts: Literals = .{};
    for (guards) |known| {
        if (panic and known.only_in_assertions) continue;
        split(self, &facts, .{ .node = known.condition, .value = known.holds });
    }
    var goals: Literals = .{};
    split(self, &goals, .{ .node = here.condition, .value = !self.index.marks(here.node, self.v.logic_failure) });
    if (goals.overflowed or goals.len == 0) return;
    for (goals.items[0..goals.len]) |goal| {
        if (settledBy(self, facts.items[0..facts.len], goal) == null) return;
    }
    const guard = settledBy(self, facts.items[0..facts.len], goals.items[0]).?;
    const line = ts.ts_node_start_point(guard).row + 1;
    try weak.weak(self, here.function, .{ .node = here.node, .rule = "guarded-assertion", .message = try self.say("This assertion can never fail: the check on line {d} already settles '{s}'.", .{ line, here.condition.text(self.source) }) });
    const finding = self.s.diagnostics.last() orelse return;
    if (!std.mem.eql(u8, finding.rule, "guarded-assertion")) return;
    const span = scope.lineAlone(self, here.node) orelse return;
    finding.fix = try self.say("Delete line {d}, `{s}`; the check on line {d} already settles it.", .{ ts.ts_node_start_point(here.node).row + 1, here.node.text(self.source), line });
    finding.edit = .{ .start = span.start, .end = span.end + 1, .replacement = "" };
}

/// Breaks `start` into the literals it amounts to. A false `a || b` is two false facts and a true
/// `a && b` two true goals; `!a` flips its operand; brackets are seen through. A fact that is a
/// true `a && b` is both parts true, and a goal that is a false `a || b` needs both parts false.
fn split(self: *File, out: *Literals, start: Literal) void {
    if (ts.ts_node_end_byte(start.node) > self.source.len) assert.panic("{s}: {f} ends past the {d}-byte file; pass a node from the tree parsed from this file", .{ self.work.facts.path, start.node.where(), self.source.len });
    const before = out.len;
    var pending: Literals = .{};
    pending.add(start);
    var steps: usize = 0;
    while (pending.len > 0) : (steps += 1) {
        if (steps > max_literals * 4) {
            out.overflowed = true;
            return;
        }
        pending.len -= 1;
        var literal = pending.items[pending.len];
        literal.node = unwrap(self, literal.node);
        if (self.index.marks(literal.node, self.v.logic_not)) {
            const operand = onlyOperand(self, literal.node) orelse {
                out.add(literal);
                continue;
            };
            pending.add(.{ .node = operand, .value = !literal.value });
            continue;
        }
        const conjunction = self.index.marks(literal.node, self.v.logic_and) and literal.value;
        const disjunction = self.index.marks(literal.node, self.v.logic_or) and !literal.value;
        const parts = if (conjunction or disjunction) operands(self, literal.node) else null;
        if (parts) |pair| {
            pending.add(.{ .node = pair[0], .value = literal.value });
            pending.add(.{ .node = pair[1], .value = literal.value });
            continue;
        }
        out.add(literal);
    }
    if (pending.overflowed) out.overflowed = true;
    if (out.len == before and !out.overflowed) assert.panic("{s}: split {f} into no literals; every branch of split() adds one or more", .{ self.work.facts.path, start.node.where() });
}

/// The guard condition whose fact settles `goal`, or null when none does.
fn settledBy(self: *File, facts: []const Literal, goal: Literal) ?ts.Node {
    if (facts.len > max_literals) assert.panic("{s}: {d} facts against the {d} held", .{ self.work.facts.path, facts.len, max_literals });
    if (ts.ts_node_is_null(goal.node)) assert.panic("{s}: settling a goal with a null node; split() adds only captured nodes", .{self.work.facts.path});
    for (facts) |fact| {
        if (sameText(fact.node.text(self.source), goal.node.text(self.source))) {
            if (fact.value == goal.value) return fact.node;
            continue;
        }
        if (fact.value != goal.value and complementary(self, fact.node, goal.node)) return fact.node;
    }
    return null;
}

/// Whether `a` and `b` compare the same two operands with opposite operators, as `x !== y` and
/// `x === y`, so one is true exactly when the other is false.
fn complementary(self: *File, a: ts.Node, b: ts.Node) bool {
    if (ts.ts_node_end_byte(a) > ts.ts_node_start_byte(b)) assert.panic("{s}: the settled condition {f} ends after the asserted {f} starts; facts come from statements before the assertion", .{ self.work.facts.path, a.where(), b.where() });
    if (ts.ts_node_end_byte(b) > self.source.len) assert.panic("{s}: the asserted {f} ends past the {d}-byte file; pass a node from the tree parsed from this file", .{ self.work.facts.path, b.where(), self.source.len });
    if (!self.index.marks(a, self.v.logic_relation) or !self.index.marks(b, self.v.logic_relation)) return false;
    const left = operands(self, a) orelse return false;
    const right = operands(self, b) orelse return false;
    if (!sameText(left[0].text(self.source), right[0].text(self.source))) return false;
    if (!sameText(left[1].text(self.source), right[1].text(self.source))) return false;
    const first = operator(self, a, left);
    const second = operator(self, b, right);
    for (complements) |pair| {
        if (sameText(first, pair[0]) and sameText(second, pair[1])) return true;
        if (sameText(first, pair[1]) and sameText(second, pair[0])) return true;
    }
    return false;
}

/// The operator between a comparison's two operands, as written: `!==`, `is not`, `~=`.
fn operator(self: *File, node: ts.Node, pair: [2]ts.Node) []const u8 {
    const start = ts.ts_node_end_byte(pair[0]);
    const end = ts.ts_node_start_byte(pair[1]);
    if (end < start) assert.panic("{s}: the operands of {f} overlap; @logic.relation must capture a comparison of two operands", .{ self.work.facts.path, node.where() });
    if (end > ts.ts_node_end_byte(node)) assert.panic("{s}: the right operand of {f} ends past it; pass a node from the tree parsed from this file", .{ self.work.facts.path, node.where() });
    return std.mem.trim(u8, self.source[start..end], " \t\r\n");
}

/// The expression inside any brackets around `node`.
fn unwrap(self: *File, node: ts.Node) ts.Node {
    if (ts.ts_node_is_null(node)) assert.panic("{s}: unwrapping a null node; split() passes only captured nodes", .{self.work.facts.path});
    var inner = node;
    for (0..max_literals) |_| {
        if (!self.index.marks(inner, self.v.logic_group)) return inner;
        inner = onlyOperand(self, inner) orelse return inner;
    }
    if (ts.ts_node_end_byte(inner) > ts.ts_node_end_byte(node)) assert.panic("{s}: unwrapping {f} reached {f}, outside it", .{ self.work.facts.path, node.where(), inner.where() });
    if (ts.ts_node_start_byte(inner) < ts.ts_node_start_byte(node)) assert.panic("{s}: unwrapping {f} reached {f}, which starts before it", .{ self.work.facts.path, node.where(), inner.where() });
    return inner;
}

/// The one named child of a negation or bracket, or null when it has another number of them.
fn onlyOperand(self: *File, node: ts.Node) ?ts.Node {
    const pair = children(self, node);
    if (pair.count > 3) assert.panic("{s}: counted {d} children of {f}, past the 3 that mean more than two; children() stops at 3", .{ self.work.facts.path, pair.count, node.where() });
    if (pair.count == 1 and ts.ts_node_end_byte(pair.nodes[0]) > ts.ts_node_end_byte(node)) assert.panic("{s}: the operand {f} of {f} ends after it; tree-sitter nests a child inside its parent", .{ self.work.facts.path, pair.nodes[0].where(), node.where() });
    return if (pair.count == 1) pair.nodes[0] else null;
}

/// The two named children of a binary expression, or null when it has another number of them.
fn operands(self: *File, node: ts.Node) ?[2]ts.Node {
    const pair = children(self, node);
    if (pair.count > 3) assert.panic("{s}: counted {d} children of {f}, past the 3 that mean more than two; children() stops at 3", .{ self.work.facts.path, pair.count, node.where() });
    if (pair.count == 2 and ts.ts_node_end_byte(pair.nodes[0]) > ts.ts_node_start_byte(pair.nodes[1])) assert.panic("{s}: the operands of {f} overlap; tree-sitter children never do", .{ self.work.facts.path, node.where() });
    return if (pair.count == 2) pair.nodes else null;
}

const Children = struct { nodes: [2]ts.Node = undefined, count: usize = 0 };

/// Up to two named children of `node` that are not comments, and whether there are more: a count
/// of 3 means more than two.
fn children(self: *File, node: ts.Node) Children {
    if (ts.ts_node_is_null(node)) assert.panic("{s}: listing the children of a null node; pass a node the query captured", .{self.work.facts.path});
    var found: Children = .{};
    const count = ts.ts_node_child_count(node);
    for (0..count) |i| {
        const child = ts.ts_node_child(node, @intCast(i));
        if (!ts.ts_node_is_named(child) and !self.index.marks(child, self.v.proof_operand)) continue;
        if (self.index.marks(child, self.v.comment)) continue;
        if (found.count == 2) return .{ .nodes = found.nodes, .count = 3 };
        found.nodes[found.count] = child;
        found.count += 1;
    }
    if (found.count > count) assert.panic("{s}: kept {d} of the {d} children of {f}", .{ self.work.facts.path, found.count, count, node.where() });
    return found;
}
