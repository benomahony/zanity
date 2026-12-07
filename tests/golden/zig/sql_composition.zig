const std = @import("std");

// The same raw SQLite entry point used by the production adapter. Nothing executes here.
const sqlite = struct {
    extern fn sqlite3_exec(db: *anyopaque, sql: [*:0]const u8, callback: ?*anyopaque, userdata: ?*anyopaque, errmsg: ?*anyopaque) c_int;
};

pub fn inlineSql(db: *anyopaque, allocator: std.mem.Allocator, name: []const u8) !c_int {
    return sqlite.sqlite3_exec(db, try std.fmt.allocPrintSentinel(allocator, "SELECT * FROM users WHERE name = '{s}'", .{name}, 0), null, null, null);
}

pub fn boundSql(db: *anyopaque, allocator: std.mem.Allocator, name: []const u8) !c_int {
    const query = try std.fmt.allocPrintSentinel(allocator, "SELECT * FROM users WHERE name = '{s}'", .{name}, 0);
    return sqlite.sqlite3_exec(db, query, null, null, null);
}

pub fn literalSql(db: *anyopaque) c_int {
    return sqlite.sqlite3_exec(db, "SELECT name FROM users WHERE id = ?1", null, null, null);
}

pub fn formattedLiteral(db: *anyopaque, allocator: std.mem.Allocator) !c_int {
    return sqlite.sqlite3_exec(db, try std.fmt.allocPrintSentinel(allocator, "SELECT 1", .{}, 0), null, null, null);
}

pub fn similarFormatter(allocator: std.mem.Allocator, name: []const u8) ![]const u8 {
    return std.fmt.allocPrint(allocator, "User: {s}", .{name});
}
