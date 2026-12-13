//! The test runner `zig build test-integration` uses: Zig's own terminal runner, with each
//! test's wall time on its line and the slowest tests listed at the end, so a CI log shows
//! where the time went.
const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const testing = std.testing;

pub const std_options: std.Options = .{ .logFn = log };

/// The slowest tests listed after the run.
const slowest_shown = 10;

var log_err_count: usize = 0;

/// Which share of the tests one run takes: every `count`th test, starting at test `index`.
const Shard = struct { index: usize, count: usize };

/// The shard `--shard INDEX/COUNT` names, so `zig build` can run one binary as several processes
/// at once; with no arguments the run takes every test.
fn shardOf(args: []const [:0]const u8) Shard {
    if (args.len == 0) std.debug.panic("the test runner got no arguments, not even its own path; the process that started it passed an empty argv", .{});
    if (args.len == 1) return .{ .index = 0, .count = 1 };
    if (args.len != 3 or !std.mem.eql(u8, args[1], "--shard")) std.debug.panic("the test runner takes only --shard INDEX/COUNT but got {d} arguments starting '{s}'; fix the Run step in build.zig", .{ args.len - 1, args[1] });
    const spec = args[2];
    const slash = std.mem.indexOfScalar(u8, spec, '/') orelse std.debug.panic("--shard '{s}' has no '/'; pass it as INDEX/COUNT, e.g. 0/4", .{spec});
    const index = std.fmt.parseInt(usize, spec[0..slash], 10) catch |err| std.debug.panic("--shard '{s}' has an index that is not a number ({t}); pass INDEX/COUNT, e.g. 0/4", .{ spec, err });
    const count = std.fmt.parseInt(usize, spec[slash + 1 ..], 10) catch |err| std.debug.panic("--shard '{s}' has a count that is not a number ({t}); pass INDEX/COUNT, e.g. 0/4", .{ spec, err });
    if (count == 0 or index >= count) std.debug.panic("--shard {d}/{d} names no shard; the index runs from 0 to one less than the count", .{ index, count });
    return .{ .index = index, .count = count };
}

/// The tests `shard` takes, written into `taken`: every `count`th one from its index, so tests
/// that sit together in one file, as the slow ones do, land in different shards.
fn shardTests(taken: []std.builtin.TestFn, all: []const std.builtin.TestFn, shard: Shard) []const std.builtin.TestFn {
    if (shard.count == 0 or shard.index >= shard.count) std.debug.panic("shard {d}/{d} names no shard; shardOf() checks every shard it returns", .{ shard.index, shard.count });
    if (taken.len < all.len) std.debug.panic("{d} slots for {d} tests; main() allocates one per test, enough for any shard", .{ taken.len, all.len });
    var len: usize = 0;
    var i = shard.index;
    while (i < all.len) : (i += shard.count) {
        taken[len] = all[i];
        len += 1;
    }
    return taken[0..len];
}

const Entry = struct { name: []const u8, ms: u64, skipped: bool = false };

/// The buffers one pass writes into: each test's result and the index order for the
/// slowest-tests list, one slot per test the pass runs.
const Buffers = struct { entries: []Entry, order: []usize };

/// What one shard's run counted, so main() can decide the exit code at the entry point.
const Tally = struct { passed: usize, skipped: usize, failed: usize, leaks: usize };

/// The process state, the shard it runs and the output stream it writes its report to.
const PassContext = struct { init: std.process.Init.Minimal, io: Io, shard: Shard, out: *Io.Writer };

/// Upper bound on captured shard report bytes read by `--summarize`.
const max_report_bytes = 512 * 1024;

pub fn main(init: std.process.Init.Minimal) !void {
    const io = Io.Threaded.global_single_threaded.io();
    var arena_state = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const args = try init.args.toSlice(arena);
    if (args.len < 1) std.debug.panic("the test runner got {d} arguments, not even its own path; the process that started it passed an empty argv", .{args.len});
    // builtin.test_functions is no longer comptime-known, so the per-test buffers are
    // allocated at runtime like std's own test runner does.
    const all_tests = builtin.test_functions;
    if (all_tests.len == 0) std.debug.panic("the test binary compiled with no tests; the runner has nothing to shard or summarize", .{});
    const entries_buf = try arena.alloc(Entry, all_tests.len);
    const order_buf = try arena.alloc(usize, all_tests.len);
    var out_buffer: [4096]u8 = undefined;
    var out_writer: Io.File.Writer = .initStreaming(.stdout(), io, &out_buffer);
    const out = &out_writer.interface;
    if (args.len >= 2 and std.mem.eql(u8, args[1], "--summarize")) {
        const storage = try arena.alloc(u8, max_report_bytes);
        try summarizeReports(io, out, .{ .paths = args[2..], .storage = storage, .buffers = Buffers{ .entries = entries_buf, .order = order_buf } });

        try out.flush();
        return;
    }
    const slots = try arena.alloc(std.builtin.TestFn, all_tests.len);
    const shard = shardOf(args);
    const tests = shardTests(slots, all_tests, shard);
    const tally = try runShard(.{ .init = init, .io = io, .shard = shard, .out = out }, tests, Buffers{ .entries = entries_buf[0..tests.len], .order = order_buf[0..tests.len] });
    try out.flush();
    // Stopping the runner is main's job: the process-exit rule allows it at the entry point.
    if (log_err_count != 0) std.debug.print("{d} errors were logged.\n", .{log_err_count});
    if (tally.leaks != 0) std.debug.print("{d} tests leaked memory.\n", .{tally.leaks});
    if (log_err_count != 0 or tally.failed != 0 or tally.leaks != 0) std.process.exit(1);
}

