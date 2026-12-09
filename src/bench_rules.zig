//! Direct worker CPU and paired, uninstrumented cold deltas are separate measurements.
const std = @import("std");
const assert = @import("assert.zig");
const config = @import("rule_profile.zig");
const rules = @import("rules.zig");
const builtin = @import("builtin");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const pairs = 4;
const focus = std.enums.values(config.ProfiledRule);
const phases = std.enums.values(config.Phase);

const Totals = struct {
    cpu: i96 = 0,
    phases: std.EnumArray(config.Phase, Phase) = .initFill(.{}),
};
const Phase = struct { cpu: i96 = 0, calls: usize = 0, findings: usize = 0 };
const Timing = struct { cpu: i96, wall: i96 };

pub fn run(arena: Allocator, io: Io, env: *std.process.Environ.Map, requested: anytype) !void {
    if (comptime builtin.os.tag != .linux and builtin.os.tag != .macos)
        std.process.fatal("bench: rule profiling requires Linux or macOS for child CPU accounting", .{});
    if (requested.paths.len == 0) assert.panic("profiling with no paths; pass the corpus or a nonempty language selection", .{});
    const set = ruleSet(requested.rules);
    const target = try initTarget(arena, requested, &set);
    const on = try target.initArgs(arena, true);
    try target.forget(io);
    defer target.forget(io) catch |err| std.log.warn("could not clean the private Bench store {s}: {t}", .{ target.store, err });
    const direct = try initDirect(arena, io, env, .{ .argv = on, .dir = target.dir });
    var buffer: [4096]u8 = undefined;
    var writer: Io.File.Writer = .initStreaming(.stdout(), io, &buffer);
    const out = &writer.interface;
    try out.print("rule profile for {s}; {d} rules in the fixed set\n", .{ target.dir, set.len });
    try printDirect(out, direct);
    try out.flush();
    try out.print("\nMarginal cold deltas (with minus without), {d} pairs; no profile clocks; not additive\n", .{pairs});
    for (focus, 0..) |rule, index| {
        const name = @tagName(rule);
        var without = target;
        without.rules = try initWithout(arena, &set, name);
        const off = try without.initArgs(arena, true);
        if (off.len != on.len) assert.panic("dropping {s} changed the number of CLI arguments ({d} vs {d}); only the rule list should change", .{ name, on.len, off.len });
        const pair = try measurePairs(io, target, .{ .on = on, .off = off, .first_on = index % 2 == 0 });
        try out.print("{s}\n", .{name});
        try printSpread(out, "process CPU", pair.cpu);
        try printSpread(out, "wall       ", pair.wall);
    }
    try out.flush();
}

fn initTarget(arena: Allocator, requested: anytype, set: *const rules.RuleSet) !@TypeOf(requested) {
    var target = requested;
    for (focus) |rule| {
        const name = @tagName(rule);
        if (!set.enabled(name)) std.process.fatal("bench: profiling requires '{s}' in -Drules; include both long-file and wide-scope", .{name});
    }
    if (set.len < focus.len) assert.panic("profiling a set of {d} rules with {d} required; validate the selection first", .{ set.len, focus.len });
    target.rules = try std.mem.join(arena, ",", set.names());
    if (std.mem.count(u8, target.rules, ",") + 1 != set.len) assert.panic("serializing {d} rules produced {s}; use one canonical name per item", .{ set.len, target.rules });
    return target;
}

const Direct = struct { argv: []const []const u8, dir: []const u8 };

fn initDirect(arena: Allocator, io: Io, env: *std.process.Environ.Map, request: Direct) !Totals {
    if (request.argv.len == 0) assert.panic("direct profiling has no child arguments; build the zanity check command", .{});
    if (request.dir.len == 0) assert.panic("direct profiling has no corpus directory; choose the child's working directory", .{});
    try env.put(config.mode_env, "direct");
    defer _ = env.swapRemove(config.mode_env);
    const direct = try std.process.run(arena, io, .{
        .argv = request.argv,
        .cwd = .{ .path = request.dir },
        .environ_map = env,
    });
    switch (direct.term) {
        .exited => |code| if (code > 1) std.process.fatal("bench: direct profiling failed: {s}", .{direct.stderr}),
        else => return error.ProfilerFailed,
    }
    return totals(direct.stderr);
}

