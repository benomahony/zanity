//! End-to-end tests of what zanity writes for a coding agent: --agent and --all, speaking to an
//! agent that sets AI_AGENT unless asked otherwise, and environment variables zanity did not set.
const std = @import("std");
const report_totals_test = @import("report_totals_test.zig");
const assert = @import("assert.zig");
const zanity_cli = @import("zanity_cli");
const infer_test = @import("infer_test.zig");
const Io = std.Io;
const golden_test = @import("golden_test.zig");
const exited = golden_test.exited;
const expectOutput = golden_test.expectOutput;

fn checkForAgent(arena: std.mem.Allocator, io: Io, environ: *const std.process.Environ.Map, flags: []const []const u8) !std.process.RunResult {
    if (flags.len > 2) assert.panic("checkForAgent() takes at most 2 flags, got {d}; add room in argv", .{flags.len});
    var argv: [4][]const u8 = .{ "check", "a.py", "", "" };
    for (flags, 2..) |flag, i| argv[i] = flag;
    return exited(try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = argv[0 .. 2 + flags.len], .cwd = .{ .path = "tests/agent" }, .environ_map = environ }), "zanity check for an agent");
}

test "--agent puts the totals and the next command first, then findings up to --limit, then the other rules by name" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var plain = std.process.Environ.Map.init(arena);
    const run = try checkForAgent(arena, std.testing.io, &plain, &.{ "--agent", "--limit=1" });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 1 }, run.term);
    try std.testing.expect(std.mem.startsWith(u8, try report_totals_test.withoutElapsed(arena, run.stdout), "zanity: 2 errors, 2 warnings in 1/1 file; 1 [--fix].\nNext: fix this displayed batch"));
    try expectOutput(run.stdout, &.{
        "rerun the full check with --fail-on warning. This is a selected batch. Resolve the displayed findings in code. If the code is correct, make that correctness explicit enough for the rule to verify; never suppress the finding, disable its rule or exclude its path. If one looks wrong, run `zanity explain <rule>` for the edit that settles it, which is quicker than arguing.\n",
        "\n\nassertion-density [error] 2 in 1 file\n",
        "\n  +1 more: --rules assertion-density --limit 0\n",
        "\nAlso, to see with --rules <name>:\n  unbounded-loop [warning] 1 in 1 file\n  assertion-message [warning] 1 in 1 file\n",
    }, &.{});
}

test "with AI_AGENT set, check speaks to the agent unless --json or --plain asks otherwise" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var agent = std.process.Environ.Map.init(arena);
    try agent.put("AI_AGENT", "some-agent@2");
    const auto = try checkForAgent(arena, std.testing.io, &agent, &.{});
    try std.testing.expect(std.mem.startsWith(u8, auto.stdout, "zanity: 2 errors"));
    const plain = try checkForAgent(arena, std.testing.io, &agent, &.{"--plain"});
    try std.testing.expect(std.mem.startsWith(u8, plain.stdout, "path=\"a.py\""));
    const json = try checkForAgent(arena, std.testing.io, &agent, &.{"--json"});
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 1 }, json.term);
    try std.testing.expect(std.mem.startsWith(u8, json.stdout, "{\"findings\":["));
    const both = try checkForAgent(arena, std.testing.io, &agent, &.{ "--agent", "--json" });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 2 }, both.term);
}

test "AI_AGENT set to nothing, or to 0, false, no or off in any case, leaves the output a person's" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var none = std.process.Environ.Map.init(arena);
    const person = try checkForAgent(arena, std.testing.io, &none, &.{});
    try std.testing.expect(!std.mem.startsWith(u8, person.stdout, "zanity: 2 errors"));
    for ([_][2][]const u8{ .{ "AI_AGENT", "0" }, .{ "AI_AGENT", "FALSE" }, .{ "AI_AGENT", " no " }, .{ "AI_AGENT", "Off" }, .{ "AI_AGENT", "" } }) |setting| {
        var environ = std.process.Environ.Map.init(arena);
        try environ.put(setting[0], setting[1]);
        const run = try checkForAgent(arena, std.testing.io, &environ, &.{});
        try std.testing.expectEqual(std.process.Child.Term{ .exited = 1 }, run.term);
        try std.testing.expectEqualStrings(person.stdout, run.stdout);
    }
}

