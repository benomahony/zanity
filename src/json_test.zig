//! The --json contract: one object per run, holding every finding and the run's totals, for a
//! single check and for each rerun under --watch. Parsing is strict, so a renamed, missing or
//! retyped field fails here rather than in a reader.
const std = @import("std");
const Io = std.Io;
const assert = @import("assert.zig");
const paths = @import("paths");
const zanity_cli = @import("zanity_cli");
const Repository = @import("scratch_repository_test.zig").Repository;

const Finding = struct {
    path: []const u8,
    line: u32,
    column: u32,
    severity: []const u8,
    rule: []const u8,
    message: []const u8,
    fix: []const u8,
    matching_total: ?usize,
    next_offset: ?usize,
    edit_start: ?u32,
    edit_end: ?u32,
    edit_text: ?[]const u8,
    id: []const u8,
    classification: []const u8,
};

const Totals = struct {
    errors: usize,
    warnings: usize,
    files: usize,
    flagged: usize,
    skipped: usize,
    elapsed_ms: u64,
};

const Run = struct {
    findings: []const Finding,
    totals: Totals,
};

const unasserted = "def f(x):\n    return x\n";

/// Runs zanity check --json with assertion-density alone, and `flags`, on a.py holding `source`,
/// in a fresh directory with a store of its own, and returns the one line it printed.
fn checkJsonLine(arena: std.mem.Allocator, source: []const u8, flags: []const []const u8, status: u8) ![]const u8 {
    if (source.len == 0) assert.panic("checking an empty a.py; give it source to check", .{});
    if (status > 1) assert.panic("expected exit status {d}; a check exits 0 when clean and 1 on findings", .{status});
    var repository = try Repository.initRepository(arena, "assertion-density", source);
    defer repository.tmp.cleanup();
    const run = try repository.check(try std.mem.concat(arena, []const u8, &.{ &.{"--json"}, flags }), status);
    try std.testing.expect(std.mem.endsWith(u8, run.stdout, "}\n"));
    try std.testing.expectEqual(@as(?usize, run.stdout.len - 1), std.mem.indexOfScalar(u8, run.stdout, '\n'));
    return run.stdout;
}

/// Runs a plain check, with no report filter, and parses its object strictly.
fn checkJson(arena: std.mem.Allocator, source: []const u8, status: u8) !Run {
    return std.json.parseFromSliceLeaky(Run, arena, try checkJsonLine(arena, source, &.{}, status), .{});
}

test "--json writes one object, on one line, with each finding and totals that count them" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const run = try checkJson(arena_state.allocator(), unasserted, 1);
    try std.testing.expectEqual(@as(usize, 1), run.findings.len);
    try std.testing.expectEqualStrings("assertion-density", run.findings[0].rule);
    try std.testing.expectEqualStrings("error", run.findings[0].severity);
    try std.testing.expectEqual(Totals{ .errors = 1, .warnings = 0, .files = 1, .flagged = 1, .skipped = 0, .elapsed_ms = run.totals.elapsed_ms }, run.totals);
}

test "--json and --plain quote a file that is not UTF-8 as text, and offer no edit JSON cannot hold" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var repository = try Repository.initRepository(arena, "assertion-message", "def f(x):\n    assert x\n    assert x == '\xe9'\n");
    defer repository.tmp.cleanup();
    const run = try std.json.parseFromSliceLeaky(Run, arena, (try repository.check(&.{"--json"}, 0)).stdout, .{});
    try std.testing.expectEqual(2, run.findings.len);
    try std.testing.expect(run.findings[0].edit_text != null);
    try std.testing.expectEqual(null, run.findings[1].edit_text);
    try std.testing.expect(std.mem.indexOf(u8, run.findings[1].fix, "assert x == '\u{FFFD}'") != null);
    for ([_][]const u8{ "--json", "--plain" }) |format| {
        const printed = (try repository.check(&.{format}, 0)).stdout;
        try std.testing.expect(std.unicode.utf8ValidateSlice(printed));
        // The replacement character is written as itself; a list of byte values has no quotes.
        try std.testing.expectEqual(null, std.mem.indexOf(u8, printed, "[87,"));
    }
}

