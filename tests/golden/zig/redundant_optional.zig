const std = @import("std");

pub fn beforeUnwrap(value: ?u32) u32 {
    std.debug.assert(value != null);
    const result = value.?;
    return result + 1;
}

pub fn beforeReturnedUnwrap(value: ?u32) u32 {
    std.debug.assert(value != null);
    return value.?;
}

pub fn differentValue(left: ?u32, right: ?u32) u32 {
    std.debug.assert(left != null);
    return right.?;
}

pub fn recoveryIsNotAnUnwrap(value: ?u32) u32 {
    std.debug.assert(value != null);
    return value orelse 0;
}

pub fn usefulCheck(value: ?u32) bool {
    std.debug.assert(value != null);
    return value == 17;
}

pub fn otherAssertion(value: ?u32) u32 {
    std.debug.assert(value != 17);
    return value.?;
}

pub fn afterUnwrap(value: ?u32) u32 {
    const result = value.?;
    std.debug.assert(value != null);
    return result;
}
