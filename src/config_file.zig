//! Finding and reading the nearest Zanity configuration, at or above the working directory and no higher
//! than the repository root.
const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const assert = @import("assert.zig");
const config = @import("config.zig");
const memory = @import("memory.zig");
const Config = config.Config;
const file_name = @import("config.zig").file_name;
const max_file_bytes = @import("config.zig").max_file_bytes;
const parseConfig = @import("config_toml.zig").parseConfig;
const yaml = @import("config_yaml.zig");

/// The most directories searched upwards for zanity.toml, deeper than any real path.
const max_parent_dirs = 64;

/// Finds and reads the nearest `zanity.toml` at or above the current directory, stopping at
/// the repository root. No file means an empty config.
pub fn initConfig(gpa: Allocator, io: Io) !Config {
    const start = try Io.Dir.cwd().realPathFileAlloc(io, ".", gpa);
    if (!std.fs.path.isAbsolute(start)) assert.panic("looking for {s} from '{s}', which is relative; pass the real path", .{ file_name, start });
    var dir: ?[]const u8 = start;
    for (0..max_parent_dirs) |_| {
        const d = dir orelse break;
        if (try readAt(gpa, io, d)) |settings| return settings;
        if (isRepositoryRoot(io, d)) break;
        dir = std.fs.path.dirname(d);
    }
    if (start.len == 0) assert.panic("searched for {s} from an empty directory; initConfig() must start from the real path of the working directory", .{file_name});
    return .{};
}

/// The [limits] of the nearest configuration, for main() to reserve room by before any command
/// runs. A file that can't be read gives the defaults: the command reads it again and reports why.
pub fn initLimits(gpa: Allocator, io: Io) memory.Limits {
    const settings = initConfig(gpa, io) catch return .{};
    if (settings.limits.files == 0 or settings.limits.text_bytes == 0) assert.panic("{s} allows {d} files and {d} bytes of text; the reader must refuse a limit of 0", .{ file_name, settings.limits.files, settings.limits.text_bytes });
    if (settings.limits.files != (memory.Limits{}).files and settings.dir.len == 0) assert.panic("limits differ from the defaults, though no {s} was found to change them", .{file_name});
    return settings.limits;
}

fn readAt(gpa: Allocator, io: Io, dir: []const u8) !?Config {
    if (dir.len == 0) assert.panic("a config lookup needs a project directory", .{});
    if (config.file_names.len == 0) assert.panic("config lookup needs at least one supported file name", .{});
    var found: ?[]const u8 = null;
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    for (config.file_names) |name| {
        const path = try std.fmt.bufPrint(&buffer, "{s}/{s}", .{ dir, name });
        Io.Dir.cwd().access(io, path, .{}) catch |err| switch (err) {
            error.FileNotFound => continue,
            else => return err,
        };
        if (found) |first| {
            _ = config.reportConfigProblem("{s} and {s} both configure {s}; keep one configuration file.", .{ first, name, dir });
            return error.InvalidConfig;
        }
        found = name;
    }
    const name = found orelse return null;
    const path = try std.fmt.bufPrint(&buffer, "{s}/{s}", .{ dir, name });
    const bytes = try initConfigBytes(gpa, io, path, name);
    var settings = if (std.mem.eql(u8, name, file_name)) try parseConfig(bytes) else try yaml.parse(gpa, bytes, name);
    settings.dir = dir;
    return settings;
}

fn initConfigBytes(gpa: Allocator, io: Io, path: []const u8, name: []const u8) ![]u8 {
    if (!std.fs.path.isAbsolute(path)) assert.panic("config path '{s}' needs to be absolute", .{path});
    const bytes = Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(max_file_bytes)) catch |err| {
        switch (err) {
            error.IsDir => _ = config.reportConfigProblem("{s}: expected a configuration file, found a directory.", .{name}),
            error.StreamTooLong => _ = config.reportConfigProblem("{s}: the configuration file exceeds the {d}-byte read limit.", .{ name, max_file_bytes }),
            else => return err,
        }
        return error.InvalidConfig;
    };
    if (bytes.len > max_file_bytes) assert.panic("config '{s}' exceeded its read limit", .{path});
    return bytes;
}

fn isRepositoryRoot(io: Io, dir: []const u8) bool {
    if (dir.len == 0) assert.panic("checking whether an empty path is a repository root; initConfig() must stop at the filesystem root before calling it", .{});
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const git = std.fmt.bufPrint(&buffer, "{s}/.git", .{dir}) catch return false;
    Io.Dir.cwd().access(io, git, .{}) catch return false;
    if (git.len <= dir.len) assert.panic("'{s}' is no longer than its directory '{s}'; isRepositoryRoot() must join .git onto the directory", .{ git, dir });
    return true;
}
