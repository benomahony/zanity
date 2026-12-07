//! Direct worker CPU and paired, uninstrumented cold deltas are separate measurements.
const std = @import("std");
const assert = @import("assert.zig");
const config = @import("rule_profile.zig");
const rules = @import("rules.zig");
const language = @import("language.zig");
const adapters = @import("adapters");
const report = @import("bench_report.zig");
const builtin = @import("builtin");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const pairs = 4;
/// On larger corpora, reuse the baseline runs rather than rerunning the same full
/// rule set for every omission. Input paths are never shortened.
const reuse_baseline_from_files = 512;
const phases = std.enums.values(config.Phase);

const Totals = struct {
    cpu: i96 = 0,
    phases: std.EnumArray(config.Phase, Phase) = .initFill(.{}),
    direct: [rules.all.len]Phase = @splat(.{}),
};
const Phase = struct { cpu: i96 = 0, calls: usize = 0, findings: usize = 0 };
const Timing = struct { cpu: i96, wall: i96 };

// The CLI needs a nonempty rule list. This question produces no work because the
// profile executable refuses inference before it can connect to a model.
const offline_floor = "comment-drift";
const CorpusLanguages = std.StaticBitSet(language.count);
pub const ProfileInput = struct { debug_zanity: []const u8, corpus_paths: []const []const u8, env: *std.process.Environ.Map };

const Mode = enum {
    measured,
    unselected,
    requires_inference,
    requires_semantic,
    requires_junit,
    no_supported_corpus_adapter,
};

const Profile = struct {
    work: Totals,
    findings: report.FindingCounts,
};

pub fn run(arena: Allocator, io: Io, requested: anytype, input: ProfileInput) !void {
    if (comptime builtin.os.tag != .linux and builtin.os.tag != .macos)
        std.process.fatal("bench: rule profiling requires Linux or macOS for child CPU accounting", .{});
    if (requested.paths.len == 0) assert.panic("profiling with no paths; pass the corpus or a nonempty language selection", .{});
    if (input.corpus_paths.len == 0) assert.panic("profiling a corpus with no source files; read it before selecting rules", .{});
    const set = ruleSet(requested.rules);
    const observed = corpusLanguages(input.corpus_paths);
    const target = try initTarget(arena, requested, &set);
    const on = try target.initArgs(arena, true);
    _ = input.env.swapRemove(config.mode_env);
    try target.forget(io);
    defer target.forget(io) catch |err| std.log.warn("could not clean the private Bench store {s}: {t}", .{ target.store, err });
    var debug_target = target;
    debug_target.zanity = input.debug_zanity;
    const direct = try initDirect(arena, io, input.env, .{ .argv = try debug_target.initArgs(arena, true), .dir = debug_target.dir });
    var buffer: [4096]u8 = undefined;
    var writer: Io.File.Writer = .initStreaming(.stdout(), io, &buffer);
    const out = &writer.interface;
    try out.print("\nRule costs for {s}; {d} of {d} canonical rules selected\n", .{ target.dir, set.len, rules.all.len });
    try out.print("Profile corpus: complete Bench selection ({d} source files available).\n", .{input.corpus_paths.len});
    try printDirect(out, direct.work);
    try printFloor(arena, io, out, target);
    const reuse_baseline = input.corpus_paths.len >= reuse_baseline_from_files;
    if (reuse_baseline)
        try out.print("\nFull-corpus marginal estimates: {d} shared baseline scans and one omission scan per rule. Ranges reflect baseline variation only; not additive.\n", .{pairs})
    else
        try out.print("\nMarginal cold deltas (with minus without), {d} pairs; ReleaseFast without instrumentation; not additive\n", .{pairs});
    try out.flush();
    const baselines = if (reuse_baseline) try measureBaselines(io, target, on) else null;
    const plan: Plan = .{ .set = &set, .observed = observed, .findings = &direct.findings, .on = on, .baselines = baselines };
    const output: ProfileOutput = .{ .arena = arena, .io = io, .writer = out, .plan = plan };
    for (rules.all, 0..) |rule, index| try printRule(output, target, rule, index);
    try out.flush();
}

fn initTarget(arena: Allocator, requested: anytype, set: *const rules.RuleSet) !@TypeOf(requested) {
    if (set.len == 0) assert.panic("profiling a set with no selected rules", .{});
    var target = requested;
    target.rules = try std.mem.join(arena, ",", set.names());
    if (std.mem.count(u8, target.rules, ",") + 1 != set.len) assert.panic("serializing {d} rules produced {s}; use one canonical name per item", .{ set.len, target.rules });
    return target;
}

const ProfileOutput = struct { arena: Allocator, io: Io, writer: *Io.Writer, plan: Plan };

