//! What `zig build bench` reports after its timings: the peak memory of zanity's runs and the
//! findings each rule made, and with `--compare`, the compared commit's beside them. A person at
//! an interactive terminal gets tables drawn by zrich; anything else gets one record per row, as
//! zanity check's --plain writes them.
const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");
const memory = @import("memory.zig");
const zrich = @import("zclig").zrich;
const Io = std.Io;

/// How many findings each rule made in one full check, by the rule's position in rules.all. A
/// compared commit may have rules this build doesn't know, and those are counted together.
pub const FindingCounts = struct {
    by_rule: [rules.all.len]usize = @splat(0),
    unknown: usize = 0,
    total: usize = 0,
};

/// Read the stable statistics records, including zeros for rules absent from the report.
pub fn readFindings(stdout: []const u8) FindingCounts {
    var counts: FindingCounts = .{};
    var lines = std.mem.splitScalar(u8, stdout, '\n');
    while (lines.next()) |line| {
        const name = fieldText(line, "rule=\"", '"') orelse continue;
        const findings = std.fmt.parseInt(usize, fieldText(line, "\tfindings=", '\t') orelse continue, 10) catch continue;
        counts.total += findings;
        if (name.len == 0) continue;
        if (rules.ruleIndex(name)) |i| {
            if (i >= counts.by_rule.len) assert.panic("rule {s} has index {d}, past {d} known rules", .{ name, i, counts.by_rule.len });
            if (counts.by_rule[i] > 0) assert.panic("statistics reports {s} more than once", .{name});
            counts.by_rule[i] = findings;
        } else counts.unknown += findings;
    }
    return counts;
}

/// The text after `key` in a --statistics --plain line, up to `end` or the end of the line.
fn fieldText(line: []const u8, key: []const u8, end: u8) ?[]const u8 {
    if (key.len == 0) assert.panic("looking for a field with no key in '{s}'; name the key and its = sign", .{line});
    if (key[key.len - 1] != '=' and key[key.len - 1] != '"') assert.panic("the key '{s}' doesn't end in = or an opening quote, so its value would start inside the key", .{key});
    if (end == '=') assert.panic("a field ending at '=' would stop at the next key's sign; end it at a tab or a closing quote", .{});
    const start = (std.mem.indexOf(u8, line, key) orelse return null) + key.len;
    return line[start .. std.mem.indexOfScalarPos(u8, line, start, end) orelse line.len];
}

/// One way of running zanity, measured: the fastest of its runs and the most memory any used.
pub const Measurement = struct { ns: u64, peak: usize };

/// A zanity measured cold and warm.
pub const Runs = struct { cold: Measurement, warm: Measurement };

/// Another commit's runs beside this one's, for the comparison table.
pub const Other = struct { label: []const u8, runs: Runs };

/// One row of the comparison table: a figure for this zanity and for the compared one.
const Figure = struct { name: []const u8, unit: []const u8, this: f64, other: f64 };

/// Where bench reports and how: whether stdout is an interactive terminal, as zrich detects it,
/// and room for the numbers its table cells show.
pub const Output = struct {
    io: Io,
    allocator: std.mem.Allocator,
    options: zrich.Options,
    text: *memory.Text,
};

/// The most rows a findings table holds: every rule, and the rules only the compared commit has.
const max_rows = rules.all.len + 1;

const alone_columns = [_]zrich.Column{ .{ .header = "Rule", .expand = true }, .{ .header = "Findings", .alignment = .right } };
const beside_columns = [_]zrich.Column{ .{ .header = "Rule", .expand = true }, .{ .header = "Current", .alignment = .right }, .{ .header = "Compared", .alignment = .right }, .{ .header = "Change", .alignment = .right } };
const figure_columns = [_]zrich.Column{ .{ .header = "Figure", .expand = true }, .{ .header = "Current", .alignment = .right }, .{ .header = "Compared", .alignment = .right }, .{ .header = "Change", .alignment = .right } };

/// Every rule that fired, most findings first, beside the compared commit's count when there is
/// one. A rule whose count changed is what a change did to what zanity says, not just how fast.
pub fn printFindings(output: Output, these: *const FindingCounts, those: ?*const FindingCounts, compared: bool) !void {
    var sum: usize = these.unknown;
    for (these.by_rule) |n| sum += n;
    if (sum > these.total) assert.panic("{d} findings counted by rule out of {d} read; each finding line adds to one count", .{ sum, these.total });
    if (those) |t| if (t.unknown > t.total) assert.panic("{d} findings from unknown rules out of {d}; each is one finding line", .{ t.unknown, t.total });
    const order = byFindings(these);
    var buffer: [4096]u8 = undefined;
    var writer: Io.File.Writer = .initStreaming(.stdout(), output.io, &buffer);
    const out = &writer.interface;
    try out.print("\nfindings   {d} from one untimed run of zanity check --statistics\n", .{these.total});
    if (compared and those == null) try out.writeAll("the compared commit has no --statistics, so its counts are unknown\n");
    if (output.options.interactive) {
        try findingsTable(output, out, .{ .these = these, .those = those, .order = &order });
    } else {
        try findingRecords(out, .{ .these = these, .those = those, .order = &order });
    }
    try out.flush();
}

