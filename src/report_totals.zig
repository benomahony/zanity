//! A check's totals: how many errors and warnings it found in how many files, and the one line
//! that ends every run, for a person and for an agent.
const std = @import("std");
const assert = @import("assert.zig");
const zrich = @import("zclig").zrich;
const rules = @import("rules.zig");
const Finding = @import("facts.zig").Finding;

pub const Counts = struct {
    files: usize,
    errors: usize = 0,
    /// Warnings and information findings together: both fail a check at `--fail-on warning`.
    warnings: usize = 0,
    flagged: usize = 0,
    /// Checkable files that zanity.toml's `exclude` left out.
    skipped: usize = 0,
    /// How long the check took, shown after the totals; null for totals no run timed.
    elapsed: ?std.Io.Duration = null,
};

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

/// ", skipped 3 files" for the files zanity.toml's `exclude` left out, or nothing when it left none.
fn skippedNote(buffer: []u8, skipped: usize) ![]const u8 {
    if (buffer.len < 40) assert.panic("{d} bytes cannot hold the skipped note for {d} files; pass at least 40", .{ buffer.len, skipped });
    if (skipped == 0) return "";
    const note = try std.fmt.bufPrint(buffer, ", skipped {d} {s}", .{ skipped, if (skipped == 1) "file" else "files" });
    if (note.len == 0) assert.panic("the note for {d} skipped files came out empty; bufPrint writes the whole format", .{skipped});
    return note;
}

/// The time a check took, as " (42ms)", " (0.51s)" or past a minute " (1m05s)", for the end of
/// the totals line; empty when the run was not timed.
fn elapsedNote(buffer: []u8, elapsed: ?std.Io.Duration) ![]const u8 {
    if (buffer.len < 32) assert.panic("{d} bytes cannot hold the elapsed note; pass at least 32", .{buffer.len});
    const took = elapsed orelse return "";
    const nanoseconds = std.math.cast(u64, took.nanoseconds) orelse assert.panic("the check took {d}ms, outside 0 to 584 years; time it on the monotonic .awake clock", .{@as(i64, @intCast(@divTrunc(took.nanoseconds, std.time.ns_per_ms)))});
    const seconds = nanoseconds / std.time.ns_per_s;
    const note = if (nanoseconds < std.time.ns_per_s)
        try std.fmt.bufPrint(buffer, " ({d}ms)", .{nanoseconds / std.time.ns_per_ms})
    else if (seconds < 60)
        try std.fmt.bufPrint(buffer, " ({d:.2}s)", .{@as(f64, @floatFromInt(nanoseconds)) / std.time.ns_per_s})
    else
        try std.fmt.bufPrint(buffer, " ({d}m{d:0>2}s)", .{ seconds / 60, seconds % 60 });
    if (note[1] != '(' or note[note.len - 1] != ')') assert.panic("the elapsed note '{s}' is not one parenthesised time; check the formats in elapsedNote()", .{note});
    return note;
}

/// The run's totals in one line, and how many findings zanity can fix itself.
pub fn renderTotals(out: *std.Io.Writer, findings: []const Finding, counts: Counts) !void {
    if (counts.errors + counts.warnings != findings.len) assert.panic("totalling {d} findings for {d} errors and {d} warnings; count() the findings being rendered", .{ findings.len, counts.errors, counts.warnings });
    const files = if (counts.files == 1) "file" else "files";
    var skipped_buffer: [64]u8 = undefined;
    const skipped = try skippedNote(&skipped_buffer, counts.skipped);
    var elapsed_buffer: [32]u8 = undefined;
    const elapsed = try elapsedNote(&elapsed_buffer, counts.elapsed);
    if (findings.len == 0) return out.print("zanity: checked {d} {s}{s}, no issues found{s}.\n", .{ counts.files, files, skipped, elapsed });
    var fixable: usize = 0;
    for (findings) |f| fixable += @intFromBool(f.fixable());
    try out.print("zanity: {d} {s}, {d} {s} in {d}/{d} {s}", .{ counts.errors, if (counts.errors == 1) "error" else "errors", counts.warnings, if (counts.warnings == 1) "warning" else "warnings", counts.flagged, counts.files, files });
    try out.writeAll(skipped);
    try out.writeAll(elapsed);
    if (fixable > 0) try out.print("; {d} [--fix]", .{fixable});
    try out.writeAll(".\n");
    if (fixable > findings.len) assert.panic("{d} fixable findings out of {d}; each finding has at most one edit", .{ fixable, findings.len });
}

pub fn summarise(console: zrich.Console, counts: Counts) !void {
    if (counts.flagged > counts.files) assert.panic("{d} files flagged out of {d} checked; summarise() must count a file at most once", .{ counts.flagged, counts.files });
    const files = if (counts.files == 1) "file" else "files";
    var buffer: [256]u8 = undefined;
    var skipped_buffer: [64]u8 = undefined;
    const skipped = try skippedNote(&skipped_buffer, counts.skipped);
    var elapsed_buffer: [32]u8 = undefined;
    const elapsed = try elapsedNote(&elapsed_buffer, counts.elapsed);
    if (counts.errors + counts.warnings == 0) {
        const line = try std.fmt.bufPrint(&buffer, "zanity: checked {d} {s}{s}, no issues found{s}", .{ counts.files, files, skipped, elapsed });
        try console.styled(line, .{ .fg = .{ .named = .green } });
        try console.writer.writeByte('\n');
        return;
    }
    if (counts.flagged == 0) assert.panic("{d} errors and {d} warnings but no file flagged; count() must flag the file of every finding", .{ counts.errors, counts.warnings });
    const line = try std.fmt.bufPrint(&buffer, "zanity: {d} {s} and {d} {s} in {d} of {d} {s}{s}{s}", .{
        counts.errors,
        if (counts.errors == 1) "error" else "errors",
        counts.warnings,
        if (counts.warnings == 1) "warning" else "warnings",
        counts.flagged,
        counts.files,
        files,
        skipped,
        elapsed,
    });
    const colour: zrich.NamedColor = if (counts.errors > 0) .red else .yellow;
    try console.styled(line, .{ .fg = .{ .named = colour } });
    try console.writer.writeByte('\n');
}