fn runShard(run: PassContext, tests: []const std.builtin.TestFn, buffers: Buffers) !Tally {
    const init = run.init;
    const io = run.io;
    const out = run.out;
    const entries = buffers.entries;
    const order = buffers.order;
    const shard = run.shard;
    if (entries.len != tests.len) std.debug.panic("{d} entry slots for {d} tests", .{ entries.len, tests.len });
    var passed: usize = 0;
    var skipped: usize = 0;
    var failed: usize = 0;
    var leaks: usize = 0;
    for (tests, entries, 0..) |test_fn, *entry, i| {
        testing.allocator_instance = .init(std.heap.page_allocator, .{ .canary = 0xc3a701ba, .check_write_after_free = true });
        testing.io_instance = .init(testing.allocator, .{ .argv0 = .init(init.args), .environ = init.environ });
        testing.log_level = .warn;
        testing.environ = init.environ;
        const number = shard.index + i * shard.count + 1;
        try out.print("{d}/{d} {s}...", .{ number, builtin.test_functions.len, test_fn.name });
        const started = Io.Timestamp.now(io, .awake);
        const outcome = test_fn.func();
        const taken = started.untilNow(io, .awake).toMilliseconds();
        if (taken < 0) std.debug.panic("{s} took {d}ms; the awake clock never runs backwards, so runShard() must read it before and after the test", .{ test_fn.name, taken });
        const ms: u64 = @intCast(taken);
        entry.* = .{ .name = test_fn.name, .ms = ms };
        testing.io_instance.deinit();
        if (testing.allocator_instance.deinit() != 0) leaks += 1;
        if (outcome) |_| {
            passed += 1;
            try out.print("OK {d}ms\n", .{ms});
        } else |err| switch (err) {
            error.SkipZigTest => {
                skipped += 1;
                entry.skipped = true;
                try out.print("SKIP {d}ms\n", .{ms});
            },
            else => {
                failed += 1;
                try out.print("FAIL ({t}) {d}ms\n", .{ err, ms });
                std.debug.print("{d}/{d} {s}...FAIL ({t}) {d}ms\n", .{ number, builtin.test_functions.len, test_fn.name, err, ms });
                if (@errorReturnTrace()) |trace| std.debug.dumpErrorReturnTrace(trace);
            },
        }
    }
    if (passed + skipped + failed != tests.len) std.debug.panic("counted {d} outcomes for {d} tests; runShard() must count each test once", .{ passed + skipped + failed, tests.len });
    try printSlowest(out, entries, order);
    try out.print("{d} passed; {d} skipped; {d} failed.\n", .{ passed, skipped, failed });
    return .{ .passed = passed, .skipped = skipped, .failed = failed, .leaks = leaks };
}

/// The inputs `--summarize` reads: the shard report paths, the bytes they are read into and the
/// buffers the parsed results go into, one slot per compiled test.
const Summary = struct { paths: []const [:0]const u8, storage: []u8, buffers: Buffers };

/// Reads captured shard reports, puts each test back at its number among all the compiled
/// tests, prints them in that order and lists the slowest overall.
fn summarizeReports(io: Io, out: *Io.Writer, summary: Summary) !void {
    const paths = summary.paths;
    const storage = summary.storage;
    const entries_buf = summary.buffers.entries;
    const order_buf = summary.buffers.order;
    if (paths.len == 0) std.debug.panic("--summarize expects at least one shard report file", .{});
    if (entries_buf.len != order_buf.len) std.debug.panic("{d} entry slots vs {d} order slots", .{ entries_buf.len, order_buf.len });
    for (entries_buf) |*entry| entry.* = .{ .name = "", .ms = 0 };
    var used: usize = 0;
    var count: usize = 0;
    var passed: usize = 0;
    var skipped: usize = 0;
    for (paths) |path| {
        const text = try readReport(io, path, storage[used..]);
        used += text.len;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |line| {
            if (line.len == 0) continue;
            if (std.mem.eql(u8, line, "Slowest tests:")) break;
            const result = parseResultLine(line, entries_buf.len);
            if (entries_buf[result.index].name.len != 0) std.debug.panic("test {d} appears in two shard reports: '{s}' and '{s}'", .{ result.index + 1, entries_buf[result.index].name, result.entry.name });
            entries_buf[result.index] = result.entry;
            count += 1;
            if (result.entry.skipped) skipped += 1 else passed += 1;
        }
    }
    if (count != entries_buf.len) std.debug.panic("{d} shard reports hold {d} of the {d} compiled tests; every shard's report must reach --summarize", .{ paths.len, count, entries_buf.len });
    const entries = entries_buf;
    for (entries, 1..) |entry, n| {
        const tag = if (entry.skipped) "SKIP" else "OK";
        try out.print("{d}/{d} {s}...{s} {d}ms\n", .{ n, entries.len, entry.name, tag, entry.ms });
    }
    try printSlowest(out, entries, order_buf[0..count]);
    try out.print("{d} passed; {d} skipped; 0 failed.\n", .{ passed, skipped });
}