/// The counts of a findings report, and the order its rules are listed in.
const Listing = struct { these: *const FindingCounts, those: ?*const FindingCounts, order: *const [rules.all.len]u16 };

/// The positions of every rule in rules.all, most findings first.
fn byFindings(these: *const FindingCounts) [rules.all.len]u16 {
    if (these.by_rule.len != rules.all.len) assert.panic("{d} counts for {d} rules; FindingCounts holds one per rule", .{ these.by_rule.len, rules.all.len });
    var order: [rules.all.len]u16 = undefined;
    for (&order, 0..) |*slot, i| slot.* = @intCast(i);
    std.mem.sort(u16, &order, these, struct {
        fn moreFindings(counts: *const FindingCounts, a: u16, b: u16) bool {
            if (a >= counts.by_rule.len) assert.panic("sorting rule position {d} of {d}; byFindings() sorts positions in rules.all", .{ a, counts.by_rule.len });
            if (b >= counts.by_rule.len) assert.panic("sorting rule position {d} of {d}; byFindings() sorts positions in rules.all", .{ b, counts.by_rule.len });
            return counts.by_rule[a] > counts.by_rule[b];
        }
    }.moreFindings);
    const first = these.by_rule[order[0]];
    const last = these.by_rule[order[order.len - 1]];
    if (first < last) assert.panic("{s}, listed first, has {d} findings, fewer than the {d} of {s}, listed last; sort most findings first", .{ rules.all[order[0]].name, first, last, rules.all[order[order.len - 1]].name });
    return order;
}

/// One record per rule that fired here or in the compared commit, for a program to read.
fn findingRecords(out: *Io.Writer, listing: Listing) !void {
    const these = listing.these;
    if (these.unknown > these.total) assert.panic("{d} findings from unknown rules out of {d}; each is one finding line", .{ these.unknown, these.total });
    var listed: usize = 0;
    for (listing.order) |i| {
        const now = these.by_rule[i];
        const before = if (listing.those) |t| t.by_rule[i] else 0;
        if (now == 0 and before == 0) continue;
        listed += now;
        try out.print("rule=\"{s}\"\tcurrent={d}", .{ rules.all[i].name, now });
        if (listing.those != null) try out.print("\tcompared={d}\tchange={d}", .{ before, @as(i64, @intCast(now)) - @as(i64, @intCast(before)) });
        try out.writeByte('\n');
    }
    if (listed > these.total) assert.panic("listed {d} findings of {d} read; each finding counts under one rule", .{ listed, these.total });
    const t = listing.those orelse return;
    if (t.unknown > 0) try out.print("rule=\"(rules only the compared has)\"\tcompared={d}\n", .{t.unknown});
}

/// The findings each rule made, and beside a compared commit its findings and the change, as a
/// table for a person, drawn by zrich.
fn findingsTable(output: Output, out: *Io.Writer, listing: Listing) !void {
    if (!output.options.interactive) assert.panic("drawing the findings table on a stream that is not an interactive terminal; write records there", .{});
    var cells: [max_rows][4]zrich.Cell = undefined;
    var body: [max_rows][]const zrich.Cell = undefined;
    const width: usize = if (listing.those == null) alone_columns.len else beside_columns.len;
    var count: usize = 0;
    for (listing.order) |i| {
        const now = listing.these.by_rule[i];
        const before = if (listing.those) |t| t.by_rule[i] else 0;
        if (now == 0 and before == 0) continue;
        cells[count] = .{ .{ .text = rules.all[i].name }, .{ .text = try output.text.format("{d}", .{now}) }, .{ .text = try output.text.format("{d}", .{before}) }, .{ .text = try changeText(output.text, now, before) } };
        body[count] = cells[count][0..width];
        count += 1;
    }
    if (listing.those) |t| if (t.unknown > 0) {
        cells[count] = .{ .{ .text = "(rules only the compared has)" }, .{ .text = "" }, .{ .text = try output.text.format("{d}", .{t.unknown}) }, .{ .text = "" } };
        body[count] = cells[count][0..width];
        count += 1;
    };
    if (count > max_rows) assert.panic("{d} findings rows in room for {d}; there is one row per rule and one for the compared commit's own rules", .{ count, max_rows });
    if (count == 0) return;
    const console: zrich.Console = .{ .writer = out, .allocator = output.allocator, .options = output.options };
    try console.table(.{ .columns = if (listing.those == null) &alone_columns else &beside_columns, .rows = body[0..count] });
}

