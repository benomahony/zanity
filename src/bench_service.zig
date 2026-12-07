//! Isolated Bench fixture costs, never an estimate of real model performance.
const std = @import("std");
const assert = @import("assert.zig");
const config = @import("rule_profile.zig");
const rules = @import("rules.zig");
const bench_rules = @import("bench_rules.zig");
const report = @import("bench_report.zig");
const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const Service = enum { inference, semantic };
pub const ServiceInput = struct { service: Service, url: []const u8 };

pub fn runFixture(arena: Allocator, io: Io, target: anytype, input: ServiceInput) !void {
    if (!config.fixtureEndpoint(input.url)) std.process.fatal("bench: service endpoint must be exactly http://127.0.0.1:PORT", .{});
    if (target.paths.len == 0) assert.panic("service profiling needs a corpus at {s}", .{target.dir});
    if (target.zanity.len == 0) assert.panic("missing the Debug executable for {s}", .{target.dir});
    const set = bench_rules.ruleSet(target.rules);
    var env = try initEnvironment(arena, input, target.store);
    var child = target;
    child.environ = &env;
    defer child.forget(io) catch |err| std.log.warn("could not clean service Bench store: {t}", .{err});
    var buffer: [4096]u8 = undefined;
    var out: Io.File.Writer = .initStreaming(.stdout(), io, &buffer);
    try out.interface.print("Debug {t} fixture profile; one rule per cold run; wall includes shared scan and requests, not marginal or real-model cost\n", .{input.service});
    for (rules.all, 0..) |rule, index| {
        if (!set.enabled(rule.name) or !usesService(rule, input.service)) continue;
        child.rules = rule.name;
        try serviceRule(.{ .arena = arena, .io = io, .out = &out.interface }, child, .{ .service = input.service, .index = index });
    }
    try out.interface.flush();
}

fn initEnvironment(arena: Allocator, input: ServiceInput, store: []const u8) !std.process.Environ.Map {
    if (!config.fixtureEndpoint(input.url)) assert.panic("fixture endpoint is not numeric loopback: {s}", .{input.url});
    if (!std.fs.path.isAbsolute(store)) assert.panic("fixture store path is relative: {s}", .{store});
    var env: std.process.Environ.Map = .init(arena);
    try env.put(config.service_env, @tagName(input.service));
    try env.put(config.endpoint_env, input.url);
    try env.put("ZANITY_STORE", store);
    return env;
}

fn usesService(rule: rules.Rule, service: Service) bool {
    if (rule.name.len == 0) assert.panic("checking model applicability of an unnamed rule", .{});
    if (service == .inference) return rule.question.len > 0;
    if (rules.embedding_rules.len == 0) assert.panic("semantic rule inventory is empty", .{});
    for (rules.embedding_rules) |name| if (std.mem.eql(u8, name, rule.name)) return true;
    return false;
}

const ServiceRule = struct { service: Service, index: usize };

const Output = struct { arena: Allocator, io: Io, out: *Io.Writer };

fn serviceRule(output: Output, target: anytype, request: ServiceRule) !void {
    if (request.index >= rules.all.len) assert.panic("service rule index {d} is out of bounds", .{request.index});
    if (!std.mem.eql(u8, rules.all[request.index].name, target.rules)) assert.panic("service rule index {d} does not match {s}", .{ request.index, target.rules });
    var temporary = std.heap.ArenaAllocator.init(output.arena);
    defer temporary.deinit();
    const gpa = temporary.allocator();
    const io = output.io;
    try target.forget(io);
    const argv = try initServiceArgs(gpa, target, request.service);
    const started: Io.Timestamp = .now(io, .awake);
    const result = try std.process.run(gpa, io, .{ .argv = argv, .cwd = .{ .path = target.dir }, .environ_map = target.environ });
    const wall = started.durationTo(.now(io, .awake)).nanoseconds;
    switch (result.term) {
        .exited => |code| if (code > 1) std.process.fatal("bench: fixture profiling failed: {s}", .{result.stderr}),
        else => return error.ProfilerFailed,
    }
    const counts = report.readFindings(result.stdout);
    const service = try readService(result.stderr);
    try output.out.print("rule={s} status={s} findings={d} fixture_requests={d} attempted={d} completed={d} items={d} request_sum_ms={d:.3} isolated_debug_wall_ms={d:.3}\n", .{
        target.rules, service.status(), counts.by_rule[request.index], service.requests, service.attempts, service.completed, service.items, bench_rules.millis(service.nanos), bench_rules.millis(wall),
    });
    try output.out.flush();
}

