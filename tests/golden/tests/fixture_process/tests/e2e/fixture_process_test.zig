const std = @import("std");
test "runs a fixture process" {
    _ = try std.process.spawn(io, .{ .argv = &.{"./fixtures/helper"} });
    _ = try std.process.spawn(io, .{ .argv = &.{"ls"} });
    _ = try std.process.spawn(io, .{ .argv = &.{name} });
    _ = try std.process.spawn(io, .{ .argv = &.{"./fixtures/helper"}, .cwd = changed });
}