pub fn ruleSet(selection: []const u8) rules.RuleSet {
    if (selection.len == 0) std.process.fatal("bench: -Drules needs all or a nonempty list", .{});
    var set: rules.RuleSet = .{};
    var items = std.mem.tokenizeScalar(u8, selection, ',');
    while (items.next()) |item| {
        const name = std.mem.trim(u8, item, " ");
        if (name.len == 0) continue;
        if (!set.includeNamed(if (std.mem.eql(u8, name, "strict")) "all" else name)) std.process.fatal("bench: unknown rule '{s}' in -Drules", .{name});
    }
    if (set.len == 0) std.process.fatal("bench: -Drules selects no rules", .{});
    if (set.len > rules.all.len) assert.panic("selected {d} rules but only {d} are known; RuleSet should deduplicate", .{ set.len, rules.all.len });
    if (!set.enabled(set.names()[0])) assert.panic("rule list and bitset disagree on {s}; add rules by canonical name", .{set.names()[0]});
    return set;
}

fn initWithout(arena: Allocator, set: *const rules.RuleSet, excluded: []const u8) ![]const u8 {
    if (!set.enabled(excluded)) assert.panic("dropping a rule absent from the fixed set: '{s}'", .{excluded});
    if (set.len <= 1) assert.panic("dropping the only rule '{s}'; include another rule in the fixed set", .{excluded});
    var choices: [rules.all.len][]const u8 = undefined;
    var count: usize = 0;
    for (set.names()) |name| {
        if (std.mem.eql(u8, name, excluded)) continue;
        choices[count] = name;
        count += 1;
    }
    return std.mem.join(arena, ",", choices[0..count]);
}

const Deltas = struct { cpu: [pairs]i96, wall: [pairs]i96 };

const Commands = struct { on: []const []const u8, off: []const []const u8, first_on: bool };

fn measurePairs(io: Io, target: anytype, commands: Commands) !Deltas {
    const on = commands.on;
    const off = commands.off;
    if (on.len == 0 or off.len == 0) assert.panic("timing a pair without two CLI commands; build both argument lists", .{});
    if (!std.mem.eql(u8, on[0], off[0])) assert.panic("pair compares {s} with {s}; both must use the exact same build", .{ on[0], off[0] });
    var deltas: Deltas = undefined;
    for (0..pairs) |index| {
        const on_first = (index % 2 == 0) == commands.first_on;
        const first = try cold(io, target, if (on_first) on else off);
        const second = try cold(io, target, if (on_first) off else on);
        const with = if (on_first) first else second;
        const without = if (on_first) second else first;
        deltas.cpu[index] = with.cpu - without.cpu;
        deltas.wall[index] = with.wall - without.wall;
    }
    return deltas;
}

fn cold(io: Io, target: anytype, argv: []const []const u8) !Timing {
    if (argv.len == 0) assert.panic("profiling a subprocess with no arguments; provide zanity check and its paths", .{});
    if (target.dir.len == 0) assert.panic("profiling from an empty working directory; use the corpus directory", .{});
    try target.forget(io);
    const started = Io.Timestamp.now(io, .awake);
    var child = try std.process.spawn(io, .{
        .argv = argv,
        .cwd = .{ .path = target.dir },
        .environ_map = target.environ,
        .stdout = .ignore,
        .stderr = .inherit,
        .request_resource_usage_statistics = true,
    });
    const term = try child.wait(io);
    const wall = started.durationTo(.now(io, .awake)).nanoseconds;
    switch (term) {
        .exited => |code| if (code > 1) return error.ProfilerFailed,
        else => return error.ProfilerFailed,
    }
    const usage = child.resource_usage_statistics.rusage orelse return error.ChildCpuUnavailable;
    const cpu = toNs(usage.utime) + toNs(usage.stime);
    return .{ .wall = wall, .cpu = cpu };
}

fn toNs(time: std.posix.timeval) i96 {
    if (time.sec < 0) assert.panic("negative process CPU seconds: {d}", .{time.sec});
    if (time.usec < 0 or time.usec >= std.time.us_per_s) assert.panic("out-of-range CPU microseconds: {d}", .{time.usec});
    return @as(i96, time.sec) * std.time.ns_per_s + @as(i96, time.usec) * std.time.ns_per_us;
}

