const std = @import("std");

fn byName(comptime Left: type, comptime Right: type) bool {
    return std.mem.eql(u8, @typeName(Left), @typeName(Right));
}

fn byType(comptime Left: type, comptime Right: type) bool {
    return Left == Right;
}

fn sameLabel(left: []const u8, right: []const u8) bool {
    return std.mem.eql(u8, left, right);
}

fn debugLabel(comptime T: type) []const u8 {
    return @typeName(T);
}