test "--json on a clean run still writes the object, with no findings and zero totals" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const run = try checkJson(arena_state.allocator(), "x = 1\n", 0);
    try std.testing.expectEqual(@as(usize, 0), run.findings.len);
    try std.testing.expectEqual(Totals{ .errors = 0, .warnings = 0, .files = 1, .flagged = 0, .skipped = 0, .elapsed_ms = run.totals.elapsed_ms }, run.totals);
}

/// A paged run: the findings shown, its totals and where the pages stand. Other fields of the
/// report-filter object are not part of this test.
const PagedRun = struct {
    findings: []const Finding,
    totals: Totals,
    pagination: struct { matching_total: usize, returned: usize, next_offset: ?usize },
};

test "--json totals count every finding of the run, however few one page shows" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const line = try checkJsonLine(arena, unasserted ++ "\n\ndef g(y):\n    return y\n", &.{ "--page-size", "1" }, 1);
    const run = try std.json.parseFromSliceLeaky(PagedRun, arena, line, .{ .ignore_unknown_fields = true });
    try std.testing.expectEqual(@as(usize, 1), run.findings.len);
    try std.testing.expectEqual(@as(usize, 2), run.totals.errors);
    try std.testing.expectEqual(@as(usize, 2), run.pagination.matching_total);
    try std.testing.expectEqual(@as(?usize, 1), run.pagination.next_offset);
}

const watch_probe =
    \\import json, pathlib, queue, subprocess, sys, threading
    \\exe, work = sys.argv[1:]
    \\root = pathlib.Path(work)
    \\p = subprocess.Popen([exe, 'check', '.', '--rules', 'assertion-density', '--watch', '--json'], cwd=work, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    \\q = queue.Queue()
    \\threading.Thread(target=lambda: [q.put(line) for line in p.stdout], daemon=True).start()
    \\keys = {'errors', 'warnings', 'files', 'flagged', 'skipped', 'elapsed_ms'}
    \\try:
    \\    first = json.loads(q.get(timeout=30))
    \\    assert set(first) == {'findings', 'totals'} and set(first['totals']) == keys, first
    \\    assert first['totals']['errors'] == 1 and len(first['findings']) == 1, first
    \\    (root / 'a.py').write_text('x = 1\n')
    \\    for _ in range(8):
    \\        after = json.loads(q.get(timeout=30))
    \\        if after['totals']['errors'] == 0:
    \\            break
    \\    assert set(after) == {'findings', 'totals'} and set(after['totals']) == keys, after
    \\    assert after['findings'] == [] and after['totals']['warnings'] == 0, after
    \\    print('clean')
    \\finally:
    \\    p.terminate()
    \\    p.wait(timeout=10)
;

/// Runs watch_probe against the built zanity in `tmp`, where a.py holds unasserted code.
fn probeWatch(arena: std.mem.Allocator, tmp: *std.testing.TmpDir) !std.process.RunResult {
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "a.py", .data = unasserted });
    const exe = try Io.Dir.cwd().realPathFileAlloc(std.testing.io, paths.zanity, arena);
    const work = try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena);
    if (!std.fs.path.isAbsolute(exe)) assert.panic("the built zanity resolved to a relative path, {s}; realPathFileAlloc returns absolute paths", .{exe});
    if (!std.fs.path.isAbsolute(work)) assert.panic("the watch workspace resolved to a relative path, {s}; realPathFileAlloc returns absolute paths", .{work});
    return zanity_cli.runProbe(arena, std.testing.io, .{ .script = watch_probe, .exe = exe, .work = work });
}

test "--json under --watch writes one object per run, so a reader ends each run on its totals" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const probe = try probeWatch(arena_state.allocator(), &tmp);
    if (!probe.term.success()) std.debug.print("watch probe failed:\n{s}\n{s}\n", .{ probe.stdout, probe.stderr });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, probe.term);
    try std.testing.expectEqualStrings("clean\n", probe.stdout);
}
