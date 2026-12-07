const std = @import("std");

pub fn shellInput(allocator: std.mem.Allocator, io: std.Io, command: []const u8) !void {
    _ = try std.process.run(allocator, io, .{ .argv = &.{ "/bin/sh", "-c", command } });
}

pub fn cmdInput(io: std.Io, command: []const u8) !std.process.Child {
    return std.process.spawn(io, .{ .argv = &.{ "cmd.exe", "/C", command } });
}

pub fn powershellInput(io: std.Io, command: []const u8) !std.process.Child {
    return std.process.spawn(io, .{ .argv = &.{ "powershell.exe", "-Command", command } });
}

pub fn ordinaryArgs(io: std.Io, value: []const u8) !std.process.Child {
    return std.process.spawn(io, .{ .argv = &.{ "printf", "%s", value } });
}

pub fn shellScriptArgument(io: std.Io, value: []const u8) !std.process.Child {
    return std.process.spawn(io, .{ .argv = &.{ "sh", "-c", "printf '%s' \"$1\"", "script", value } });
}

pub fn shellFileArgument(io: std.Io, script_path: []const u8) !std.process.Child {
    return std.process.spawn(io, .{ .argv = &.{ "sh", "--", script_path } });
}

test "instantiate without spawning subprocesses" {
    _ = &shellInput;
    _ = &cmdInput;
    _ = &powershellInput;
    _ = &ordinaryArgs;
    _ = &shellScriptArgument;
    _ = &shellFileArgument;
}
