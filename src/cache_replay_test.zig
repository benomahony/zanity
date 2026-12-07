//! The analyzer cache must preserve local diagnostics and facts across a process boundary.
const std = @import("std");
const memory = @import("memory.zig");
const language = @import("language.zig");
const check = @import("check.zig");
const rules = @import("rules.zig");
const cache = @import("cache.zig");
const Facts = @import("facts.zig").Facts;
const AnalysisContext = cache.AnalysisContext;
const Diagnostic = check.Diagnostic;

test "a cached analysis replays local findings and cross-file facts" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var source_text = try memory.Text.initText(arena, 4096);
    var source_facts = try Facts.initFacts(arena, .{ .definitions = 8, .functions = 8, .calls = 8, .references = 8, .text_bytes = 4096 }, &source_text);
    const loaded = try language.loadedOnce(language.forPath("a.py").?);
    source_facts.path = "src/a.py";
    source_facts.language = loaded.adapter.name;
    try source_facts.define("answer", "function", .{ .at = .{ 2, 4 }, .public = true, .unmarked = "answer" });
    const function = try source_facts.function("answer", .{ 2, 4 }, false);
    try source_facts.call(.{ .caller = function, .callee = "helper", .reach = .functions });
    try source_facts.references.add(.{ .name = 7 });
    try source_facts.references.add(.{ .name = 7 });
    const checker = try check.Checker.initChecker(arena, loaded, rules.RuleSet.defaults());
    const context: AnalysisContext = .{ .language = loaded.adapter.name, .query = loaded.adapter.query, .revision = loaded.adapter.revision, .enabled = checker.enabled, .collect_units = false };
    const diagnostic: Diagnostic = .{ .line = 2, .column = 4, .rule = "long-function", .message = "too long" };
    var encoded: [8192]u8 = undefined;
    const payload = try cache.encode(&encoded, context, &source_facts, &.{diagnostic});

    var target_text = try memory.Text.initText(arena, 4096);
    var target_facts = try Facts.initFacts(arena, .{ .definitions = 8, .functions = 8, .calls = 8, .references = 8, .text_bytes = 4096 }, &target_text);
    var findings = try memory.Bounded(Diagnostic).initBounded(arena, 8, "test findings");
    var scratch: [64 * 1024]u8 = undefined;
    try cache.fillFromCache(.{ .payload = payload, .scratch = &scratch, .path = "src/a.py", .language = loaded.adapter.name, .text = &target_text, .facts = &target_facts, .diagnostics = &findings });
    try std.testing.expectEqual(@as(usize, 1), target_facts.definitions.len);
    try std.testing.expectEqual(@as(usize, 1), target_facts.functions.len);
    try std.testing.expectEqual(@as(usize, 1), target_facts.calls.len);
    try std.testing.expectEqual(@as(usize, 1), target_facts.references.len);
    try std.testing.expectEqualStrings("answer", target_facts.definitions.items()[0].unmarked);
    try std.testing.expectEqualStrings("answer", target_facts.functions.items()[0].name);
    try std.testing.expectEqualStrings("too long", findings.items()[0].message);
}
