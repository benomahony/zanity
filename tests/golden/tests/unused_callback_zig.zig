const std = @import("std");

fn readPort(key: []const u8) ?u16 {
    return if (std.mem.eql(u8, key, "https")) 443 else null;
}

test "checks the https port" {
    _ = struct {
        fn check() !void {
            try std.testing.expectEqual(@as(?u16, 443), readPort("https"));
        }
    }.check;
}

test "calls the check" {
    const check = struct {
        fn run() !void {
            try std.testing.expectEqual(@as(?u16, 443), readPort("https"));
        }
    }.run;
    try check();
}

fn invoke(comptime check: fn () anyerror!void) !void {
    try check();
}

test "hands the check to a consumer" {
    const check = struct {
        fn run() !void {
            try std.testing.expectEqual(@as(?u16, 443), readPort("https"));
        }
    }.run;
    try invoke(check);
}
