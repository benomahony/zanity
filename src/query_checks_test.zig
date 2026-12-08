//! Validate the actual adapter queries and measure redundant work before capture deduplication.
const std = @import("std");
const captures = @import("captures.zig");
const language = @import("language.zig");
const query_compile = @import("query_compile.zig");
const ts = @import("ts.zig");

fn rawMatches(query: *ts.Query, root: ts.Node) !usize {
    const cursor = ts.ts_query_cursor_new() orelse return error.OutOfMemory;
    defer ts.ts_query_cursor_delete(cursor);
    ts.ts_query_cursor_set_match_limit(cursor, std.math.maxInt(u32));
    ts.ts_query_cursor_exec(cursor, query, root);
    var count: usize = 0;
    var match: ts.QueryMatch = undefined;
    while (ts.ts_query_cursor_next_match(cursor, &match)) count += 1;
    try std.testing.expect(!ts.ts_query_cursor_did_exceed_match_limit(cursor));
    return count;
}

test "Zig, Rust and Go emit fewer query matches without changing the capture index" {
    const cases = [_]struct { path: []const u8, source: []const u8, removed: []const u8 }{
        .{ .path = "fixture.zig", .source = "fn one() void {}\nfn two() void {}\n", .removed = "(function_declaration) @function.outer" },
        .{ .path = "fixture.rs", .source = "fn one() {}\nfn two() {}\n", .removed = "(function_item) @function.outer" },
        .{ .path = "fixture.go", .source = "package main\nfunc one(a int, b int) {}\n", .removed = "(parameter_declaration name: (identifier) type: (_)) @parameter.inner" },
    };
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const parser = ts.ts_parser_new() orelse return error.OutOfMemory;
    defer ts.ts_parser_delete(parser);
    const limits = @import("memory.zig").Limits{ .captures = 2048, .per_file = 256 };

    var checked: usize = 0;
    for (cases) |case| {
        const adapter = language.forPath(case.path) orelse return error.AdapterMissing;
        const loaded = try language.loadedOnce(adapter);
        var duplicate = adapter.*;
        duplicate.query = try std.fmt.allocPrint(arena, "{s}\n{s}\n", .{ adapter.query, case.removed });
        const with_duplicate = try query_compile.compileAdapterQueries(&duplicate, null);
        defer ts.ts_query_delete(with_duplicate);
        try std.testing.expect(ts.ts_parser_set_language(parser, @ptrCast(adapter.grammar())));
        const tree = ts.ts_parser_parse_string(parser, null, case.source.ptr, @intCast(case.source.len)) orelse return error.ParseFailed;
        defer ts.ts_tree_delete(tree);
        const root = ts.ts_tree_root_node(tree);
        try std.testing.expect(!ts.ts_node_has_error(root));
        const before = try rawMatches(with_duplicate, root);
        const after = try rawMatches(loaded.query, root);
        std.testing.expectEqual(after + 2, before) catch |err| {
            std.debug.print("\n{s}: {d} raw query matches with duplicate, {d} without", .{ case.path, before, after });
            return err;
        };

        var before_scratch = try captures.CaptureScratch.initCaptureScratch(arena, limits);
        var after_scratch = try captures.CaptureScratch.initCaptureScratch(arena, limits);
        const before_compiled = try captures.Compiled.initCompiled(arena, with_duplicate);
        const after_compiled = try captures.Compiled.initCompiled(arena, loaded.query);
        const before_index = try captures.index(&before_scratch, before_compiled, root, case.source);
        const after_index = try captures.index(&after_scratch, after_compiled, root, case.source);
        try std.testing.expect(before_index.triples.len > 0);
        try std.testing.expectEqualDeep(before_index.triples, after_index.triples);
        checked += 1;
    }
    try std.testing.expectEqual(cases.len, checked);
}
