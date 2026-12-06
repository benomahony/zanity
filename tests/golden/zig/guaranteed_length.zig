const std = @import("std");
const assert = std.debug.assert;

fn direct() void {
    assert("orders".len >= 0);
    assert(0 <= ([2]u8{ 1, 2 }).len);
    assert("orders".len > 0);
}

fn assigned() void {
    const orders = [_]u8{ 1, 2 };
    assert(orders.len >= 0);
    const length = "orders".len;
    assert(0 <= length);
}

fn signedField(order: struct { len: i32 }) void {
    assert(order.len >= 0);
    const length = order.len;
    assert(length >= 0);
}

fn switched(input: struct { len: i32 }) void {
    var order: @TypeOf(input) = .{ .len = 2 };
    order = .{ .len = input.len };
    assert(order.len >= 0);
}
