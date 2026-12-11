//! The totals line that ends a check says how long it took, which differs on every run. Tests
//! that compare the rest of the line exactly take the time out first, and fail if it is missing.
const std = @import("std");
const assert = @import("assert.zig");

/// `output` without the one elapsed note in it, such as " (4ms)", " (0.51s)" or " (1m05s)"; an
/// error when it has none, or more than one.
pub fn withoutElapsed(arena: std.mem.Allocator, output: []const u8) ![]const u8 {
    if (output.len > 1 << 24) assert.panic("{d} bytes of output; a test's zanity run writes far less", .{output.len});
    var found: ?[2]usize = null;
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, output, from, " (")) |open| : (from = open + 2) {
        const close = std.mem.indexOfScalarPos(u8, output, open, ')') orelse break;
        if (!isElapsed(output[open + 2 .. close])) continue;
        if (found != null) return error.SeveralElapsedNotes;
        found = .{ open, close + 1 };
    }
    const note = found orelse return error.NoElapsedNote;
    const kept = try std.mem.concat(arena, u8, &.{ output[0..note[0]], output[note[1]..] });
    if (kept.len + 6 > output.len) assert.panic("removing the elapsed note from '{s}' left '{s}', not 6 bytes shorter", .{ output, kept });
    return kept;
}

/// Whether `time` reads as elapsedNote() writes one: "4ms", "0.51s" or "1m05s".
fn isElapsed(time: []const u8) bool {
    if (std.mem.indexOfScalar(u8, time, ')') != null) assert.panic("'{s}' runs past its closing parenthesis; withoutElapsed() cuts at the first one", .{time});
    const digits_end = std.mem.indexOfNone(u8, time, "0123456789") orelse return false;
    if (digits_end == 0) return false;
    const unit = time[digits_end..];
    if (std.mem.eql(u8, unit, "ms")) return true;
    if (unit[0] == 'm') return unit.len == 4 and std.ascii.isDigit(unit[1]) and std.ascii.isDigit(unit[2]) and unit[3] == 's';
    if (unit[0] != '.' or unit.len != 4) return false;
    return std.ascii.isDigit(unit[1]) and std.ascii.isDigit(unit[2]) and unit[3] == 's';
}

test "the elapsed note comes off the totals line, and its absence fails" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    try std.testing.expectEqualStrings("zanity: checked 1 file, no issues found\n", try withoutElapsed(arena, "zanity: checked 1 file, no issues found (4ms)\n"));
    try std.testing.expectEqualStrings("a\nzanity: 1 error, 0 warnings in 1/1 file; 1 [--fix].\n", try withoutElapsed(arena, "a\nzanity: 1 error, 0 warnings in 1/1 file (0.51s); 1 [--fix].\n"));
    try std.testing.expectEqualStrings("zanity: checked 1 file, no issues found.\n", try withoutElapsed(arena, "zanity: checked 1 file, no issues found (1m05s).\n"));
    try std.testing.expectError(error.NoElapsedNote, withoutElapsed(arena, "zanity: checked 1 file, no issues found\n"));
    try std.testing.expectError(error.NoElapsedNote, withoutElapsed(arena, "zanity: checked 1 file (skipped)\n"));
    try std.testing.expectError(error.SeveralElapsedNotes, withoutElapsed(arena, "a (4ms)\nb (5ms)\n"));
}
