//! The parts of SQLite's C API the store uses: handles, status codes, statement helpers, the
//! fixed heap SQLite is given once per process, and why the calling thread's last call failed.
const std = @import("std");
const assert = @import("assert.zig");
const store_failure = @import("store_failure.zig");
const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const sqlite3 = opaque {};
pub const sqlite3_stmt = opaque {};

pub extern fn sqlite3_config(op: c_int, ...) c_int;
pub extern fn sqlite3_initialize() c_int;
pub extern fn sqlite3_close_v2(db: *sqlite3) c_int;
pub extern fn sqlite3_finalize(stmt: *sqlite3_stmt) c_int;
pub extern fn sqlite3_open_v2(filename: [*:0]const u8, db: *?*sqlite3, flags: c_int, vfs: ?[*:0]const u8) c_int;
pub extern fn sqlite3_busy_timeout(db: *sqlite3, ms: c_int) c_int;
pub extern fn sqlite3_exec(db: *sqlite3, sql: [*:0]const u8, callback: ?*const anyopaque, arg: ?*anyopaque, errmsg: ?*?[*:0]u8) c_int;
pub extern fn sqlite3_errmsg(db: *sqlite3) [*:0]const u8;
pub extern fn sqlite3_errcode(db: *sqlite3) c_int;
pub extern fn sqlite3_db_handle(stmt: *sqlite3_stmt) *sqlite3;
pub extern fn sqlite3_prepare_v2(db: *sqlite3, sql: [*]const u8, n: c_int, stmt: *?*sqlite3_stmt, tail: ?*?[*]const u8) c_int;
pub extern fn sqlite3_reset(stmt: *sqlite3_stmt) c_int;
pub extern fn sqlite3_step(stmt: *sqlite3_stmt) c_int;
pub extern fn sqlite3_bind_text(stmt: *sqlite3_stmt, i: c_int, text: [*]const u8, n: c_int, destructor: isize) c_int;
pub extern fn sqlite3_bind_int64(stmt: *sqlite3_stmt, i: c_int, value: i64) c_int;
pub extern fn sqlite3_bind_blob(stmt: *sqlite3_stmt, i: c_int, blob: [*]const u8, n: c_int, destructor: isize) c_int;
pub extern fn sqlite3_column_blob(stmt: *sqlite3_stmt, i: c_int) ?[*]const u8;
pub extern fn sqlite3_bind_double(stmt: *sqlite3_stmt, i: c_int, value: f64) c_int;
pub extern fn sqlite3_column_double(stmt: *sqlite3_stmt, i: c_int) f64;
pub extern fn sqlite3_column_text(stmt: *sqlite3_stmt, i: c_int) ?[*]const u8;
pub extern fn sqlite3_column_bytes(stmt: *sqlite3_stmt, i: c_int) c_int;
pub extern fn sqlite3_column_int64(stmt: *sqlite3_stmt, i: c_int) i64;
pub extern fn sqlite3_changes(db: *sqlite3) c_int;
pub extern fn sqlite3_column_type(stmt: *sqlite3_stmt, i: c_int) c_int;
pub extern fn sqlite3_column_count(stmt: *sqlite3_stmt) c_int;
pub extern fn sqlite3_txn_state(db: *sqlite3, schema: ?[*:0]const u8) c_int;

pub const ok = 0;
pub const row = 100;
pub const done = 101;
pub const open_readwrite = 0x2;
pub const open_create = 0x4;
pub const config_heap = 8;
pub const transient: isize = -1;
pub const column_null = 5;
/// sqlite3_txn_state()'s answer for a connection holding a write transaction.
pub const txn_write = 2;

/// Process-lifetime ownership of SQLite's accepted heap and the lock guarding its initialization.
const ProcessHeap = struct { configured: bool = false, mutex: Io.Mutex = .init };
var process_heap: ProcessHeap = .{};
pub const minimum_heap_bytes = 1 << 20;
pub const sqlite_heap_alignment = 64;

/// Serializes SQLite's global heap setup. SQLite owns an accepted heap until process exit.
pub fn initializeSqliteHeap(gpa: Allocator, io: Io, heap_bytes: usize) !void {
    const owner = &process_heap;
    if (heap_bytes < minimum_heap_bytes) assert.panic("SQLite was given a {d}-byte heap; it needs at least {d} bytes", .{ heap_bytes, minimum_heap_bytes });
    if (heap_bytes > std.math.maxInt(c_int)) {
        store_failure.describeStoreFailure("SQLite heap size {d} exceeds its {d}-byte limit; reduce memory.Limits.store_bytes", .{ heap_bytes, std.math.maxInt(c_int) });
        return error.StoreUnavailable;
    }
    owner.mutex.lockUncancelable(io);
    defer owner.mutex.unlock(io);
    if (!owner.configured) {
        // SQLite initializes the storage it uses. Do not touch the rest of the fixed heap.
        const alignment = std.mem.Alignment.fromByteUnits(sqlite_heap_alignment);
        const raw = gpa.rawAlloc(heap_bytes, alignment, @returnAddress()) orelse {
            store_failure.describeStoreFailure("Could not allocate SQLite's {d}-byte heap; free memory or reduce memory.Limits.store_bytes", .{heap_bytes});
            return error.StoreUnavailable;
        };
        const heap = raw[0..heap_bytes];
        if (@intFromPtr(heap.ptr) % sqlite_heap_alignment != 0) assert.panic("SQLite's heap is not {d}-byte aligned; rawAlloc() must honor its requested alignment", .{sqlite_heap_alignment});
        const configured = sqlite3_config(config_heap, heap.ptr, @as(c_int, @intCast(heap.len)), @as(c_int, sqlite_heap_alignment));
        if (configured != ok) {
            gpa.rawFree(heap, alignment, @returnAddress());
            store_failure.describeStoreFailure("SQLite rejected its fixed heap with status {d}; initialize zanity's cache before any other SQLite user", .{configured});
            return error.StoreUnavailable;
        }
        // Even failed sqlite3_initialize() may retain this accepted heap; never free or replace it.
        owner.configured = true;
    }
    const initialized = sqlite3_initialize();
    if (initialized != ok) {
        store_failure.describeStoreFailure("SQLite initialization failed with status {d}; increase memory.Limits.store_bytes and retry", .{initialized});
        return error.StoreUnavailable;
    }
}

