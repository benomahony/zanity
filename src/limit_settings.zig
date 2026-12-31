//! The [limits] table of zanity.toml: how much of each thing zanity reserves room for at startup.
//! Each setting raises or lowers the memory.Limits field of the same name, and lists the
//! descriptions a full buffer reports, so running out of room names the setting to raise.

const std = @import("std");
const assert = @import("assert.zig");
const memory = @import("memory.zig");
const toml_values = @import("toml_values.zig");
const options = @import("config_options.zig");
const config = @import("config.zig");

/// How many times its default a limit may be. Room is reserved, not filled, so raising one costs
/// address space; past this, reserving it can fail on an ordinary machine.
const max_growth = 8;
const defaults: memory.Limits = .{};

/// The most findings [limits] lets one editor check hold.
pub const max_editor_findings = defaults.editor_findings * max_growth;
/// The longest message [limits] lets an editor send, in bytes.
pub const max_editor_message_bytes = defaults.editor_message_bytes * max_growth;

const Setting = struct {
    key: std.meta.FieldEnum(memory.Limits),
    doc: []const u8,
    covers: []const []const u8,
};

const settings = [_]Setting{
    .{ .key = .file_bytes, .doc = "The largest source file checked, in bytes. A larger one is an oversized-file error.", .covers = &.{ "bytes in one file", "bytes in one fixed file" } },
    .{ .key = .analysis_bytes, .doc = "Room for one file's analysis as it is cached, in bytes. Generated and minified files need the most.", .covers = &.{"bytes in one file's cached analysis"} },
    .{ .key = .captures, .doc = "Syntax nodes the rules look at in one file.", .covers = &.{ "captured nodes in one file", "calls in one file" } },
    .{ .key = .depth, .doc = "How deeply syntax may nest in one file.", .covers = &.{ "nested constructs in one file", "constructs opened per syntax node in one file", "nested statements in one file", "syntax nodes on the walk's path in one file", "ancestors of one syntax node" } },
    .{ .key = .per_file, .doc = "Room in one file for each kind of thing counted on its own, such as findings, parameters, assignments and distinct names.", .covers = &.{ "captures in one query match", "top-level imports in one file", "members read through a name in one file", "distinct names in one file", "distinct places names are referred to from in one file", "file-private definitions in one file", "findings in one file", "suppression comments in one file", "suppressed rule names in one file", "parameters in one file", "weak assertions in one file", "local names in one file", "declared names in one file", "unqualified calls in one file", "async functions in one file", "calls made as statements in one file", "repeatable expressions in one function", "assignments in one file" } },
    .{ .key = .name_words, .doc = "Words in one name, as retryFailedPayment has three.", .covers = &.{"words in one name"} },
    .{ .key = .files, .doc = "Files, and directories, in one run.", .covers = &.{ "files", "directories" } },
    .{ .key = .findings, .doc = "Findings in one run.", .covers = &.{ "findings across all files", "uses of names to rename", "findings and absent baseline entries" } },
    .{ .key = .text_bytes, .doc = "Names, paths and messages kept in one run, in bytes.", .covers = &.{ "bytes of message text", "bytes of names and paths" } },
    .{ .key = .definitions, .doc = "Definitions in one run.", .covers = &.{ "definitions across all files", "fields across all files", "interfaces and abstract types across all files", "implemented interfaces across all files", "spellings of one concept", "kinds of one concept", "unmarked spellings of one concept" } },
    .{ .key = .functions, .doc = "Functions in one run.", .covers = &.{ "functions across all files", "functions with error messages across all files", "functions to ask TypeSafe about", "function shapes across all files", "request handlers that start no span across all files", "request handlers registered by name across all files", "files that trace or register instrumentation" } },
    .{ .key = .calls, .doc = "Calls in one run.", .covers = &.{"calls across all files"} },
    .{ .key = .references, .doc = "Distinct names each file refers to, added up over the run.", .covers = &.{ "names referred to across all files", "names functions use across all files", "names types hold across all files", "functions passed as values across all files" } },
    .{ .key = .edges, .doc = "Functions each call could reach, added up over the run.", .covers = &.{"call edges across all files"} },
    .{ .key = .imports, .doc = "Top-level imports in one run.", .covers = &.{"top-level imports across all files"} },
    .{ .key = .questions, .doc = "Questions --infer asks in one run.", .covers = &.{"questions --infer asks in one run"} },
    .{ .key = .infer_bytes, .doc = "Source and requests --infer sends in one run, in bytes.", .covers = &.{"bytes of --infer requests"} },
    .{ .key = .embeddings, .doc = "Texts --semantic embeds in one run: names, docstrings and function bodies.", .covers = &.{ "texts to embed", "functions to embed", "names to embed", "texts the store has no vector for" } },
    .{ .key = .embedding_values, .doc = "Numbers in the vectors --semantic compares in one run: the texts it embeds times the length of the model's vectors.", .covers = &.{"vector values to compare"} },
    .{ .key = .embedding_text_bytes, .doc = "Text --semantic embeds in one run, in bytes.", .covers = &.{"bytes of text to embed"} },
    .{ .key = .editor_message_bytes, .doc = "The largest message zanity lsp reads or sends, in bytes. An editor sends a whole file in one.", .covers = &.{"bytes in one message to or from the editor"} },
    .{ .key = .editor_text_bytes, .doc = "Room for the findings of one zanity lsp check and the source of the files they are in, in bytes.", .covers = &.{ "bytes of sources and paths in one editor check", "bytes of findings in one editor check" } },
    .{ .key = .editor_findings, .doc = "Findings in one zanity lsp check.", .covers = &.{ "findings in one editor check", "fixes in one file", "edits fix-all makes in one file", "findings fix-all fixes in one file" } },
    .{ .key = .editor_files, .doc = "Files with findings in one zanity lsp check, and files edited since it.", .covers = &.{ "files with findings in one editor check", "files edited since the last check" } },
    .{ .key = .editor_actions, .doc = "Code actions zanity lsp offers at once.", .covers = &.{"code actions in one answer"} },
    .{ .key = .editor_flags, .doc = "Findings flagged as false positives in one zanity lsp session.", .covers = &.{"findings flagged in one session"} },
};

