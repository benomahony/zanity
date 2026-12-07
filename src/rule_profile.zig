//! Cold diagnostic profiling for Bench's dedicated executable. Normal builds erase these hooks.
const std = @import("std");
const assert = @import("assert.zig");
const Io = std.Io;
const rules = @import("rules.zig");

const options = @import("profile_options");
pub const instrumented = @import("builtin").mode == .debug and options.enabled;
pub const offline = options.offline;
pub const mode_env = "ZANITY_BENCH_PROFILE";
pub const Phase = enum { parse, captures };
const phases = std.enums.values(Phase);
pub const RuleScope = if (instrumented) ?struct { since: Io.Timestamp, before: usize, index: u16 } else void;
pub const Marker = if (instrumented) ?Io.Timestamp else void;
threadlocal var active: ?*Worker = null;
var direct = false;

pub fn enable(mode: []const u8) void {
    if (direct) assert.panic("enabling the direct profile twice, this time with '{s}'; run one check per process", .{mode});
    if (active != null) assert.panic("switching profile mode to '{s}' while a batch is active", .{mode});
    direct = std.mem.eql(u8, mode, "direct");
}

const Sample = struct {
    nanos: i96 = 0,
    calls: usize = 0,
    findings: usize = 0,
};

pub const Worker = if (!instrumented) struct {} else struct {
    io: Io = undefined,
    start: Io.Timestamp = undefined,
    samples: std.EnumArray(Phase, Sample) = .initFill(.{}),
    rule_samples: [rules.all.len]Sample = @splat(.{}),
    active_rule: ?u16 = null,
};

pub inline fn begin(worker: *Worker, io: Io) void {
    if (comptime !instrumented) return;
    if (!direct) return;
    if (active != null) assert.panic("profiling a worker before its previous batch ended; run one batch per thread", .{});
    worker.* = .{ .io = io, .start = .now(io, .cpu_thread) };
    if (worker.start.nanoseconds < 0) std.debug.panic("the thread CPU clock returned a negative start time: {d}ns", .{worker.start.nanoseconds});
    active = worker;
}

pub inline fn end(worker: *Worker) void {
    if (comptime !instrumented) return;
    if (active == null) return;
    if (active != worker) std.debug.panic("ending profile {*} but active is {*}; finish on the thread that began it", .{ worker, active.? });
    const total = worker.start.durationTo(.now(worker.io, .cpu_thread)).nanoseconds;
    if (total < 0) std.debug.panic("the worker thread CPU clock moved backwards by {d}ns", .{-total});
    if (worker.active_rule) |index| assert.panic("worker left the {s} evaluation open", .{rules.all[index].name});
    active = null;
    if (worker.samples.get(.parse).calls == 0) return;
    std.debug.print("BENCH_WORKER {d}\n", .{total});
    for (phases) |phase| {
        const sample = worker.samples.get(phase);
        std.debug.print("BENCH_PHASE {s} {d} {d} {d}\n", .{ @tagName(phase), sample.nanos, sample.calls, sample.findings });
    }
    for (worker.rule_samples, rules.all) |sample, rule| {
        if (sample.calls == 0) continue;
        std.debug.print("BENCH_RULE {s} {d} {d} {d}\n", .{ rule.name, sample.nanos, sample.calls, sample.findings });
    }
}

pub inline fn mark(enabled: bool) Marker {
    if (comptime !instrumented) return;
    if (!enabled) return null;
    const worker = active orelse return null;
    if (!direct) assert.panic("a worker is attached while direct rule profiling is disabled; clear it at the end of its batch", .{});
    const marked: Io.Timestamp = .now(worker.io, .cpu_thread);
    if (marked.nanoseconds < worker.start.nanoseconds) std.debug.panic("a phase clock read {d}ns before its worker started at {d}ns", .{ marked.nanoseconds, worker.start.nanoseconds });
    return marked;
}

pub inline fn record(phase: Phase, start: Marker, findings: usize) void {
    if (comptime !instrumented) return;
    const since = start orelse return;
    const worker = active orelse assert.panic("recording a phase after its worker ended; finish before ending the profile", .{});
    const elapsed = since.durationTo(.now(worker.io, .cpu_thread)).nanoseconds;
    if (elapsed < 0) std.debug.panic("a thread CPU clock moved backwards by {d}ns; read both timestamps on the same thread", .{-elapsed});
    if (since.nanoseconds < worker.start.nanoseconds) std.debug.panic("phase {t} started at {d}ns before its worker at {d}ns", .{ phase, since.nanoseconds, worker.start.nanoseconds });
    const sample = worker.samples.getPtr(phase);
    sample.nanos += elapsed;
    sample.calls += 1;
    sample.findings += findings;
}

/// Starts timing only a single-rule evaluator, not the common scan that supplies its input.
pub inline fn beginFileRule(comptime name: []const u8, file: anytype) RuleScope {
    if (comptime !instrumented) return;
    const worker = active orelse return null;
    const index = comptime rules.ruleIndex(name) orelse @compileError("unknown Bench rule: " ++ name);
    comptime if (!std.mem.eql(u8, rules.all[index].name, name)) @compileError("Bench evaluator must name its canonical rule: " ++ name);
    if (!file.checker.enabled.enabled(name)) return null;
    if (worker.active_rule) |open| assert.panic("starting {s} in {s}; directly attributed scopes must not overlap", .{ name, rules.all[open].name });
    const since: Io.Timestamp = .now(worker.io, .cpu_thread);
    if (since.nanoseconds < worker.start.nanoseconds) std.debug.panic("{s} starts before its worker", .{name});
    worker.active_rule = index;
    const diagnostics = &file.s.diagnostics;
    return .{ .since = since, .before = diagnostics.len, .index = index };
}

/// Ends the evaluator and counts the findings it appended before path filtering and deduplication.
pub inline fn endFileRule(scope: RuleScope, file: anytype) void {
    if (comptime !instrumented) return;
    const timed = scope orelse return;
    const worker = active orelse assert.panic("ending {s} outside its worker", .{rules.all[timed.index].name});
    if (worker.active_rule != timed.index) assert.panic("ending {s} without its own active scope", .{rules.all[timed.index].name});
    const elapsed = timed.since.durationTo(.now(worker.io, .cpu_thread)).nanoseconds;
    worker.active_rule = null;
    if (elapsed < 0) std.debug.panic("{s} CPU time went backwards by {d}ns", .{ rules.all[timed.index].name, -elapsed });
    const diagnostics = &file.s.diagnostics;
    if (diagnostics.len < timed.before) assert.panic("{s} removed {d} pre-existing diagnostics", .{ rules.all[timed.index].name, timed.before - diagnostics.len });
    // Check after reading the clock; the validation is not rule CPU.
    const name = rules.all[timed.index].name;
    for (diagnostics.items()[timed.before..]) |diagnostic| {
        if (!std.mem.eql(u8, diagnostic.rule, name)) assert.panic("{s}'s evaluator also reported {s}; its CPU is not attributable to one rule", .{ name, diagnostic.rule });
    }
    const sample = &worker.rule_samples[timed.index];
    sample.nanos += elapsed;
    sample.calls += 1;
    sample.findings += diagnostics.len - timed.before;
}
