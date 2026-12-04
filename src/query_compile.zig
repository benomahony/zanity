//! Compiling a language's queries the slow way, with tree-sitter's own pattern analysis. zig build
//! does it once to record the analysis that every run then loads, and a test does it to check the
//! recording still matches. It lives apart from language.zig because the build step that writes
//! the recorded analysis cannot import the module that reads it.

const std = @import("std");
const adapters = @import("adapters");
const ts = @import("ts.zig");
const assert = @import("assert.zig");

/// `adapter`'s queries compiled by tree-sitter from source, analysis and all; the caller deletes
/// the query. A query that doesn't compile is logged with the byte tree-sitter stopped at.
pub fn compileWithFullAnalysis(adapter: *const adapters.Adapter) error{InvalidQuery}!*ts.Query {
    const source = adapter.query;
    if (source.len == 0 or source.len >= std.math.maxInt(u32)) assert.panic("{s} has {d} bytes of queries; it needs some, and fewer than 4 GiB", .{ adapter.name, source.len });
    var offset: u32 = 0;
    var err: ts.QueryError = .none;
    const query = ts.ts_query_new(@ptrCast(adapter.grammar()), source.ptr, @intCast(source.len), &offset, &err) orelse {
        std.log.err("{s} queries do not compile: {t} at byte {d}", .{ adapter.name, err, offset });
        return error.InvalidQuery;
    };
    if (ts.ts_query_pattern_count(query) == 0) assert.panic("{s} queries compiled to no patterns; check the query files listed in languages/manifest.zon", .{adapter.name});
    return query;
}
