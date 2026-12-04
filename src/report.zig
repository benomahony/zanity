const std = @import("std");
const assert = @import("assert.zig");
const zrich = @import("zclig").zrich;
const rules = @import("rules.zig");
const memory = @import("memory.zig");
const Finding = @import("facts.zig").Finding;
/// The narrowest `line:column`, as in `1:1`.
const min_location_width = 3;
/// The widest `line:column`, two 10-digit numbers and a colon.
const max_location_width = 21;
/// Room for one preview line's location.
const preview_line_bytes = 512;
/// Spaces between a preview's columns.
const column_gap = 2;
/// The narrowest room a shortened message is still readable in.
const min_message_room = 20;
/// What marks a shortened message.
const ellipsis = "...";

const quiet: zrich.Style = .{ .dim = true };

pub const Counts = struct {
    files: usize,
    errors: usize = 0,
    /// Warnings and information findings together: both fail a check at `--fail-on warning`.
    warnings: usize = 0,
    flagged: usize = 0,
    /// Checkable files that zanity.toml's `exclude` left out.
    skipped: usize = 0,
};

/// Where an index's finding has been moved to its sorted place.
const moved = std.math.maxInt(u32);

/// Sorts findings by path and position, keeping equal ones in the order they came. A finding is
/// over a hundred bytes, so it sorts their indices in `order` and then moves each finding once.
pub fn sortFindings(findings: []Finding, order: []u32) void {
    if (findings.len >= moved) assert.panic("{d} findings is more than a report can number; raise the u32 counts in report.zig", .{findings.len});
    if (order.len < findings.len) assert.panic("sorting {d} findings with room to order {d}; reserve memory.Limits.findings indices", .{ findings.len, order.len });
    const indices = order[0..findings.len];
    for (indices, 0..) |*index, i| index.* = @intCast(i);
    std.sort.pdq(u32, indices, findings, indexOrder);
    for (0..indices.len) |start| {
        if (indices[start] == moved) continue;
        const first = findings[start];
        var at = start;
        for (0..indices.len) |_| {
            const from = indices[at];
            indices[at] = moved;
            if (from == start) {
                findings[at] = first;
                break;
            }
            findings[at] = findings[from];
            at = from;
        }
    }
    if (!std.sort.isSorted(Finding, findings, {}, findingOrder)) assert.panic("expected findings sorted by path and position, got {d} findings out of order; sort with findingOrder before checking the order", .{findings.len});
}

/// Index order for sortFindings(): by finding, then by index, which keeps equal findings stable.
fn indexOrder(findings: []const Finding, a: u32, b: u32) bool {
    if (a >= findings.len) assert.panic("ordering finding {d} of {d}; sortFindings() fills indices below the count", .{ a, findings.len });
    if (b >= findings.len) assert.panic("ordering finding {d} of {d}; sortFindings() fills indices below the count", .{ b, findings.len });
    return switch (compareFindings(findings[a], findings[b])) {
        .lt => true,
        .gt => false,
        .eq => a < b,
    };
}

fn findingOrder(_: void, a: Finding, b: Finding) bool {
    if (a.rule.len == 0) assert.panic("a finding at {s}:{d} has no rule; every finding is reported under one", .{ a.path, a.line + 1 });
    if (b.rule.len == 0) assert.panic("a finding at {s}:{d} has no rule; every finding is reported under one", .{ b.path, b.line + 1 });
    return compareFindings(a, b) == .lt;
}

fn compareFindings(a: Finding, b: Finding) std.math.Order {
    if (a.path.len == 0) assert.panic("a {s} finding at line {d} has no path; findings are added with the path of the file checked", .{ a.rule, a.line + 1 });
    if (b.path.len == 0) assert.panic("a {s} finding at line {d} has no path; findings are added with the path of the file checked", .{ b.rule, b.line + 1 });
    // Findings of one file nearly always share its path's bytes, which needs no comparing.
    const same_path = a.path.ptr == b.path.ptr and a.path.len == b.path.len;
    const by_path = if (same_path) .eq else std.mem.order(u8, a.path, b.path);
    if (by_path != .eq) return by_path;
    if (a.line != b.line) return std.math.order(a.line, b.line);
    if (a.column != b.column) return std.math.order(a.column, b.column);
    const by_rule = std.mem.order(u8, a.rule, b.rule);
    if (by_rule != .eq) return by_rule;
    // Two renames of one name edit the same bytes; the lower number goes first in every file.
    return std.math.order(a.rename, b.rename);
}

