//! YAML presentation of the shared starter configuration. The active mappings
//! and commented examples have the same values as the TOML writer.
const std = @import("std");
const assert = @import("assert.zig");
const options = @import("config_options.zig");
const rules = @import("rules.zig");
const schema = @import("schema.zig");
const starter = @import("init.zig");

pub fn renderYamlConfig(w: *std.Io.Writer, project: starter.Project) !void {
    if (project.present.len > starter.usual_excludes.len) assert.panic("found {d} exclusions, more than the {d} candidates", .{ project.present.len, starter.usual_excludes.len });
    if (options.starter_categories.len == 0) assert.panic("the YAML starter needs a category", .{});
    if (!project.minimal) try w.print("# yaml-language-server: $schema={s}\n", .{schema.url});
    var exclusions: [starter.usual_excludes.len][]const u8 = undefined;
    const paths = starter.exclusionPaths(project.present, &exclusions);
    if (paths.len > 0 or !project.minimal) {
        const example = options.exclude;
        if (!project.minimal) try doc(w, 0, example.doc);
        try renderYamlOption(w, 0, example.key, .{ .value = if (paths.len == 0) example.example else .{ .strings = paths }, .commented = paths.len == 0 });
    }
    var previous: []const []const u8 = &.{};
    for (options.starter_categories) |category| {
        if (project.minimal and !category.minimal) continue;
        const shared = commonPrefix(previous, category.path);
        try renderYamlCategory(w, category, shared, project.minimal);
        previous = category.path;
    }
}

fn commonPrefix(left: []const []const u8, right: []const []const u8) usize {
    if (right.len == 0) assert.panic("a YAML category path cannot be empty", .{});
    var shared: usize = 0;
    for (left[0..@min(left.len, right.len)], right[0..@min(left.len, right.len)]) |a, b| {
        if (!std.mem.eql(u8, a, b)) break;
        shared += 1;
    }
    if (shared == right.len) assert.panic("YAML category '{s}' repeats a previously written parent", .{right[0]});
    return shared;
}

fn renderYamlCategory(w: *std.Io.Writer, category: options.Category, shared: usize, minimal: bool) !void {
    if (shared >= category.path.len) assert.panic("YAML category reuses {d} of {d} keys; each needs a new key", .{ shared, category.path.len });
    if (category.options.len == 0) assert.panic("YAML category '{s}' needs an option", .{category.path[0]});
    try w.writeByte('\n');
    if (!minimal) try doc(w, shared, category.doc);
    for (category.path[shared..], shared..) |key, i| {
        try w.splatByteAll(' ', i * 2);
        if (category.example_only) try w.writeAll("# ");
        try w.print("{f}:\n", .{std.json.fmt(key, .{})});
    }
    for (category.options) |item| {
        if (minimal and !item.minimal) continue;
        if (!minimal) try doc(w, category.path.len, item.doc);
        if (!minimal and item.rule_catalogue) {
            try ruleCatalogue(w, category.path.len, item.key);
        } else try renderYamlOption(w, category.path.len, item.key, .{ .value = item.example, .commented = category.example_only or !item.written });
    }
}

fn doc(w: *std.Io.Writer, depth: usize, text: []const u8) !void {
    if (text.len == 0) return;
    if (depth > 16) assert.panic("YAML documentation is indented {d} levels; check the category path", .{depth});
    if (!std.unicode.utf8ValidateSlice(text)) assert.panic("the {d}-byte YAML docstring needs valid UTF-8", .{text.len});
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        try w.splatByteAll(' ', depth * 2);
        try w.print("# {s}\n", .{line});
    }
}

fn renderYamlOption(w: *std.Io.Writer, depth: usize, key: []const u8, item: struct { value: options.Value, commented: bool }) !void {
    if (depth > 16) assert.panic("YAML option '{s}' is {d} levels deep; check the category path", .{ key, depth });
    if (key.len == 0) assert.panic("a YAML option needs a key", .{});
    try w.splatByteAll(' ', depth * 2);
    if (item.commented) try w.writeAll("# ");
    try w.print("{f}: ", .{std.json.fmt(key, .{})});
    switch (item.value) {
        .decimal => |number| try w.print("{d}", .{number}),
        inline else => |typed| try std.json.Stringify.value(typed, .{}, w),
    }
    try w.writeByte('\n');
}

fn ruleCatalogue(w: *std.Io.Writer, depth: usize, key: []const u8) !void {
    if (rules.core.len == 0) assert.panic("starter YAML needs a non-empty rule catalogue", .{});
    if (depth > 16) assert.panic("the rule catalogue is {d} levels deep; check the rules path", .{depth});
    try w.splatByteAll(' ', depth * 2);
    try w.print("{f}: [\n", .{std.json.fmt(key, .{})});
    for (rules.core) |rule| {
        try w.splatByteAll(' ', (depth + 1) * 2);
        try w.print("# {f},  # {t}, {s}. {s}\n", .{ std.json.fmt(rule.name, .{}), rule.severity, rules.tier_descriptions.get(rule.tier), rule.advice });
    }
    try w.splatByteAll(' ', depth * 2);
    try w.writeAll("]\n");
}
