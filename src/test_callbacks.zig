//! Recognizes test doubles whose callback routes responses by the supplied arguments.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const File = check.File;
const Context = check.Context;
const contains = check.contains;
const header = check.header;

/// A test double given behaviour that branches on what it is called with, such as
/// `vi.fn((url) => url.includes("/users") ? users : orders)`: the stand-in routes requests the way
/// the thing it replaces does, so the test checks that copy, and a fake that answers every call
/// hides the code calling the wrong one.
pub fn checkBranchingDouble(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: checking {f} for a branching double, but it is a {t}; call checkBranchingDouble() only from closeCall(), with a call context", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: the call {f} has an empty name; capture the callee as @call.name in the language's zanity.scm", .{ self.work.facts.path, ctx.node.where() });
    const double = self.calleeIn(ctx, name, self.tables.test_doubles) orelse
        (if (ctx.receiver != null and contains(self.tables.double_behaviour_methods, name)) name else null);
    const callee = double orelse if (self.index.marks(ctx.node, self.v.double_construct))
        if (ctx.callee) |callee_node| callee_node.text(self.source) else name
    else
        return;
    for (ctx.arguments) |maybe| {
        const argument = maybe orelse continue;
        const behaviour = if (self.index.marks(argument, self.v.double_behaviour))
            argument
        else
            try namedBehaviour(self, argument) orelse continue;
        const branch = self.index.within(behaviour, self.v.double_branch) orelse continue;
        _ = try self.report(branch, "branching-double", try self.say("The stand-in given to '{s}' picks its answer by what it is called with, at '{s}', so it re-implements what it replaces and the test checks that copy.", .{ callee, header(branch.text(self.source)) }));
        return;
    }
}

/// Finds a callback declaration in an enclosing namespace, never in an unrelated container.
fn namedBehaviour(self: *File, argument: ts.Node) !?ts.Node {
    const named = self.checker.compiled.id("double.named") orelse return null;
    const reference = self.index.within(argument, self.checker.compiled.id("double.reference")) orelse argument;
    const wanted = reference.text(self.source);
    if (wanted.len == 0) assert.panic("{s}: mock callback {f} has no name", .{ self.work.facts.path, argument.where() });
    const scopes = try self.ancestorsOf(argument);
    if (scopes.len == 0) assert.panic("{s}: mock callback {f} has no namespace", .{ self.work.facts.path, argument.where() });
    for (self.index.triples) |candidate| {
        if (candidate.id != named or !std.mem.eql(u8, candidate.node.text(self.source), wanted)) continue;
        const declaration = candidate.node.parent() orelse continue;
        const owner = declaration.parent() orelse continue;
        for (scopes) |scope| if (owner.eql(scope)) return declaration;
    }
    return null;
}