pub fn count(findings: []const Finding, files: usize, skipped: usize) Counts {
    var counts: Counts = .{ .files = files, .skipped = skipped };
    var previous: []const u8 = "";
    for (findings) |f| {
        switch ((rules.find(f.rule) orelse unreachable).severity) {
            .@"error" => counts.errors += 1,
            .warning, .information => counts.warnings += 1,
        }
        if (!std.mem.eql(u8, previous, f.path)) counts.flagged += 1;
        previous = f.path;
    }
    if (counts.errors + counts.warnings != findings.len) assert.panic("counted {d} errors and {d} warnings among {d} findings; a severity is missing from count()", .{ counts.errors, counts.warnings, findings.len });
    if (counts.flagged > findings.len) assert.panic("counted {d} flagged files from {d} findings; findings must be sorted by path before counting", .{ counts.flagged, findings.len });
    return counts;
}

/// What one file's findings add up to: `findings[start..end]` are its findings.
const FileTally = struct {
    path: []const u8,
    start: usize,
    end: usize,
    errors: u32 = 0,
    warnings: u32 = 0,
};

pub const TableScratch = struct {
    tallies: memory.Bounded(FileTally),

    pub fn initTableScratch(gpa: std.mem.Allocator, files: u32) std.mem.Allocator.Error!TableScratch {
        if (files == 0) assert.panic("the report table was given room for 0 files; memory.Limits.files must be above 0", .{});
        const scratch: TableScratch = .{ .tallies = try .initBounded(gpa, files, "files with findings") };
        if (scratch.tallies.capacity() != files) assert.panic("the report table asked for room for {d} files and got {d}", .{ files, scratch.tallies.capacity() });
        return scratch;
    }
};

pub const Sink = struct { console: zrich.Console, scratch: *TableScratch, text: *memory.Text };

/// The first findings, errors first, then a table of files, worst first, with a total, as a
/// coverage report has. How to fix each finding is in --agent, --plain and --json.
pub fn render(sink: Sink, findings: []const Finding) !void {
    if (!std.sort.isSorted(Finding, findings, {}, findingOrder)) assert.panic("expected findings sorted by path and position, got {d} findings out of order; call sortFindings() before render()", .{findings.len});
    if (findings.len >= std.math.maxInt(u32)) assert.panic("{d} findings is more than a report can number; lower memory.Limits.findings below 4 billion", .{findings.len});
    try summariseFiles(sink, findings);
    try renderPreview(sink.console, findings);
    try renderTable(sink, findings);
}

fn summariseFiles(sink: Sink, findings: []const Finding) !void {
    const tallies = &sink.scratch.tallies;
    tallies.clear();
    var start: usize = 0;
    for (0..findings.len) |_| {
        if (start == findings.len) break;
        var end = start;
        while (end < findings.len and std.mem.eql(u8, findings[end].path, findings[start].path)) end += 1;
        try tallies.add(summariseFile(findings[start].path, findings[start..end], start));
        start = end;
    }
    if (start != findings.len) assert.panic("tallied files up to finding {d} of {d}; findings must be sorted by path so each file's run is contiguous", .{ start, findings.len });
    if (tallies.len > findings.len) assert.panic("{d} file tallies from {d} findings; each tally needs a finding", .{ tallies.len, findings.len });
}

