//! End-to-end tests of --format sarif and --output: the log against the published schema and
//! against the one kept in tests/sarif, and what stays the same from one check to the next.
const std = @import("std");
const Io = std.Io;
const assert = @import("assert.zig");
const Repository = @import("scratch_repository_test.zig").Repository;
const max_flags = @import("scratch_repository_test.zig").max_flags;
const withoutElapsed = @import("report_totals_test.zig").withoutElapsed;

/// What the tests read of a log.
const Log = struct {
    runs: [1]struct { results: []const Result },

    const Region = struct { startLine: usize, startColumn: ?usize = null };
    const Result = struct {
        ruleId: []const u8,
        baselineState: ?[]const u8 = null,
        partialFingerprints: struct { @"zanityIdentity/v1": []const u8 },
        locations: [1]struct { physicalLocation: struct { artifactLocation: struct { uri: []const u8 }, region: Region } },
    };
};

/// The results of a check, once its log has passed the schema.
fn resultsOf(repository: *const Repository, flags: []const []const u8) ![]const Log.Result {
    if (flags.len + 2 > max_flags) assert.panic("{d} flags leave no room for --format sarif", .{flags.len});
    const all = try std.mem.concat(repository.arena, []const u8, &.{ flags, &.{ "--format", "sarif" } });
    const run = try repository.check(all, 0);
    try expectValid(repository.arena, run.stdout);
    const log = try std.json.parseFromSliceLeaky(Log, repository.arena, run.stdout, .{ .ignore_unknown_fields = true });
    if (log.runs.len != 1) assert.panic("a log of {d} runs; zanity writes one", .{log.runs.len});
    return log.runs[0].results;
}

fn expectValid(arena: std.mem.Allocator, log: []const u8) !void {
    if (log.len == 0) assert.panic("validating an empty log; the check should have written one", .{});
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "log.sarif", .data = log });
    const path = try tmp.dir.realPathFileAlloc(std.testing.io, "log.sarif", arena);
    const run = try std.process.run(arena, std.testing.io, .{ .argv = &.{ "python3", "tests/sarif/validate.py", path } });
    if (run.stderr.len > 0) std.debug.print("{s}", .{run.stderr});
    try std.testing.expectEqualStrings("", run.stdout);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, run.term);
    if (!std.mem.endsWith(u8, log, "}\n")) assert.panic("the log ends in '{s}'; it should be one line", .{log[log.len -| 10..]});
}

fn readKept(arena: std.mem.Allocator, comptime name: []const u8) ![]const u8 {
    if (name.len == 0) assert.panic("reading a file of tests/sarif with no name", .{});
    const kept = try Io.Dir.cwd().readFileAlloc(std.testing.io, "tests/sarif/" ++ name, arena, .limited(1 << 16));
    if (kept.len == 0) assert.panic("tests/sarif/{s} is empty", .{name});
    return kept;
}

/// The kept fixture, one finding with an edit and one without.
fn initFixture(arena: std.mem.Allocator) !Repository {
    const source = try readKept(arena, "a.py");
    if (std.mem.count(u8, source, "assert ") != 2) assert.panic("tests/sarif/a.py should hold 2 assertions:\n{s}", .{source});
    const repository = try Repository.initRepository(arena, "assertion-message", source);
    if (repository.work.len == 0) assert.panic("the fixture's repository has no directory", .{});
    return repository;
}

test "a check's SARIF log is valid and holds each finding, its rule, place, identity and edit" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var repository = try initFixture(arena);
    defer repository.tmp.cleanup();
    const run = try repository.check(&.{ "--format", "sarif" }, 0);
    try expectValid(arena, run.stdout);
    const Any = std.json.Value;
    var written = try std.json.parseFromSliceLeaky(Any, arena, run.stdout, .{});
    const driver = written.object.get("runs").?.array.items[0].object.get("tool").?.object.getPtr("driver").?;
    // The version is this build's own, so the kept log has none.
    try std.testing.expect(driver.object.orderedRemove("version"));
    const kept = try readKept(arena, "a.sarif");
    try std.testing.expectEqualStrings(kept, try std.fmt.allocPrint(arena, "{s}\n", .{try std.json.Stringify.valueAlloc(arena, written, .{ .whitespace = .indent_2 })}));
}

test "a clean check still writes a valid log, with no results" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    var repository = try Repository.initRepository(arena_state.allocator(), "assertion-message", "print(1)\n");
    defer repository.tmp.cleanup();
    try std.testing.expectEqual(0, (try resultsOf(&repository, &.{})).len);
}

test "a file that is not UTF-8 leaves the log valid, without the edits UTF-8 cannot hold" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var repository = try Repository.initRepository(arena, "assertion-message", "def f(x):\n    assert x\n    assert x == '\xe9'\n");
    defer repository.tmp.cleanup();
    const run = try repository.check(&.{ "--format", "sarif" }, 0);
    try expectValid(arena, run.stdout);
    try std.testing.expectEqual(1, std.mem.count(u8, run.stdout, "\"fixes\":"));
    try std.testing.expect(std.mem.indexOf(u8, run.stdout, "`assert x == '\u{FFFD}'") != null);
}