const Plan = struct {
    set: *const rules.RuleSet,
    observed: CorpusLanguages,
    findings: *const report.FindingCounts,
    on: []const []const u8,
    baselines: ?Deltas,
};

fn corpusLanguages(paths: []const []const u8) CorpusLanguages {
    if (paths.len == 0) assert.panic("no source paths for adapter inventory", .{});
    var observed: CorpusLanguages = .empty;
    for (paths) |path| {
        const adapter = language.forPath(path) orelse assert.panic("bench listed {s} without a source adapter", .{path});
        observed.set(language.indexOf(adapter));
    }
    if (observed.count() == 0) assert.panic("{d} source paths did not set any adapter bits", .{paths.len});
    return observed;
}

fn modeFor(rule: rules.Rule, selected: bool, observed: CorpusLanguages, findings: usize) Mode {
    if (rule.name.len == 0) assert.panic("a profile rule needs its canonical name", .{});
    if (!selected) return .unselected;
    if (findings > 0) return .measured;
    if (rule.question.len > 0 and rule.pattern.len == 0 and rule.needs.len == 0) return .requires_inference;
    for (rules.embedding_rules) |name| if (std.mem.eql(u8, name, rule.name)) return .requires_semantic;
    if (std.mem.eql(u8, rule.name, "slow-test")) return .requires_junit;
    if (rule.needs.len == 0 and rule.pattern.len == 0) return .measured;
    if (observed.count() == 0) assert.panic("no source adapters from which to determine support for {s}", .{rule.name});
    for (adapters.all, 0..) |*adapter, index| {
        if (observed.isSet(index) and language.applies(adapter, rule.name)) return .measured;
    }
    return .no_supported_corpus_adapter;
}

fn printRule(output: ProfileOutput, target: anytype, rule: rules.Rule, index: usize) !void {
    const plan = output.plan;
    const out = output.writer;
    if (index >= rules.all.len) assert.panic("rule index {d} is past {d} canonical rules", .{ index, rules.all.len });
    const name = rule.name;
    if (!std.mem.eql(u8, rules.all[index].name, name)) assert.panic("rule index {d} does not name {s}", .{ index, name });
    const findings = plan.findings.by_rule[index];
    const mode = modeFor(rule, plan.set.enabled(name), plan.observed, findings);
    const measured = mode == .measured;
    // Do not present unsupported or unselected rules as measured zeros.
    if (!measured) return out.print("rule={s} status={t} findings=not_measured\n", .{ name, mode });
    try out.print("rule={s} status=measured findings={d}\n", .{ name, findings });
    var temporary = std.heap.ArenaAllocator.init(output.arena);
    defer temporary.deinit();
    const gpa = temporary.allocator();
    var without = target;
    without.rules = try initWithout(gpa, plan.set, name);
    const off = try without.initArgs(gpa, true);
    if (plan.baselines) |baselines| {
        const estimate = subtractOmission(baselines, try cold(output.io, target, off));
        try printSpread(out, "process CPU", estimate.cpu, "baseline deltas");
        try printSpread(out, "wall       ", estimate.wall, "baseline deltas");
    } else {
        const pair = try measurePairs(output.io, target, .{ .on = plan.on, .off = off, .first_on = index % 2 == 0 });
        try printSpread(out, "process CPU", pair.cpu, "pairs");
        try printSpread(out, "wall       ", pair.wall, "pairs");
    }
    try out.flush();
}

fn printFloor(arena: Allocator, io: Io, out: *Io.Writer, target: anytype) !void {
    const question = rules.find(offline_floor) orelse assert.panic("the inactive baseline question {s} was removed", .{offline_floor});
    if (question.question.len == 0) assert.panic("the baseline rule {s} must be an inference question", .{offline_floor});
    if (question.needs.len > 0 or question.pattern.len > 0) assert.panic("the baseline question {s} must not do deterministic check work", .{offline_floor});
    var floor = target;
    floor.rules = offline_floor;
    const timing = try cold(io, floor, try floor.initArgs(arena, true));
    try out.print("Shared process floor (only an inactive inference question): CPU {d:.3} ms, wall {d:.3} ms; includes startup and scan, not charged to a rule\n", .{ millis(timing.cpu), millis(timing.wall) });
}

const Direct = struct { argv: []const []const u8, dir: []const u8 };

fn initDirect(arena: Allocator, io: Io, env: *std.process.Environ.Map, request: Direct) !Profile {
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
    return .{ .work = try totals(direct.stderr), .findings = report.readFindings(direct.stdout) };
}

