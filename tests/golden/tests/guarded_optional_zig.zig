const std = @import("std");

fn findPort(key: []const u8) ?u16 {
    return if (std.mem.eql(u8, key, "https")) 443 else null;
}

test "port only if present" {
    const key = "https";
    const port = findPort(key);
    if (port) |actual| {
        try std.testing.expectEqual(@as(u16, 443), actual);
    }
}

test "port must exist" {
    const port = findPort("https");
    try std.testing.expectEqual(@as(?u16, 443), port);
}

test "unrelated check" {
    const key = "https";
    const port = findPort(key);
    if (port) |_| {
        try std.testing.expectEqualStrings("https", key);
    }
}

test "explicit skip" {
    const port = findPort("https") orelse return error.SkipZigTest;
    try std.testing.expectEqual(@as(u16, 443), port);
}
