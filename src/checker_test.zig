//! Rule-selection changes reuse compiled query storage across watched checks.
const std = @import("std");
const language = @import("language.zig");
const ts = @import("ts.zig");
const rules = @import("rules.zig");
const Checker = @import("check.zig").Checker;

test "changing selected rules retains the compiled language query" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const loaded = try language.compileQueries(language.forPath("a.py").?);
    defer ts.ts_query_delete(loaded.query);
    var initial: rules.RuleSet = .{};
    initial.include("assertion-message");
    var checker = try Checker.initChecker(arena.allocator(), loaded, initial);
    const original_query = checker.loaded.query;
    var replacement: rules.RuleSet = .{};
    replacement.include("long-function");
    try checker.selectRules(replacement);
    try std.testing.expect(checker.enabled.same(replacement));
    try std.testing.expectEqual(original_query, checker.loaded.query);
    try std.testing.expectEqual(original_query, checker.compiled.query);
}

test "watching with padding switched off preserves Zig sequence captures and reuses both modes" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const loaded = try language.compileQueries(language.forPath("a.zig").?);
    defer ts.ts_query_delete(loaded.query);
    var no_padding: rules.RuleSet = .{};
    no_padding.include("field-chain-in-loop");
    var with_padding = no_padding;
    with_padding.include("padded-struct");

    const source =
        \\const Child = extern struct { lo: u8, value: u64, hi: u8 };
        \\const Parent = struct { child: *const Child };
        \\fn collect(rows: []const Parent) void {
        \\    for (rows) |row| { _ = row.child.value; }
        \\}
    ;
    const parser = ts.ts_parser_new().?;
    defer ts.ts_parser_delete(parser);
    try std.testing.expect(ts.ts_parser_set_language(parser, @ptrCast(loaded.adapter.grammar())));
    const tree = ts.ts_parser_parse_string(parser, null, source, source.len).?;
    defer ts.ts_tree_delete(tree);
    const root = ts.ts_tree_root_node(tree);
    try std.testing.expect(!ts.ts_node_has_error(root));

    var checker = try Checker.initChecker(arena.allocator(), loaded, no_padding);
    const without = layoutCaptures(checker, root);
    try std.testing.expectEqual(0, without.padding);
    try std.testing.expect(without.sequence >= 1);

    try checker.selectRules(with_padding);
    const with_query = checker.loaded.query;
    defer ts.ts_query_delete(with_query);
    const with = layoutCaptures(checker, root);
    try std.testing.expect(with.padding >= 1);
    try std.testing.expectEqual(without.sequence, with.sequence);

    try checker.selectRules(no_padding);
    try std.testing.expectEqual(loaded.query, checker.loaded.query);
    try std.testing.expectEqual(without, layoutCaptures(checker, root));
    try checker.selectRules(with_padding);
    try std.testing.expectEqual(with_query, checker.loaded.query);
    try std.testing.expectEqual(with, layoutCaptures(checker, root));
}

const Layout = struct { padding: usize = 0, sequence: usize = 0 };

fn layoutCaptures(checker: Checker, root: ts.Node) Layout {
    const assert = @import("assert.zig");
    if (root.id == null) assert.panic("counting layout captures on a null test tree", .{});
    const cursor = ts.ts_query_cursor_new().?;
    defer ts.ts_query_cursor_delete(cursor);
    ts.ts_query_cursor_exec(cursor, checker.loaded.query, root);
    var matched: ts.QueryMatch = undefined;
    var result: Layout = .{};
    const padding = checker.compiled.id("layout.struct").?;
    const sequence = checker.compiled.id("layout.loop_binding").?;
    if (padding == sequence) assert.panic("padding and sequence share capture ID {d}; fixture needs independent labels", .{padding});
    while (ts.ts_query_cursor_next_match(cursor, &matched)) {
        for (matched.captures[0..matched.capture_count]) |capture| {
            result.padding += @intFromBool(capture.index == padding);
            result.sequence += @intFromBool(capture.index == sequence);
        }
    }
    return result;
}
