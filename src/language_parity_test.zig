//! Behavioural coverage across languages: each rule that reads a language's captures has a golden
//! finding in every language that runs it, or is listed as untested by zig build coverage, and each
//! rule a language leaves out says why.
const std = @import("std");
const rules = @import("rules.zig");
const adapters = @import("adapters");
const coverage = @import("coverage.zig");

test "no language that tests/golden/untested.txt lists gains an untested rule, and the file is up to date" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const committed = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, coverage.path, arena, .unlimited);
    const written = try coverage.buildCoverage(arena, std.testing.io, committed);
    for (written.new_gaps) |gap| std.debug.print("\n{s}: no golden case exercises it; add one in that language, or list the rule there with a reason under unsupported or not_applicable", .{gap});
    try std.testing.expectEqual(@as(usize, 0), written.new_gaps.len);
    std.testing.expectEqualStrings(written.text, committed) catch |e| {
        std.debug.print("\n{s} is out of date with the golden cases or the manifest; run zig build coverage and commit the result\n", .{coverage.path});
        return e;
    };
}

test "every rule a language leaves out is a real rule, listed once, with a reason" {
    var problems: usize = 0;
    for (adapters.all) |adapter| for ([_]@TypeOf(adapter.not_applicable){ adapter.not_applicable, adapter.unsupported }) |list| for (list) |omitted| {
        if (rules.find(omitted.rule) == null) {
            std.debug.print("\n{s} leaves out '{s}', which is no rule", .{ adapter.name, omitted.rule });
            problems += 1;
        }
        if (omitted.reason.len < 2 or omitted.reason[omitted.reason.len - 1] != '.') {
            std.debug.print("\n{s} leaves out {s} without a reason written as a sentence", .{ adapter.name, omitted.rule });
            problems += 1;
        }
        var listings: usize = 0;
        for (adapter.not_applicable) |other| listings += @intFromBool(std.mem.eql(u8, other.rule, omitted.rule));
        for (adapter.unsupported) |other| listings += @intFromBool(std.mem.eql(u8, other.rule, omitted.rule));
        if (listings != 1) {
            std.debug.print("\n{s} lists {s} {d} times across not_applicable and unsupported; list it once", .{ adapter.name, omitted.rule, listings });
            problems += 1;
        }
    };
    try std.testing.expectEqual(@as(usize, 0), problems);
}
