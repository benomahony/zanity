//! `zanity init`: a starter zanity.toml written from the option definitions and rule catalogue.
//! `zanity init --minimal` writes only the settings themselves, with no notes and no rule list.
const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");
const options = @import("config_options.zig");
const schema = @import("schema.zig");

/// Directories that usually hold code a project doesn't own or keeps wrong on purpose.
pub const usual_excludes = [_][]const u8{ "vendor", "third_party", "external", "testdata", "tests/fixtures", "test/fixtures", "tests/data", "fixtures" };

/// Which known fixture or dependency directories `zanity init` should exclude.
pub const Project = struct {
    /// The entries of `usual_excludes` that exist in the project.
    present: []const []const u8,
    /// Write only the settings, without the notes and the list of every rule.
    minimal: bool = false,
};

/// Writes the whole zanity.toml: what applies to the whole project first, then the tables, and
/// the long list of rules last, below everything else.
pub fn renderConfig(w: *std.Io.Writer, project: Project) !void {
    if (options.starter_categories.len == 0) assert.panic("init needs at least one starter category", .{});
    if (rules.all.len == 0) assert.panic("rules.all is empty, so zanity init would list no rules; add the rules back to src/rules.zig", .{});
    try w.print("#:schema {s}\n", .{schema.url});
    if (!project.minimal) try w.writeAll("# Zanity's settings for this project. Every line is optional.\n");
    try renderExcludes(w, project);
    for (options.starter_categories) |category| {
        if (project.minimal and !category.minimal) continue;
        try renderTomlCategory(w, category, project.minimal);
    }
}

