const standard = @import("std");

pub fn dropsRelative(io: standard.Io, path: []const u8) !void {
    _ = try standard.Io.Dir.cwd().openFile(io, path, .{});
}

pub fn dropsAbsolute(io: standard.Io, path: []const u8) !void {
    _ = try @import("std").Io.Dir.openFileAbsolute(io, path, .{});
}

pub fn borrowsStdout() void {
    _ = standard.Io.File.stdout();
    _ = standard.Io.Dir.cwd();
}

pub fn explicitlyCloses(io: standard.Io, path: []const u8) !void {
    const owned = try standard.Io.Dir.openFileAbsolute(io, path, .{});
    owned.close(io);
}

pub fn deferredClose(io: standard.Io, path: []const u8) !void {
    const owned = try standard.Io.Dir.cwd().openFile(io, path, .{});
    defer owned.close(io);
    _ = try owned.length(io);
}

pub fn transfers(io: standard.Io, path: []const u8) !standard.Io.File {
    return standard.Io.Dir.cwd().openFile(io, path, .{});
}
