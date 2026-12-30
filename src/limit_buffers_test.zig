//! Every buffer a [limits] setting sizes is listed under that setting, so a run that fills it names
//! the setting to raise.

const std = @import("std");
const assert = @import("assert.zig");
const limit_settings = @import("limit_settings.zig");
const paths = @import("architecture_inputs").paths;

const sources = sources: {
    var embedded: [paths.len][]const u8 = undefined;
    for (paths, 0..) |path, i| embedded[i] = @embedFile(path);
    break :sources embedded;
};

/// Buffers of --infer, --semantic, the language server and the benchmark, whose limits are not settings.
const without_settings = [_][]const u8{ "infer.zig", "embed.zig", "lsp.zig", "lsp_results.zig", "bench.zig" };

test "every buffer a setting sizes is listed under that setting" {
    var listed: usize = 0;
    for (paths, sources) |path, source| {
        const skipped = for (without_settings) |name| {
            if (std.mem.eql(u8, std.fs.path.basename(path), name)) break true;
        } else false;
        if (skipped) continue;
        var parts = std.mem.splitSequence(u8, source, "initBounded(gpa, limits.");
        _ = parts.first();
        while (parts.next()) |part| listed += try expectListed(part);
    }
    try std.testing.expect(listed > 30);
}

/// Expects the buffer described at the start of `part`, `<limit>, "<description>")`, to be listed
/// under its limit when that limit is a setting. Returns how many it checked.
fn expectListed(part: []const u8) !usize {
    const comma = std.mem.findScalar(u8, part, ',') orelse assert.panic("'{s}' sizes a buffer without describing it", .{part});
    const limit = part[0..comma];
    if (limit.len == 0) assert.panic("a buffer is sized by an unnamed limit in '{s}'", .{part});
    for (limit_settings.category.options) |option| {
        if (!std.mem.eql(u8, option.key, limit)) continue;
        var quoted = std.mem.splitScalar(u8, part[comma..], '"');
        _ = quoted.first();
        const what = quoted.next() orelse return error.BufferNotDescribed;
        const advice = limit_settings.adviceFor(what) orelse {
            std.debug.print("\n'{s}' is sized by limits.{s}; list it under that setting in limit_settings.zig\n", .{ what, limit });
            return error.BufferNotListed;
        };
        var buffer: [64]u8 = undefined;
        try std.testing.expect(std.mem.startsWith(u8, advice, try std.fmt.bufPrint(&buffer, "Raise {s} under", .{limit})));
        return 1;
    }
    return 0;
}
