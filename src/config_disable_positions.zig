//! Source positions for strings inside the TOML parser's active disable lists.
const assert = @import("assert.zig");

/// The source range of one disabled rule name, starting after its opening quote.
pub const DisabledRule = struct { at: u32, length: u32 };

pub const DisablePositions = struct {
    positions: []DisabledRule,
    count: usize = 0,
    full: bool = false,

    /// Capture the decoded names' offsets while they still point into the config text.
    pub fn noteItems(self: *DisablePositions, bytes: []const u8, cursor: usize, names: []const []const u8) void {
        if (cursor > bytes.len) assert.panic("TOML reader stopped at byte {d} past the {d}-byte input; pass the cursor directly from readStrings()", .{ cursor, bytes.len });
        const origin = @intFromPtr(bytes.ptr);
        for (names) |name| {
            if (self.count == self.positions.len) {
                self.full = true;
                return;
            }
            if (@intFromPtr(name.ptr) < origin) assert.panic("disabled rule '{s}' starts before the config bytes; readStrings() must return slices into the original config", .{name});
            const at = @intFromPtr(name.ptr) - origin;
            if (at > cursor or name.len > cursor - at) assert.panic("disabled rule '{s}' lies past the parser's position; noteItems() must use the last readStrings() result", .{name});
            self.positions[self.count] = .{ .at = @intCast(at), .length = @intCast(name.len) };
            self.count += 1;
        }
    }
};
