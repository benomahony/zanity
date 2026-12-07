//! The same expression written out several times in one function, so a change to it has to be
//! made in every copy, and a reader has to check that the copies really are the same.
const std = @import("std");
const profile = @import("rule_profile.zig");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const rules = @import("rules.zig");
const check = @import("check.zig");
const File = check.File;
const Context = check.Context;
const contains = check.contains;
const scope = @import("scope.zig");
/// The most reported expressions compared against.
const max_reported = 64;

const Repeat = @import("constructs.zig").Repeat;

/// Records what a call changes: the receiver of a method that mutates it, such as `items.pop()`,
/// and anything passed by address, as `&cursor` is.
pub fn noteCallWrites(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: noting what {f} changes, but it is a {t}, not a call; call noteCallWrites() only from closeCall()", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: the call {f} has an empty name; capture the callee as @call.name", .{ self.work.facts.path, ctx.node.where() });
    if (contains(self.tables.mutating_calls, name)) if (ctx.receiver) |receiver| try noteWrite(self, ctx.node, receiver.text(self.source));
    for (ctx.arguments) |argument| if (argument) |a| {
        const text = a.text(self.source);
        if (std.mem.startsWith(u8, text, "&")) try noteWrite(self, ctx.node, std.mem.trimStart(u8, text[1..], " "));
    };
}

