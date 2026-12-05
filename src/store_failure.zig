//! Why a store call failed, in SQLite's words. The reason is kept per thread, beside the
//! connection that failed, so concurrent workers can't overwrite one another's.

const std = @import("std");
const assert = @import("assert.zig");
const sqlite = @import("sqlite.zig");

/// The most bytes of a failure reason the store keeps; a caller copying one sizes its buffer by it.
pub const max_failure_reason_bytes = sqlite.failure.len;

/// Why the last store call on this thread failed, in SQLite's words, or empty when it gave none.
/// It belongs to the calling thread, so a worker must copy it before another thread reports it.
/// Callers read it here so that SQLite stays the store's own business.
pub fn failureReason() []const u8 {
    if (sqlite.failure_len > sqlite.failure.len) assert.panic("the store kept {d} bytes of failure reason in room for {d}; the store must cut its reason to fit its buffer", .{ sqlite.failure_len, sqlite.failure.len });
    const reason = sqlite.failure[0..sqlite.failure_len];
    if (std.mem.indexOfScalar(u8, reason, 0) != null) assert.panic("the store's failure reason '{s}' holds a NUL byte; it is formatted text, so check the template that wrote it", .{reason});
    return reason;
}

/// Makes `reason`, copied from the worker thread whose store call failed, this thread's failure
/// reason, so the caller reports why the store failed as if its own call had.
pub fn restoreFailureReason(reason: []const u8) void {
    if (reason.len > sqlite.failure.len) assert.panic("restoring a {d}-byte failure reason into room for {d}; copy it into a buffer of max_failure_reason_bytes", .{ reason.len, sqlite.failure.len });
    if (std.mem.indexOfScalar(u8, reason, 0) != null) assert.panic("restoring the failure reason '{s}', which holds a NUL byte; copy it from failureReason()", .{reason});
    @memcpy(sqlite.failure[0..reason.len], reason);
    sqlite.failure_len = reason.len;
}
