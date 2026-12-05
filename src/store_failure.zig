//! Why a store call failed, in SQLite's words. The reason is kept per thread, beside the
//! connection that failed, so concurrent workers can't overwrite one another's.

const std = @import("std");
const assert = @import("assert.zig");
const Io = std.Io;

/// Why the calling thread's last store operation failed, as SQLite put it.
/// A worker using another connection cannot overwrite the caller's failure reason.
pub threadlocal var failure: [512]u8 = undefined;
pub threadlocal var failure_len: usize = 0;

/// Sets an actionable failure reason for the calling thread's store-error path.
pub fn describeStoreFailure(comptime template: []const u8, args: anytype) void {
    if (template.len == 0) assert.panic("store failure has no description; pass a message naming the failing configuration and recovery", .{});
    const shown = std.fmt.bufPrint(&failure, template, args) catch assert.panic("store failure reason '{s}' exceeds the {d}-byte failure buffer; shorten the template", .{ template, failure.len });
    failure_len = shown.len;
    if (failure_len == 0) assert.panic("the store failure template '{s}' formatted to no reason; retain its description for the caller", .{template});
}

/// The most bytes of a failure reason the store keeps; a caller copying one sizes its buffer by it.
pub const max_failure_reason_bytes = failure.len;

/// Why the last store call on this thread failed, in SQLite's words, or empty when it gave none.
/// It belongs to the calling thread, so a worker must copy it before another thread reports it.
/// Callers read it here so that SQLite stays the store's own business.
pub fn failureReason() []const u8 {
    if (failure_len > failure.len) assert.panic("the store kept {d} bytes of failure reason in room for {d}; the store must cut its reason to fit its buffer", .{ failure_len, failure.len });
    const reason = failure[0..failure_len];
    if (std.mem.indexOfScalar(u8, reason, 0) != null) assert.panic("the store's failure reason '{s}' holds a NUL byte; it is formatted text, so check the template that wrote it", .{reason});
    return reason;
}

/// Makes `reason`, copied from the worker thread whose store call failed, this thread's failure
/// reason, so the caller reports why the store failed as if its own call had.
pub fn restoreFailureReason(reason: []const u8) void {
    if (reason.len > failure.len) assert.panic("restoring a {d}-byte failure reason into room for {d}; copy it into a buffer of max_failure_reason_bytes", .{ reason.len, failure.len });
    if (std.mem.indexOfScalar(u8, reason, 0) != null) assert.panic("restoring the failure reason '{s}', which holds a NUL byte; copy it from failureReason()", .{reason});
    @memcpy(failure[0..reason.len], reason);
    failure_len = reason.len;
}

/// SQLITE_OK, which SQLite's C API fixes at 0. Named here because sqlite.zig imports this file,
/// so importing it back would make a cycle.
const sqlite_ok: c_int = 0;

/// Space left for cleanup context after retaining the original SQLite failure prefix.
const rollback_context_bytes = 128;

/// When undoing a half-kept answer fails too, adds SQLite's status for that to the calling
/// thread's failure reason, cutting the original cause short when needed so both fit.
pub fn appendAnswerRollbackFailure(status: c_int) void {
    if (status == sqlite_ok) assert.panic("appending an answer rollback failure with successful SQLite status {d}; only append cleanup context on failure", .{status});
    if (failure_len > failure.len) assert.panic("the original SQLite cause has {d} bytes in room for {d}; bound it before adding rollback context", .{ failure_len, failure.len });
    var output: Io.Writer = .fixed(&failure);
    output.end = @min(failure_len, failure.len - rollback_context_bytes);
    output.print("; answer rollback failed with SQLite status {d}; restart zanity before reusing this cache", .{status}) catch assert.panic("answer rollback status {d} exceeds its {d}-byte context budget; shorten the fixed context", .{ status, rollback_context_bytes });
    failure_len = output.end;
}