/// Counts one file's errors and warnings.
fn summariseFile(path: []const u8, findings: []const Finding, start: usize) FileTally {
    if (findings.len == 0) assert.panic("tallying {s} with no findings; only files with findings get a row, so summarise() must skip files with none", .{path});
    var tally: FileTally = .{ .path = path, .start = start, .end = start + findings.len };
    for (findings) |f| {
        switch (rules.all[ruleIndex(f.rule)].severity) {
            .@"error" => tally.errors += 1,
            .warning, .information => tally.warnings += 1,
        }
    }
    if (tally.errors + tally.warnings != findings.len) assert.panic("{s}: counted {d} errors and {d} warnings among {d} findings; every finding is an error or a warning, so check the severity switch in summariseFile()", .{ path, tally.errors, tally.warnings, findings.len });
    if (tally.end <= tally.start) assert.panic("{s}: tally covers findings {d}..{d}; the range must run forwards within the findings, so check how summarise() sets start and end", .{ path, tally.start, tally.end });
    return tally;
}

fn ruleOrder(per_rule: *const [rules.all.len]u32, a: usize, b: usize) bool {
    if (per_rule[a] == 0) assert.panic("sorting rule {s}, which did not fire; only fired rules are ordered", .{rules.all[a].name});
    if (per_rule[b] == 0) assert.panic("sorting rule {s}, which did not fire; only fired rules are ordered", .{rules.all[b].name});
    const sa = @backingInt(rules.all[a].severity);
    const sb = @backingInt(rules.all[b].severity);
    if (sa != sb) return sa < sb;
    if (per_rule[a] != per_rule[b]) return per_rule[a] > per_rule[b];
    return a < b;
}

/// Findings shown before the table, errors first; the table counts the rest.
const preview_findings = 10;
/// Files the table lists, worst first; the others share one row.
const table_files = 20;

const Preview = struct { picked: [preview_findings]usize, len: usize, where: usize, rule: usize };

fn choosePreview(findings: []const Finding) Preview {
    if (findings.len == 0) assert.panic("choosing a preview from no findings; renderPreview returns before calling choosePreview", .{});
    var preview: Preview = .{ .picked = undefined, .len = 0, .where = 0, .rule = 0 };
    for ([_]bool{ true, false }) |errors| {
        for (findings, 0..) |f, i| {
            if (preview.len == preview_findings) break;
            if ((rules.all[ruleIndex(f.rule)].severity == .@"error") != errors) continue;
            preview.picked[preview.len] = i;
            preview.len += 1;
        }
    }
    for (preview.picked[0..preview.len]) |i| {
        const f = findings[i];
        preview.where = @max(preview.where, f.path.len + 1 + locationWidth(f));
        preview.rule = @max(preview.rule, f.rule.len);
    }
    if (preview.where < "a:1:1".len or preview.rule == 0) assert.panic("the preview's columns came out {d} and {d} wide; fix choosePreview() to measure every selected location and rule", .{ preview.where, preview.rule });
    if (preview.len > preview_findings) assert.panic("picked {d} findings to show, past the {d} the preview holds; the loops stop at preview_findings", .{ preview.len, preview_findings });
    return preview;
}

/// Up to `preview_findings` findings, errors first, one line each: where, how bad, which rule, and
/// what is wrong without the explanation every finding of its rule shares.
fn renderPreview(console: zrich.Console, findings: []const Finding) !void {
    if (findings.len == 0) return;
    const preview = choosePreview(findings);
    if (preview.len == 0) assert.panic("choosePreview selected nothing from {d} findings; it must choose at least one", .{findings.len});
    if (preview.len > findings.len) assert.panic("choosePreview selected {d} indices from {d} findings; it cannot select more than exist", .{ preview.len, findings.len });
    const out = console.writer;
    var buffer: [preview_line_bytes]u8 = undefined;
    for (preview.picked[0..preview.len]) |i| {
        const f = findings[i];
        const severity = rules.all[ruleIndex(f.rule)].severity;
        const location = std.fmt.bufPrint(&buffer, "{s}:{d}:{d}", .{ f.path, f.line + 1, f.column + 1 }) catch f.path;
        try out.writeAll(location);
        try out.splatByteAll(' ', preview.where - @min(preview.where, location.len) + column_gap);
        try console.styled(severityLabel(severity), severityStyle(severity));
        try out.splatByteAll(' ', "warning".len - severityLabel(severity).len + column_gap);
        try console.styled(f.rule, quiet);
        try out.splatByteAll(' ', preview.rule - f.rule.len + column_gap);
        const message = brief(f.message);
        const room = console.options.width -| (preview.where + column_gap + "warning".len + column_gap + preview.rule + column_gap);
        if (message.len <= room or room < min_message_room) try out.print("{s}\n", .{message}) else try out.print("{s}" ++ ellipsis ++ "\n", .{message[0 .. room - ellipsis.len]});
    }
    if (findings.len > preview.len) try console.styled(try std.fmt.bufPrint(&buffer, "+{d} more\n", .{findings.len - preview.len}), quiet);
}