/// A table and its values: category and option documentation has no TOML syntax.
fn renderTomlCategory(w: *std.Io.Writer, category: options.Category, minimal: bool) !void {
    if (category.path.len == 0 or category.options.len == 0) assert.panic("starter categories require a path and at least one option", .{});
    try w.writeByte('\n');
    if (!minimal) try writeDoc(w, category.doc);
    try w.writeAll(if (category.example_only) "# [" else "[");
    for (category.path, 0..) |part, i| {
        if (i > 0) try w.writeByte('.');
        if (part.len == 0) assert.panic("a category path contains an empty part", .{});
        if (std.mem.findNone(u8, part, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-") == null) {
            try w.writeAll(part);
        } else {
            try std.json.Stringify.value(part, .{}, w);
        }
    }
    try w.writeAll("]\n");
    for (category.options) |option| {
        if (!minimal) try writeDoc(w, option.doc);
        if (minimal and !option.minimal) continue;
        if (!minimal and option.rule_catalogue) {
            try w.print("{s} = [\n", .{option.key});
            try renderRuleList(w);
            try w.writeAll("]\n");
        } else try renderTomlOption(w, option.key, option.example, category.example_only or !option.written);
    }
}

fn writeDoc(w: *std.Io.Writer, doc: []const u8) !void {
    if (doc.len == 0) return;
    if (!std.unicode.utf8ValidateSlice(doc)) assert.panic("the {d}-byte starter documentation needs valid UTF-8", .{doc.len});
    if (std.mem.findScalar(u8, doc, '\r') != null) assert.panic("starter documentation uses LF line endings", .{});
    var lines = std.mem.splitScalar(u8, doc, '\n');
    while (lines.next()) |line| try w.print("# {s}\n", .{line});
}

/// One commented line per rule written in src/rules.zig, `#   "name",  # severity, when it runs.
/// advice`, then one for the catalogue questions together.
fn renderRuleList(w: *std.Io.Writer) !void {
    var widest: usize = 0;
    for (rules.core) |rule| widest = @max(widest, rule.name.len);
    for (rules.core) |rule| {
        if (rule.advice.len == 0) assert.panic("rule {s} has no advice for zanity init to show; give it an .advice in src/rules.zig", .{rule.name});
        try w.print("  # \"{s}\",", .{rule.name});
        try w.splatByteAll(' ', widest - rule.name.len + 1);
        try w.print("# {t}, {s}. {s}\n", .{ rule.severity, rules.tier_descriptions.get(rule.tier), rule.advice });
    }
    if (widest == 0) assert.panic("every rule in rules.all has an empty name; give each a .name in src/rules.zig", .{});
    try w.print("  # ...and {d} catalogue questions, named for their family such as \"cwe-89\" or \"ext-distributed-001\", that --infer asks about each function, file or the project's build files; select or disable them by name like any rule.\n", .{rules.catalogue.questions.len});
}

fn renderExcludes(w: *std.Io.Writer, project: Project) !void {
    if (project.present.len > usual_excludes.len) assert.panic("init found {d} usual excludes of {d}; pass only recognised exclusions", .{ project.present.len, usual_excludes.len });
    if (!project.minimal) {
        try w.writeByte('\n');
        try writeDoc(w, options.exclude.doc);
    }
    if (project.present.len == 0) {
        if (!project.minimal) try renderTomlOption(w, options.exclude.key, options.exclude.example, true);
        return;
    }
    var paths: [usual_excludes.len][]const u8 = undefined;
    const patterns = exclusionPaths(project.present, &paths);
    if (patterns.len != project.present.len) assert.panic("formed {d} exclude patterns for {d} directories", .{ patterns.len, project.present.len });
    try renderTomlOption(w, options.exclude.key, .{ .strings = patterns }, false);
}

pub fn exclusionPaths(present: []const []const u8, paths: *[usual_excludes.len][]const u8) []const []const u8 {
    if (present.len > paths.len) assert.panic("found {d} conventions in {d} slots", .{ present.len, paths.len });
    for (present, 0..) |name, i| {
        if (name.len == 0) assert.panic("an empty directory name is not a conventional exclusion", .{});
        paths[i] = for (usual_excludes, excluded_paths) |candidate, path| {
            if (std.mem.eql(u8, candidate, name)) break path;
        } else assert.panic("'{s}' is not a conventional exclusion", .{name});
    }
    return paths[0..present.len];
}

const excluded_paths = blk: {
    var paths: [usual_excludes.len][]const u8 = undefined;
    for (usual_excludes, 0..) |dir, i| paths[i] = dir ++ "/";
    break :blk paths;
};

fn renderTomlOption(w: *std.Io.Writer, key: []const u8, value: options.Value, commented: bool) !void {
    if (key.len == 0) assert.panic("a starter option needs a key", .{});
    if (std.mem.findNone(u8, key, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-") != null) assert.panic("'{s}' is not a bare TOML option key", .{key});
    try w.print("{s}{s} = ", .{ if (commented) "# " else "", key });
    switch (value) {
        .boolean => |enabled| try w.writeAll(if (enabled) "true" else "false"),
        .integer => |number| try w.print("{d}", .{number}),
        .decimal => |number| try w.print("{d}", .{number}),
        .string => |item| try std.json.Stringify.value(item, .{}, w),
        .strings => |items| {
            try w.writeByte('[');
            for (items, 0..) |item, i| {
                if (i > 0) try w.writeAll(", ");
                try std.json.Stringify.value(item, .{}, w);
            }
            try w.writeByte(']');
        },
    }
    try w.writeByte('\n');
}

test "starter category examples can be enabled without rewriting the TOML" {
    const config_toml = @import("config_toml.zig");
    var out: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();
    inline for (options.starter_categories) |category| {
        var active = category;
        var examples: [category.options.len]options.Option = category.options[0..category.options.len].*;
        for (&examples) |*option| option.written = true;
        active.options = &examples;
        active.example_only = false;
        try renderTomlCategory(&out.writer, active, false);
    }
    const config = try config_toml.parseConfig(out.written());
    try std.testing.expectEqualStrings(options.server_url, config.url.?);
    try std.testing.expectEqualStrings(options.paths.path[1], config.paths[0].glob);
    try std.testing.expectEqualStrings(options.contexts.path[1], config.scopes[0].name);
    try std.testing.expect(config.rules.?.len > 0);
}
