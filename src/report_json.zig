//! `zanity check --json`: one object per run, holding every finding and the run's totals, written
//! on one line so a reader of `--watch` parses each run as it ends.
const std = @import("std");
const assert = @import("assert.zig");
const Counts = @import("report_totals.zig").Counts;
const PublishedFinding = @import("rows.zig").PublishedFinding;

/// A run's totals as --json writes them: findings by severity, the files checked, flagged and
/// skipped, and how long the run took.
pub const Totals = struct {
    errors: usize,
    warnings: usize,
    files: usize,
    flagged: usize,
    skipped: usize,
    /// Null only for totals no run timed.
    elapsed_ms: ?u64,
};

pub fn jsonTotals(counts: Counts) Totals {
    if (counts.flagged > counts.files) assert.panic("{d} files flagged out of {d} checked; count() flags each file at most once", .{ counts.flagged, counts.files });
    const elapsed_ms: ?u64 = if (counts.elapsed) |took| (std.math.cast(u64, took.nanoseconds) orelse assert.panic("the check took a negative time or over 584 years; time it on the monotonic .awake clock", .{})) / std.time.ns_per_ms else null;
    const totals: Totals = .{ .errors = counts.errors, .warnings = counts.warnings, .files = counts.files, .flagged = counts.flagged, .skipped = counts.skipped, .elapsed_ms = elapsed_ms };
    if ((totals.errors + totals.warnings == 0) != (totals.flagged == 0)) assert.panic("{d} errors and {d} warnings in {d} flagged files; a file is flagged exactly when it has a finding", .{ totals.errors, totals.warnings, totals.flagged });
    return totals;
}

/// Writes the run as one line: `{"findings":[...],"totals":{...}}`.
pub fn renderJson(out: *std.Io.Writer, rows: []const PublishedFinding, counts: Counts) !void {
    if (rows.len != counts.errors + counts.warnings) assert.panic("writing {d} findings for {d} errors and {d} warnings; --json lists every finding the totals count", .{ rows.len, counts.errors, counts.warnings });
    const totals = jsonTotals(counts);
    try std.json.Stringify.value(.{ .findings = rows, .totals = totals }, .{}, out);
    try out.writeByte('\n');
    if (totals.errors + totals.warnings != rows.len) assert.panic("totals count {d} findings but {d} were written; jsonTotals() must keep the counts", .{ totals.errors + totals.warnings, rows.len });
}

test "a run is one line: its findings, then totals that count them and say how long it took" {
    const rows = [_]PublishedFinding{.{ .path = "a.py", .line = 2, .column = 3, .severity = "warning", .rule = "example", .message = "found", .fix = "fix it", .id = "abc" }};
    var buffer: [1024]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);
    try renderJson(&out, &rows, .{ .files = 4, .warnings = 1, .flagged = 1, .skipped = 2, .elapsed = .fromMilliseconds(1234) });
    try std.testing.expectEqualStrings("{\"findings\":[{\"path\":\"a.py\",\"line\":2,\"column\":3,\"severity\":\"warning\",\"rule\":\"example\",\"message\":\"found\",\"fix\":\"fix it\",\"matching_total\":null,\"next_offset\":null,\"edit_start\":null,\"edit_end\":null,\"edit_text\":null,\"id\":\"abc\",\"classification\":\"unclassified\"}],\"totals\":{\"errors\":0,\"warnings\":1,\"files\":4,\"flagged\":1,\"skipped\":2,\"elapsed_ms\":1234}}\n", out.buffered());
}

test "a clean run still writes its totals, with no findings" {
    var buffer: [256]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);
    try renderJson(&out, &.{}, .{ .files = 3 });
    try std.testing.expectEqualStrings("{\"findings\":[],\"totals\":{\"errors\":0,\"warnings\":0,\"files\":3,\"flagged\":0,\"skipped\":0,\"elapsed_ms\":null}}\n", out.buffered());
}
