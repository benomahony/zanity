//! Formats the same starter settings and catalogue as TOML or YAML.
//! `zanity init --minimal` writes only the settings themselves, with no notes and no rule list.
const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");
const options = @import("config_options.zig");
const schema = @import("schema.zig");

/// Directories that usually hold code a project doesn't own or keeps wrong on purpose.
pub const usual_excludes = [_][]const u8{ "vendor", "third_party", "external", "testdata", "tests/fixtures", "test/fixtures", "tests/data", "fixtures" };

pub const Format = enum { toml, yaml };

/// Which known fixture or dependency directories `zanity init` should exclude.
pub const Project = struct {
    /// The entries of `usual_excludes` that exist in the project.
    present: []const []const u8,
    /// Write only the settings, without the notes and the list of every rule.
    minimal: bool = false,
    format: Format = .toml,
};

/// Writes project options first, then categories, with the long rule list last.
pub fn renderConfig(w: *std.Io.Writer, project: Project) !void {
    if (options.starter_categories.len == 0) assert.panic("init needs at least one starter category", .{});
    if (rules.all.len == 0) assert.panic("rules.all is empty, so zanity init would list no rules", .{});
    switch (project.format) {
        .toml => {
            try w.print("#:schema {s}\n", .{schema.url});
            if (!project.minimal) try w.writeAll("# Zanity's settings for this project. Every line is optional.\n");
        },
        .yaml => if (!project.minimal) try w.print("# yaml-language-server: $schema={s}\n", .{schema.url}),
    }
    try renderExcludes(w, project);
    var previous: []const []const u8 = &.{};
    for (options.starter_categories) |category| {
        if (project.minimal and !category.minimal) continue;
        const shared = if (project.format == .yaml) commonPrefix(previous, category.path) else 0;
        try renderCategory(w, category, .{ .project = project, .shared = shared });
        previous = category.path;
    }
}

/// YAML reuses parent mappings; TOML spells out each table's complete path.
fn commonPrefix(left: []const []const u8, right: []const []const u8) usize {
    if (right.len == 0) assert.panic("a starter category path cannot be empty", .{});
    var shared: usize = 0;
    for (left[0..@min(left.len, right.len)], right[0..@min(left.len, right.len)]) |a, b| {
        if (!std.mem.eql(u8, a, b)) break;
        shared += 1;
    }
    if (shared == right.len) assert.panic("YAML category '{s}' repeats a previously written parent", .{right[0]});
    return shared;
}

const Layout = struct { format: Format, indent: usize = 0, commented: bool = false };

fn renderCategory(w: *std.Io.Writer, category: options.Category, context: struct { project: Project, shared: usize = 0 }) !void {
    const format = context.project.format;
    const minimal = context.project.minimal;
    if (category.path.len == 0 or category.options.len == 0) assert.panic("starter categories require a path and at least one option", .{});
    if (context.shared >= category.path.len) assert.panic("category reuses {d} of {d} keys; each needs a new key", .{ context.shared, category.path.len });
    try w.writeByte('\n');
    if (!minimal) try writeDoc(w, context.shared * 2, category.doc);
    switch (format) {
        .toml => try writeTomlTable(w, category),
        .yaml => try writeYamlKeys(w, category, context.shared),
    }
    const indent: usize = if (format == .yaml) category.path.len * 2 else 0;
    for (category.options) |item| {
        if (minimal and !item.minimal) continue;
        if (!minimal) try writeDoc(w, indent, item.doc);
        const layout: Layout = .{ .format = format, .indent = indent, .commented = category.example_only or !item.written };
        if (!minimal and item.rule_catalogue) {
            try writeOptionKey(w, item.key, layout);
            try w.writeAll("[\n");
            try renderRuleList(w, indent + 2);
            try w.splatByteAll(' ', indent);
            try w.writeAll("]\n");
        } else try renderOption(w, item.key, item.example, layout);
    }
}

fn writeTomlTable(w: *std.Io.Writer, category: options.Category) !void {
    if (category.path.len == 0) assert.panic("a TOML table needs a path", .{});
    try w.writeAll(if (category.example_only) "# [" else "[");
    for (category.path, 0..) |part, i| {
        if (i > 0) try w.writeByte('.');
        if (part.len == 0) assert.panic("a TOML table path contains an empty part", .{});
        if (std.mem.findNone(u8, part, bare_key) == null) {
            try w.writeAll(part);
        } else {
            try std.json.Stringify.value(part, .{}, w);
        }
    }
    try w.writeAll("]\n");
}