/// Reads one shard's report into `storage`, failing when it does not fit rather than
/// summarizing a cut-off report.
fn readReport(io: Io, path: []const u8, storage: []u8) ![]u8 {
    if (path.len == 0) std.debug.panic("--summarize got an empty report path; build.zig passes each shard's captured stdout", .{});
    if (storage.len == 0) std.debug.panic("no report storage left before reading '{s}'; readReport() fails on a full buffer before it can run out", .{path});
    const text = try Io.Dir.cwd().readFile(io, path, storage);
    if (text.len == storage.len) return error.ReportTooLarge;
    return text;
}

/// One parsed report line: the test's place among every compiled test, and its result.
const Result = struct { index: usize, entry: Entry };

fn parseResultLine(line: []const u8, total: usize) Result {
    const space = std.mem.indexOfScalar(u8, line, ' ') orelse std.debug.panic("unexpected test result line '{s}'; expected '<n>/<total> <name>...OK <ms>ms'", .{line});
    const slash = std.mem.indexOfScalar(u8, line[0..space], '/') orelse std.debug.panic("test result line '{s}' has no '<n>/<total>' before its name", .{line});
    const number = std.fmt.parseInt(usize, line[0..slash], 10) catch |err| std.debug.panic("test number in '{s}' is not a number ({t})", .{ line, err });
    if (number == 0 or number > total) std.debug.panic("test number {d} in '{s}' is outside the {d} compiled tests", .{ number, line, total });
    const rest = line[space + 1 ..];
    const ok_marker = "...OK ";
    const skip_marker = "...SKIP ";
    const Split = struct { idx: usize, len: usize, skipped: bool };
    const split: Split = if (std.mem.lastIndexOf(u8, rest, ok_marker)) |idx|
        .{ .idx = idx, .len = ok_marker.len, .skipped = false }
    else if (std.mem.lastIndexOf(u8, rest, skip_marker)) |idx|
        .{ .idx = idx, .len = skip_marker.len, .skipped = true }
    else
        std.debug.panic("unexpected test result line '{s}'; expected '...OK <ms>ms' or '...SKIP <ms>ms'", .{line});
    const ms_field = rest[split.idx + split.len ..];
    if (!std.mem.endsWith(u8, ms_field, "ms")) std.debug.panic("test duration '{s}' does not end in 'ms'", .{ms_field});
    const ms = std.fmt.parseInt(u64, ms_field[0 .. ms_field.len - 2], 10) catch |err| std.debug.panic("test duration '{s}' is not a number ({t})", .{ ms_field, err });
    return .{ .index = number - 1, .entry = .{ .name = rest[0..split.idx], .ms = ms, .skipped = split.skipped } };
}

/// Lists the slowest tests, longest first, picking each in turn into the front of `order`.
fn printSlowest(out: *Io.Writer, entries: []const Entry, order: []usize) !void {
    if (order.len != entries.len) std.debug.panic("{d} order slots for {d} tests; caller allocates one per test", .{ order.len, entries.len });
    if (entries.len > builtin.test_functions.len) std.debug.panic("{d} entries exceed {d} compiled tests", .{ entries.len, builtin.test_functions.len });

    for (order, 0..) |*slot, i| slot.* = i;
    try out.writeAll("Slowest tests:\n");
    for (0..@min(slowest_shown, order.len)) |rank| {
        var slowest = rank;
        for (order[rank..], rank..) |test_index, at| {
            if (entries[test_index].ms > entries[order[slowest]].ms) slowest = at;
        }
        std.mem.swap(usize, &order[rank], &order[slowest]);
        const shown = order[rank];
        if (shown >= entries.len) std.debug.panic("slowest index {d} out of range for {d} entries", .{ shown, entries.len });
        try out.print("{d:>8}ms {s}\n", .{ entries[shown].ms, entries[shown].name });
    }
}

/// Counts every error logged, so a test that logs one fails the run, as Zig's own runner does.
pub fn log(comptime level: std.log.Level, comptime scope: @EnumLiteral(), comptime format: []const u8, args: anytype) void {
    if (format.len == 0) @compileError("an empty " ++ @tagName(level) ++ " message was logged in scope " ++ @tagName(scope) ++ "; say what happened");
    if (comptime std.mem.endsWith(u8, format, "\n")) @compileError("the log message '" ++ format ++ "' ends in a newline; log() adds one, so remove it");
    if (@backingInt(level) <= @backingInt(std.log.Level.err)) log_err_count +|= 1;
    if (@backingInt(level) <= @backingInt(testing.log_level)) std.debug.print("[" ++ @tagName(scope) ++ "] (" ++ @tagName(level) ++ "): " ++ format ++ "\n", args);
}
