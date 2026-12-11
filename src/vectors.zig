const std = @import("std");
const assert = @import("assert.zig");
const Io = std.Io;

/// More workers than this would each wait on the lock more than they compare.
const max_workers = 64;

pub fn normalise(vector: []f32) void {
    if (vector.len == 0) assert.panic("normalising a vector with no values; the server must return at least one per text", .{});
    var sum: f64 = 0;
    for (vector) |v| sum += @as(f64, v) * v;
    if (std.math.isNan(sum)) assert.panic("normalising a {d}-value vector whose squares sum to {d}; the server returned an invalid embedding", .{ vector.len, sum });
    if (sum == 0) return;
    const scale: f32 = @floatCast(1 / @sqrt(sum));
    for (vector) |*v| v.* *= scale;
}

const lanes = std.simd.suggestVectorLength(f32) orelse 4;
const Lane = @Vector(lanes, f32);
/// Four independent sums keep the multiply-add units busy instead of waiting on one another.
const unroll = 4;
const stride = lanes * unroll;
/// How far from 1 a normalised vector's squared length may drift: f32 rounding over thousands of values.
const length_slack = 1e-3;

/// The dot product of `a` and `b`, summed in f32 lanes as wide as the target's SIMD registers.
pub fn dot(a: []const f32, b: []const f32) f32 {
    if (a.len != b.len) assert.panic("comparing a {d}-value vector with a {d}-value one; every vector of a run comes from one model, so check [semantic] model", .{ a.len, b.len });
    if (a.len == 0) assert.panic("comparing vectors with no values; the server must return at least one per text", .{});
    var sums: [unroll]Lane = @splat(@splat(0));
    const strides = a.len / stride;
    for (0..strides) |s| {
        const at = s * stride;
        inline for (&sums, 0..) |*sum, k| {
            const x: Lane = a[at + k * lanes ..][0..lanes].*;
            const y: Lane = b[at + k * lanes ..][0..lanes].*;
            sum.* = @mulAdd(Lane, x, y, sum.*);
        }
    }
    var total = @reduce(.Add, (sums[0] + sums[1]) + (sums[2] + sums[3]));
    for (a[strides * stride ..], b[strides * stride ..]) |x, y| total = @mulAdd(f32, x, y, total);
    return total;
}

/// Whether `vector` has length 1, as normalise() leaves it, or 0, which has no direction.
pub fn normalisedOrZero(vector: []const f32) bool {
    if (vector.len == 0) assert.panic("measuring a vector with no values; the server must return at least one per text", .{});
    const squared = dot(vector, vector);
    if (std.math.isNan(squared)) assert.panic("measuring a {d}-value vector whose squares sum to NaN; the server returned an invalid embedding", .{vector.len});
    return squared == 0 or @abs(squared - 1) <= length_slack;
}

pub fn cosine(a: []const f32, b: []const f32) f32 {
    if (a.len != b.len) assert.panic("comparing a {d}-value vector with a {d}-value one; every vector of a run comes from one model, so check [semantic] model", .{ a.len, b.len });
    if (a.len == 0) assert.panic("comparing vectors with no values; the server must return at least one per text", .{});
    const aa = dot(a, a);
    const bb = dot(b, b);
    if (aa == 0 or bb == 0) return 0;
    return dot(a, b) / @sqrt(aa * bb);
}

pub fn centroid(members: []const []const f32, out: []f32) void {
    if (members.len == 0) assert.panic("a centroid of no vectors; group at least one name before taking its centroid", .{});
    if (out.len != members[0].len) assert.panic("writing a {d}-value centroid of {d}-value vectors; size the buffer to the vectors", .{ out.len, members[0].len });
    @memset(out, 0);
    for (members) |member| {
        var sum: f64 = 0;
        for (member) |v| sum += @as(f64, v) * v;
        if (sum == 0) continue;
        const scale: f32 = @floatCast(1 / @sqrt(sum));
        for (out, member) |*o, v| o.* += v * scale;
    }
    normalise(out);
}

pub fn nearest(vector: []const f32, centroids: []const []const f32) struct { index: usize, score: f32 } {
    if (centroids.len == 0) assert.panic("finding the nearest of no centroids; context-outlier needs at least two contexts", .{});
    var best: usize = 0;
    var score = cosine(vector, centroids[0]);
    for (centroids[1..], 1..) |c, i| {
        const s = cosine(vector, c);
        if (s > score) {
            best = i;
            score = s;
        }
    }
    if (best >= centroids.len) assert.panic("chose centroid {d} of {d}", .{ best, centroids.len });
    return .{ .index = best, .score = score };
}

