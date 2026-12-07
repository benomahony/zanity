const std = @import("std");

fn fromReturn(value: ?u8, ready: bool) void {
    if (value == null or !ready) return;
    std.debug.assert(value != null and ready);
}

fn fromBlock(value: ?u8) void {
    if (value == null) {
        return;
    }
    std.debug.assert(value != null);
}

fn fromPanic(ready: bool) void {
    if (!ready) @panic("not ready");
    std.debug.assert(ready);
    std.debug.assert(ready);
    if (!ready) {
        @panic("unreachable");
    }
}

fn overwritten(first: bool, last: bool) void {
    var ready = first;
    if (!ready) return;
    ready = last;
    std.debug.assert(ready);
}

fn callCondition() void {
    if (!next()) return;
    std.debug.assert(next());
}

fn callBetween(ready: bool) void {
    std.debug.assert(ready);
    if (!next()) return;
    std.debug.assert(ready);
}

fn withElse(ready: bool) void {
    if (!ready) return else {
        _ = next();
    }
    std.debug.assert(ready);
}

fn nestedReturn(ready: bool, other: bool) void {
    if (!ready) {
        if (other) return;
    }
    std.debug.assert(ready);
}

fn indirectRead(ptr: *volatile bool) void {
    if (!ptr.*) return;
    std.debug.assert(ptr.*);
}

fn runtimeCheck(ready: bool) void {
    std.debug.assert(ready);
    if (!ready) @panic("check in every release mode");
}

fn labeledBlock(ready: bool, skip: bool) void {
    if (!ready) early: {
        if (skip) break :early;
        return;
    }
    std.debug.assert(ready);
}

fn misleadingPanic(ready: bool) void {
    if (ready) return;
    if (!ready) @panic("this does fail");
}

fn next() bool {
    return true;
}