/// Every finding on its own line, as compilers print them, with nothing grouped or left out.
pub fn renderList(out: *std.Io.Writer, findings: []const Finding) !void {
    if (!std.sort.isSorted(Finding, findings, {}, findingOrder)) assert.panic("expected findings sorted by path and position, got {d} findings out of order; call sortFindings() before renderList()", .{findings.len});
    for (findings) |f| {
        const severity = rules.all[ruleIndex(f.rule)].severity;
        try out.print("{s}:{d}:{d}: {s} [{s}] {s}\n", .{ f.path, f.line + 1, f.column + 1, severityLabel(severity), f.rule, f.message });
    }
    if (findings.len > 0 and findings[findings.len - 1].path.len == 0) assert.panic("listed a {s} finding with no path; findings are added with the path of the file checked", .{findings[findings.len - 1].rule});
}

/// One row per file with findings, worst first, up to `table_files`, then one row for the rest and
/// a total, each with its errors, its warnings and the rule that fired most there: plain aligned
/// columns, as a coverage report has, fitted to the terminal by shortening paths from the left.
fn renderTable(sink: Sink, findings: []const Finding) !void {
    const scratch = sink.scratch;
    const tallies = scratch.tallies.items();
    if (tallies.len == 0) return;
    if (tallies.len > findings.len) assert.panic("{d} files with findings among {d} findings; each tallied file has at least one", .{ tallies.len, findings.len });
    std.mem.sort(FileTally, tallies, {}, worstFirst);
    const listed = @min(tallies.len, table_files);
    var rows: [table_files + 1]Row = undefined;
    for (tallies[0..listed], 0..) |t, i| rows[i] = .{ .name = t.path, .counts = .{ .errors = t.errors, .warnings = t.warnings }, .most = mostCommon(findings, tallies[i .. i + 1]) };
    var filled = listed;
    var total: Pair = .{};
    for (tallies) |t| total = .{ .errors = total.errors + t.errors, .warnings = total.warnings + t.warnings };
    if (tallies.len > listed) {
        var rest: Pair = .{};
        for (tallies[listed..]) |t| rest = .{ .errors = rest.errors + t.errors, .warnings = rest.warnings + t.warnings };
        const more = tallies.len - listed;
        rows[filled] = .{ .name = try sink.text.format("... {d} more {s}", .{ more, if (more == 1) "file" else "files" }), .counts = rest, .most = mostCommon(findings, tallies[listed..]) };
        filled += 1;
    }
    try writeTable(sink, rows[0..filled], .{ .name = "TOTAL", .counts = total, .most = mostCommon(findings, tallies) });
    if (filled > rows.len) assert.panic("filled {d} table rows in room for {d}; the table lists at most table_files files and the rest", .{ filled, rows.len });
}

const Pair = struct { errors: u32 = 0, warnings: u32 = 0 };
const Row = struct { name: []const u8, counts: Pair, most: []const u8 };

/// The rule that fired most in the files of `tallies`.
fn mostCommon(findings: []const Finding, tallies: []const FileTally) []const u8 {
    if (tallies.len == 0) assert.panic("finding the most common rule of no files; renderTable() passes at least one", .{});
    var per_rule: [rules.all.len]u32 = @splat(0);
    for (tallies) |t| for (findings[t.start..t.end]) |f| {
        per_rule[ruleIndex(f.rule)] += 1;
    };
    var most: usize = 0;
    for (per_rule, 0..) |n, i| if (n > per_rule[most]) {
        most = i;
    };
    if (per_rule[most] == 0) assert.panic("the files of {d} tallies hold no findings; pass only non-empty tallies produced by summariseFiles()", .{tallies.len});
    return rules.all[most].name;
}

