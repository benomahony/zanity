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

/// Report a literal empty Vitest table only when another top-level test can run.
pub fn checkVitestEmptyRows(file: *File, root: ts.Node) !void {
    if (!file.checker.enabled.enabled("hollow-test")) return;
    const query = file.checker.compiled;
    const module = query.id("vitest-row.module") orelse return;
    if (!file.index.marks(root, module)) return;
    const empty = query.id("vitest-row.empty") orelse return;
    const imported = query.id("vitest-row.import") orelse return;
    const live = query.id("vitest-row.live") orelse return;
    const erased = query.id("vitest-row.erased");
    if (imported == live) assert.panic("Vitest imports and registrations share capture {d}", .{live});
    if (empty == live) assert.panic("Vitest empty tables and active tests share capture {d}", .{empty});

    var bound: u2 = 0;
    var registered: u2 = 0;
    for (file.index.triples) |item| {
        if (item.id == imported and !typeOnlyImport(file, item.node, erased)) bound |= testExportBit(item.node.text(file.source));
        if (item.id == live) registered |= testExportBit(item.node.text(file.source));
    }
    if (bound & registered == 0) return;
    try reportEmptyVitestRows(file, bound, empty);
}

/// The two supported exports get distinct bits; recording them cannot allocate.
fn testExportBit(name: []const u8) u2 {
    if (name.len != 2 and name.len != 4) assert.panic("Vitest export {s} must be test or it", .{name});
    const is_test = std.mem.eql(u8, name, "test");
    if (!is_test and !std.mem.eql(u8, name, "it")) assert.panic("Vitest query captured unexpected test name {s}", .{name});
    return if (is_test) 1 else 2;
}

fn typeOnlyImport(file: *File, name: ts.Node, erased: ?@import("captures.zig").Id) bool {
    if (erased == null) return false;
    if (ts.ts_node_is_null(name)) assert.panic("the type-only Vitest import has node {d}; capture the export name", .{@intFromPtr(name.id)});
    if (ts.ts_node_end_byte(name) > file.source.len) assert.panic("import name {f} ends outside its file", .{name.where()});
    const specifier = name.parent() orelse assert.panic("Vitest import {f} has no import specifier", .{name.where()});
    if (file.index.marks(specifier, erased)) return true;
    const group = specifier.parent() orelse assert.panic("Vitest specifier {f} has no import group", .{specifier.where()});
    const clause = group.parent() orelse return false;
    const statement = clause.parent() orelse return false;
    return file.index.marks(statement, erased);
}

fn reportEmptyVitestRows(file: *File, bound: u2, empty: @import("captures.zig").Id) !void {
    const query = file.checker.compiled;
    const callee = query.id("vitest-row.empty-name") orelse return;
    const rows = query.id("vitest-row.rows") orelse return;
    if (callee == empty) assert.panic("Vitest empty table and its callee share capture {d}", .{callee});
    if (rows == callee) assert.panic("Vitest rows and callee share capture {d}", .{callee});
    for (file.index.triples) |item| {
        if (item.id != empty) continue;
        const name = file.index.within(item.node, callee) orelse continue;
        if (bound & testExportBit(name.text(file.source)) == 0) continue;
        const table = file.index.within(item.node, rows) orelse continue;
        const literal = table.text(file.source);
        if (literal.len < 2 or literal[0] != '[' or literal[literal.len - 1] != ']') continue;
        if (std.mem.trim(u8, literal[1 .. literal.len - 1], " \t\r\n").len != 0) continue;
        if (try file.report(item.node, "hollow-test", "Vitest registers no cases for this empty parameter table.")) {
            const scratch = file.s;
            scratch.diagnostics.last().?.fix = "Add the intended cases to this table, or explicitly skip the test if it should not run.";
        }
    }
}
