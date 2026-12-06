//! `zanity check --statistics`: how many findings each rule made and in how many files, instead
//! of the findings, so the rules that dominate a codebase show before any finding is read.

const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");
const report = @import("report.zig");
const memory = @import("memory.zig");
const zrich = @import("zclig").zrich;
const Finding = @import("facts.zig").Finding;

/// How --statistics writes its counts for a program that chose --plain or --json: one record per
/// rule, as the finding rows are.
pub const StatisticsFormat = enum { plain, json };

/// How many findings each rule made and in how many files, as one record per rule, errors first and
/// then the most frequent, as Fired orders them, for a program that chose --plain or --json.
pub fn renderStatistics(out: *std.Io.Writer, findings: []const Finding, format: StatisticsFormat) !void {
    const fired = report.Fired.initFired(findings);
    if (fired.count > findings.len) assert.panic("{d} rules fired among {d} findings; each fired rule has at least one", .{ fired.count, findings.len });
    if (format == .json) try out.writeAll("[");
    var listed: usize = 0;
    for (fired.order[0..fired.count], 0..) |index, i| {
        const rule = rules.all[index];
        const total = fired.per_rule[index];
        const files = fired.files[index];
        listed += total;
        switch (format) {
            .plain => try out.print("rule=\"{s}\"\tseverity=\"{s}\"\tfindings={d}\tfiles={d}\n", .{ rule.name, @tagName(rule.severity), total, files }),
            .json => try out.print("{s}{{\"rule\":\"{s}\",\"severity\":\"{s}\",\"findings\":{d},\"files\":{d}}}", .{ if (i == 0) "" else ",", rule.name, @tagName(rule.severity), total, files }),
        }
    }
    if (listed != findings.len) assert.panic("listed {d} findings under their rules but was given {d}; every finding is counted under one rule", .{ listed, findings.len });
    if (format == .json) try out.writeAll("]\n");
}

/// The same counts as a table for a person, drawn by zrich, which owns fitting and borders, with
/// each severity in its colour and the total in the footer. It answers which rules dominate a
/// codebase before any finding is read, as ruff's and flake8's --statistics do.
pub fn renderTable(console: zrich.Console, text: *memory.Text, findings: []const Finding) !void {
    const fired = report.Fired.initFired(findings);
    if (fired.count > findings.len) assert.panic("{d} rules fired among {d} findings; each fired rule has at least one", .{ fired.count, findings.len });
    if (fired.count > rules.all.len) assert.panic("{d} rules fired of the {d} there are; Fired counts each rule once", .{ fired.count, rules.all.len });
    var cells: [rules.all.len][4]zrich.Cell = undefined;
    var body: [rules.all.len][]const zrich.Cell = undefined;
    var listed: usize = 0;
    for (fired.order[0..fired.count], 0..) |index, i| {
        const rule = rules.all[index];
        const style = report.severityStyle(rule.severity);
        listed += fired.per_rule[index];
        cells[i] = .{
            .{ .text = rule.name },
            .{ .text = report.severityLabel(rule.severity), .style = style },
            .{ .text = try text.format("{d}", .{fired.per_rule[index]}), .style = style },
            .{ .text = try text.format("{d}", .{fired.files[index]}) },
        };
        body[i] = &cells[i];
    }
    if (listed != findings.len) assert.panic("listed {d} findings under their rules but was given {d}; every finding is counted under one rule", .{ listed, findings.len });
    var footer_cells: [4]zrich.Cell = .{ .{ .text = "Total" }, .{ .text = "" }, .{ .text = try text.format("{d}", .{findings.len}) }, .{ .text = "" } };
    const footer = [_][]const zrich.Cell{&footer_cells};
    try console.table(.{
        .columns = &.{
            .{ .header = "Rule", .overflow = .ellipsis_end, .expand = true },
            .{ .header = "Severity" },
            .{ .header = "Findings", .alignment = .right },
            .{ .header = "Files", .alignment = .right },
        },
        .rows = body[0..fired.count],
        .footer = &footer,
    });
}

test "--statistics draws a table for a person, errors first and then the most frequent, with a total" {
    const findings = [_]Finding{
        .{ .path = "a.py", .line = 1, .column = 1, .rule = "unbounded-loop", .message = "" },
        .{ .path = "b.py", .line = 2, .column = 1, .rule = "assertion-density", .message = "" },
        .{ .path = "b.py", .line = 3, .column = 1, .rule = "unbounded-loop", .message = "" },
    };
    var buffer: [8192]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);
    var bytes: [256]u8 = undefined;
    var text: memory.Text = .{ .buffer = &bytes };
    try renderTable(.{ .writer = &out, .allocator = std.testing.allocator, .options = .{ .width = 80 } }, &text, &findings);
    const drawn = out.buffered();
    const header = std.mem.indexOf(u8, drawn, "Rule") orelse return error.TestExpectedHeader;
    const first = std.mem.indexOf(u8, drawn, "assertion-density") orelse return error.TestExpectedError;
    const second = std.mem.indexOf(u8, drawn, "unbounded-loop") orelse return error.TestExpectedWarning;
    const total = std.mem.indexOf(u8, drawn, "Total") orelse return error.TestExpectedTotal;
    try std.testing.expect(header < first and first < second and second < total);
    const row = drawn[second..std.mem.indexOfScalarPos(u8, drawn, second, '\n').?];
    try std.testing.expect(std.mem.indexOf(u8, row, "warning") != null and std.mem.indexOf(u8, row, " 2 ") != null);
}
