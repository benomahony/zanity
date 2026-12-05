//! The [infer] settings as a person reads them, in the zanity.toml that zanity init writes and in
//! the schema an editor checks it against. infer.zig holds the defaults; this says what each means.

const std = @import("std");
const assert = @import("assert.zig");
const config = @import("config.zig");
const infer = @import("infer.zig");

/// One [infer] setting, as both zanity init's commented zanity.toml and the schema show it.
pub const InferSetting = struct {
    key: []const u8,
    /// What the setting does: a comment in zanity init's file and the description in the schema.
    note: []const u8,
    /// The values allowed, which zanity init adds to the note and the schema states as facets.
    range: []const u8 = "",
    /// The value zanity init shows.
    example: []const u8,
    /// Whether zanity init writes the setting, or shows it commented out because its default is
    /// usually right.
    written: bool = false,
    /// The JSON schema's facets after the description, one per line.
    schema: []const []const u8,
};

/// The [infer] settings, each described once, so adding one here adds it to zanity init's file
/// and to the schema alike.
pub const infer_settings = [_]InferSetting{
    .{ .key = "enabled", .note = "Whether every check asks the model, as if run with --infer.", .example = "true", .schema = &.{ "\"type\": \"boolean\"", "\"default\": false" } },
    .{ .key = "url", .note = "The System One server to ask, such as a local Kev. Defaults to TYPESAFE_BASE_URL, then TypeSafe's API.", .example = "\"http://127.0.0.1:8009\"", .schema = &.{ "\"type\": \"string\"", "\"pattern\": \"^https?://\"", "\"examples\": [\"http://127.0.0.1:8009\"]" } },
    .{ .key = "model", .note = "The model to ask. Defaults to TYPESAFE_DEFAULT_MODEL, then jev-latest.", .example = "\"kev-latest\"", .schema = &.{ "\"type\": \"string\"", "\"minLength\": 1", "\"examples\": [\"kev-latest\"]" } },
    .{ .key = "api_key_env", .note = "The environment variable holding the API key, which only TypeSafe's API requires. Defaults to TYPESAFE_API_KEY.", .example = "\"KEV_API_KEY\"", .schema = &.{ "\"type\": \"string\"", "\"minLength\": 1" } },
    .{ .key = "concurrency", .note = "Requests sent to the model at once.", .range = std.fmt.comptimePrint("From 1 to {d}.", .{config.max_concurrency}), .example = std.fmt.comptimePrint("{d}", .{infer.default_concurrency}), .written = true, .schema = &.{ "\"type\": \"integer\"", "\"minimum\": 1", std.fmt.comptimePrint("\"maximum\": {d}", .{config.max_concurrency}), std.fmt.comptimePrint("\"default\": {d}", .{infer.default_concurrency}) } },
    .{ .key = "threshold", .note = "How sure the model must be for a judgement to become a finding: 0.9 reports only what it is at least 90% sure of, and a lower value reports more.", .range = "Above 0 and at most 1.", .example = std.fmt.comptimePrint("{d}", .{infer.default_threshold}), .written = true, .schema = &.{ "\"type\": \"number\"", "\"exclusiveMinimum\": 0", "\"maximum\": 1", std.fmt.comptimePrint("\"default\": {d}", .{infer.default_threshold}) } },
};

/// Writes every [infer] setting with `writeSetting`, telling it which is last, so zanity init and
/// the schema list the same settings in the same order and differ only in how each is written.
pub fn writeInferSettings(w: *std.Io.Writer, comptime writeSetting: fn (*std.Io.Writer, InferSetting, bool) anyerror!void) !void {
    for (infer_settings, 0..) |setting, i| {
        if (setting.key.len == 0 or setting.note.len == 0) assert.panic("[infer] setting {d} has key '{s}' and note '{s}'; give every setting both", .{ i, setting.key, setting.note });
        if (std.mem.indexOfScalar(u8, setting.note, '"') != null) assert.panic("the note for [infer] {s} holds a double quote, which the schema writes unescaped; reword it", .{setting.key});
        try writeSetting(w, setting, i + 1 == infer_settings.len);
    }
}
