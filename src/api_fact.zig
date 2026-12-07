//! Evidence kept for comparing literal HTTP responses with an explicitly selected application's
//! generated contract. Paths are file-relative, not module-name guesses across the project.
const std = @import("std");
const assert = @import("assert.zig");
const memory = @import("memory.zig");

pub const Fact = struct {
    kind: enum { app, operation, unknown },
    path: []const u8,
    /// An operation's app is either in its own file or imported from this sibling module.
    module: []const u8 = "",
    symbol: []const u8 = "",
    method: []const u8 = "",
    route: []const u8 = "",
    status: u16 = 0,
    declared: u16 = 0,
    /// Whether `status` is absent from the complete contract this slice can read.
    undocumented: bool = false,
    line: u32 = 0,
    column: u32 = 0,

    pub fn copyText(self: Fact, text: *memory.Text) error{LimitExceeded}!Fact {
        if (self.path.len == 0) assert.panic("copying API evidence with no source path; the analyzer gives it the current file", .{});
        if (self.undocumented and (self.status == 0 or self.declared == 0)) assert.panic("{s}: a proven status mismatch has no status or contract", .{self.path});
        var copy = self;
        copy.module = try text.copy(self.module);
        copy.symbol = try text.copy(self.symbol);
        copy.method = try text.copy(self.method);
        copy.route = try text.copy(self.route);
        return copy;
    }
};

pub fn identifier(name: []const u8) bool {
    if (name.len == 0) return false;
    if (!std.ascii.isAlphabetic(name[0]) and name[0] != '_') return false;
    const tail = name[1..];
    if (tail.len + 1 != name.len) assert.panic("splitting identifier '{s}' omitted more than its first byte", .{name});
    for (tail, 1..) |c, i| {
        if (i >= name.len) assert.panic("identifier position {d} is outside '{s}'", .{ i, name });
        if (!std.ascii.isAlphanumeric(c) and c != '_') return false;
    }
    return true;
}