/// How a rule's count moved, left blank when it didn't, so the rules that changed stand out.
fn changeText(text: *memory.Text, now: usize, before: usize) ![]const u8 {
    if (now > std.math.maxInt(i64) or before > std.math.maxInt(i64)) assert.panic("counts of {d} and {d} findings are past what a signed change can hold; no check makes that many", .{ now, before });
    const change = @as(i64, @intCast(now)) - @as(i64, @intCast(before));
    if (change == 0) return "";
    const shown = try text.format("{s}{d}", .{ if (change > 0) "+" else "", change });
    if (shown.len < 2) assert.panic("the change {d} came out as '{s}', without its sign", .{ change, shown });
    return shown;
}

/// The peak memory of each run, and with `--compare`, both commits' times and memory and the change.
pub fn printMemory(output: Output, this: Runs, other: ?Other) !void {
    if (this.cold.ns == 0 or this.warm.ns == 0) assert.panic("a run of zanity took no time; the clock can't resolve the work, so use a larger corpus", .{});
    if (other) |o| if (o.label.len == 0) assert.panic("comparing with a commit that has no name; buildRef() names it by ref and commit", .{});
    var buffer: [4096]u8 = undefined;
    var writer: Io.File.Writer = .initStreaming(.stdout(), output.io, &buffer);
    const out = &writer.interface;
    const mb: f64 = 1e6;
    const ns: f64 = std.time.ns_per_s;
    try out.print("memory   {d:>7.1} MB peak cold, {d:.1} MB peak warm\n", .{ @as(f64, @floatFromInt(this.cold.peak)) / mb, @as(f64, @floatFromInt(this.warm.peak)) / mb });
    const o = other orelse return out.flush();
    const theirs = o.runs;
    try out.print("\ncompared with {s}, each running the rules it has of those selected\n", .{o.label});
    const figures = [_]Figure{
        .{ .name = "cold time", .unit = "s", .this = @as(f64, @floatFromInt(this.cold.ns)) / ns, .other = @as(f64, @floatFromInt(theirs.cold.ns)) / ns },
        .{ .name = "warm time", .unit = "s", .this = @as(f64, @floatFromInt(this.warm.ns)) / ns, .other = @as(f64, @floatFromInt(theirs.warm.ns)) / ns },
        .{ .name = "cold memory", .unit = "MB", .this = @as(f64, @floatFromInt(this.cold.peak)) / mb, .other = @as(f64, @floatFromInt(theirs.cold.peak)) / mb },
        .{ .name = "warm memory", .unit = "MB", .this = @as(f64, @floatFromInt(this.warm.peak)) / mb, .other = @as(f64, @floatFromInt(theirs.warm.peak)) / mb },
    };
    if (output.options.interactive) {
        try figuresTable(output, out, &figures);
    } else {
        for (figures) |figure| try out.print("figure=\"{s}\"\tunit=\"{s}\"\tcurrent={d:.3}\tcompared={d:.3}\tchange={d:.1}%\n", .{ figure.name, figure.unit, figure.this, figure.other, percentChange(figure) });
    }
    try out.flush();
}

/// Both commits' figures as a table for a person, drawn by zrich.
fn figuresTable(output: Output, out: *Io.Writer, figures: []const Figure) !void {
    if (!output.options.interactive) assert.panic("drawing the comparison table on a stream that is not an interactive terminal; write records there", .{});
    if (figures.len == 0 or figures.len > 8) assert.panic("a comparison of {d} figures; printMemory() compares time and memory, cold and warm", .{figures.len});
    var cells: [8][4]zrich.Cell = undefined;
    var body: [8][]const zrich.Cell = undefined;
    for (figures, 0..) |figure, i| {
        const percent = percentChange(figure);
        cells[i] = .{
            .{ .text = figure.name },
            .{ .text = try output.text.format("{d:.3} {s}", .{ figure.this, figure.unit }) },
            .{ .text = try output.text.format("{d:.3} {s}", .{ figure.other, figure.unit }) },
            .{ .text = try output.text.format("{s}{d:.1}%", .{ if (percent >= 0) "+" else "", percent }) },
        };
        body[i] = &cells[i];
    }
    const console: zrich.Console = .{ .writer = out, .allocator = output.allocator, .options = output.options };
    try console.table(.{ .columns = &figure_columns, .rows = body[0..figures.len] });
}

/// How much this zanity's figure differs from the compared one's, as a percentage of it.
fn percentChange(figure: Figure) f64 {
    if (figure.name.len == 0 or figure.unit.len == 0) assert.panic("a comparison row with no name or unit; printMemory() names each", .{});
    if (figure.this < 0 or figure.other < 0) assert.panic("{s} came out negative, {d} against {d}; times and sizes are never below zero", .{ figure.name, figure.this, figure.other });
    return if (figure.other == 0) 0 else (figure.this - figure.other) / figure.other * 100;
}