test "environment variables zanity did not set never crash it" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var watched = std.process.Environ.Map.init(arena);
    try watched.put("ZANITY_WATCH", "12");
    const rerun = try checkForAgent(arena, std.testing.io, &watched, &.{});
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 1 }, rerun.term);
    var agent = std.process.Environ.Map.init(arena);
    const unusual = try arena.alloc(u8, 100);
    @memset(unusual, 'x');
    try agent.put("AI_AGENT", unusual);
    const speaking = try checkForAgent(arena, std.testing.io, &agent, &.{});
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 1 }, speaking.term);
    // The mock project's zanity.toml sets nothing and its URL is dropped, so zanity would ask
    // TypeSafe, which requires the key; a key it cannot send stops the run before any request.
    var project = try infer_test.InferRun.initInferRun(arena, std.testing.io);
    defer project.tmp.cleanup();
    defer project.mock.child.kill(std.testing.io);
    try project.mock.env.put("TYPESAFE_API_KEY", "abc\ndef");
    const dropped = project.mock.env.swapRemove("TYPESAFE_BASE_URL");
    if (!dropped) assert.panic("startMock() set no TYPESAFE_BASE_URL to drop; it points zanity at the mock", .{});
    const inferring = try project.checkInferring(arena, std.testing.io);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 2 }, inferring.term);
}

test "--all lists every finding on its own line after the totals, with or without AI_AGENT, and refuses --json" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var agent = std.process.Environ.Map.init(arena);
    try agent.put("AI_AGENT", "1");
    const run = try checkForAgent(arena, std.testing.io, &agent, &.{"--all"});
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 1 }, run.term);
    try std.testing.expect(std.mem.startsWith(u8, try report_totals_test.withoutElapsed(arena, run.stdout),
        \\zanity: 2 errors, 2 warnings in 1/1 file; 1 [--fix].
        \\a.py:1:5: error [assertion-density] 'f' has 1 assertion that can catch a bug; it needs at least 2.
        \\a.py:2:5: warning [unbounded-loop] 'while True' has no bound, so it can run forever.
        \\a.py:3:9: warning [assertion-message] This assertion has no message, so when it fails nobody will know which invariant broke, why it must hold, or with what values.
        \\a.py:6:5: error [assertion-density] 'g' has 0 assertions that can catch a bug; it needs at least 2.
        \\Inspect/export:
    ));
    var plain = std.process.Environ.Map.init(arena);
    const outside = try checkForAgent(arena, std.testing.io, &plain, &.{"--all"});
    try std.testing.expectEqualStrings(try report_totals_test.withoutElapsed(arena, run.stdout), try report_totals_test.withoutElapsed(arena, outside.stdout));
    const both = try checkForAgent(arena, std.testing.io, &agent, &.{ "--all", "--json" });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 2 }, both.term);
}

test "machine reports handle multibyte literals and identifiers in structural twin fixes" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for ([_][]const u8{ "--json", "--plain" }) |format| {
        const run = try zanity_cli.runBuiltZanityFixture(arena, std.testing.io, .{
            .argv = &.{ "check", "--rules", "structural-twins", format, "twins_utf8.ts" },
            .cwd = .{ .path = "tests/agent" },
        });
        if (!run.term.success()) std.debug.print("{s}", .{run.stderr});
        try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, run.term);
        try std.testing.expect(std.unicode.utf8ValidateSlice(run.stdout));
        try expectOutput(run.stdout, &.{ "structural-twins", "A甲甲", "B乙乙", "keep one, and pass what differs in as parameters" }, &.{"�"});
        const identifiers = try zanity_cli.runBuiltZanityFixture(arena, std.testing.io, .{
            .argv = &.{ "check", "--rules", "structural-twins", format, "twins_utf8_identifiers.ts" },
            .cwd = .{ .path = "tests/agent" },
        });
        try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, identifiers.term);
        try expectOutput(identifiers.stdout, &.{ "raiseAlpha", "raiseBeta", "pass what differs in as parameters" }, &.{"�"});
    }
}
