//! The near-synonym, context-outlier and semantic-coupling judgements, on hand-made vectors.
const std = @import("std");
const assert = @import("assert.zig");
const semantic = @import("semantic.zig");

fn named(name: []const u8, vector: []const f32) semantic.Named {
    if (name.len == 0) assert.panic("a test name with no text", .{});
    if (vector.len != 2) assert.panic("'{s}' has {d} values; the tests use two", .{ name, vector.len });
    return .{ .name = name, .path = "src/core/a.py", .vector = vector };
}

test "near-synonym reports close names that share no word" {
    var f: semantic.Fixture = .{};
    try semantic.nearSynonyms(f.scratch(), &.{ named("fetch_order", &semantic.east), named("retrieve_purchase", &semantic.east_ish) }, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 1), f.fired());
    try std.testing.expectApproxEqAbs(@as(f64, 0.96), f.found[0].score, 1e-6);
    try std.testing.expectEqualStrings("'fetch_order' and 'retrieve_purchase' name the same idea in unrelated words (mean cosine 0.96).", f.found[0].message);
    try std.testing.expectEqualStrings("Rename 'retrieve_purchase' (src/core/a.py:1) to the words of 'fetch_order', the name nearest the others; if they mean different things, rename them so their words say how.", f.found[0].fix);
}

test "near-synonym ignores names that already share a word" {
    var f: semantic.Fixture = .{};
    try semantic.nearSynonyms(f.scratch(), &.{ named("fetch_order", &semantic.east), named("order_fetcher", &semantic.east_ish) }, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 0), f.insights.len);
}

test "near-synonym compares a one-letter name, all of whose words are letters, without stopping" {
    var f: semantic.Fixture = .{};
    try semantic.nearSynonyms(f.scratch(), &.{ named("R", &semantic.east), named("load_rows", &semantic.east_ish) }, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 1), f.fired());
    try std.testing.expectEqualStrings("'R' and 'load_rows' name the same idea in unrelated words (mean cosine 0.96).", f.found[0].message);
}

test "near-synonym ignores distant names" {
    var f: semantic.Fixture = .{};
    try semantic.nearSynonyms(f.scratch(), &.{ named("fetch_order", &semantic.east), named("send_invoice", &semantic.north) }, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 0), f.insights.len);
}

test "near-synonym takes a plural or a longer form of a word as the same word" {
    var f: semantic.Fixture = .{};
    try semantic.nearSynonyms(f.scratch(), &.{ named("Definition", &semantic.east), named("definitions", &semantic.east_ish) }, 0.9, &f.insights);
    try semantic.nearSynonyms(f.scratch(), &.{ named("Embeddings", &semantic.east), named("_embedder", &semantic.east_ish), named("embed_names", &.{ 0.97, 0.2431 }) }, 0.9, &f.insights);
    try semantic.nearSynonyms(f.scratch(), &.{ named("_alias_map", &semantic.east), named("map_points", &semantic.east_ish) }, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 0), f.insights.len);
}

test "near-synonym takes an inflection of a short word as the same word" {
    var f: semantic.Fixture = .{};
    try semantic.nearSynonyms(f.scratch(), &.{ named("fit", &semantic.east), named("fits", &semantic.east_ish) }, 0.9, &f.insights);
    try semantic.nearSynonyms(f.scratch(), &.{ named("calling", &semantic.east), named("calls", &semantic.east_ish) }, 0.9, &f.insights);
    try semantic.nearSynonyms(f.scratch(), &.{ named("id", &semantic.east), named("ids", &semantic.east_ish) }, 0.9, &f.insights);
    try semantic.nearSynonyms(f.scratch(), &.{ named("Reading", &semantic.east), named("reads", &semantic.east_ish) }, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 0), f.insights.len);
}

test "near-synonym scores a cluster by its mean cosine, not its weakest pair" {
    var f: semantic.Fixture = .{};
    try semantic.nearSynonyms(f.scratch(), &.{ named("fetch", &semantic.east), named("retrieve", &semantic.east_ish), named("collect", &.{ 0.89, 0.456 }) }, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 1), f.insights.len);
    try std.testing.expect(f.found[0].score > 0.9 and f.found[0].score < 1.0);
    try std.testing.expectEqualStrings("Rename 'fetch' (src/core/a.py:1) and 'collect' (src/core/a.py:1) to the words of 'retrieve', the name nearest the others; if they mean different things, rename them so their words say how.", f.found[0].fix);
}

