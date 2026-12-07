const std = @import("std");

pub fn emptyImmediate(io: std.Io, mutex: *std.Io.Mutex) void {
    mutex.lockUncancelable(io);
    // There is no work here.
    mutex.unlock(io);
}

pub fn emptyDeferred(io: std.Io, mutex: *std.Io.Mutex) !void {
    {
        try mutex.lock(io);
        defer mutex.unlock(io);
    }
}

pub fn emptyShared(io: std.Io, lock: *std.Io.RwLock) !void {
    try lock.lockShared(io);
    defer lock.unlockShared(io);
}

pub fn usefulImmediate(io: std.Io, mutex: *std.Io.Mutex, counter: *u32) void {
    mutex.lockUncancelable(io);
    counter.* += 1;
    mutex.unlock(io);
}

pub fn usefulDeferred(io: std.Io, mutex: *std.Io.Mutex, counter: *u32) !void {
    try mutex.lock(io);
    defer mutex.unlock(io);
    counter.* += 1;
}

pub fn differentBinding(io: std.Io, first: *std.Io.Mutex, second: *std.Io.Mutex, counter: *u32) void {
    second.lockUncancelable(io);
    first.lockUncancelable(io);
    second.unlock(io);
    counter.* += 1;
    first.unlock(io);
}

const LocalLock = struct {
    pub fn lockUncancelable(_: *LocalLock, _: std.Io) void {}
    pub fn unlock(_: *LocalLock, _: std.Io) void {}
};
pub fn lookalike(io: std.Io, mutex: *LocalLock) void {
    mutex.lockUncancelable(io);
    mutex.unlock(io);
}

test "instantiate lock shapes without acquiring actual locks" {
    _ = &emptyImmediate;
    _ = &emptyDeferred;
    _ = &emptyShared;
    _ = &usefulImmediate;
    _ = &usefulDeferred;
    _ = &differentBinding;
    _ = &lookalike;
}
