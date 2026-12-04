//! Compiling a language's queries, either from the pattern analysis zig build recorded or with
//! tree-sitter's own. It lives apart from language.zig because the build step that records the
//! analysis cannot import the module that reads it.

const std = @import("std");
const adapters = @import("adapters");
const ts = @import("ts.zig");
const assert = @import("assert.zig");

/// `adapter`'s queries, compiled from the pattern analysis `recorded` when there is one, which
/// spares tree-sitter redoing it, or else by tree-sitter's own analysis. The caller deletes the
/// query. A query that doesn't compile is logged with the byte tree-sitter stopped at.
pub fn compileAdapterQueries(adapter: *const adapters.Adapter, recorded: ?[]const u8) error{InvalidQuery}!*ts.Query {
    const source = adapter.query;
    if (source.len == 0 or source.len >= std.math.maxInt(u32)) assert.panic("{s} has {d} bytes of queries; it needs some, and fewer than 4 GiB", .{ adapter.name, source.len });
    var offset: u32 = 0;
    var err: ts.QueryError = .none;
    const language: *const ts.Language = @ptrCast(adapter.grammar());
    const compiled = if (recorded) |analysis|
        ts.zanity_query_new_analysed(language, source.ptr, @intCast(source.len), analysis.ptr, @intCast(analysis.len), &offset, &err)
    else
        ts.ts_query_new(language, source.ptr, @intCast(source.len), &offset, &err);
    const query = compiled orelse {
        if (recorded != null and err == .structure and offset == 0) assert.panic("{s}'s queries do not match the pattern analysis recorded when zanity was built; zig build writes it from languages/, so rebuild", .{adapter.name});
        std.log.err("{s} queries do not compile: {t} at byte {d}", .{ adapter.name, err, offset });
        return error.InvalidQuery;
    };
    if (ts.ts_query_pattern_count(query) == 0) assert.panic("{s} queries compiled to no patterns; check the query files listed in languages/manifest.zon", .{adapter.name});
    return query;
}