fn root(parent: []u32, index: u32) u32 {
    if (index >= parent.len) assert.panic("finding the root of vector {d} of {d}", .{ index, parent.len });
    if (parent[index] >= parent.len) assert.panic("vector {d} points at {d}, past the {d} clustered", .{ index, parent[index], parent.len });
    var at = index;
    for (0..parent.len) |_| {
        if (parent[at] == at) return at;
        parent[at] = parent[parent[at]];
        at = parent[at];
    }
    assert.panic("the cluster of vector {d} has no root after {d} steps; join() must only point a root at another root", .{ index, parent.len });
}

/// Rows handed out one at a time to every worker, so a worker that draws short rows takes more.
fn Rows(comptime Context: type, comptime each: fn (Context, usize) void) type {
    comptime if (@sizeOf(Context) == 0) @compileError("Rows(" ++ @typeName(Context) ++ ") shares a zero-sized context; pass the slices or pointer each row writes to");
    comptime if (@typeInfo(Context) != .pointer and @typeInfo(Context) != .@"struct") @compileError("Rows(" ++ @typeName(Context) ++ ") copies its context to every worker, so each row can only write through a pointer or a struct of slices");
    return struct {
        context: Context,
        count: usize,
        next: std.atomic.Value(usize) = .init(0),

        fn work(self: *@This()) void {
            if (self.count == 0) assert.panic("a worker started on no rows; eachRow() returns before when there are none", .{});
            for (0..self.count) |_| {
                const row = self.next.fetchAdd(1, .monotonic);
                if (row >= self.count) return;
                each(self.context, row);
            }
            if (self.next.load(.monotonic) < self.count) assert.panic("a worker stopped with row {d} of {d} still to hand out", .{ self.next.load(.monotonic), self.count });
        }
    };
}

/// Calls `each(context, row)` for every row below `count`, on one worker per core.
pub fn eachRow(io: Io, count: usize, context: anytype, comptime each: fn (@TypeOf(context), usize) void) Io.Cancelable!void {
    if (count == 0) return;
    var shared: Rows(@TypeOf(context), each) = .{ .context = context, .count = count };
    const cores = std.Thread.getCpuCount() catch 1;
    const workers = @max(1, @min(cores, count, max_workers));
    if (workers > count) assert.panic("{d} workers for {d} rows; no worker should start idle", .{ workers, count });
    var group: Io.Group = .init;
    for (0..workers) |_| group.async(io, @TypeOf(shared).work, .{&shared});
    try group.await(io);
    if (shared.next.load(.monotonic) < count) assert.panic("handed out {d} of {d} rows; every worker runs until none are left", .{ shared.next.load(.monotonic), count });
}

const Clustering = struct {
    io: Io,
    vectors: []const []const f32,
    threshold: f32,
    parent: []u32,
    joining: Io.Mutex = .init,

    fn row(self: *Clustering, i: usize) void {
        if (i >= self.vectors.len) assert.panic("clustering row {d} of {d}", .{ i, self.vectors.len });
        if (self.parent.len != self.vectors.len) assert.panic("{d} parents for {d} vectors", .{ self.parent.len, self.vectors.len });
        const a = self.vectors[i];
        for (self.vectors[i + 1 ..], i + 1..) |b, j| {
            if (dot(a, b) < self.threshold) continue;
            self.joining.lockUncancelable(self.io);
            defer self.joining.unlock(self.io);
            const x = root(self.parent, @intCast(i));
            const y = root(self.parent, @intCast(j));
            if (x != y) self.parent[@max(x, y)] = @min(x, y);
        }
    }
};

/// Where clusters() works and what it writes: a parent and a cluster slot for each vector.
pub const Marks = struct { parent: []u32, cluster: []u32 };

pub fn clusters(io: Io, vectors: []const []const f32, threshold: f32, marks: Marks) Io.Cancelable!void {
    const parent = marks.parent;
    const cluster = marks.cluster;
    if (!(threshold >= 0 and threshold <= 1)) assert.panic("clustering at a threshold of {d}; a threshold is a cosine between 0 and 1", .{threshold});
    if (parent.len != vectors.len or cluster.len != vectors.len) assert.panic("clustering {d} vectors with {d} parents and {d} cluster slots; size both to the vectors", .{ vectors.len, parent.len, cluster.len });
    for (vectors, 0..) |v, i| if (!normalisedOrZero(v)) assert.panic("clustering vector {d}, whose squared length is {d}; every vector is normalised when it is embedded or read from the store", .{ i, dot(v, v) });
    for (parent, 0..) |*p, i| p.* = @intCast(i);
    var clustering: Clustering = .{ .io = io, .vectors = vectors, .threshold = threshold, .parent = parent };
    try eachRow(io, vectors.len, &clustering, Clustering.row);
    for (cluster, 0..) |*c, i| c.* = root(parent, @intCast(i));
}

