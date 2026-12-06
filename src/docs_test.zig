//! Keeps docs/content/test-checks.smd listing exactly the rules that check tests, as
//! src/rules.zig defines them: every rule marked .tests or asked of tests and fixtures has one
//! row with its severity, and no other rule has a row. The complete reference must also include
//! every compiled-in rule exactly once, and every rule must describe what it detects.
const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");

test "the tutorial shows the golden input and corrected code for every example" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    const page = try std.Io.Dir.cwd().readFileAlloc(io, "docs/content/understanding.smd", arena, .unlimited);
    for ([_][]const u8{ "swallowed", "test_total", "query" }) |name| {
        for ([_][]const u8{ "", "_ok" }) |suffix| {
            const path = try std.fmt.allocPrint(arena, "tests/golden/docs/{s}{s}.py", .{ name, suffix });
            const code = try std.Io.Dir.cwd().readFileAlloc(io, path, arena, .unlimited);
            try std.testing.expect(code.len > 0);
            try std.testing.expect(std.mem.indexOf(u8, page, code) != null);
        }
        const path = try std.fmt.allocPrint(arena, "tests/golden/docs/{s}.expected", .{name});
        const expected = try std.Io.Dir.cwd().readFileAlloc(io, path, arena, .unlimited);
        var lines = std.mem.tokenizeScalar(u8, expected, '\n');
        _ = lines.next();
        _ = lines.next();
        const finding = lines.next() orelse return error.MissingExampleFinding;
        try std.testing.expect(std.mem.indexOf(u8, page, finding) != null);
    }
}

test "every built-in rule has a description and exactly one entry in the generated reference" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const page = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, "docs/content/rules.smd", arena, .unlimited);
    try std.testing.expectEqual(rules.all.len, std.mem.count(u8, page, "<details class=\"rule-entry\""));
    for (rules.all) |rule| {
        if (rule.description.len == 0) std.debug.print("\n{s} has no description; say what it detects in its Rule definition\n", .{rule.name});
        try std.testing.expect(rule.description.len > 0);
        const anchor = try std.fmt.allocPrint(arena, "id=\"{s}\"", .{rule.name});
        const count = std.mem.count(u8, page, anchor);
        if (count != 1) std.debug.print("\n{s} has {d} reference entries; run python3 docs/sync.py\n", .{ rule.name, count });
        try std.testing.expectEqual(@as(usize, 1), count);
    }
}

fn checksTests(rule: rules.Rule) bool {
    if (rule.name.len == 0) assert.panic("a rule in rules.all has no name (advice: '{s}'); give every entry in rules.all a .name", .{rule.advice});
    if (rule.tests and rule.question.len > 0) assert.panic("rule {s} is marked .tests and has an --infer question; .tests marks the rules found in the code, and the question's .asks already says it checks tests", .{rule.name});
    return rule.tests or (rule.question.len > 0 and (rule.asks == .@"test" or rule.asks == .fixture));
}

fn rowName(line: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, line, "| `")) return null;
    const end = std.mem.indexOfScalarPos(u8, line, 3, '`') orelse assert.panic("the table row '{s}' opens a rule name it never closes; run python3 docs/sync.py", .{line});
    if (end == 3) assert.panic("the table row '{s}' has an empty rule name; run python3 docs/sync.py", .{line});
    if (std.mem.indexOfAny(u8, line[3..end], " |") != null) assert.panic("the table row '{s}' has a rule name with a space or bar in it; run python3 docs/sync.py", .{line});
    return line[3..end];
}

test "the test checks page has one row for each rule that checks tests, and no other" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    const page = try std.Io.Dir.cwd().readFileAlloc(io, "docs/content/test-checks.smd", arena, .unlimited);
    var problems: usize = 0;
    var rows: usize = 0;
    var lines = std.mem.splitScalar(u8, page, '\n');
    while (lines.next()) |line| {
        const name = rowName(line) orelse continue;
        rows += 1;
        const rule = rules.find(name) orelse {
            std.debug.print("\ndocs/content/test-checks.smd lists {s}, which zanity does not have; run python3 docs/sync.py", .{name});
            problems += 1;
            continue;
        };
        if (!checksTests(rule)) {
            std.debug.print("\ndocs/content/test-checks.smd lists {s}, which does not check tests; mark it .tests in src/rules.zig, or run python3 docs/sync.py", .{name});
            problems += 1;
        }
        const severity = try std.fmt.allocPrint(arena, "| {s}, ", .{@tagName(rule.severity)});
        if (std.mem.indexOf(u8, line, severity) == null) {
            std.debug.print("\ndocs/content/test-checks.smd does not give {s} its severity, {s}; run python3 docs/sync.py", .{ name, @tagName(rule.severity) });
            problems += 1;
        }
    }
    var expected: usize = 0;
    for (rules.all) |rule| {
        if (!checksTests(rule)) continue;
        expected += 1;
        const row = try std.fmt.allocPrint(arena, "\n| `{s}` |", .{rule.name});
        const count = std.mem.count(u8, page, row);
        if (count != 1) {
            std.debug.print("\ndocs/content/test-checks.smd has {d} rows for {s}, which checks tests; run python3 docs/sync.py", .{ count, rule.name });
            problems += 1;
        }
    }
    if (expected == 0) assert.panic("no rule in src/rules.zig checks tests; mark the rules that do .tests = true", .{});
    try std.testing.expectEqual(expected, rows);
    try std.testing.expectEqual(@as(usize, 0), problems);
}