/// Writes the file rows and a separated total through zrich, which owns fitting and borders.
fn writeTable(sink: Sink, rows: []const Row, total: Row) !void {
    if (rows.len == 0) assert.panic("writing a report table with no files; renderTable() returns when no file has findings", .{});
    const console = sink.console;
    var cells: [table_files + 1][4]zrich.Cell = undefined;
    var body: [table_files + 1][]const zrich.Cell = undefined;
    for (rows, 0..) |row, i| {
        cells[i] = .{
            .{ .text = row.name },
            .{ .text = try sink.text.format("{d}", .{row.counts.errors}), .style = if (row.counts.errors > 0) severityStyle(.@"error") else quiet },
            .{ .text = try sink.text.format("{d}", .{row.counts.warnings}), .style = if (row.counts.warnings > 0) severityStyle(.warning) else quiet },
            .{ .text = row.most, .style = quiet },
        };
        body[i] = &cells[i];
    }
    var footer_cells: [4]zrich.Cell = .{
        .{ .text = total.name },
        .{ .text = try sink.text.format("{d}", .{total.counts.errors}), .style = if (total.counts.errors > 0) severityStyle(.@"error") else quiet },
        .{ .text = try sink.text.format("{d}", .{total.counts.warnings}), .style = if (total.counts.warnings > 0) severityStyle(.warning) else quiet },
        .{ .text = total.most, .style = quiet },
    };
    const footer = [_][]const zrich.Cell{&footer_cells};
    try console.writer.writeByte('\n');
    try console.table(.{
        .columns = &.{
            .{ .header = "File", .overflow = .ellipsis_start, .expand = true },
            .{ .header = "Errors", .alignment = .right },
            .{ .header = "Warnings", .alignment = .right },
            .{ .header = "Most common", .overflow = .ellipsis_end },
        },
        .rows = body[0..rows.len],
        .footer = &footer,
    });
    if (rows.len > body.len) assert.panic("rendering {d} table rows in room for {d}; renderTable() caps rows at table_files plus the rest", .{ rows.len, body.len });
}

/// How often each rule fired and in how many files, and the fired rules' indexes in rules.all,
/// errors first and then the most frequent.
pub const Fired = struct {
    per_rule: [rules.all.len]u32 = @splat(0),
    files: [rules.all.len]u32 = @splat(0),
    order: [rules.all.len]usize = undefined,
    count: usize = 0,

    /// Counts `findings`, which are sorted by path, so a rule's findings in one file are adjacent
    /// among that rule's.
    pub fn initFired(findings: []const Finding) Fired {
        var fired: Fired = .{};
        var last_path: [rules.all.len][]const u8 = @splat("");
        for (findings) |f| {
            const index = ruleIndex(f.rule);
            fired.per_rule[index] += 1;
            if (std.mem.eql(u8, last_path[index], f.path)) continue;
            fired.files[index] += 1;
            last_path[index] = f.path;
        }
        var total: usize = 0;
        for (fired.per_rule, 0..) |n, i| if (n > 0) {
            total += n;
            fired.order[fired.count] = i;
            fired.count += 1;
        };
        if (total != findings.len) assert.panic("counted {d} findings under their rules but was given {d}; every finding needs a known rule", .{ total, findings.len });
        std.mem.sort(usize, fired.order[0..fired.count], &fired.per_rule, ruleOrder);
        if (findings.len > 0 and fired.count == 0) assert.panic("{d} findings but no rule fired; initFired() must count every finding under its rule", .{findings.len});
        return fired;
    }
};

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
    const fired = Fired.initFired(findings);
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
            .table => try out.print(statistics_row, .{ rule.name, severityLabel(rule.severity), try std.fmt.bufPrint(&buffers[0], "{d}", .{total}), try std.fmt.bufPrint(&buffers[1], "{d}", .{files}) }),
            .plain => try out.print("rule=\"{s}\"\tseverity=\"{s}\"\tfindings={d}\tfiles={d}\n", .{ rule.name, @tagName(rule.severity), total, files }),
            .json => try out.print("{s}{{\"rule\":\"{s}\",\"severity\":\"{s}\",\"findings\":{d},\"files\":{d}}}", .{ if (i == 0) "" else ",", rule.name, @tagName(rule.severity), total, files }),
        }
    }
    if (listed != findings.len) assert.panic("listed {d} findings under their rules but was given {d}; every finding is counted under one rule", .{ listed, findings.len });
    if (format == .json) try out.writeAll("]\n");
    if (format == .table) try out.print(statistics_row, .{ "Total", "", try std.fmt.bufPrint(&buffers[0], "{d}", .{findings.len}), "" });
}