const right = [_]f32{ 1, 0 };
const right_ish = [_]f32{ 0.96, 0.28 };
const up = [_]f32{ 0, 1 };

test "cosines compare direction, not length" {
    const twice = [_]f32{ 2, 0 };
    try std.testing.expectApproxEqAbs(@as(f32, 1), cosine(&right, &right), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0), cosine(&right, &up), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 1), cosine(&right, &twice), 1e-6);
}

test "dot sums every value, past the last full stride of lanes" {
    var a: [2 * stride + 3]f32 = undefined;
    var b: [2 * stride + 3]f32 = undefined;
    for (&a, &b, 0..) |*x, *y, i| {
        x.* = @floatFromInt(i % 7);
        y.* = @floatFromInt(i % 5);
    }
    var expected: f64 = 0;
    for (a, b) |x, y| expected += @as(f64, x) * y;
    try std.testing.expectApproxEqRel(@as(f32, @floatCast(expected)), dot(&a, &b), 1e-6);
}

test "normalisedOrZero holds for normalised and zero vectors only" {
    var long = [_]f32{ 3, 4 };
    try std.testing.expect(!normalisedOrZero(&long));
    normalise(&long);
    try std.testing.expect(normalisedOrZero(&long));
    try std.testing.expect(normalisedOrZero(&[_]f32{ 0, 0 }));
}

test "a zero vector has no direction, so its cosine with anything is 0" {
    const zero = [_]f32{ 0, 0 };
    try std.testing.expectEqual(@as(f32, 0), cosine(&zero, &zero));
}

test "clusters group vectors above the threshold only" {
    var parent: [3]u32 = undefined;
    var cluster: [3]u32 = undefined;
    try clusters(std.testing.io, &.{ &right, &right_ish, &up }, 0.9, .{ .parent = &parent, .cluster = &cluster });
    try std.testing.expectEqualSlices(u32, &.{ 0, 0, 2 }, &cluster);
    try clusters(std.testing.io, &.{ &right, &right_ish, &up }, 0.99, .{ .parent = &parent, .cluster = &cluster });
    try std.testing.expectEqualSlices(u32, &.{ 0, 1, 2 }, &cluster);
}

test "clusters link transitively, so a chain of close pairs is one cluster" {
    const further = [_]f32{ 0.848, 0.53 };
    var parent: [3]u32 = undefined;
    var cluster: [3]u32 = undefined;
    try clusters(std.testing.io, &.{ &right, &right_ish, &further }, 0.9, .{ .parent = &parent, .cluster = &cluster });
    try std.testing.expectEqualSlices(u32, &.{ 0, 0, 0 }, &cluster);
}

test "eachRow visits every row once, however many workers share them" {
    var seen: [257]std.atomic.Value(u32) = @splat(.init(0));
    const Visit = struct {
        fn each(counts: []std.atomic.Value(u32), row: usize) void {
            if (row >= counts.len) assert.panic("visited row {d} of {d}", .{ row, counts.len });
            const before = counts[row].fetchAdd(1, .monotonic);
            if (before != 0) assert.panic("visited row {d} a {d}th time; each row is handed out once", .{ row, before + 1 });
        }
    };
    try eachRow(std.testing.io, seen.len, @as([]std.atomic.Value(u32), &seen), Visit.each);
    for (seen) |s| try std.testing.expectEqual(@as(u32, 1), s.load(.monotonic));
}

test "a centroid is the mean of the unit vectors" {
    const a = [_]f32{ 3, 0 };
    const b = [_]f32{ 0, 3 };
    var out: [2]f32 = undefined;
    centroid(&.{ &a, &b }, &out);
    try std.testing.expectApproxEqAbs(@as(f32, @sqrt(0.5)), out[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, @sqrt(0.5)), out[1], 1e-6);
}

test "nearest picks the closest centroid" {
    const found = nearest(&right, &.{ &right_ish, &up });
    try std.testing.expectEqual(@as(usize, 0), found.index);
    try std.testing.expectApproxEqAbs(@as(f32, 0.96), found.score, 1e-6);
}
