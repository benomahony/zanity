//! Deterministic, balanced sample of Bench source paths for rule-cost runs.
const std = @import("std");
const assert = @import("assert.zig");
const language = @import("language.zig");
const strings = @import("strings.zig");
const Allocator = std.mem.Allocator;

const ProfileBin = struct { available: usize = 0, seen: usize = 0, quota: usize = 0, chosen: usize = 0 };

pub fn initProfileSample(arena: Allocator, sources: []const []const u8, limit: usize) ![]const []const u8 {
    if (sources.len <= limit or limit == 0) assert.panic("sampling {d} paths needs a smaller positive limit, got {d}", .{ sources.len, limit });
    var bins: [language.count]ProfileBin = @splat(.{});
    const ordered = try arena.dupe([]const u8, sources);
    std.mem.sort([]const u8, ordered, {}, strings.lessThan);
    for (ordered) |path| bins[profileLanguage(path)].available += 1;
    var represented: usize = 0;
    for (bins) |bin| represented += @intFromBool(bin.available > 0);
    if (represented > limit) return error.ProfileSampleOmitsLanguages;
    assignQuotas(&bins, limit);
    var out: std.ArrayList([]const u8) = try .initCapacity(arena, limit);
    for (ordered) |path| {
        const bin = &bins[profileLanguage(path)];
        if (bin.chosen < bin.quota and bin.seen == (2 * bin.chosen + 1) * bin.available / (2 * bin.quota)) {
            out.appendAssumeCapacity(path);
            bin.chosen += 1;
        }
        bin.seen += 1;
    }
    if (out.items.len != limit) assert.panic("sample has {d} paths, expected {d}", .{ out.items.len, limit });
    return out.items;
}

fn assignQuotas(bins: *[language.count]ProfileBin, limit: usize) void {
    if (limit == 0) assert.panic("assigning zero corpus paths to the profile sample", .{});
    var selected: usize = 0;
    while (selected < limit) {
        const before = selected;
        for (bins) |*bin| {
            if (selected == limit) break;
            if (bin.quota == bin.available) continue;
            bin.quota += 1;
            selected += 1;
        }
        if (selected == before) assert.panic("only {d} paths were available for a sample of {d}", .{ selected, limit });
    }
}

fn profileLanguage(path: []const u8) usize {
    if (path.len == 0) assert.panic("profiling a file without a path", .{});
    const adapter = language.forPath(path) orelse assert.panic("no language adapter for profile input {s}", .{path});
    const index = language.indexOf(adapter);
    if (index >= language.count) assert.panic("profile language index {d} for {s} is outside the adapter inventory", .{ index, path });
    return index;
}

test "Bench sample retains minority adapters and is independent of directory order" {
    const files = [_][]const u8{ "z.py", "a.zig", "b.py", "a.py", "other.js", "m.py" };
    const reversed = [_][]const u8{ "m.py", "other.js", "z.py", "a.py", "b.py", "a.zig" };
    var alloc = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer alloc.deinit();
    const arena = alloc.allocator();
    const first = try initProfileSample(arena, &files, 3);
    const second = try initProfileSample(arena, &reversed, 3);
    try std.testing.expectEqual(@as(usize, 3), first.len);
    for (first, second) |a, b| try std.testing.expectEqualStrings(a, b);
    try std.testing.expectEqualStrings("a.zig", first[0]);
    try std.testing.expectEqualStrings("m.py", first[1]);
    try std.testing.expectEqualStrings("other.js", first[2]);
    try std.testing.expectError(error.ProfileSampleOmitsLanguages, initProfileSample(arena, &files, 2));
}
