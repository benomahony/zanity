const std = @import("std");
const sqlite = @import("sqlite");

extern "c" fn tmpnam(buffer: [*]u8) ?[*:0]u8;
extern "c" fn mkstemp(template: [*:0]u8) c_int;
extern "c" fn close(fd: c_int) c_int;

test "reads the test order directly from SQLite" {
    var database: ?*sqlite.sqlite3 = null;
    try std.testing.expectEqual(sqlite.SQLITE_OK, sqlite.sqlite3_open("orders.db", &database));
    defer _ = sqlite.sqlite3_close(database);
    var statement: ?*sqlite.sqlite3_stmt = null;
    try std.testing.expectEqual(sqlite.SQLITE_OK, sqlite.sqlite3_prepare_v2(database, "SELECT id FROM orders", -1, &statement, null));
    defer _ = sqlite.sqlite3_finalize(statement);
    try std.testing.expectEqual(sqlite.SQLITE_ROW, sqlite.sqlite3_step(statement));
}

test "opens an isolated in-memory database" {
    var database: ?*sqlite.sqlite3 = null;
    try std.testing.expectEqual(sqlite.SQLITE_OK, sqlite.sqlite3_open(":memory:", &database));
    defer _ = sqlite.sqlite3_close(database);
}

test "creates a temporary file outside the testing directory" {
    var template = "/tmp/zanity-golden-XXXXXX".*;
    const fd = mkstemp(&template);
    if (fd >= 0) _ = close(fd);
    try std.testing.expect(fd >= 0);
}

test "lets the test framework clean up its directory" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try std.testing.expect(directory.sub_path.len > 0);
}

fn chooseTemporaryName(buffer: []u8) ?[*:0]u8 {
    return tmpnam(buffer.ptr);
}

const MockLedger = struct {
    calls: usize = 0,

    fn init() MockLedger {
        return .{};
    }

    fn record(self: *MockLedger, _: usize) void {
        self.calls += 1;
    }

    fn expectCalls(self: MockLedger, count: usize) !void {
        try std.testing.expectEqual(count, self.calls);
    }
};

fn settle(ledger: *MockLedger) void {
    ledger.record(42);
}

test "verifies the call rather than the settled amount" {
    var ledger = MockLedger.init();
    settle(&ledger);
    try ledger.expectCalls(1);
}

fn release(buffer: *std.ArrayList(u8), allocator: std.mem.Allocator) void {
    buffer.deinit(allocator);
}

test "prepares a write rather than checking stored rows" {
    var database: ?*sqlite.sqlite3 = null;
    try std.testing.expectEqual(sqlite.SQLITE_OK, sqlite.sqlite3_open(":memory:", &database));
    defer _ = sqlite.sqlite3_close(database);
    var statement: ?*sqlite.sqlite3_stmt = null;
    try std.testing.expectEqual(sqlite.SQLITE_OK, sqlite.sqlite3_prepare_v2(database, "CREATE TABLE orders(id INTEGER)", -1, &statement, null));
    defer _ = sqlite.sqlite3_finalize(statement);
}