fn worstFirst(_: void, a: FileTally, b: FileTally) bool {
    if (a.path.len == 0) assert.panic("a file tally with {d} errors has no path; summarise() must set each tally's path from its findings", .{a.errors});
    if (b.path.len == 0) assert.panic("a file tally with {d} errors has no path; summarise() must set each tally's path from its findings", .{b.errors});
    if (a.errors != b.errors) return a.errors > b.errors;
    if (a.warnings != b.warnings) return a.warnings > b.warnings;
    return std.mem.order(u8, a.path, b.path) == .lt;
}

fn ruleIndex(name: []const u8) usize {
    if (name.len == 0) assert.panic("looked up the report column of a finding with no rule name; report() must always pass a rule name", .{});
    for (rules.all, 0..) |r, i| if (std.mem.eql(u8, r.name, name)) {
        if (rules.find(name).?.severity != r.severity) assert.panic("rule {s} has two severities: {t} by name, {t} in rules.all; take the severity from rules.find(), not from the finding", .{ name, rules.find(name).?.severity, r.severity });
        return i;
    };
    unreachable;
}

fn locationWidth(f: Finding) usize {
    const width = digits(f.line + 1) + 1 + digits(f.column + 1);
    if (width < min_location_width) assert.panic("'{d}:{d}' is {d} characters wide; a location is at least '1:1', so pass line and column counted from 1", .{ f.line + 1, f.column + 1, width });
    if (width > max_location_width) assert.panic("'{d}:{d}' is {d} characters wide; the report pads locations to at most 21, so widen the padding in renderFile() for larger files", .{ f.line + 1, f.column + 1, width });
    return width;
}

pub fn severityLabel(severity: rules.Severity) []const u8 {
    const text = switch (severity) {
        .@"error" => "error",
        .warning => "warning",
        .information => "info",
    };
    if (text.len == 0) assert.panic("severity {t} has an empty label; give it a label in severityLabel()'s switch", .{severity});
    if (text.len > "warning".len) assert.panic("severity label '{s}' is longer than 'warning', which the report pads to, so shorten it or widen the padding in renderFile()", .{text});
    return text;
}

fn severityStyle(severity: rules.Severity) zrich.Style {
    const colour: zrich.NamedColor = switch (severity) {
        .@"error" => .red,
        .warning => .yellow,
        .information => .blue,
    };
    if (@backingInt(colour) >= 8) assert.panic("severity {t} uses colour {t}, outside the 8 basic terminal colours; pick one of zrich's named basic colours in severityStyle()", .{ severity, colour });
    if (colour == .green) assert.panic("severity {t} is green, which the report keeps for 'no issues found'; pick another colour for it in severityStyle()", .{severity});
    return .{ .fg = .{ .named = colour }, .bold = severity == .@"error" };
}

/// ", skipped 3 files" for the files zanity.toml's `exclude` left out, or nothing when it left none.
fn skippedNote(buffer: []u8, skipped: usize) ![]const u8 {
    if (buffer.len < 40) assert.panic("{d} bytes cannot hold the skipped note for {d} files; pass at least 40", .{ buffer.len, skipped });
    if (skipped == 0) return "";
    const note = try std.fmt.bufPrint(buffer, ", skipped {d} {s}", .{ skipped, if (skipped == 1) "file" else "files" });
    if (note.len == 0) assert.panic("the note for {d} skipped files came out empty; bufPrint writes the whole format", .{skipped});
    return note;
}

