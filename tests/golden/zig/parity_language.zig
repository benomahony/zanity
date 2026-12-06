const std = @import("std");
const lua = @import("lua");

fn runScript(state: *lua.lua_State, source: [*:0]const u8) c_int {
    return lua.luaL_dostring(state, source);
}

fn uncheckedDivide(value: u32, divisor: u32) u32 {
    @setRuntimeSafety(false);
    return value / divisor;
}

fn checkedDivide(value: u32, divisor: u32) u32 {
    @setRuntimeSafety(true);
    return value / divisor;
}

fn parseAutomatic(text: []const u8) !u32 {
    return std.fmt.parseInt(u32, text, 0);
}

fn parseDecimal(text: []const u8) !u32 {
    return std.fmt.parseInt(u32, text, 10);
}

fn allocateFromInput(allocator: std.mem.Allocator, size: usize) ![]u8 {
    return allocator.alloc(u8, size);
}

fn allocateFixed(allocator: std.mem.Allocator) ![]u8 {
    return allocator.alloc(u8, 32);
}

fn decodeOld(bytes: []const u8) !u21 {
    return std.unicode.utf8Decode(bytes);
}

fn decodeAscii(byte: u8) ?u21 {
    return if (std.ascii.isAscii(byte)) byte else null;
}

fn boundedAllocation(allocator: std.mem.Allocator, size: usize) ![]u8 {
    return allocator.alloc(u8, @min(size, 32));
}

fn unrelatedAlloc(cache: anytype, size: usize) ![]u8 {
    return cache.alloc(u8, size);
}
