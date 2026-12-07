const std = @import("std");
fn generate(io: std.Io) !void {
try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = "assets/zig.svg", .data = "<svg/>" });
try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = "assets/linked-zig.svg", .data = "<svg/>" });
}