fn totals(stderr: []const u8) !Totals {
    if (stderr.len == 0) return error.MissingProfile;
    var result: Totals = .{};
    var lines = std.mem.splitScalar(u8, stderr, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "BENCH_WORKER ")) {
            result.cpu += try std.fmt.parseInt(i96, line["BENCH_WORKER ".len..], 10);
        } else if (std.mem.startsWith(u8, line, "BENCH_PHASE ")) {
            try addPhase(&result, line["BENCH_PHASE ".len..]);
        }
    }
    const parsed = result.phases.get(.parse).calls;
    if (parsed == 0) return error.MissingProfile;
    if (result.phases.get(.captures).calls != parsed) assert.panic("profile has {d} parses but {d} capture stages; exactly one should follow each successful parse", .{ parsed, result.phases.get(.captures).calls });
    if (result.cpu < 0) std.debug.panic("profile reported negative total worker CPU: {d}ns", .{result.cpu});
    return result;
}

fn addPhase(result: *Totals, line: []const u8) !void {
    if (line.len == 0) return error.InvalidProfile;
    var fields = std.mem.tokenizeScalar(u8, line, ' ');
    const key = std.meta.stringToEnum(config.Phase, fields.next() orelse return error.InvalidProfile) orelse return error.InvalidProfile;
    const part = result.phases.getPtr(key);
    const nanos = try std.fmt.parseInt(i96, fields.next() orelse return error.InvalidProfile, 10);
    const calls = try std.fmt.parseInt(usize, fields.next() orelse return error.InvalidProfile, 10);
    const findings = try std.fmt.parseInt(usize, fields.next() orelse return error.InvalidProfile, 10);
    if (nanos < 0) std.debug.panic("profile stage {t} had negative worker CPU: {d}ns", .{ key, nanos });
    if (calls == 0 and findings > 0) assert.panic("profile stage {t} reported {d} findings without any invocations", .{ key, findings });
    part.cpu += nanos;
    part.calls += calls;
    part.findings += findings;
}

fn printDirect(out: *Io.Writer, data: Totals) !void {
    if (data.cpu <= 0) return error.MissingProfile;
    if (data.phases.get(.parse).calls == 0) std.debug.panic("reporting {d}ns of profile CPU with no analyzed files", .{data.cpu});
    var attributed: i96 = 0;
    for (phases) |phase| attributed += data.phases.get(phase).cpu;
    if (attributed > data.cpu) std.debug.panic("profile attributed {d}ns of a total {d}ns; do not overlap phases", .{ attributed, data.cpu });
    try out.print("Shared worker CPU (ms): parse {d:.3}, query/captures {d:.3}, unattributed traversal/bookkeeping {d:.3}\n", .{
        millis(data.phases.get(.parse).cpu), millis(data.phases.get(.captures).cpu), millis(data.cpu - attributed),
    });
    try out.writeAll("Direct check work (worker CPU, invocations, findings emitted before report filtering):\n");
    for (focus) |rule| {
        const phase: config.Phase = switch (rule) {
            .@"long-file" => .long_file,
            .@"wide-scope" => .wide_scope,
        };
        const part = data.phases.get(phase);
        try out.print("{s}: {d:.3} ms, {d} invocations, {d} findings\n", .{ @tagName(rule), millis(part.cpu), part.calls, part.findings });
    }
}

fn printSpread(out: *Io.Writer, values_name: []const u8, values: [pairs]i96) !void {
    if (values_name.len == 0) assert.panic("reporting a delta without its measure; name CPU or wall", .{});
    comptime if (pairs < 2 or pairs % 2 != 0) @compileError(std.fmt.comptimePrint("profile needs an even number of pairs, got {d}", .{pairs}));
    var sorted = values;
    std.mem.sort(i96, &sorted, {}, comptime std.sort.asc(i96));
    const low = sorted[0];
    const high = sorted[pairs - 1];
    const median = (millis(sorted[pairs / 2 - 1]) + millis(sorted[pairs / 2])) / 2;
    if (high < low) std.debug.panic("a sorted delta range goes backwards: {d} to {d}", .{ low, high });
    try out.print("  {s} {d:.3} ms [{d:.3}, {d:.3}]{s}; pairs:", .{ values_name, median, millis(low), millis(high), if (low <= 0 and high >= 0) " (within noise: range includes zero)" else "" });
    for (values) |value| try out.print(" {d:.3}", .{millis(value)});
    try out.writeByte('\n');
}

fn millis(nanos: i96) f64 {
    if (nanos > std.math.maxInt(i64) or nanos < std.math.minInt(i64)) std.debug.panic("timing {d}ns does not fit a signed 64-bit clock reading", .{nanos});
    const result = @as(f64, @floatFromInt(nanos)) / std.time.ns_per_ms;
    if (nanos != 0 and result == 0) std.debug.panic("converting {d}ns to milliseconds underflowed; keep the report value fractional", .{nanos});
    return result;
}
