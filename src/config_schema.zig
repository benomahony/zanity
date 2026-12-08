//! JSON Schema formatting shared by config examples and option properties.
const std = @import("std");
const assert = @import("assert.zig");
const options = @import("config_options.zig");

const kinds = std.EnumArray(std.meta.Tag(options.Value), []const u8).init(.{
    .boolean = "boolean",
    .integer = "integer",
    .decimal = "number",
    .string = "string",
    .strings = "array",
});

pub fn writeOption(w: *std.Io.Writer, option: options.Option) !void {
    const kind = kinds.get(std.meta.activeTag(option.example));
    if (option.key.len == 0 or option.doc.len == 0) assert.panic("a schema property must have a name and description", .{});
    if (option.minimum != null and option.exclusive_minimum != null) assert.panic("'{s}' has two lower bounds", .{option.key});
    try w.print("        {f}: {{\n          \"description\": {f},\n          \"type\": {f}", .{ std.json.fmt(option.key, .{}), std.json.fmt(option.doc, .{}), std.json.fmt(kind, .{}) });
    if (option.minimum) |v| try w.print(",\n          \"minimum\": {d}", .{v});
    if (option.maximum) |v| try w.print(",\n          \"maximum\": {d}", .{v});
    if (option.exclusive_minimum) |v| try w.print(",\n          \"exclusiveMinimum\": {d}", .{v});
    if (option.min_length) |v| try w.print(",\n          \"minLength\": {d}", .{v});
    if (option.pattern) |v| try w.print(",\n          \"pattern\": {f}", .{std.json.fmt(v, .{})});
    if (option.default orelse (if (option.written) option.example else null)) |value| {
        try w.print(",\n          \"default\": {f}", .{Value{ .value = value }});
    }
    if (!option.written) {
        try w.print(",\n          \"examples\": [{f}]", .{Value{ .value = option.example }});
    }
    try w.writeAll("\n        }");
}

const Value = struct {
    value: options.Value,

    pub fn format(self: Value, w: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (self.value) {
            .decimal => |item| {
                if (!std.math.isFinite(item)) assert.panic("example {d} is not finite; use a finite numeric value", .{item});
                try std.json.Stringify.value(item, .{}, w);
            },
            .string => |item| {
                if (!std.unicode.utf8ValidateSlice(item)) assert.panic("the {d}-byte example needs valid UTF-8", .{item.len});
                try std.json.Stringify.value(item, .{}, w);
            },
            inline else => |item| try std.json.Stringify.value(item, .{}, w),
        }
    }
};

/// JSON object for the same typed example the TOML writer shows, relative to a schema property.
pub const CategoryExample = struct {
    category: options.Category,
    skip: usize,

    pub fn format(self: CategoryExample, w: *std.Io.Writer) std.Io.Writer.Error!void {
        if (self.skip > self.category.path.len) assert.panic("an example path cannot skip more than its {d} parts", .{self.category.path.len});
        if (self.category.options.len == 0) assert.panic("a category example must have an option", .{});
        for (self.category.path[self.skip..]) |part| try w.print("{{{f}:", .{std.json.fmt(part, .{})});
        try w.writeByte('{');
        for (self.category.options, 0..) |option, i| {
            if (i > 0) try w.writeByte(',');
            try w.print("{f}:{f}", .{ std.json.fmt(option.key, .{}), Value{ .value = option.example } });
        }
        try w.splatByteAll('}', 1 + self.category.path.len - self.skip);
    }
};
