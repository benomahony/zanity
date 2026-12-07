var seen = [_]usize{0};
var snapshot = [_]usize{1};
var shadowed = [_]usize{0};
const immutable = 42;

fn remember(value: usize) void {
    seen[0] = value;
}
fn reset() void {
    seen[0] = 0;
}
fn local(shadowed: []usize) void {
    shadowed[0] = 1;
}
fn read() usize {
    return snapshot[0] + immutable;
}

const std = @import("std");
var pending: std.ArrayList(usize) = .empty;

fn schedule(gpa: std.mem.Allocator, value: usize) !void {
    try pending.append(gpa, value);
}