test "a fingerprint survives lines moving above its finding, and changes with the finding's line" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    var repository = try Repository.initRepository(arena_state.allocator(), "assertion-message", "def f(x):\n    assert x\n");
    defer repository.tmp.cleanup();
    const first = (try resultsOf(&repository, &.{}))[0];
    try repository.write("import os\n\n\ndef f(x):\n    assert x\n");
    const moved = (try resultsOf(&repository, &.{}))[0];
    try std.testing.expectEqual(2, first.locations[0].physicalLocation.region.startLine);
    try std.testing.expectEqual(5, moved.locations[0].physicalLocation.region.startLine);
    try std.testing.expectEqualStrings(first.partialFingerprints.@"zanityIdentity/v1", moved.partialFingerprints.@"zanityIdentity/v1");
    try repository.write("def f(x):\n    assert x > 0\n");
    const edited = (try resultsOf(&repository, &.{}))[0];
    if (std.mem.eql(u8, first.partialFingerprints.@"zanityIdentity/v1", edited.partialFingerprints.@"zanityIdentity/v1")) return error.TestSameFingerprint;
}

test "with a baseline, each result says whether it is new, unchanged or absent" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    var repository = try Repository.initRepository(arena_state.allocator(), "assertion-message", "def f(x):\n    assert x\n    assert x > 0\n");
    defer repository.tmp.cleanup();
    for (try resultsOf(&repository, &.{})) |result| try std.testing.expectEqual(null, result.baselineState);
    _ = try repository.check(&.{ "--baseline", "b.json", "--capture-baseline" }, 0);
    try repository.write("def f(x):\n    assert x\n    assert x > 1\n");
    const found = try resultsOf(&repository, &.{ "--baseline", "b.json" });
    const States = std.enums.EnumFieldStruct(enum { new, unchanged, absent }, usize, 0);
    var states: States = .{};
    for (found) |result| {
        const state = result.baselineState orelse return error.TestExpectedState;
        const region = result.locations[0].physicalLocation.region;
        inline for (.{ "new", "unchanged", "absent" }) |name| if (std.mem.eql(u8, state, name)) {
            @field(states, name) += 1;
        };
        // The line an absent finding was on has changed, so its column means nothing now.
        try std.testing.expectEqual(std.mem.eql(u8, state, "absent"), region.startColumn == null);
    }
    try std.testing.expectEqual(States{ .new = 1, .unchanged = 1, .absent = 1 }, states);
    try std.testing.expectEqual(3, found.len);
}

test "--output writes what --format prints, beside the usual report" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var repository = try initFixture(arena);
    defer repository.tmp.cleanup();
    const alone = try repository.check(&.{ "--format", "sarif", "--fail-on", "warning" }, 1);
    const both = try repository.check(&.{ "--format", "human", "--output", "sarif:out.sarif", "--output=json:out.json", "--fail-on", "warning" }, 1);
    try std.testing.expectEqualStrings(alone.stdout, try repository.tmp.dir.readFileAlloc(std.testing.io, "sub/out.sarif", arena, .limited(1 << 16)));
    const json = try repository.tmp.dir.readFileAlloc(std.testing.io, "sub/out.json", arena, .limited(1 << 16));
    const Findings = struct { findings: []const struct { rule: []const u8 } };
    try std.testing.expectEqual(2, (try std.json.parseFromSliceLeaky(Findings, arena, json, .{ .ignore_unknown_fields = true })).findings.len);
    const human = try repository.check(&.{ "--format", "human", "--fail-on", "warning" }, 1);
    try std.testing.expectEqualStrings(human.stdout, both.stdout);
    try std.testing.expectEqual(1, std.mem.count(u8, both.stderr, "zanity: "));
}

test "--format takes the names its shorthands stand for, and refuses two at once" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var repository = try initFixture(arena);
    defer repository.tmp.cleanup();
    for ([_][]const u8{ "json", "plain", "agent" }) |name| {
        const short = try repository.check(&.{try std.fmt.allocPrint(arena, "--{s}", .{name})}, 0);
        const long = try repository.check(&.{ "--format", name }, 0);
        const expected, const actual = if (std.mem.eql(u8, name, "agent")) .{ try withoutElapsed(arena, short.stdout), try withoutElapsed(arena, long.stdout) } else .{ short.stdout, long.stdout };
        // A run's time and the command line it repeats are its own.
        const compared = std.mem.indexOfDiff(u8, expected, actual) orelse continue;
        if (std.mem.indexOf(u8, expected[0..compared], "\"elapsed_ms\":") == null and std.mem.indexOf(u8, expected[0..compared], "Inspect/export: ") == null) {
            std.debug.print("--format {s} differs from --{s} at: {s}\n", .{ name, name, expected[compared..] });
            return error.TestDifferentOutput;
        }
    }
    for ([_][]const []const u8{ &.{ "--format", "sarif", "--json" }, &.{ "--format", "sarif", "--agent" }, &.{ "--format", "sarif", "--watch" }, &.{ "--statistics", "--output", "sarif:x" }, &.{ "--format", "xml" }, &.{ "--output", "x.sarif" } }) |flags| {
        const refused = try repository.check(flags, 2);
        try std.testing.expectEqualStrings("", refused.stdout);
    }
}