fn ruleSet(selection: []const u8) rules.RuleSet {
    if (selection.len == 0) std.process.fatal("bench: rule profiling needs -Drules=all or a nonempty list", .{});
    var set: rules.RuleSet = .{};
    var items = std.mem.tokenizeScalar(u8, selection, ',');
    while (items.next()) |item| {
        const name = std.mem.trim(u8, item, " ");
        if (name.len == 0) continue;
        if (!set.includeNamed(name)) std.process.fatal("bench: unknown rule '{s}' in -Drules", .{name});
    }
    if (set.len == 0) std.process.fatal("bench: -Drules selects no rules", .{});
    if (set.len > rules.all.len) assert.panic("selected {d} rules but only {d} are known; RuleSet should deduplicate", .{ set.len, rules.all.len });
    if (!set.enabled(set.names()[0])) assert.panic("rule list and bitset disagree on {s}; add rules by canonical name", .{set.names()[0]});
    return set;
}

fn initWithout(arena: Allocator, set: *const rules.RuleSet, excluded: []const u8) ![]const u8 {
    if (!set.enabled(excluded)) assert.panic("dropping a rule absent from the fixed set: '{s}'", .{excluded});
    if (set.len == 0) assert.panic("cannot remove {s} from an empty rule set", .{excluded});
    if (set.len == 1) return offline_floor;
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

fn measureBaselines(io: Io, target: anytype, on: []const []const u8) !Deltas {
    if (on.len == 0) assert.panic("measuring the shared baseline without a CLI command", .{});
    if (target.paths.len == 0) assert.panic("measuring the shared baseline with no corpus paths", .{});
    var result: Deltas = undefined;
    for (0..pairs) |index| {
        const sample = try cold(io, target, on);
        result.cpu[index] = sample.cpu;
        result.wall[index] = sample.wall;
    }
    return result;
}

fn subtractOmission(baseline: Deltas, omitted: Timing) Deltas {
    if (omitted.cpu < 0) std.debug.panic("an omission cannot use {d}ns of CPU", .{omitted.cpu});
    if (omitted.wall < 0) std.debug.panic("an omission cannot take {d}ns of wall time", .{omitted.wall});
    var result: Deltas = undefined;
    for (0..pairs) |index| {
        result.cpu[index] = baseline.cpu[index] - omitted.cpu;
        result.wall[index] = baseline.wall[index] - omitted.wall;
    }
    return result;
}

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
    var result: Totals = .{};
    var lines = std.mem.splitScalar(u8, stderr, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "BENCH_WORKER ")) {
            result.cpu += try std.fmt.parseInt(i96, line["BENCH_WORKER ".len..], 10);
        } else if (std.mem.startsWith(u8, line, "BENCH_PHASE ")) {
            try addProfileRecord(&result, line["BENCH_PHASE ".len..], .shared);
        } else if (std.mem.startsWith(u8, line, "BENCH_RULE ")) {
            try addProfileRecord(&result, line["BENCH_RULE ".len..], .rule);
        }
    }
    const parsed = result.phases.get(.parse).calls;
    if (result.phases.get(.captures).calls != parsed) assert.panic("profile has {d} parses but {d} capture stages; exactly one should follow each successful parse", .{ parsed, result.phases.get(.captures).calls });
    if (result.cpu < 0) std.debug.panic("profile reported negative total worker CPU: {d}ns", .{result.cpu});
    return result;
}

const RecordKind = enum { shared, rule };

fn addProfileRecord(result: *Totals, line: []const u8, kind: RecordKind) !void {
    var fields = std.mem.tokenizeScalar(u8, line, ' ');
    const name = fields.next() orelse return error.InvalidProfile;
    const part = switch (kind) {
        .shared => result.phases.getPtr(std.meta.stringToEnum(config.Phase, name) orelse return error.InvalidProfile),
        .rule => slot: {
            const index = rules.ruleIndex(name) orelse return error.InvalidProfile;
            if (!std.mem.eql(u8, rules.all[index].name, name)) return error.InvalidProfile;
            break :slot &result.direct[index];
        },
    };
    const nanos = try std.fmt.parseInt(i96, fields.next() orelse return error.InvalidProfile, 10);
    const calls = try std.fmt.parseInt(usize, fields.next() orelse return error.InvalidProfile, 10);
    const findings = try std.fmt.parseInt(usize, fields.next() orelse return error.InvalidProfile, 10);
    if (nanos < 0 or fields.next() != null) return error.InvalidProfile;
    if (calls == 0 and findings > 0) return error.InvalidProfile;
    if (part.cpu < 0) std.debug.panic("accumulated worker CPU for {s} is negative: {d}ns", .{ name, part.cpu });
    if (part.calls == 0 and part.findings != 0) assert.panic("accumulated worker sample for {s} has {d} findings without any evaluations", .{ name, part.findings });
    part.cpu = try std.math.add(i96, part.cpu, nanos);
    part.calls = try std.math.add(usize, part.calls, calls);
    part.findings = try std.math.add(usize, part.findings, findings);
}

