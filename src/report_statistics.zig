//! `zanity check --statistics`: how many findings each rule made and in how many files, instead
//! of the findings, so the rules that dominate a codebase show before any finding is read.

const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");
const report = @import("report.zig");
const Finding = @import("facts.zig").Finding;

/// How --statistics writes its counts: a table for a person, or one record per rule, as the
/// finding rows are, when --plain or --json chose a format for a program.
pub const StatisticsFormat = enum { table, plain, json };

/// The --statistics table's row, its first column as wide as the longest rule name.
const statistics_row = blk: {
    var widest: usize = "Rule".len;
    for (rules.all) |r| widest = @max(widest, r.name.len);
    break :blk std.fmt.comptimePrint("{{s:<{d}}}  {{s:<8}}  {{s:>8}}  {{s:>5}}\n", .{widest});
};

/// How many findings each rule made and in how many files, one rule per line, errors first and
/// then the most frequent, as Fired orders them. It answers which rules dominate a codebase before
/// any finding is read, as ruff's and flake8's --statistics do.
pub fn renderStatistics(out: *std.Io.Writer, findings: []const Finding, format: StatisticsFormat) !void {
    const fired = report.Fired.initFired(findings);
    var buffers: [2][20]u8 = undefined;
    if (fired.count > findings.len) assert.panic("{d} rules fired among {d} findings; each fired rule has at least one", .{ fired.count, findings.len });
    if (format == .json) try out.writeAll("[");
    if (format == .table) try out.print(statistics_row, .{ "Rule", "Severity", "Findings", "Files" });
    var listed: usize = 0;
    for (fired.order[0..fired.count], 0..) |index, i| {
        const rule = rules.all[index];
        const total = fired.per_rule[index];
        const files = fired.files[index];
        listed += total;
        switch (format) {
            .table => try out.print(statistics_row, .{ rule.name, report.severityLabel(rule.severity), try std.fmt.bufPrint(&buffers[0], "{d}", .{total}), try std.fmt.bufPrint(&buffers[1], "{d}", .{files}) }),
            .plain => try out.print("rule=\"{s}\"\tseverity=\"{s}\"\tfindings={d}\tfiles={d}\n", .{ rule.name, @tagName(rule.severity), total, files }),
            .json => try out.print("{s}{{\"rule\":\"{s}\",\"severity\":\"{s}\",\"findings\":{d},\"files\":{d}}}", .{ if (i == 0) "" else ",", rule.name, @tagName(rule.severity), total, files }),
        }
    }
    if (listed != findings.len) assert.panic("listed {d} findings under their rules but was given {d}; every finding is counted under one rule", .{ listed, findings.len });
    if (format == .json) try out.writeAll("]\n");
    if (format == .table) try out.print(statistics_row, .{ "Total", "", try std.fmt.bufPrint(&buffers[0], "{d}", .{findings.len}), "" });
}

test "--statistics lays out a table for a person, errors first and then the most frequent, with a total" {
    const findings = [_]Finding{
        .{ .path = "a.py", .line = 1, .column = 1, .rule = "unbounded-loop", .message = "" },
        .{ .path = "b.py", .line = 2, .column = 1, .rule = "assertion-density", .message = "" },
        .{ .path = "b.py", .line = 3, .column = 1, .rule = "unbounded-loop", .message = "" },
    };
    var buffer: [2048]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);
    try renderStatistics(&out, &findings, .table);
    var lines = std.mem.splitScalar(u8, out.buffered(), '\n');
    try std.testing.expect(std.mem.startsWith(u8, lines.next().?, "Rule "));
    const first = lines.next().?;
    try std.testing.expect(std.mem.startsWith(u8, first, "assertion-density ") and std.mem.indexOf(u8, first, " error ") != null);
    const second = lines.next().?;
    try std.testing.expect(std.mem.startsWith(u8, second, "unbounded-loop ") and std.mem.endsWith(u8, second, " 2      2"));
    const total = lines.next().?;
    try std.testing.expect(std.mem.startsWith(u8, total, "Total ") and std.mem.indexOf(u8, total, " 3 ") != null);
}