fn initServiceArgs(gpa: Allocator, target: anytype, service: Service) ![]const []const u8 {
    if (target.paths.len == 0) assert.panic("no service source paths in {s}", .{target.dir});
    if (target.rules.len == 0) assert.panic("service profiling no rule in {s}", .{target.dir});
    const flag = if (service == .inference) "--infer" else "--semantic";
    return std.mem.concat(gpa, []const u8, &.{ try target.initArgs(gpa, true), &.{flag} });
}

const ServiceCounts = struct {
    requests: usize = 0,
    attempts: usize = 0,
    completed: usize = 0,
    items: usize = 0,
    nanos: i96 = 0,

    fn status(self: ServiceCounts) []const u8 {
        if (self.completed > self.requests) assert.panic("completed {d} calls in {d} requests", .{ self.completed, self.requests });
        if (self.nanos < 0) std.debug.panic("negative request time: {d}", .{self.nanos});
        if (self.requests == 0) return "no_fixture_requests";
        return if (self.completed == self.requests) "fixture_measured" else "fixture_request_failed";
    }
};

fn readService(stderr: []const u8) !ServiceCounts {
    const prefix = "BENCH_SERVICE ";
    var totals_service: ServiceCounts = .{};
    var lines = std.mem.tokenizeScalar(u8, stderr, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, prefix)) continue;
        var fields = std.mem.tokenizeScalar(u8, line[prefix.len..], ' ');
        totals_service.nanos += try std.fmt.parseInt(i96, fields.next() orelse return error.InvalidServiceSample, 10);
        totals_service.items += try std.fmt.parseInt(usize, fields.next() orelse return error.InvalidServiceSample, 10);
        totals_service.attempts += try std.fmt.parseInt(usize, fields.next() orelse return error.InvalidServiceSample, 10);
        totals_service.completed += try std.fmt.parseInt(u1, fields.next() orelse return error.InvalidServiceSample, 10);
        if (fields.next() != null) return error.InvalidServiceSample;
        totals_service.requests += 1;
    }
    if (totals_service.completed > totals_service.requests)
        assert.panic("counted {d} completed out of {d} requests", .{ totals_service.completed, totals_service.requests });
    if (totals_service.items < totals_service.requests)
        assert.panic("counted {d} items over {d} requests, each sending one or more", .{ totals_service.items, totals_service.requests });
    return totals_service;
}

test "service profiler only accepts explicit numeric loopback origins" {
    try std.testing.expect(config.fixtureEndpoint("http://127.0.0.1:1234"));
    for ([_][]const u8{ "https://127.0.0.1:1234", "http://localhost:4321", "http://127.0.0.1", "http://127.0.0.1:1234@outside.invalid", "http://127.0.0.1:1234/foo", "http://127.0.0.1:0" }) |url|
        try std.testing.expect(!config.fixtureEndpoint(url));
}

test "service profile counts requests, attempts, and completions separately" {
    const counts = try readService("ignored\nBENCH_SERVICE 2000 3 2 1\nBENCH_SERVICE 3000 4 1 0\n");
    try std.testing.expectEqualStrings("fixture_request_failed", counts.status());
    try std.testing.expectEqual(@as(usize, 3), counts.attempts);
    try std.testing.expectEqual(@as(usize, 7), counts.items);
    try std.testing.expectEqual(@as(i96, 5000), counts.nanos);
}
