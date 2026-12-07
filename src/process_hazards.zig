//! Calls that run unreviewable code or stop the entire process.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const profile = @import("rule_profile.zig");
const File = check.File;
const Context = check.Context;
const contains = check.contains;

/// A call that runs code no one can review: a bare builtin such as Python's `compile(source, ...)`,
/// or a method that evaluates code on any receiver, such as `obj.eval()`. `re.compile` is neither,
/// and nor is `getattr(obj, 'name')`, whose attribute is named in the source.
pub fn checkForbiddenCall(self: *File, ctx: Context, name: []const u8) !void {
    const timing = profile.beginFileRule("forbidden-call", self);
    defer profile.endFileRule(timing, self);
    if (ctx.family != .call) assert.panic("{s}: checking {f} for a forbidden call, but it is a {t}; call checkForbiddenCall() only from closeCall()", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: the call {f} has an empty name; capture the callee as @call.name in the language's zanity.scm", .{ self.work.facts.path, ctx.node.where() });
    const forbidden = if (ctx.receiver == null) self.tables.forbidden_calls else self.tables.forbidden_methods;
    if (!contains(forbidden, name) and self.calleeIn(ctx, name, self.tables.forbidden_qualified_calls) == null) return;
    const attribute = ctx.receiver == null and contains(self.tables.attribute_calls, name);
    if (attribute and literalName(self, ctx.arguments[1])) return;
    if (!try self.report(ctx.callee orelse ctx.name.?, "forbidden-call", try self.say("Calling '{s}' runs code that can't be reviewed or checked before it runs.", .{name}))) return;
    self.s.diagnostics.last().?.fix = if (attribute)
        try self.say("The attribute's name here comes from a value; look it up in a dict of the attributes you allow, or call '{s}' with the name written out.", .{name})
    else if (std.mem.eql(u8, name, "globals") or std.mem.eql(u8, name, "locals"))
        try self.say("Pass the values the code needs explicitly instead of reading '{s}()'.", .{name})
    else
        try self.say("Parse the input as data, such as JSON, or map each allowed name to the code it runs, instead of running it with '{s}'.", .{name});
}

/// Whether `argument` is a string literal holding a plain name, such as `"headers"`.
fn literalName(self: *File, argument: ?ts.Node) bool {
    const node = argument orelse return false;
    const text = node.text(self.source);
    if (ts.ts_node_start_byte(node) > ts.ts_node_end_byte(node)) assert.panic("{s}: the argument {f} runs backwards; pass a node from a live tree", .{ self.work.facts.path, node.where() });
    if (text.len < 3) return false;
    const quote = text[0];
    if ((quote != '"' and quote != '\'') or text[text.len - 1] != quote) return false;
    for (text[1 .. text.len - 1]) |c| if (!(std.ascii.isAlphanumeric(c) or c == '_')) return false;
    if (ts.ts_node_end_byte(node) > self.source.len) assert.panic("{s}: the argument {f} ends past the file; pass a node from this file", .{ self.work.facts.path, node.where() });
    return true;
}

/// A call that stops the process outside the program's entry point.
pub fn checkProcessExit(self: *File, ctx: Context, name: []const u8, at: ts.Node) !void {
    const timing = profile.beginFileRule("process-exit", self);
    defer profile.endFileRule(timing, self);
    if (ctx.family != .call) assert.panic("{s}: checking {f} for a process exit, but it is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking an unnamed call for a process exit; capture @call.name in the language query", .{self.work.facts.path});
    const m = self.calleeIn(ctx, name, self.tables.process_exit_calls) orelse return;
    if (atEntryPoint(self)) return;
    _ = try self.report(at, "process-exit", try self.say("'{s}' stops the whole process, so callers cannot recover or finish cleanup.", .{m}));
}

/// Whether the code runs as the program's entry point, at the top level of a script or in `main`,
/// where stopping the process is the boundary process-exit asks for.
fn atEntryPoint(self: *File) bool {
    const function = self.enclosingFunction() orelse return true;
    const name = function.name orelse return false;
    if (ts.ts_node_end_byte(name) > self.source.len) assert.panic("{s}: the function name {f} ends past the {d} bytes of source; pass a node from this file's tree", .{ self.work.facts.path, name.where(), self.source.len });
    if (function.family != .function) assert.panic("{s}: the enclosing construct {f} is a {t}, not a function", .{ self.work.facts.path, function.node.where(), function.family });
    return std.mem.eql(u8, name.text(self.source), "main");
}
