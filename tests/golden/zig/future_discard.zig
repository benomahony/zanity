const std = @import("std");

fn readScore() u32 {
    return 17;
}

pub fn discardMethod(io: std.Io) void {
    _ = io.async(readScore, .{});
}

pub fn discardQualified(io: std.Io) void {
    _ = std.Io.async(io, readScore, .{});
}

pub fn discardConcurrent(io: std.Io) !void {
    _ = try io.concurrent(readScore, .{});
}

pub fn waitForResult(io: std.Io) u32 {
    var result = io.async(readScore, .{});
    return result.await(io);
}

pub fn closeIfAbandoned(io: std.Io) void {
    var result = io.async(readScore, .{});
    defer _ = result.cancel(io);
}

pub fn handOff(io: std.Io) std.Io.Future(u32) {
    return io.async(readScore, .{});
}

fn background() void {}
pub fn groupOwnsWork(io: std.Io, tasks: *std.Io.Group) !void {
    tasks.async(io, background, .{});
    try tasks.await(io);
}

const Fake = struct {
    pub fn async(_: Fake, _: *const fn () u32, _: @TypeOf(.{})) u32 {
        return 0;
    }
};
pub fn unrelatedAsync(io: Fake) void {
    _ = io.async(readScore, .{});
}

test "instantiate all forms without launching tasks" {
    _ = &discardMethod;
    _ = &discardQualified;
    _ = &discardConcurrent;
    _ = &waitForResult;
    _ = &closeIfAbandoned;
    _ = &handOff;
    _ = &groupOwnsWork;
    _ = &unrelatedAsync;
}