/// Records that the code at `node` writes to `target`: an assignment's target, a receiver a method
/// changes, or a value passed by address, as `&cursor` is.
pub fn noteWrite(self: *File, node: ts.Node, target: []const u8) !void {
    if (!self.checker.enabled.enabled("duplicated-expression")) return;
    if (ts.ts_node_end_byte(node) > self.source.len) assert.panic("{s}: the write at {f} ends past the {d}-byte file; pass a node from this file's tree", .{ self.work.facts.path, node.where(), self.source.len });
    const name = if (std.mem.startsWith(u8, target, "mut ")) target[4..] else target;
    const end = std.mem.indexOfNone(u8, name, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_$@") orelse name.len;
    if (end == 0) return;
    if (end > name.len) assert.panic("{s}: the written name runs {d} bytes into the {d}-byte target '{s}'; noteWrite() must slice within it", .{ self.work.facts.path, end, name.len, name });
    try self.s.writes.add(.{ .at = ts.ts_node_start_byte(node), .root = name[0..end] });
}

/// Records an expression captured as `@expression.repeatable` against the function it is in, when
/// it computes something (a call, an index or arithmetic, not a plain member read such as
/// `ctx.node`), is on one line, is used rather than called for its effect or returned on the way
/// out, isn't part of an assertion, and is long enough that writing it again is duplication
/// rather than idiom.
pub fn noteRepeatable(self: *File, node: ts.Node) !void {
    if (!self.checker.enabled.enabled("duplicated-expression")) return;
    if (ts.ts_node_end_byte(node) <= ts.ts_node_start_byte(node)) assert.panic("{s}: the expression {f} covers no text; put @expression.repeatable on the whole expression in the language's zanity.scm", .{ self.work.facts.path, node.where() });
    if (!candidate(self, node)) return;
    const text = node.text(self.source);
    var hasher = std.hash.Wyhash.init(0);
    var size: u32 = 0;
    for (text) |c| if (!std.ascii.isWhitespace(c)) {
        hasher.update(&.{c});
        size += 1;
    };
    if (size > text.len) assert.panic("{s}: counted {d} visible bytes in the {d}-byte expression {f}; noteRepeatable() must count each byte once", .{ self.work.facts.path, size, text.len, node.where() });
    try self.s.repeats.add(.{ .node = node, .hash = hasher.final(), .size = size });
}

/// Whether an `@expression.repeatable` capture is one computation worth writing once: it computes
/// something, sits on one line in a function outside a test or an assertion, is used rather than
/// called for its effect or returned, is long enough to matter, and gives the same value each
/// time it runs.
pub fn candidate(self: *File, node: ts.Node) bool {
    if (ts.ts_node_end_byte(node) > self.source.len) assert.panic("{s}: the expression {f} ends past the {d}-byte file; pass a node from this file's tree", .{ self.work.facts.path, node.where(), self.source.len });
    if (self.enclosingFunction() == null or self.innermost(.assertion) != null) return false;
    if (self.index.marks(node, self.v.chain_link)) return false;
    if (self.index.marks(node, self.checker.compiled.id("call.discarded"))) return false;
    if (self.index.marks(node, self.checker.compiled.id("expression.returned"))) return false;
    const text = node.text(self.source);
    if (std.mem.indexOfScalar(u8, text, '\n') != null) return false;
    var size: u32 = 0;
    for (text) |c| size += @intFromBool(!std.ascii.isWhitespace(c));
    if (size > text.len) assert.panic("{s}: counted {d} visible bytes in the {d}-byte expression {f}; candidate() must count each byte once", .{ self.work.facts.path, size, text.len, node.where() });
    if (size < rules.min_repeated_expression) return false;
    return !(copiesDiffer(self, text) or self.inTest() or self.inTestFile());
}

/// Whether the expression calls, or names, a method that changes state, such as `items.pop()`,
/// whose copies each do something, so they aren't duplicates.
fn mutates(self: *File, text: []const u8) bool {
    if (text.len == 0) assert.panic("{s}: asked whether an empty expression changes state; the @expression.repeatable capture matched no text", .{self.work.facts.path});
    const callee = if (text[text.len - 1] == ')') text[0 .. std.mem.indexOfScalar(u8, text, '(') orelse return false] else text;
    const name = callee[if (std.mem.lastIndexOfAny(u8, callee, ".:>")) |at| at + 1 else 0..];
    if (name.len > callee.len) assert.panic("{s}: the called name '{s}' is longer than its callee '{s}'; mutates() must slice the name out of the callee", .{ self.work.facts.path, name, callee });
    return name.len > 0 and contains(self.tables.mutating_calls, name);
}

/// Whether the expression makes a new object, as `new Event()` or Python's `Event()` do, whose
/// copies are each a different object, so computing it once would share one.
fn constructs(self: *File, text: []const u8) bool {
    if (text.len == 0) assert.panic("{s}: asked whether an empty expression makes an object; the @expression.repeatable capture matched no text", .{self.work.facts.path});
    if (std.mem.startsWith(u8, text, "new ")) return true;
    if (!self.tables.constructors_capitalised or text[text.len - 1] != ')') return false;
    const callee = text[0 .. std.mem.indexOfScalar(u8, text, '(') orelse return false];
    const name = callee[if (std.mem.lastIndexOfScalar(u8, callee, '.')) |at| at + 1 else 0..];
    if (name.len > callee.len) assert.panic("{s}: the called name '{s}' is longer than its callee '{s}'; capture the name inside the callee in the language's zanity.scm", .{ self.work.facts.path, name, callee });
    return name.len > 0 and std.ascii.isUpper(name[0]);
}

/// Whether copies of the expression aren't the same computation: each changes state, makes a new
/// object or gives its own value, so writing it once would change what the code does.
fn copiesDiffer(self: *File, text: []const u8) bool {
    if (text.len == 0) assert.panic("{s}: asked whether copies of an empty expression differ; the @expression.repeatable capture matched no text", .{self.work.facts.path});
    if (std.mem.indexOfScalar(u8, text, '\n') != null) assert.panic("{s}: '{s}' spans lines; noteRepeatable() skips those first", .{ self.work.facts.path, text });
    return mutates(self, text) or constructs(self, text) or varies(self, text);
}

/// Whether each copy of the expression gives its own value, as a clock or a random call does, or
/// the expression is a generic type such as `dict[str, Any]`, which isn't computed at all.
fn varies(self: *File, text: []const u8) bool {
    if (text.len == 0) assert.panic("{s}: asked whether an empty expression varies; the @expression.repeatable capture matched no text", .{self.work.facts.path});
    const bracket = std.mem.indexOfScalar(u8, text, '[');
    if (bracket) |at| if (at > 0 and text[text.len - 1] == ']' and contains(self.tables.generic_types, text[0..at])) return true;
    if (text[text.len - 1] != ')') return false;
    const open = std.mem.indexOfScalar(u8, text, '(') orelse return false;
    if (open == 0) return false;
    if (open >= text.len) assert.panic("{s}: the call '{s}' opens at {d}, past its end", .{ self.work.facts.path, text, open });
    return contains(self.tables.nondeterministic, text[0..open]);
}

/// A name for the variable that holds an expression computed once: its last word of two or more
/// letters, such as `retry_at` for `data.get('retry_at')`, or empty when it has none.
fn variableName(text: []const u8) []const u8 {
    if (text.len == 0) assert.panic("naming a variable for an empty expression; noteRepeatable() skips short ones", .{});
    var end = text.len;
    for (0..text.len) |_| {
        while (end > 0 and !(std.ascii.isAlphanumeric(text[end - 1]) or text[end - 1] == '_')) end -= 1;
        var start = end;
        while (start > 0 and (std.ascii.isAlphanumeric(text[start - 1]) or text[start - 1] == '_')) start -= 1;
        if (end - start >= 2 and std.ascii.isAlphabetic(text[start])) return text[start..end];
        if (start == 0) return "";
        end = start;
    }
    if (end > text.len) assert.panic("looking for a name in '{s}' from byte {d}, past its end", .{ text, end });
    return "";
}

/// Reports each expression written `rules.min_repeats` times or more in the function that is
/// closing, once, at its first copy; an expression inside a larger one that is reported is not.
/// Then forgets the function's expressions, so the enclosing function sees only its own.
pub fn checkRepeats(self: *File, ctx: Context, name: []const u8) !void {
    const timing = profile.beginFileRule("duplicated-expression", self);
    defer profile.endFileRule(timing, self);
    if (ctx.family != .function) assert.panic("{s}: checking repeated expressions of {f}, which is a {t}, not a function; call checkRepeats() only from closeFunction()", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    const all = self.s.repeats.items();
    if (ctx.repeat_mark > all.len) assert.panic("{s}: '{s}' marked its expressions from {d}, but only {d} are recorded; closeFunction() must forget only the closing function's expressions", .{ self.work.facts.path, name, ctx.repeat_mark, all.len });
    const mine = all[ctx.repeat_mark..];
    defer self.s.repeats.len = ctx.repeat_mark;
    std.mem.sort(Repeat, mine, {}, biggestFirst);
    var groups: [64]CopyGroup = undefined;
    var reported: usize = 0;
    var i: usize = 0;
    while (i < mine.len) {
        const group: CopyGroup = .{ .start = i, .end = groupEnd(mine, i) };
        i = group.end;
        const copies = mine[group.start..group.end];
        if (copies.len < rules.min_repeats or covered(mine, groups[0..reported], copies)) continue;
        if (changesBetween(self, copies)) continue;
        const first = earliest(copies);
        const text = first.text(self.source);
        if (try self.report(first, "duplicated-expression", try self.say("'{s}' is written {d} times in '{s}', so a change to it has to be made in every copy.", .{ text, copies.len, name }))) {
            const variable = variableName(text);
            self.s.diagnostics.last().?.fix = if (variable.len > 0)
                try self.say("Compute `{s}` once, before line {d}, into a variable such as '{s}', and use that in all {d} places.", .{ text, ts.ts_node_start_point(first).row + 1, variable, copies.len })
            else
                try self.say("Compute `{s}` once, before line {d}, into a variable named for what it is, and use that in all {d} places.", .{ text, ts.ts_node_start_point(first).row + 1, copies.len });
        }
        if (reported < groups.len) {
            groups[reported] = group;
            reported += 1;
        }
    }
    if (reported > groups.len) assert.panic("{s}: kept {d} reported groups in room for {d}; checkRepeats() must stop keeping them when full", .{ self.work.facts.path, reported, groups.len });
}

const CopyGroup = struct { start: usize, end: usize };

/// Whether something the expression reads is written between its first copy and its last, as
/// `self.at` is between the reads of `self.bytes[self.at]` in a parser, so the copies differ.
fn changesBetween(self: *File, copies: []const Repeat) bool {
    if (copies.len < 2) assert.panic("{s}: asked whether {d} copy changes between copies; checkRepeats() only asks about groups of min_repeats", .{ self.work.facts.path, copies.len });
    var first: u32 = std.math.maxInt(u32);
    var last: u32 = 0;
    for (copies) |c| {
        first = @min(first, ts.ts_node_end_byte(c.node));
        last = @max(last, ts.ts_node_start_byte(c.node));
    }
    if (first == std.math.maxInt(u32)) assert.panic("{s}: the {d} copies of an expression end nowhere; changesBetween() must take each copy's end", .{ self.work.facts.path, copies.len });
    const text = copies[0].node.text(self.source);
    for (self.s.writes.items()) |w| {
        if (w.root.len == 0) assert.panic("{s}: a write at byte {d} has no name; noteWrite() must skip targets without one", .{ self.work.facts.path, w.at });
        if (w.at <= first or w.at >= last) continue;
        if (scope.containsWord(text, w.root)) return true;
    }
    return false;
}

fn biggestFirst(_: void, a: Repeat, b: Repeat) bool {
    if (a.size == 0 or b.size == 0) assert.panic("sorting an expression with no visible characters; noteRepeatable() records only those of min_repeated_expression or more", .{});
    if (a.node.id == null or b.node.id == null) assert.panic("sorting a repeated expression with no node; noteRepeatable() records captured nodes", .{});
    if (a.size != b.size) return a.size > b.size;
    if (a.hash != b.hash) return a.hash < b.hash;
    return ts.ts_node_start_byte(a.node) < ts.ts_node_start_byte(b.node);
}

/// Where the run of copies of `items[start]` ends.
fn groupEnd(items: []const Repeat, start: usize) usize {
    if (start >= items.len) assert.panic("a group of repeated expressions starts at {d} of {d}; checkRepeats() must stop at the end", .{ start, items.len });
    var end = start + 1;
    while (end < items.len and items[end].hash == items[start].hash and items[end].size == items[start].size) end += 1;
    if (end <= start) assert.panic("the group starting at {d} ends at {d}; a group holds at least the expression it starts with", .{ start, end });
    return end;
}

/// Whether every copy sits inside a copy of an expression already reported, like `item.get` inside
/// `item.get("price", 0)`, so the larger finding covers it.
fn covered(items: []const Repeat, reported: []const CopyGroup, copies: []const Repeat) bool {
    if (copies.len == 0) assert.panic("asked whether an empty group of copies is covered; groupEnd() always returns at least one", .{});
    if (reported.len > max_reported) assert.panic("{d} reported groups, more than checkRepeats() keeps; it must stop recording at its array's length", .{reported.len});
    if (reported.len == 0) return false;
    for (copies) |copy| {
        if (!insideAny(items, reported, copy.node)) return false;
    }
    return true;
}

fn insideAny(items: []const Repeat, reported: []const CopyGroup, node: ts.Node) bool {
    if (node.id == null) assert.panic("asked whether a null node is inside a reported expression; pass a copy's node", .{});
    for (reported) |group| {
        if (group.end > items.len) assert.panic("a reported group ends at {d}, past the {d} expressions; checkRepeats() records groups from groupEnd()", .{ group.end, items.len });
        for (items[group.start..group.end]) |r| {
            if (ts.ts_node_start_byte(node) >= ts.ts_node_start_byte(r.node) and ts.ts_node_end_byte(node) <= ts.ts_node_end_byte(r.node)) return true;
        }
    }
    return false;
}

fn earliest(copies: []const Repeat) ts.Node {
    if (copies.len == 0) assert.panic("asked for the first of no copies; groupEnd() always returns at least one", .{});
    var first = copies[0].node;
    for (copies[1..]) |c| if (ts.ts_node_start_byte(c.node) < ts.ts_node_start_byte(first)) {
        first = c.node;
    };
    if (ts.ts_node_start_byte(first) > ts.ts_node_start_byte(copies[0].node)) assert.panic("the earliest copy {f} starts after another copy {f}; earliest() must keep the smaller start", .{ first.where(), copies[0].node.where() });
    return first;
}