fn printDirect(out: *Io.Writer, data: Totals) !void {
    if (data.phases.get(.parse).calls == 0) return out.writeAll("Debug shared worker CPU: no source parsed in the baseline check\n");
    if (data.cpu <= 0) std.debug.panic("source was parsed without any worker CPU: {d}ns", .{data.cpu});
    var attributed: i96 = 0;
    for (phases) |phase| attributed += data.phases.get(phase).cpu;
    for (data.direct) |part| attributed += part.cpu;
    if (attributed > data.cpu) std.debug.panic("profile attributed {d}ns of a total {d}ns; do not overlap phases", .{ attributed, data.cpu });
    try out.print("Debug shared worker CPU (ms): parse {d:.3}, query/captures {d:.3}, unattributed traversal/bookkeeping {d:.3}\n", .{
        millis(data.phases.get(.parse).cpu), millis(data.phases.get(.captures).cpu), millis(data.cpu - attributed),
    });
    try out.writeAll("Debug direct check work (worker CPU, invocations, findings emitted before report filtering):\n");
    for (data.direct, rules.all) |part, rule| {
        if (part.calls == 0) continue;
        try out.print("{s}: {d:.3} ms, {d} evaluations, {d} findings\n", .{ rule.name, millis(part.cpu), part.calls, part.findings });
    }
}

fn printSpread(out: *Io.Writer, values_name: []const u8, values: [pairs]i96, label: []const u8) !void {
    if (values_name.len == 0) assert.panic("reporting a delta without its measure; name CPU or wall", .{});
    comptime if (pairs < 2 or pairs % 2 != 0) @compileError(std.fmt.comptimePrint("profile needs an even number of pairs, got {d}", .{pairs}));
    var sorted = values;
    std.mem.sort(i96, &sorted, {}, comptime std.sort.asc(i96));
    const low = sorted[0];
    const high = sorted[pairs - 1];
    const median = (millis(sorted[pairs / 2 - 1]) + millis(sorted[pairs / 2])) / 2;
    if (high < low) std.debug.panic("a sorted delta range goes backwards: {d} to {d}", .{ low, high });
    try out.print("  {s} {d:.3} ms [{d:.3}, {d:.3}]{s}; {s}:", .{ values_name, median, millis(low), millis(high), if (low <= 0 and high >= 0) " (range includes zero)" else "", label });
    for (values) |value| try out.print(" {d:.3}", .{millis(value)});
    try out.writeByte('\n');
}

fn millis(nanos: i96) f64 {
    if (nanos > std.math.maxInt(i64) or nanos < std.math.minInt(i64)) std.debug.panic("timing {d}ns does not fit a signed 64-bit clock reading", .{nanos});
    const result = @as(f64, @floatFromInt(nanos)) / std.time.ns_per_ms;
    if (nanos != 0 and result == 0) std.debug.panic("converting {d}ns to milliseconds underflowed; keep the report value fractional", .{nanos});
    return result;
}

test "Bench distinguishes zero findings and inactive rule inputs" {
    const observed = corpusLanguages(&.{"main.py"});
    const local = rules.find("long-file").?;
    try std.testing.expectEqual(Mode.measured, modeFor(local, true, observed, 0));
    try std.testing.expectEqual(Mode.unselected, modeFor(local, false, observed, 0));
    try std.testing.expectEqual(Mode.no_supported_corpus_adapter, modeFor(rules.find("wide-scope").?, true, observed, 0));
    try std.testing.expectEqual(Mode.requires_inference, modeFor(rules.find("comment-drift").?, true, observed, 0));
    try std.testing.expectEqual(Mode.measured, modeFor(rules.find("vague-error").?, true, observed, 0));
    try std.testing.expectEqual(Mode.requires_semantic, modeFor(rules.find("near-synonym").?, true, observed, 0));
    try std.testing.expectEqual(Mode.requires_junit, modeFor(rules.find("slow-test").?, true, observed, 0));
}

test "aliases are one rule and removing the only rule uses the offline floor" {
    const set = ruleSet("NASA06,wide-scope");
    try std.testing.expectEqual(@as(usize, 1), set.names().len);
    try std.testing.expectEqualStrings("wide-scope", set.names()[0]);
    try std.testing.expectEqualStrings(offline_floor, try initWithout(std.testing.allocator, &set, "wide-scope"));
    const all = ruleSet("all");
    try std.testing.expectEqual(rules.all.len, all.names().len);
}
