//! Which rules each language runs without a golden case to show it working there, written to
//! tests/golden/untested.txt by `zig build coverage`, never by hand. A language's list may only
//! shrink: a new rule must come with a golden case in every language that runs it, or be listed
//! for that language as unsupported or not applicable with a reason. Only a language new to the
//! file may arrive with gaps, because adding a language is when every rule is untested at once.
const std = @import("std");
const assert = @import("assert.zig");
const language = @import("language.zig");
const rules = @import("rules.zig");
const adapters = @import("adapters");

pub const path = "tests/golden/untested.txt";

const header =
    \\# Written by zig build coverage from the rules, languages/manifest.zon and the golden cases;
    \\# never edit it by hand. Under each language, the rules it runs that no golden case there
    \\# exercises yet. A language's list only shrinks: a new gap fails the build, so a new rule needs
    \\# a golden case in each language that runs it, or a reason under unsupported or not_applicable.
    \\
;

/// The file as `zig build coverage` writes it, and any gap that would grow the list of a language
/// the committed file already has, which the build refuses as "language rule".
pub const Coverage = struct {
    text: []const u8,
    new_gaps: []const []const u8,
};

/// Whether `rule` reads a language's captures, so each language needs its own golden case: it names
/// captures in .needs or reports through a @finding pattern. Rules on CI, container and settings
/// files, and the semantic rules, read no language's captures.
pub fn readsLanguage(rule: rules.Rule) bool {
    if (rule.name.len == 0) assert.panic("asking whether an unnamed rule reads a language; every rule in rules.all has a name", .{});
    if (rules.ruleIndex(rule.name) == null) assert.panic("asking whether '{s}' reads a language, but it is not in rules.all", .{rule.name});
    return rule.question.len == 0 and (rule.needs.len > 0 or rule.pattern.len > 0);
}

/// Works out the file from the code and the golden cases, keeping the committed file's languages
/// to the gaps they already list.
pub fn buildCoverage(arena: std.mem.Allocator, io: std.Io, committed: []const u8) !Coverage {
    if (adapters.all.len == 0) assert.panic("writing coverage with no languages; languages/manifest.zon lists them", .{});
    if (rules.all.len == 0) assert.panic("writing coverage with no rules; rules.all lists them", .{});
    const found = try buildGoldenFindings(arena, io);
    const listed = try buildListedGaps(arena, committed);
    var text: std.Io.Writer.Allocating = .init(arena);
    var new_gaps: std.ArrayList([]const u8) = .empty;
    try text.writer.writeAll(header);
    for (adapters.all) |*adapter| {
        const known = listed.contains(adapter.name);
        try text.writer.print("\n[{s}]\n", .{adapter.name});
        for (rules.all) |rule| {
            if (!readsLanguage(rule) or !language.applies(adapter, rule.name)) continue;
            const key = try std.fmt.allocPrint(arena, "{s} {s}", .{ adapter.name, rule.name });
            if (found.contains(key)) continue;
            if (known and !listed.contains(key)) {
                try new_gaps.append(arena, key);
                continue;
            }
            try text.writer.print("{s}\n", .{rule.name});
        }
    }
    return .{ .text = text.written(), .new_gaps = new_gaps.items };
}

/// "language rule" for every finding a golden case expects, such as "rust weak-random".
fn buildGoldenFindings(arena: std.mem.Allocator, io: std.Io) !std.StringHashMapUnmanaged(void) {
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
            const code = line[open + 2 .. line.len - 1];
            if (code.len == 0) continue;
            const rule = rules.all[rules.ruleIndex(code) orelse continue];
            try keys.put(arena, try std.fmt.allocPrint(arena, "{s} {s}", .{ adapter.name, rule.name }), {});
        }
    }
    if (keys.count() == 0) assert.panic("no golden case expects a finding; run from the repository root, where tests/golden is", .{});
    if (keys.contains("")) assert.panic("a golden finding has no language or rule; expected lines read path:line:column: severity [rule]", .{});
    return keys;
}

/// The committed file's languages, by their [language] headers, and its gaps as "language rule".
fn buildListedGaps(arena: std.mem.Allocator, committed: []const u8) !std.StringHashMapUnmanaged(void) {
    if (committed.len > 1 << 24) assert.panic("{s} is {d} bytes; a list of gaps is far smaller, so the wrong file was read", .{ path, committed.len });
    var keys: std.StringHashMapUnmanaged(void) = .empty;
    var section: []const u8 = "";
    var lines = std.mem.splitScalar(u8, committed, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        if (line[0] == '[' and line[line.len - 1] == ']') {
            section = line[1 .. line.len - 1];
            try keys.put(arena, section, {});
            continue;
        }
        if (section.len == 0) std.process.fatal("{s} lists '{s}' before any [language] header; run zig build coverage", .{ path, line });
        try keys.put(arena, try std.fmt.allocPrint(arena, "{s} {s}", .{ section, line }), {});
    }
    if (keys.contains("")) assert.panic("{s} has an empty [] header; zig build coverage names every language", .{path});
    return keys;
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const committed = std.Io.Dir.cwd().readFileAlloc(init.io, path, arena, .unlimited) catch |e| switch (e) {
        error.FileNotFound => "",
        else => return e,
    };
    const coverage = try buildCoverage(arena, init.io, committed);
    if (coverage.new_gaps.len > 0) {
        for (coverage.new_gaps) |gap| std.debug.print("{s}: no golden case exercises it, and the language already has its list\n", .{gap});
        std.process.fatal("{d} new gaps; add a golden case for each in that language, or list the rule there with a reason under unsupported or not_applicable in languages/manifest.zon", .{coverage.new_gaps.len});
    }
    var buffer: [4096]u8 = undefined;
    var out: std.Io.File.Writer = .initStreaming(.stdout(), init.io, &buffer);
    if (!std.mem.startsWith(u8, coverage.text, header)) assert.panic("the coverage file starts {s}, not the header {s}; buildCoverage() writes the header first", .{ coverage.text[0..@min(coverage.text.len, header.len)], header });
    try out.interface.writeAll(coverage.text);
    try out.interface.flush();
    if (out.interface.end != 0) assert.panic("flushing the coverage file left {d} bytes unwritten; check that stdout is writable", .{out.interface.end});
}
