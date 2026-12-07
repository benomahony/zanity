const std = @import("std");
const analysis = @import("analysis.zig");
const language = @import("language.zig");
const check = @import("check.zig");
const memory = @import("memory.zig");
const Facts = @import("facts.zig").Facts;

test "inference units retain attached documentation across languages" {
    const cases = [_]struct { path: []const u8, source: []const u8, expected: []const u8 }{
        .{ .path = "menu.swift", .source = "/// Loads languages.\n/// Data flow: menu.\n@MainActor\nfunc loadLanguages() -> [String] { [\"en-US\"] }", .expected = "/// Loads languages." },
        .{ .path = "menu.swift", .source = "/** Loads\n * languages. */\nfunc loadLanguages() {}", .expected = "/** Loads" },
        .{ .path = "menu.go", .source = "package main\n// Loads languages.\nfunc loadLanguages() {}", .expected = "// Loads languages." },
        .{ .path = "menu.rs", .source = "/// Loads languages.\n#[inline]\nfn load_languages() {}", .expected = "/// Loads languages." },
        .{ .path = "menu.java", .source = "class Menu {\n/** Loads languages. */\npublic void loadLanguages() {}\n}", .expected = "/** Loads languages." },
        .{ .path = "menu.cs", .source = "class Menu {\n/// Loads languages.\npublic void LoadLanguages() {}\n}", .expected = "/// Loads languages." },
        .{ .path = "menu.ts", .source = "/** Loads languages. */\nexport function loadLanguages() {}", .expected = "/** Loads languages." },
        .{ .path = "menu.py", .source = "def load_languages():\n    \"\"\"Loads languages.\"\"\"\n    pass\n", .expected = "def load_languages" },
        .{ .path = "menu.swift", .source = "// Detached header.\n\nfunc loadLanguages() {}", .expected = "func loadLanguages" },
        .{ .path = "menu.go", .source = "package main\nvar x = 1 // Other declaration.\nfunc loadLanguages() {}", .expected = "func loadLanguages" },
    };
    for (cases) |case| {
        var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
        defer arena_state.deinit();
        const arena = arena_state.allocator();
        const limits: memory.Limits = .{ .captures = 1 << 14, .depth = 128, .per_file = 1024, .text_bytes = 1 << 16, .definitions = 128, .functions = 128, .calls = 128, .references = 1024 };
        const adapter = language.forPath(case.path).?;
        var enabled: @import("rules.zig").RuleSet = .{};
        enabled.include("long-function");
        const checker = try check.Checker.initChecker(arena, try language.compileQueries(adapter), enabled);
        var text = try memory.Text.initText(arena, limits.text_bytes);
        var facts = try Facts.initFacts(arena, limits, &text);
        facts.path = case.path;
        facts.language = adapter.name;
        facts.collect_units = true;
        var scratch = try check.FileScratch.initCheckScratch(arena, limits);
        _ = try analysis.checkFile(&checker, .{ .scratch = &scratch, .text = &text, .facts = &facts }, case.source);
        const unit = for (facts.units.items()) |candidate| {
            if (candidate.kind == .function) break candidate;
        } else return error.MissingFunctionUnit;
        try std.testing.expectEqualStrings(case.expected, unit.source[0..@min(unit.source.len, case.expected.len)]);
        try std.testing.expect(std.mem.endsWith(u8, case.source, unit.source) or std.mem.indexOf(u8, case.source, unit.source) != null);
    }
}

test "a doc is the comments above a declaration, or the docstring that opens its body, never a nested one" {
    const documentation = @import("documentation.zig");
    try std.testing.expectEqualStrings("/// Adds one.", documentation.docOf("/// Adds one.\nfn inc(x: u8) u8 {\n    return x + 1;\n}"));
    try std.testing.expectEqualStrings("Adds one.", documentation.docOf("def inc(x):\n    \"\"\"Adds one.\"\"\"\n    return x + 1\n"));
    try std.testing.expectEqualStrings("", documentation.docOf("def inc(x):\n    return x + 1\n"));
    try std.testing.expectEqualStrings("", documentation.docOf("class Finding:\n    def line(self):\n        \"\"\"The line it is on.\"\"\"\n        return 0\n"));
}

test "an opening docstring takes precedence over an attached banner" {
    const documentation = @import("documentation.zig");
    const banner = "# ---------- Heading: ----------\n";
    try std.testing.expectEqualStrings("Adds one.", documentation.docOf(banner ++ "@trace\nasync def inc(x):\n    \"\"\"Adds one.\"\"\"\n    return x + 1\n"));
    try std.testing.expectEqualStrings("# ---------- Heading: ----------", documentation.docOf(banner ++ "def inc(x):\n    return x + 1\n"));
}

test "a multiline string in a brace-delimited body does not replace attached docs" {
    const documentation = @import("documentation.zig");
    const declared = "func label() -> String {\n    \"\"\"\n    Print title\n    \"\"\"\n}\n";
    try std.testing.expectEqualStrings("/// Returns a label.", documentation.docOf("/// Returns a label.\n" ++ declared));
    try std.testing.expectEqualStrings("", documentation.docOf(declared));
}

test "a type's doc of matching line comments carries the span and prefix --fix rewrites" {
    const documentation = @import("documentation.zig");
    var buffer: [256]u8 = undefined;
    var text: memory.Text = .{ .buffer = &buffer };
    const source = "const a = 1;\n    /// One problem\n    /// in a file.\n    pub const Finding = struct {};\n";
    const declared = source[17..];
    const doc = try documentation.typeDoc(&text, source, declared);
    try std.testing.expectEqualStrings("One problem in a file.", doc.words);
    try std.testing.expectEqualStrings("    /// ", doc.prefix);
    try std.testing.expectEqualStrings("    /// One problem\n    /// in a file.", source[doc.start..doc.end]);
    const mixed = "/// One problem\n// in a file.\nconst Finding = struct {};\n";
    const unfixable = try documentation.typeDoc(&text, mixed, mixed);
    try std.testing.expectEqualStrings("One problem in a file.", unfixable.words);
    try std.testing.expectEqual(@as(u32, 0), unfixable.end);
}
