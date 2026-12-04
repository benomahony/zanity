//! Native behavioral coverage, independent of which languages external reference tools support.
const std = @import("std");
const language = @import("language.zig");
const rules = @import("rules.zig");
const adapters = @import("adapters");

/// The common deterministic test checks every language must exercise through the golden CLI suite.
const common = [_][]const u8{
    "eager-test",    "long-test",          "sleep-in-test",
    "polling-loop",  "filesystem-in-test", "network-in-test",
    "stdin-in-test", "process-in-test",    "nondeterministic-test",
    "skipped-test",  "vague-test-name",    "constant-test-assertion",
};

test "every language has behavioral fixtures for every common deterministic test check" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var dir = try std.Io.Dir.cwd().openDir(io, "tests/golden", .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(arena);
    defer walker.deinit();
    var covered: [language.count][common.len]bool = @splat(@splat(false));
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".expected")) continue;
        const bytes = try dir.readFileAlloc(io, entry.path, arena, .unlimited);
        var lines = std.mem.splitScalar(u8, bytes, '\n');
        while (lines.next()) |line| {
            const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
            const adapter = language.forPath(line[0..colon]) orelse continue;
            for (common, 0..) |rule, i| {
                const marker = try std.fmt.allocPrint(arena, " [{s}]", .{rule});
                if (std.mem.endsWith(u8, line, marker)) covered[language.indexOf(adapter)][i] = true;
            }
        }
    }
    var missing: usize = 0;
    for (adapters.all, covered) |adapter, checks| {
        for (common, checks) |rule, found| {
            if (found) continue;
            std.debug.print("\n{s}: no golden finding exercises {s}; add a positive fixture and its negative controls", .{ adapter.name, rule });
            missing += 1;
        }
    }
    try std.testing.expectEqual(@as(usize, 0), missing);
}

/// Whether `rule` reads a language's captures, so each language needs its own golden case: it names
/// captures in .needs or reports through a @finding pattern. Rules on CI, container and settings
/// files, and the semantic rules, read no language's captures.
fn readsLanguage(rule: rules.Rule) bool {
    return rule.question.len == 0 and (rule.needs.len > 0 or rule.pattern.len > 0);
}

/// "language rule" for every finding a golden case expects, such as "rust weak-random".
fn goldenFindingKeys(arena: std.mem.Allocator, io: std.Io) !std.StringHashMapUnmanaged(void) {
    var keys: std.StringHashMapUnmanaged(void) = .empty;
    var dir = try std.Io.Dir.cwd().openDir(io, "tests/golden", .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".expected")) continue;
        const bytes = try dir.readFileAlloc(io, entry.path, arena, .unlimited);
        var lines = std.mem.splitScalar(u8, bytes, '\n');
        while (lines.next()) |line| {
            const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
            const adapter = language.forPath(line[0..colon]) orelse continue;
            const open = std.mem.lastIndexOf(u8, line, " [") orelse continue;
            if (!std.mem.endsWith(u8, line, "]")) continue;
            try keys.put(arena, try std.fmt.allocPrint(arena, "{s} {s}", .{ adapter.name, line[open + 2 .. line.len - 1] }), {});
        }
    }
    return keys;
}

/// The "language rule" lines of tests/golden/untested.txt, without its comments.
fn untestedKeys(arena: std.mem.Allocator, io: std.Io) !std.StringHashMapUnmanaged(void) {
    var keys: std.StringHashMapUnmanaged(void) = .empty;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, "tests/golden/untested.txt", arena, .unlimited);
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        if (keys.contains(line)) std.debug.print("\ntests/golden/untested.txt lists '{s}' twice", .{line});
        try std.testing.expect(!keys.contains(line));
        try keys.put(arena, line, {});
    }
    return keys;
}

test "every rule a language runs has a golden finding in that language, or is listed as untested" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    const found = try goldenFindingKeys(arena, io);
    var untested = try untestedKeys(arena, io);
    var problems: usize = 0;
    for (adapters.all) |*adapter| for (rules.all) |rule| {
        if (!readsLanguage(rule) or !language.applies(adapter, rule.name)) continue;
        const key = try std.fmt.allocPrint(arena, "{s} {s}", .{ adapter.name, rule.name });
        const listed = untested.remove(key);
        if (found.contains(key) == listed) {
            std.debug.print("\n{s}: {s}", .{ key, if (listed) "has a golden finding now; remove it from tests/golden/untested.txt" else "no golden case exercises it; add one, or list it in tests/golden/untested.txt" });
            problems += 1;
        }
    };
    var stale = untested.keyIterator();
    while (stale.next()) |key| {
        std.debug.print("\ntests/golden/untested.txt lists '{s}', which is no rule that language runs; remove it", .{key.*});
        problems += 1;
    }
    try std.testing.expectEqual(@as(usize, 0), problems);
}

test "every rule a language leaves out is a real rule, listed once, with a reason" {
    var problems: usize = 0;
    for (adapters.all) |adapter| for ([_]@TypeOf(adapter.not_applicable){ adapter.not_applicable, adapter.unsupported }) |list| for (list) |omitted| {
        if (rules.find(omitted.rule) == null) {
            std.debug.print("\n{s} leaves out '{s}', which is no rule", .{ adapter.name, omitted.rule });
            problems += 1;
        }
        if (omitted.reason.len < 2 or omitted.reason[omitted.reason.len - 1] != '.') {
            std.debug.print("\n{s} leaves out {s} without a reason written as a sentence", .{ adapter.name, omitted.rule });
            problems += 1;
        }
        var listings: usize = 0;
        for (adapter.not_applicable) |other| listings += @intFromBool(std.mem.eql(u8, other.rule, omitted.rule));
        for (adapter.unsupported) |other| listings += @intFromBool(std.mem.eql(u8, other.rule, omitted.rule));
        if (listings != 1) {
            std.debug.print("\n{s} lists {s} {d} times across not_applicable and unsupported; list it once", .{ adapter.name, omitted.rule, listings });
            problems += 1;
        }
    };
    try std.testing.expectEqual(@as(usize, 0), problems);
}
