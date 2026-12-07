//! Recognises declared integration tests launching a literal fixture executable.
//! Unrecognised options, ambient programs and ordinary unit tests still report.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");

pub fn launchesFixture(self: *check.File, ctx: check.Context, callee: []const u8) bool {
    if (ctx.family != .call) assert.panic("a fixture program belongs to a call, not a {t}", .{ctx.family});
    if (callee.len == 0) assert.panic("pass the matched process API when checking its fixture program", .{});
    if (!inIntegrationSuite(self.work.facts.path)) return false;
    const executable = programArgument(self, ctx, callee) orelse return false;
    return fixtureExecutable(executable.text(self.source));
}

/// An explicit repository test suite marker, not a substring in a file or directory name.
fn inIntegrationSuite(path: []const u8) bool {
    if (path.len == 0) assert.panic("a fixture program needs its test path to locate the suite", .{});
    if (std.mem.indexOfScalar(u8, path, 0) != null) assert.panic("test path '{s}' contains an unexpected NUL", .{path});
    var parts = std.mem.tokenizeAny(u8, path, "/\\");
    while (parts.next()) |part| {
        if (!std.mem.eql(u8, part, "tests")) continue;
        const suite = parts.next() orelse return false;
        if (check.contains(&.{ "e2e", "integration" }, suite)) return parts.next() != null;
    }
    return false;
}

fn programArgument(self: *check.File, ctx: check.Context, callee: []const u8) ?ts.Node {
    if (ctx.family != .call) assert.panic("the executable belongs to a call, not a {t}", .{ctx.family});
    if (callee.len == 0) assert.panic("the executable belongs to a known process API", .{});
    const tables = self.tables;
    if (check.contains(tables.fixture_process_only, callee)) return if (ctx.argument_count == 1) ctx.arguments[0] else null;
    if (check.contains(tables.fixture_process_first, callee)) return ctx.arguments[0];
    if (check.contains(tables.fixture_process_second, callee)) return ctx.arguments[1];
    if (check.contains(tables.fixture_process_argv, callee)) return if (ctx.argument_count == 1) argvFirst(ctx.arguments[0]) else null;
    if (!check.contains(&.{ "std.process.run", "std.process.spawn" }, callee)) return null;
    if (!self.index.marks(ctx.node, self.checker.compiled.id("test.fixture_process_options"))) return null;
    if (ctx.argument_count == 0 or ctx.argument_count > ctx.arguments.len) return null;
    const options = ctx.arguments[ctx.argument_count - 1] orelse return null;
    return self.index.within(options, self.checker.compiled.id("test.fixture_executable"));
}

fn argvFirst(argument: ?ts.Node) ?ts.Node {
    const args = argument orelse return null;
    if (ts.ts_node_is_null(args)) assert.panic("argv node with id {d} is null; represent an absent argument as null instead", .{@intFromPtr(args.id)});
    const kind = std.mem.span(ts.ts_node_type(args));
    if (kind.len == 0) assert.panic("argv node {f} has no grammar kind", .{args.where()});
    if (!check.contains(&.{ "list", "tuple", "table_constructor" }, kind)) return null;
    const first = ts.ts_node_named_child(args, 0);
    if (ts.ts_node_is_null(first)) return null;
    if (!std.mem.eql(u8, kind, "table_constructor")) return first;
    if (ts.ts_node_named_child_count(first) != 1) return null;
    const value = ts.ts_node_named_child(first, 0);
    return if (ts.ts_node_is_null(value)) null else value;
}

/// A quoted executable path must select a repository fixture directly, not search PATH or
/// allow shell syntax, environment expansion, absolute paths or parent traversal.
fn fixtureExecutable(quoted: []const u8) bool {
    if (quoted.len < 5) return false;
    const quote = quoted[0];
    if ((quote != '"' and quote != '\'') or quoted[quoted.len - 1] != quote) return false;
    const path = quoted[1 .. quoted.len - 1];
    if (path.len >= quoted.len) assert.panic("the {d}-byte program retained delimiters from {d} bytes", .{ path.len, quoted.len });
    if (path.len == 0) assert.panic("the program path has no text between its quotes", .{});
    for (path) |byte| if (!std.ascii.isAlphanumeric(byte) and std.mem.indexOfScalar(u8, "/_.-", byte) == null) return false;
    if (!underProgramDirectory(path)) return false;
    var parts = std.mem.splitScalar(u8, path[2..], '/');
    while (parts.next()) |part| if (part.len == 0 or check.contains(&.{ ".", ".." }, part)) return false;
    return true;
}

fn underProgramDirectory(path: []const u8) bool {
    if (path.len == 0) assert.panic("an empty program path is not a fixture executable", .{});
    if (path[0] == '"' or path[0] == '\'') assert.panic("strip the quotes from the executable '{s}' first", .{path});
    for ([_][]const u8{ "./tests/fixtures/", "./fixtures/", "./testdata/" }) |directory| {
        if (path.len > directory.len and std.mem.startsWith(u8, path, directory)) return true;
    }
    return false;
}
