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
    return std.process.run(arena, io, command);
}

/// Like runBuiltZanityFixture, but exposes the child's streams to protocol tests.
pub fn spawn(arena: std.mem.Allocator, io: std.Io, options: std.process.SpawnOptions) !std.process.Child {
    if (options.argv.len == 0) std.debug.panic("starting zanity needs a subcommand", .{});
    if (options.argv.len >= max_arguments) std.debug.panic("starting zanity with {d} arguments exceeds the test command buffer", .{options.argv.len});
    var argv: [max_arguments][]const u8 = undefined;
    var command = options;
    command.argv = try prepareArguments(arena, io, options.argv, &argv);
    return std.process.spawn(io, command);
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
