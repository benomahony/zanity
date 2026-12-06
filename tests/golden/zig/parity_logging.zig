const std = @import("std");

fn runtimeMessage(message: []const u8) void {
    std.log.info("{s}", .{message});
}

fn compileTimeMessage(comptime message: []const u8) void {
    std.log.info(message, .{});
}

fn structuredMessage(order_id: u64) void {
    std.log.info("order {d} settled", .{order_id});
}
