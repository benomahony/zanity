const std = @import("std");
const Io = std.Io;

test "reads fixtures but does not depend on ambient files" {
    _ = try Io.Dir.cwd().openDir(io, "tests/golden", .{ .iterate = true });
    _ = try std.Io.Dir.cwd().readFileAlloc(io, "fixtures/input.txt", arena, .unlimited);
    _ = try Io.Dir.cwd().realPathFileAlloc(io, "./testdata/case.json", arena);

    _ = try Io.Dir.cwd().readFileAlloc(io, "settings.toml", arena, .unlimited);
    _ = try Io.Dir.cwd().openDir(io, "/etc", .{});
    _ = try Io.Dir.cwd().openDir(io, "tests/golden/../../settings", .{});
    _ = try Io.Dir.cwd().openDir(io, "tests/golden\\x2f..", .{});
    _ = try Io.Dir.cwd().openDir(io, "tests/golden-backup", .{});
    _ = try Io.Dir.cwd().openDir(io, configured_path, .{});
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = "fixtures/output.txt", .data = "changed" });
}