fn digits(value: usize) usize {
    if (value == 0) assert.panic("counting the digits of 0; line and column numbers start at 1, so pass them counted from 1", .{});
    const result = std.math.log10_int(value) + 1;
    if (result > 20) assert.panic("{d} has {d} digits, more than a usize can; the loop in digits() must stop at 0, so check its division", .{ value, result });
    return result;
}

/// The run's totals in one line, and how many findings zanity can fix itself.
pub fn renderTotals(out: *std.Io.Writer, findings: []const Finding, counts: Counts) !void {
    if (counts.errors + counts.warnings != findings.len) assert.panic("totalling {d} findings for {d} errors and {d} warnings; count() the findings being rendered", .{ findings.len, counts.errors, counts.warnings });
    const files = if (counts.files == 1) "file" else "files";
    var skipped_buffer: [64]u8 = undefined;
    const skipped = try skippedNote(&skipped_buffer, counts.skipped);
    if (findings.len == 0) return out.print("zanity: checked {d} {s}{s}, no issues found.\n", .{ counts.files, files, skipped });
    var fixable: usize = 0;
    for (findings) |f| fixable += @intFromBool(f.fixable());
    try out.print("zanity: {d} {s}, {d} {s} in {d}/{d} {s}", .{ counts.errors, if (counts.errors == 1) "error" else "errors", counts.warnings, if (counts.warnings == 1) "warning" else "warnings", counts.flagged, counts.files, files });
    try out.writeAll(skipped);
    if (fixable > 0) try out.print("; {d} [--fix]", .{fixable});
    try out.writeAll(".\n");
    if (fixable > findings.len) assert.panic("{d} fixable findings out of {d}; each finding has at most one edit", .{ fixable, findings.len });
}

/// A finding's message or fix without its explanation, which is the same for every finding of its rule:
/// "'x' is written 3 times in 'f'" from "..., so a change to it has to be made in every copy."
pub fn brief(message: []const u8) []const u8 {
    if (message.len == 0) assert.panic("shortening an empty message; every finding says what is wrong", .{});
    const end = std.mem.indexOf(u8, message, ", so ") orelse message.len;
    const kept = std.mem.trimEnd(u8, message[0..end], ".");
    if (kept.len > message.len) assert.panic("'{s}' came out longer than '{s}'; check brief()'s delimiter and trim bounds", .{ kept, message });
    return kept;
}

/// A rule that fired: its index in rules.all, its findings, and the files they are in.
pub const RuleTally = struct { index: usize, total: u32, files: u32 };

pub fn summarise(console: zrich.Console, counts: Counts) !void {
    if (counts.flagged > counts.files) assert.panic("{d} files flagged out of {d} checked; summarise() must count a file at most once", .{ counts.flagged, counts.files });
    const files = if (counts.files == 1) "file" else "files";
    var buffer: [256]u8 = undefined;
    var skipped_buffer: [64]u8 = undefined;
    const skipped = try skippedNote(&skipped_buffer, counts.skipped);
    if (counts.errors + counts.warnings == 0) {
        const line = try std.fmt.bufPrint(&buffer, "zanity: checked {d} {s}{s}, no issues found", .{ counts.files, files, skipped });
        try console.styled(line, .{ .fg = .{ .named = .green } });
        try console.writer.writeByte('\n');
        return;
    }
    if (counts.flagged == 0) assert.panic("{d} errors and {d} warnings but no file flagged; count() must flag the file of every finding", .{ counts.errors, counts.warnings });
    const line = try std.fmt.bufPrint(&buffer, "zanity: {d} {s} and {d} {s} in {d} of {d} {s}{s}", .{
        counts.errors,
        if (counts.errors == 1) "error" else "errors",
        counts.warnings,
        if (counts.warnings == 1) "warning" else "warnings",
        counts.flagged,
        counts.files,
        files,
        skipped,
    });
    const colour: zrich.NamedColor = if (counts.errors > 0) .red else .yellow;
    try console.styled(line, .{ .fg = .{ .named = colour } });
    try console.writer.writeByte('\n');
}