fn inContext(name: []const u8, scope: []const u8, vector: []const f32) semantic.Named {
    if (name.len == 0 or scope.len == 0) assert.panic("a test name '{s}' in scope '{s}'; give both", .{ name, scope });
    if (vector.len != 2) assert.panic("'{s}' has {d} values; the tests use two", .{ name, vector.len });
    return .{ .name = name, .path = "src/a.py", .scope = scope, .vector = vector };
}

test "context-outlier reports a name nearer another context's centroid than its own" {
    var f: semantic.Fixture = .{};
    try semantic.contextOutliers(f.scratch(), &.{ inContext("Invoice", "billing", &semantic.east), inContext("InvoiceLine", "billing", &semantic.east_ish), inContext("Order", "core", &semantic.north), inContext("InvoiceTotal", "core", &.{ 0.98, 0.2 }) }, 0.05, &f.insights);
    try std.testing.expectEqual(@as(usize, 1), f.fired());
    try std.testing.expectEqualStrings("InvoiceTotal", f.found[0].name);
    try std.testing.expect(std.mem.indexOf(u8, f.found[0].message, "billing vocabulary but lives in core") != null);
    try std.testing.expectEqualStrings("Move 'InvoiceTotal' into billing, whose 'InvoiceLine' it reads like, or rename it in core's words, as 'Order' is named.", f.found[0].fix);
}

test "context-outlier stays quiet when each name sits in its own context" {
    var f: semantic.Fixture = .{};
    try semantic.contextOutliers(f.scratch(), &.{ inContext("Invoice", "billing", &semantic.east), inContext("Order", "core", &semantic.north) }, 0.05, &f.insights);
    try std.testing.expectEqual(@as(usize, 0), f.insights.len);
}

test "context-outlier needs at least two contexts" {
    var f: semantic.Fixture = .{};
    try semantic.contextOutliers(f.scratch(), &.{ inContext("Invoice", "billing", &semantic.east), inContext("Order", "billing", &semantic.north) }, 0.05, &f.insights);
    try std.testing.expectEqual(@as(usize, 0), f.insights.len);
}

test "semantic-coupling pairs bodies in different files once, at the first" {
    var f: semantic.Fixture = .{};
    const bodies = [_]semantic.Coded{ .{ .name = "charge", .path = "a.py", .vector = &semantic.east }, .{ .name = "bill", .path = "b.py", .vector = &semantic.east_ish }, .{ .name = "ship", .path = "c.py", .vector = &semantic.north } };
    try semantic.semanticCoupling(f.scratch(), &bodies, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 1), f.fired());
    try std.testing.expectEqualStrings("charge", f.found[0].name);
    try std.testing.expectEqualStrings("Keep one of 'charge' (a.py:1) and 'bill' (b.py:1), call it where the other is called and delete the other; if they differ on purpose, rename each to say how.", f.found[0].fix);
}

test "semantic-coupling leaves a function and the one it calls alone, since a wrapper reads like what it wraps" {
    var f: semantic.Fixture = .{};
    const bodies = [_]semantic.Coded{ .{ .name = "replayCached", .path = "a.zig", .vector = &semantic.east, .source = "fn replayCached() void {\n    cache.replay(x);\n}" }, .{ .name = "replay", .path = "b.zig", .vector = &semantic.east_ish, .source = "pub fn replay(x: X) void {}" } };
    try semantic.semanticCoupling(f.scratch(), &bodies, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 0), f.insights.len);
}

test "semantic-coupling leaves two bodies alone once they share a helper no other body calls" {
    var f: semantic.Fixture = .{};
    const bodies = [_]semantic.Coded{
        .{ .name = "escapes", .path = "a.zig", .vector = &semantic.east, .source = "fn escapes() bool {\n    return !enclosedFrom(a);\n}" },
        .{ .name = "leaves", .path = "b.zig", .vector = &semantic.east_ish, .source = "fn leaves() bool {\n    return !enclosedFrom(b);\n}" },
        .{ .name = "enclosedFrom", .path = "c.zig", .vector = &semantic.north, .source = "pub fn enclosedFrom(x: u32) bool {}" },
    };
    try semantic.semanticCoupling(f.scratch(), &bodies, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 0), f.fired());
}

test "semantic-coupling leaves bodies in the same file to structural rules" {
    var f: semantic.Fixture = .{};
    const bodies = [_]semantic.Coded{ .{ .name = "charge", .path = "a.py", .vector = &semantic.east }, .{ .name = "bill", .path = "a.py", .vector = &semantic.east_ish } };
    try semantic.semanticCoupling(f.scratch(), &bodies, 0.9, &f.insights);
    try std.testing.expectEqual(@as(usize, 0), f.insights.len);
}
