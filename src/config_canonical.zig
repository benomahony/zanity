//! Read and validate the explicitly configured canonical API policy.
const std = @import("std");
const assert = @import("assert.zig");
const config = @import("config.zig");
const toml = @import("toml_values.zig");
const Error = config.Error;

pub fn readHeader(cursor: *toml.Cursor) Error!void {
    const start = cursor.at;
    if (start >= cursor.bytes.len) return cursor.fail("write [canonical.http] for an HTTP routing policy.", .{});
    if (cursor.peek() != '.') return cursor.fail("write [canonical.http] for an HTTP routing policy.", .{});
    cursor.at += 1;
    const kind = toml.readKey(cursor) orelse "";
    if (!std.mem.eql(u8, kind, "http") or cursor.peek() != ']')
        return cursor.fail("expected [canonical.http].", .{});
    cursor.at += 1;
    if (cursor.at <= start) assert.panic("reading a canonical table at byte {d} consumed nothing", .{start});
    if (cursor.at > cursor.bytes.len) assert.panic("canonical table ends at byte {d} of {d}", .{ cursor.at, cursor.bytes.len });
}

pub fn readSetting(cursor: *toml.Cursor, policy: *config.CanonicalHttp, key: []const u8) Error!void {
    if (key.len == 0) assert.panic("reading canonical setting with no key at byte {d}", .{cursor.at});
    if (cursor.at > cursor.bytes.len) assert.panic("reading '{s}' beyond byte {d} of the config", .{ key, cursor.bytes.len });
    const field = std.meta.stringToEnum(enum { use, forbid, include, wrapper }, key) orelse
        return cursor.fail("[canonical.http] takes use, forbid, include and wrapper, not '{s}'.", .{key});
    if (field != .forbid) {
        const target = switch (field) {
            .use => &policy.use,
            .include => &policy.include,
            .wrapper => &policy.wrapper,
            .forbid => unreachable,
        };
        target.* = try toml.readString(cursor, key);
    } else {
        const symbols = try toml.readStrings(cursor, key);
        for (symbols) |symbol| if (symbol.len == 0)
            return cursor.fail("forbid entries must name a package or symbol.", .{});
        @memcpy(policy.forbid[0..symbols.len], symbols);
        policy.forbid_len = symbols.len;
    }
}

pub fn validate(cursor: *toml.Cursor, policy: *const config.CanonicalHttp) Error!void {
    if (cursor.at != cursor.bytes.len) assert.panic("validating canonical settings at byte {d} of {d}, before parsing has finished", .{ cursor.at, cursor.bytes.len });
    if (policy.forbid_len > policy.forbid.len) assert.panic("{d} forbidden APIs exceed space for {d}", .{ policy.forbid_len, policy.forbid.len });
    if (policy.forbid_len != 0 and (policy.use.len == 0 or policy.include.len == 0 or policy.wrapper.len == 0))
        return cursor.fail("[canonical.http] requires use, include and wrapper when forbid is set.", .{});
}
