//! Which calls in a file pass a value for one of a function's parameters.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const File = check.File;
const Context = check.Context;

/// The most levels a called name sits below its call, as in `a.b.name(x)`.
const max_name_depth = 4;
const identifier_bytes = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_";

/// The calls to a function in its file, and how many of them pass the parameter asked about.
pub const CallTally = struct { total: usize = 0, passing: usize = 0 };

/// The function's formal parameters around the one asked about.
const Slot = struct {
    name: []const u8,
    /// Every name the function's parameters declare.
    declared: []const check.Parameter,
    /// How many formal parameters come before it, or null when that can't be told.
    before: ?usize,
    /// Whether the first is a receiver, such as `self`, that `object.name(...)` doesn't write.
    receiver: bool,
    /// Whether one before it takes every other argument, so it is only passed by name.
    by_name_only: bool,
};

/// Counts the calls in the file to `ctx`'s function, named `name`, and those that pass `parameter`.
/// A call that can't be read for certain, such as one spreading a list, counts as passing it.
pub fn countCalls(self: *File, ctx: Context, name: []const u8, parameter: ts.Node) CallTally {
    if (ctx.family != .function) assert.panic("{s}: counting calls to {f}, which is a {t}, not a function", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: counting calls to an unnamed function; skip unnamed functions first", .{self.work.facts.path});
    const called = self.checker.compiled.id("call.name") orelse return .{};
    const own = ts.ts_node_start_byte(ctx.name orelse ctx.node);
    const slot = slotOf(self, ctx, parameter);
    var calls: CallTally = .{};
    for (self.index.triples) |t| {
        if (t.id != called or t.key.start == own or !std.mem.eql(u8, t.node.text(self.source), name)) continue;
        const call = callAround(self, t.node, max_name_depth) orelse continue;
        calls.total += 1;
        const on_object = t.key.start > 0 and self.source[t.key.start - 1] == '.';
        calls.passing += @intFromBool(passes(self, call, slot, on_object));
    }
    return calls;
}

fn slotOf(self: *File, ctx: Context, parameter: ts.Node) Slot {
    const at = ts.ts_node_start_byte(parameter);
    const declared = self.s.signature.items()[ctx.parameter_start..][0..ctx.parameter_count];
    var slot: Slot = .{ .name = parameter.text(self.source), .declared = declared, .before = null, .receiver = false, .by_name_only = false };
    if (slot.name.len == 0) assert.panic("{s}: the parameter at {f} has no name; skip unnamed parameters first", .{ self.work.facts.path, parameter.where() });
    if (at < ts.ts_node_start_byte(ctx.node)) assert.panic("{s}: the parameter {f} starts before its function {f}", .{ self.work.facts.path, parameter.where(), ctx.node.where() });
    const formal = self.checker.compiled.id("function.parameter") orelse return slot;
    var before: usize = 0;
    for (self.index.capturesWithin(ctx.node)) |t| {
        if (t.key.start > at) break;
        if (t.id != formal or !ownParameter(self, ctx.node, t.node)) continue;
        if (ts.ts_node_end_byte(t.node) > at) {
            slot.before = before;
            continue;
        }
        const text = t.node.text(self.source);
        const leading = leadingName(text);
        if (before == 0 and leading.len > 0) slot.receiver = check.contains(self.tables.self_receivers, leading);
        if (std.mem.startsWith(u8, text, "*") or std.mem.indexOf(u8, text, "...") != null) slot.by_name_only = true;
        before += 1;
    }
    return slot;
}

/// Whether `name` is one of the function's own parameters rather than one inside a parameter's type,
/// such as `msg` in `logger: (msg: string) => void`: in every grammar a parameter's name sits at
/// most four levels below its function: name, parameter, parameter list, function, and in Odin the
/// declaration, `name :: proc(...)`, that binds the function's value to its name.
pub fn ownParameter(self: *File, function: ts.Node, name: ts.Node) bool {
    if (ts.ts_node_start_byte(name) < ts.ts_node_start_byte(function)) assert.panic("{s}: the parameter {f} starts before its function {f}; capture parameters inside @function.outer", .{ self.work.facts.path, name.where(), function.where() });
    var current = name;
    for (0..4) |_| {
        current = current.parent() orelse return false;
        if (current.eql(function)) return true;
    }
    if (current.eql(name)) assert.panic("{s}: climbing from {f} stayed on it; parent() must return the enclosing node", .{ self.work.facts.path, name.where() });
    return false;
}

/// The name a parameter's text starts with, past the `&` or `mut` of a receiver; empty for a
/// destructured one, such as `{ a, b }`.
fn leadingName(text: []const u8) []const u8 {
    if (text.len == 0) assert.panic("reading the name of an empty parameter; @function.parameter captures visible text", .{});
    var rest = std.mem.trimStart(u8, text, "& ");
    if (std.mem.startsWith(u8, rest, "mut ")) rest = rest["mut ".len..];
    if (rest.len > text.len) assert.panic("trimming '{s}' gave the longer '{s}'", .{ text, rest });
    return rest[0 .. std.mem.indexOfNone(u8, rest, identifier_bytes) orelse rest.len];
}

/// The nearest call around `node`, at most `depth` levels up.
fn callAround(self: *File, node: ts.Node, depth: usize) ?ts.Node {
    const outer = self.checker.compiled.id("call.outer") orelse return null;
    if (depth == 0) assert.panic("{s}: looked no levels up from {f} for its call", .{ self.work.facts.path, node.where() });
    if (ts.ts_node_is_null(node)) assert.panic("{s}: looked for the call around a null node", .{self.work.facts.path});
    var current = self.parentOf(node);
    for (0..depth) |_| {
        const candidate = current orelse return null;
        if (self.index.marks(candidate, outer)) return candidate;
        current = self.parentOf(candidate);
    }
    return null;
}

/// Whether `call` passes the parameter in `slot`, by position or by name.
fn passes(self: *File, call: ts.Node, slot: Slot, on_object: bool) bool {
    const text = call.text(self.source);
    if (text.len == 0) assert.panic("{s}: the call {f} covers no text; capture the whole call as @call.outer", .{ self.work.facts.path, call.where() });
    if (slot.name.len == 0) assert.panic("{s}: asked whether {f} passes an unnamed parameter", .{ self.work.facts.path, call.where() });
    const argument = self.checker.compiled.id("call.argument") orelse return true;
    const before = slot.before orelse return true;
    if (text[text.len - 1] != ')') return true;
    var positional: usize = 0;
    var seen: usize = 0;
    for (self.index.capturesWithin(call)) |t| {
        if (t.id != argument or self.index.marks(t.node, self.v.comment)) continue;
        const holder = callAround(self, t.node, max_name_depth) orelse return true;
        if (!holder.eql(call)) continue;
        seen += 1;
        const shown = t.node.text(self.source);
        if (std.mem.startsWith(u8, shown, "*") or std.mem.indexOf(u8, shown, "...") != null) return true;
        const label = labelOf(self.source, t.node) orelse {
            positional += 1;
            continue;
        };
        if (std.mem.eql(u8, label, slot.name)) return true;
        if (!declares(self, slot.declared, label)) return true;
    }
    if (seen == 0) return !std.mem.endsWith(u8, std.mem.trimEnd(u8, text[0 .. text.len - 1], " \t\r\n"), "(");
    if (slot.by_name_only) return false;
    return positional + @intFromBool(slot.receiver and on_object) > before;
}

/// The name an argument is passed by, as `seed` in `seed=1` or `seed: 1`, whether the capture
/// covers the whole of it or only the value.
fn labelOf(source: []const u8, argument: ts.Node) ?[]const u8 {
    const start = ts.ts_node_start_byte(argument);
    const end = ts.ts_node_end_byte(argument);
    if (start >= end or end > source.len) assert.panic("the argument {f} is not a stretch of the {d}-byte file", .{ argument.where(), source.len });
    const text = source[start..end];
    const name_end = std.mem.indexOfNone(u8, text, identifier_bytes) orelse text.len;
    const after = std.mem.trimStart(u8, text[name_end..], " ");
    if (name_end > 0 and after.len > 1 and after[0] == '=' and after[1] != '=' and after[1] != '>') return text[0..name_end];
    const left = std.mem.trimEnd(u8, source[0..start], " \t\r\n");
    if (left.len < 2 or (left[left.len - 1] != ':' and left[left.len - 1] != '=')) return null;
    const label = std.mem.trimEnd(u8, left[0 .. left.len - 1], " ");
    const from = if (std.mem.lastIndexOfNone(u8, label, identifier_bytes)) |at| at + 1 else 0;
    if (from > label.len) assert.panic("the label before {f} starts at {d}, past its end", .{ argument.where(), from });
    return if (from == label.len) null else label[from..];
}

/// Whether one of a function's parameters is named `label`. An argument passed by another name,
/// such as Swift's external one, can't be matched to its parameter.
fn declares(self: *File, declared: []const check.Parameter, label: []const u8) bool {
    if (label.len == 0) assert.panic("{s}: matching an argument with no name; labelOf() returns null for one", .{self.work.facts.path});
    if (declared.len > self.s.signature.len) assert.panic("{s}: matching '{s}' with {d} parameters of {d} recorded", .{ self.work.facts.path, label, declared.len, self.s.signature.len });
    for (declared) |parameter| if (std.mem.eql(u8, parameter.name.text(self.source), label)) return true;
    return false;
}
