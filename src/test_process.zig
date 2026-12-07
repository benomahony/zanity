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
    const quoted = executable.text(self.source);
    const path = literalFixturePath(quoted) orelse return false;
    return underProgramDirectory(path);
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
    if (check.contains(tables.fixture_process_argv, callee)) return if (ctx.argument_count == 1) argvFirst(self, ctx.arguments[0]) else null;
    if (!check.contains(&.{ "std.process.run", "std.process.spawn" }, callee)) return null;
    if (!self.index.marks(ctx.node, self.checker.compiled.id("test.fixture_process_options"))) return null;
    if (ctx.argument_count == 0 or ctx.argument_count > ctx.arguments.len) return null;
    const options = ctx.arguments[ctx.argument_count - 1] orelse return null;
    return self.index.within(options, self.checker.compiled.id("test.fixture_executable"));
}

fn argvFirst(self: *check.File, argument: ?ts.Node) ?ts.Node {
    const args = argument orelse return null;
    if (ts.ts_node_is_null(args)) assert.panic("argv node with id {d} is null; represent an absent argument as null instead", .{@intFromPtr(args.id)});
    if (!self.index.marks(args, self.checker.compiled.id("test.fixture_argv"))) return null;
    const program = self.index.within(args, self.checker.compiled.id("test.fixture_executable"));
    if (program == null) assert.panic("marked argument vector {f} has no fixture executable; query must capture its first entry", .{args.where()});
    return program;
}

/// Decode only a literal repository-relative path with ordinary components.
pub fn literalFixturePath(quoted: []const u8) ?[]const u8 {
    if (quoted.len < 3) return null;
    const quote = quoted[0];
    if ((quote != '"' and quote != '\'') or quoted[quoted.len - 1] != quote) return null;
    const raw = quoted[1 .. quoted.len - 1];
    if (raw.len + 2 != quoted.len) assert.panic("the decoded fixture path has {d} bytes from {d} quoted bytes; remove exactly both delimiters", .{ raw.len, quoted.len });
    if (raw.len == 0) assert.panic("a fixture path has no text between its quotes", .{});
    for (raw) |byte| if (!std.ascii.isAlphanumeric(byte) and std.mem.indexOfScalar(u8, "/_.-", byte) == null) return null;
    const relative = if (std.mem.startsWith(u8, raw, "./")) raw[2..] else raw;
    var parts = std.mem.splitScalar(u8, relative, '/');
    while (parts.next()) |part| if (part.len == 0 or check.contains(&.{ ".", ".." }, part)) return null;
    return raw;
}

fn underProgramDirectory(path: []const u8) bool {
    if (path.len == 0) assert.panic("an empty program path is not a fixture executable", .{});
    if (path[0] == '"' or path[0] == '\'') assert.panic("strip the quotes from the executable '{s}' first", .{path});
    for ([_][]const u8{ "./tests/fixtures/", "./fixtures/", "./testdata/" }) |directory| {
        if (path.len > directory.len and std.mem.startsWith(u8, path, directory)) return true;
    }
    return false;
}
