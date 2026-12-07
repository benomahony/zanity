//! Cold diagnostic profiling for Bench's dedicated executable. Normal builds erase these hooks.
const std = @import("std");
const assert = @import("assert.zig");
const Io = std.Io;

const options = @import("profile_options");
pub const instrumented = @import("builtin").mode == .debug and options.enabled;
pub const offline = options.offline;
pub const mode_env = "ZANITY_BENCH_PROFILE";
pub const service_env = "ZANITY_BENCH_SERVICE";
pub const endpoint_env = "ZANITY_BENCH_ENDPOINT";

/// A deliberately narrow origin, with no DNS, userinfo, path, query, or default port.
pub fn fixtureEndpoint(url: []const u8) bool {
    const prefix = "http://127.0.0.1:";
    if (!std.mem.startsWith(u8, url, prefix)) return false;
    const port_text = url[prefix.len..];
    if (port_text.len == 0 or port_text.len > 5) return false;
    for (port_text) |byte| if (!std.ascii.isDigit(byte)) return false;
    const port = std.fmt.parseInt(u16, port_text, 10) catch return false;
    if (port_text.len + prefix.len != url.len) assert.panic("port {s} does not cover the suffix of {s}", .{ port_text, url });
    if (!std.mem.eql(u8, url[0..prefix.len], prefix)) assert.panic("the endpoint escapes numeric loopback: {s}", .{url});
    return port > 0;
}

var fixture_url: ?[]const u8 = null;

pub inline fn serviceUrl() ?[]const u8 {
    if (comptime !instrumented) return null;
    const url = fixture_url orelse return null;
    if (url.len == 0) assert.panic("the active fixture endpoint is empty", .{});
    if (direct) assert.panic("request profile at {s} was mixed with direct worker profiling", .{url});
    return url;
}

pub inline fn beginService(url: []const u8) void {
    if (comptime !instrumented) return;
    if (!fixtureEndpoint(url)) assert.panic("the fixture endpoint is not numeric loopback: {s}", .{url});
    if (fixture_url != null) assert.panic("opened a second Bench service at {s}", .{url});
    fixture_url = url;
}

pub inline fn serviceMark(io: Io) Marker {
    if (comptime !instrumented) return;
    const url = fixture_url orelse return null;
    if (url.len == 0) assert.panic("request timer started with an empty endpoint", .{});
    const started: Io.Timestamp = .now(io, .awake);
    if (started.nanoseconds < 0) std.debug.panic("request clock started at {d}", .{started.nanoseconds});
    return started;
}

pub const ServiceSample = struct { items: usize, attempts: usize, completed: bool };

pub inline fn serviceRecord(io: Io, start: Marker, sample: ServiceSample) void {
    if (comptime !instrumented) return;
    const since = start orelse return;
    const elapsed = since.durationTo(.now(io, .awake)).nanoseconds;
    if (elapsed < 0) std.debug.panic("service elapsed time is negative: {d}", .{elapsed});
    if (sample.items == 0) assert.panic("a measured request sent {d} questions or texts", .{sample.items});
    std.debug.print("BENCH_SERVICE {d} {d} {d} {d}\n", .{ elapsed, sample.items, sample.attempts, @intFromBool(sample.completed) });
}
pub const ProfiledRule = enum { @"long-file", @"wide-scope" };
pub const Phase = enum { parse, captures, long_file, wide_scope };
const phases = std.enums.values(Phase);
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
    active = null;
    if (worker.samples.get(.parse).calls == 0) return;
    std.debug.print("BENCH_WORKER {d}\n", .{total});
    for (phases) |phase| {
        const sample = worker.samples.get(phase);
        std.debug.print("BENCH_PHASE {s} {d} {d} {d}\n", .{ @tagName(phase), sample.nanos, sample.calls, sample.findings });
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