pub const category: options.Category = .{
    .path = &.{@tagName(options.Table.limits)},
    .doc = "How much zanity reserves room for at startup. Raise one when zanity says it ran out; the memory is only used if it is needed.",
    .options = blk: {
        var described: [settings.len]options.Option = undefined;
        for (settings, &described) |setting, *option| {
            const default: u32 = @field(defaults, @tagName(setting.key));
            option.* = .{ .key = @tagName(setting.key), .doc = setting.doc, .example = .{ .integer = default * 2 }, .default = .{ .integer = default }, .minimum = 1, .maximum = default * max_growth };
        }
        const finished = described;
        break :blk &finished;
    },
};

/// What to do when zanity runs out of `what`, as memory.exceededLimit() names it: the setting to
/// raise, or null when no setting changes it. Its text is fixed, as there may be no room for more.
pub fn adviceFor(what: []const u8) ?[]const u8 {
    if (what.len == 0) assert.panic("asked which setting raises an unnamed limit; memory.exceededLimit() names the one that ran out", .{});
    inline for (settings) |setting| for (setting.covers) |covered| {
        if (covered.len == 0) assert.panic("[limits] {t} covers an unnamed limit; list what its buffers are described as", .{setting.key});
        if (std.mem.eql(u8, covered, what)) return comptime std.fmt.comptimePrint("Raise {t} under [limits] in zanity.toml; it is {d} by default. Generated, vendored or minified files belong in exclude instead.", .{ setting.key, @field(defaults, @tagName(setting.key)) });
    };
    return null;
}

/// Reads one setting of the [limits] table.
pub fn readLimit(cursor: *toml_values.Cursor, limits: *memory.Limits, key: []const u8) config.Error!void {
    if (key.len == 0) assert.panic("reading an unnamed [limits] setting; the cursor reads a key before its value", .{});
    inline for (settings) |setting| if (std.mem.eql(u8, @tagName(setting.key), key)) {
        const value = try toml_values.readInteger(cursor, key);
        const most = comptime @field(defaults, @tagName(setting.key)) * max_growth;
        if (value < 1 or value > most) return cursor.fail("{s} is {d}; it must be between 1 and {d}, {d} times its default.", .{ key, value, most, max_growth });
        @field(limits, @tagName(setting.key)) = @intCast(value);
        switch (setting.key) {
            .analysis_bytes => limits.store_bytes = storeRoom(limits.analysis_bytes),
            .editor_message_bytes => limits.editor_parse_bytes = defaults.editor_parse_bytes / defaults.editor_message_bytes * limits.editor_message_bytes,
            .editor_text_bytes => limits.editor_check_bytes = defaults.editor_check_bytes / defaults.editor_text_bytes * limits.editor_text_bytes,
            else => {},
        }
        return;
    };
    if (adviceFor(key) != null) assert.panic("'{s}' is both a setting and what a full buffer reports; describe the buffer in words", .{key});
    return cursor.fail("'{s}' isn't a [limits] setting; the settings are " ++ names ++ ".", .{key});
}

const names = blk: {
    var joined: []const u8 = @tagName(settings[0].key);
    for (settings[1..], 2..) |setting, n| joined = joined ++ (if (n == settings.len) " and " else ", ") ++ @tagName(setting.key);
    break :blk joined;
};

/// SQLite's heap for analyses of up to `analysis_bytes`: it keeps the default's proportion, as a
/// row has to fit in the heap to be written, and never drops below the default.
fn storeRoom(analysis_bytes: u32) usize {
    const proportion = defaults.store_bytes / defaults.analysis_bytes;
    if (proportion == 0) assert.panic("SQLite's heap of {d} bytes is smaller than one analysis of {d}", .{ defaults.store_bytes, defaults.analysis_bytes });
    const room = @min(std.math.maxInt(c_int), @max(defaults.store_bytes, proportion * analysis_bytes));
    if (room < defaults.store_bytes) assert.panic("SQLite's heap shrank to {d} bytes from {d}", .{ room, defaults.store_bytes });
    return room;
}