/// The schema version a store was last made at, 0 for one from before versions were kept.
pub fn userVersion(db: *sqlite3) !i64 {
    const stmt = try prepareStatement(db, "PRAGMA user_version");
    defer _ = sqlite3_finalize(stmt);
    if (sqlite3_db_handle(stmt) != db) assert.panic("the user_version statement uses connection 0x{x}, not 0x{x}; prepare it on the store's", .{ @intFromPtr(sqlite3_db_handle(stmt)), @intFromPtr(db) });
    if (sqlite3_step(stmt) != row) return captureDatabaseFailure(db);
    const version = sqlite3_column_int64(stmt, 0);
    if (version < 0) assert.panic("the store's user_version is {d}; zanity only ever sets it to a schema version, which is positive", .{version});
    return version;
}

pub fn prepareStatement(db: *sqlite3, comptime trusted_sql: []const u8) !*sqlite3_stmt {
    // comptime prevents runtime file contents, environment or request data becoming SQL here.
    if (trusted_sql.len == 0) assert.panic("preparing an empty built-in statement; pass a module SQL constant to prepareStatement()", .{});
    if (std.mem.indexOfScalar(u8, trusted_sql, ';') != null) assert.panic("'{s}' holds more than one built-in statement; prepare them one at a time", .{trusted_sql});
    var stmt: ?*sqlite3_stmt = null;
    if (sqlite3_prepare_v2(db, trusted_sql.ptr, @intCast(trusted_sql.len), &stmt, null) != ok) return captureDatabaseFailure(db);
    return stmt orelse assert.panic("SQLite prepared '{s}' but returned no statement; check the built-in SQL passed to prepareStatement() is a single statement", .{trusted_sql});
}

pub fn bind(stmt: *sqlite3_stmt, index: c_int, text: []const u8) !void {
    if (index < 1) assert.panic("binding parameter {d}; SQLite numbers parameters from 1", .{index});
    if (text.len > std.math.maxInt(c_int)) assert.panic("binding {d} bytes of text, more than SQLite takes in one parameter; shorten the function's source, or split the function", .{text.len});
    if (sqlite3_bind_text(stmt, index, text.ptr, @intCast(text.len), transient) != ok) return captureDatabaseFailure(sqlite3_db_handle(stmt));
}

/// The text of column `index` in the current row, valid until the next row is read.
pub fn columnText(stmt: *sqlite3_stmt, index: c_int) []const u8 {
    if (index < 0) assert.panic("reading column {d}; SQLite numbers columns from 0", .{index});
    const text = sqlite3_column_text(stmt, index) orelse return "";
    const length = sqlite3_column_bytes(stmt, index);
    if (length < 0) assert.panic("SQLite gave column {d} a length of {d}", .{ index, length });
    return text[0..@intCast(length)];
}

pub fn bindInt(stmt: *sqlite3_stmt, index: c_int, value: u64) !void {
    if (index < 1) assert.panic("binding parameter {d}; SQLite numbers parameters from 1", .{index});
    if (value > std.math.maxInt(i64)) assert.panic("binding {d}, past the largest integer SQLite stores; count something smaller", .{value});
    if (sqlite3_bind_int64(stmt, index, @intCast(value)) != ok) return captureDatabaseFailure(sqlite3_db_handle(stmt));
}

/// Converts a failed SQLite operation into the store's stable error, retaining its detailed cause.
/// The failure reason belongs to this calling thread, not to all connections in the process.
pub fn captureDatabaseFailure(db: *sqlite3) error{StoreUnavailable} {
    // The diagnostic belongs to the calling thread, so another worker cannot replace it.
    // Callers still own the connection here, so its message is copied before any next operation.
    const code = sqlite3_errcode(db);
    if (code == ok or code == row or code == done) assert.panic("capturing SQLite failure after successful status {d}; call captureDatabaseFailure() only after an operation reports an error", .{code});
    const message = std.mem.span(sqlite3_errmsg(db));
    if (message.len == 0) assert.panic("SQLite reported a failure with no message; check the store file with the sqlite3 command-line tool", .{});
    store_failure.restoreFailureReason(message[0..@min(message.len, store_failure.max_failure_reason_bytes)]);
    // SQLite error kinds deliberately share this public error; failure retains the specific cause.
    return error.StoreUnavailable;
}
