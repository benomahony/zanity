//! Process boundary for the exact executable built alongside the integration suite.
const std = @import("std");
const paths = @import("paths");

/// Leave room for the executable and the longest CLI invocation in the suite.
const max_arguments = 32;

/// The arguments name a zanity subcommand, never an executable to look up on PATH.
pub fn runBuiltZanityFixture(arena: std.mem.Allocator, io: std.Io, options: std.process.RunOptions) !std.process.RunResult {
    if (options.argv.len == 0) std.debug.panic("running zanity needs a subcommand", .{});
    if (options.argv.len >= max_arguments) std.debug.panic("running zanity with {d} arguments exceeds the test command buffer", .{options.argv.len});
    var argv: [max_arguments][]const u8 = undefined;
    var command = options;
    command.argv = try prepareArguments(arena, io, options.argv, &argv);
    var clean_env = if (options.environ_map == null) try fixtureEnviron(arena) else null;
    defer if (clean_env) |*env| env.deinit();
    if (clean_env) |*env| command.environ_map = env;
    return std.process.run(arena, io, command);
}

/// Like runBuiltZanityFixture, but exposes the child's streams to protocol tests.
pub fn spawn(arena: std.mem.Allocator, io: std.Io, options: std.process.SpawnOptions) !std.process.Child {
    if (options.argv.len == 0) std.debug.panic("starting zanity needs a subcommand", .{});
    if (options.argv.len >= max_arguments) std.debug.panic("starting zanity with {d} arguments exceeds the test command buffer", .{options.argv.len});
    var argv: [max_arguments][]const u8 = undefined;
    var command = options;
    command.argv = try prepareArguments(arena, io, options.argv, &argv);
    var clean_env = if (options.environ_map == null) try fixtureEnviron(arena) else null;
    defer if (clean_env) |*env| env.deinit();
    if (clean_env) |*env| command.environ_map = env;
    return std.process.spawn(io, command);
}

/// A Python script that drives the built zanity `exe` in the workspace `work`, given both as
/// its arguments.
pub const Probe = struct { script: []const u8, exe: []const u8, work: []const u8 };

/// Runs `probe` under python3 with the fixture environment, so the zanity it starts gives the
/// output anyone else gets rather than a coding agent's.
pub fn runProbe(arena: std.mem.Allocator, io: std.Io, probe: Probe) !std.process.RunResult {
    if (probe.script.len == 0) std.debug.panic("running an empty probe script against {s}; pass the script's source", .{probe.exe});
    if (!std.fs.path.isAbsolute(probe.exe) or !std.fs.path.isAbsolute(probe.work)) std.debug.panic("probe paths must be absolute, got {s} and {s}; the script runs from its own directory", .{ probe.exe, probe.work });
    var environ = try fixtureEnviron(arena);
    defer environ.deinit();
    return std.process.run(arena, io, .{ .argv = &.{ "python3", "-c", probe.script, probe.exe, probe.work }, .environ_map = &environ });
}

/// Drops `AI_AGENT` from an inherited environment so coding-agent runs get standard CLI output,
/// without cloning the host environment into the build configuration at configure time.
fn fixtureEnviron(arena: std.mem.Allocator) !std.process.Environ.Map {
    var env = try std.testing.environ.createMap(arena);
    if (env.count() == 0) std.debug.panic("the integration tests inherited an empty environment; the fixtures need at least PATH and HOME", .{});
    _ = env.swapRemove("AI_AGENT");
    if (env.get("AI_AGENT") != null) std.debug.panic("fixtureEnviron() failed to remove AI_AGENT from the child environment", .{});
    return env;
}

fn prepareArguments(arena: std.mem.Allocator, io: std.Io, args: []const []const u8, argv: *[max_arguments][]const u8) ![]const []const u8 {
    if (args.len >= argv.len) std.debug.panic("the command buffer needs one slot for the executable before its {d} arguments", .{args.len});
    // Resolve in the integration suite's directory, before changing to the fixture's.
    const exe = try std.Io.Dir.cwd().realPathFileAlloc(io, paths.zanity, arena);
    if (!std.fs.path.isAbsolute(exe)) std.debug.panic("the built zanity path '{s}' must remain valid from a fixture directory", .{exe});
    argv[0] = exe;
    @memcpy(argv[1..][0..args.len], args);
    return argv[0 .. args.len + 1];
}