fn writeYamlKeys(w: *std.Io.Writer, category: options.Category, shared: usize) !void {
    if (shared >= category.path.len) assert.panic("YAML needs a new mapping key after {d} shared keys", .{shared});
    for (category.path[shared..], shared..) |key, i| {
        if (key.len == 0) assert.panic("YAML mapping key at depth {d} is empty", .{i});
        try w.splatByteAll(' ', i * 2);
        if (category.example_only) try w.writeAll("# ");
        try w.print("{f}:\n", .{std.json.fmt(key, .{})});
    }
}

fn writeDoc(w: *std.Io.Writer, indent: usize, doc: []const u8) !void {
    if (doc.len == 0) return;
    if (!std.unicode.utf8ValidateSlice(doc)) assert.panic("the {d}-byte starter documentation needs valid UTF-8", .{doc.len});
    if (std.mem.findScalar(u8, doc, '\r') != null) assert.panic("starter documentation uses LF line endings", .{});
    var lines = std.mem.splitScalar(u8, doc, '\n');
    while (lines.next()) |line| {
        try w.splatByteAll(' ', indent);
        try w.print("# {s}\n", .{line});
    }
}

/// One commented line per rule written in src/rules.zig, `#   "name",  # severity, when it runs.
/// advice`, then one for the catalogue questions together.
fn renderRuleList(w: *std.Io.Writer, indent: usize) !void {
    var widest: usize = 0;
    for (rules.core) |rule| widest = @max(widest, rule.name.len);
    for (rules.core) |rule| {
        if (rule.advice.len == 0) assert.panic("rule {s} has no advice for zanity init to show; give it an .advice in src/rules.zig", .{rule.name});
        try w.splatByteAll(' ', indent);
        try w.print("# {f},", .{std.json.fmt(rule.name, .{})});
        try w.splatByteAll(' ', widest - rule.name.len + 1);
        try w.print("# {t}, {s}. {s}\n", .{ rule.severity, rules.tier_descriptions.get(rule.tier), rule.advice });
    }
    if (widest == 0) assert.panic("every rule in rules.all has an empty name; give each a .name in src/rules.zig", .{});
    try w.splatByteAll(' ', indent);
    try w.print("# ...and {d} catalogue questions, named for their family such as \"cwe-89\" or \"ext-distributed-001\", that --infer asks about each function, file or the project's build files; select or disable them by name like any rule.\n", .{rules.catalogue.questions.len});
}

fn renderExcludes(w: *std.Io.Writer, project: Project) !void {
    if (project.present.len > usual_excludes.len) assert.panic("init found {d} usual excludes of {d}; pass only recognised exclusions", .{ project.present.len, usual_excludes.len });
    if (!project.minimal) {
        if (project.format == .toml) try w.writeByte('\n');
        try writeDoc(w, 0, options.exclude.doc);
    }
    if (project.present.len == 0) {
        if (!project.minimal) try renderOption(w, options.exclude.key, options.exclude.example, .{ .format = project.format, .commented = true });
        return;
    }
    var paths: [usual_excludes.len][]const u8 = undefined;
    const patterns = exclusionPaths(project.present, &paths);
    if (patterns.len != project.present.len) assert.panic("formed {d} exclude patterns for {d} directories", .{ patterns.len, project.present.len });
    try renderOption(w, options.exclude.key, .{ .strings = patterns }, .{ .format = project.format });
}

fn exclusionPaths(present: []const []const u8, paths: *[usual_excludes.len][]const u8) []const []const u8 {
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

const bare_key = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-";

fn writeOptionKey(w: *std.Io.Writer, key: []const u8, layout: Layout) !void {
    if (key.len == 0) assert.panic("a starter option needs a key", .{});
    if (layout.format == .toml and std.mem.findNone(u8, key, bare_key) != null) assert.panic("'{s}' is not a bare TOML option key", .{key});
    try w.splatByteAll(' ', layout.indent);
    if (layout.commented) try w.writeAll("# ");
    switch (layout.format) {
        .toml => try w.print("{s} = ", .{key}),
        .yaml => try w.print("{f}: ", .{std.json.fmt(key, .{})}),
    }
}

fn renderOption(w: *std.Io.Writer, key: []const u8, value: options.Value, layout: Layout) !void {
    if (key.len == 0) assert.panic("a starter option needs a key", .{});
    if (layout.format == .toml and layout.indent != 0) assert.panic("unexpected TOML indentation of {d} spaces", .{layout.indent});
    try writeOptionKey(w, key, layout);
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
        try renderCategory(&out.writer, active, .{ .project = .{ .present = &.{} } });
    }
    const config = try config_toml.parseConfig(out.written());
    try std.testing.expectEqualStrings(options.server_url, config.url.?);
    try std.testing.expectEqualStrings(options.paths.path[1], config.paths[0].glob);
    try std.testing.expectEqualStrings(options.contexts.path[1], config.scopes[0].name);
    try std.testing.expect(config.rules.?.len > 0);
}
