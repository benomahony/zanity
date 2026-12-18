//! The [infer] and [semantic] tables of zanity.toml: the model servers zanity asks, the names
//! that address them, and how hard it asks. Kept apart from the reader of the rest of the file, as
//! they take only the cursor, the config and the table being read.
const std = @import("std");
const assert = @import("assert.zig");
const toml_values = @import("toml_values.zig");
const Cursor = toml_values.Cursor;
const options = @import("config_options.zig");
const Table = options.Table;
const config_module = @import("config.zig");
const Config = config_module.Config;
const Error = config_module.Error;
const max_concurrency = config_module.max_concurrency;
const max_embed_batch = config_module.max_embed_batch;

/// Reads one setting of the [infer] or [semantic] table, whichever `table` is.
pub fn readServerTable(cursor: *Cursor, config: *Config, table: Table, key: []const u8) Error!void {
    if (table != .infer and table != .semantic) assert.panic("reading '{s}' of [{t}] as a server setting; readSetting() must hand over only [infer] and [semantic] settings", .{ key, table });
    if (key.len == 0) assert.panic("reading an unnamed [{t}] setting; the cursor reads a key before its value", .{table});
    return if (table == .infer) readInferSetting(cursor, config, table, key) else readSemanticSetting(cursor, config, table, key);
}

/// The [infer] settings that name the server, with the punctuation each may hold besides ASCII
/// letters and digits, and an example to show when a value holds anything else.
const ServerForm = struct { target: enum { url, model, api_key_env }, allowed: []const u8, example: []const u8 };
const server_forms = [_]ServerForm{
    .{ .target = .url, .allowed = "-._~:/[]%", .example = options.server_url },
    .{ .target = .model, .allowed = "-._:/", .example = options.server_model },
    .{ .target = .api_key_env, .allowed = "_", .example = options.server_key_env },
};

/// The first byte of `text` that is neither an ASCII letter or digit nor one of `extra`, or null.
/// Only ASCII passes, so no look-alike letter from another script can stand in for one.
fn firstOutside(text: []const u8, extra: []const u8) ?usize {
    if (extra.len == 0) assert.panic("server_forms allows no punctuation in one of its settings; give each entry the characters it allows besides letters and digits", .{});
    const found = for (text, 0..) |c, i| {
        if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, extra, c) == null) break i;
    } else null;
    const at = found orelse return null;
    if (at >= text.len) assert.panic("firstOutside() returned byte {d} of a {d}-byte value; it must return a byte inside the value", .{ at, text.len });
    if (std.ascii.isAlphanumeric(text[at])) assert.panic("firstOutside() returned byte {d}, the letter or digit '{c}'; it must return only a byte outside the allowed set", .{ at, text[at] });
    return at;
}

fn readInferSetting(cursor: *Cursor, config: *Config, table: Table, key: []const u8) Error!void {
    if (table != .infer) assert.panic("reading '{s}' as an [infer] setting outside [infer]; readSetting() must hand over only [infer] settings", .{key});
    const setting = std.meta.stringToEnum(options.InferKey, key) orelse return cursor.fail("'{s}' isn't an [infer] setting; the settings are enabled, url, model, api_key_env, concurrency, threshold and max_request_bytes.", .{key});
    switch (setting) {
        .enabled => config.infer = try toml_values.readBoolean(cursor, key),
        .url, .model, .api_key_env => try readServerSetting(cursor, config, table, key),
        .concurrency => {
            const value = try toml_values.readInteger(cursor, key);
            if (value < 1 or value > max_concurrency) return cursor.fail("concurrency is {d}; it must be between 1 and {d}.", .{ value, max_concurrency });
            config.concurrency = @intCast(value);
        },
        .threshold => {
            const value = try toml_values.readDecimal(cursor, key);
            if (!(value > 0 and value <= 1)) return cursor.fail("threshold is {d}; it must be above 0 and at most 1, such as 0.9 to report only what the model is at least 90% sure of.", .{value});
            config.threshold = value;
        },
        .max_request_bytes => {
            const value = try toml_values.readInteger(cursor, key);
            if (value < 1 or value > std.math.maxInt(u32)) return cursor.fail("max_request_bytes is {d}; it must be between 1 and {d} bytes, such as max_request_bytes = 250000.", .{ value, std.math.maxInt(u32) });
            config.max_request_bytes = @intCast(value);
        },
    }
    if (setting == .concurrency and config.concurrency == null) assert.panic("read [infer] concurrency but stored nothing; its branch of readInferSetting() must store it", .{});
    if (setting == .threshold and config.threshold == null) assert.panic("read [infer] threshold but stored nothing; its branch of readInferSetting() must store it", .{});
    if (setting == .max_request_bytes and config.max_request_bytes == null) assert.panic("read [infer] max_request_bytes but stored nothing; its branch of readInferSetting() must store it", .{});
}

fn readSemanticSetting(cursor: *Cursor, config: *Config, table: Table, key: []const u8) Error!void {
    if (table != .semantic) assert.panic("reading '{s}' as an [semantic] setting outside [semantic]; readSetting() must hand over only [semantic] settings", .{key});
    const SemanticSetting = enum { enabled, url, model, api_key_env, batch, concurrency, @"near-synonym", @"context-outlier", @"semantic-coupling", @"intent-mismatch", @"term-meaning" };
    const setting = std.meta.stringToEnum(SemanticSetting, key) orelse return cursor.fail("'{s}' isn't an [semantic] setting; the settings are enabled, url, model, api_key_env, batch, concurrency, near-synonym, context-outlier, semantic-coupling, intent-mismatch and term-meaning.", .{key});
    switch (setting) {
        .enabled => config.semantic.enabled = try toml_values.readBoolean(cursor, key),
        .url, .model, .api_key_env => try readServerSetting(cursor, config, table, key),
        .batch, .concurrency => {
            const value = try toml_values.readInteger(cursor, key);
            const most: i64 = if (setting == .batch) max_embed_batch else max_concurrency;
            if (value < 1 or value > most) return cursor.fail("{s} is {d}; it must be between 1 and {d}.", .{ key, value, most });
            if (setting == .batch) config.semantic.batch = @intCast(value) else config.semantic.concurrency = @intCast(value);
        },
        inline .@"near-synonym", .@"context-outlier", .@"semantic-coupling", .@"intent-mismatch", .@"term-meaning" => |rule| {
            const value = try toml_values.readDecimal(cursor, key);
            if (!(value > 0 and value <= 1)) return cursor.fail("{s} is {d}; it must be above 0 and at most 1, such as 0.85 to report only scores of 0.85 and up.", .{ key, value });
            @field(config.semantic, @tagName(rule)) = value;
        },
    }
    if (setting == .batch and config.semantic.batch == null) assert.panic("read [semantic] batch but stored nothing; its branch of readSemanticSetting() must store it", .{});
}

/// The [infer] settings naming the server: `url`, `model` and `api_key_env`, each held to the
/// characters its kind of name uses.
fn readServerSetting(cursor: *Cursor, config: *Config, table: Table, key: []const u8) Error!void {
    const text = try toml_values.readString(cursor, key);
    const form = for (server_forms) |f| {
        if (std.mem.eql(u8, @tagName(f.target), key)) break f;
    } else assert.panic("read '{s}' as a server setting; readInferSetting() must hand over only url, model and api_key_env", .{key});
    if (text.len == 0) return cursor.fail("'{s}' is empty; name one, or remove the line to use the default.", .{key});
    if (firstOutside(text, form.allowed)) |i| return cursor.fail("{s} is '{s}', which has '{c}' at byte {d}; use only letters, digits and '{s}', such as \"{s}\".", .{ key, text, text[i], i, form.allowed, form.example });
    if (form.target == .api_key_env and std.ascii.isDigit(text[0])) return cursor.fail("api_key_env is '{s}', which starts with a digit; name an environment variable, such as \"KEV_API_KEY\".", .{text});
    if (form.target == .url) try checkServerUrl(cursor, text);
    const embedding = table == .semantic;
    const slot = switch (form.target) {
        .url => if (embedding) &config.semantic.url else &config.url,
        .model => if (embedding) &config.semantic.model else &config.model,
        .api_key_env => if (embedding) &config.semantic.api_key_env else &config.api_key_env,
    };
    slot.* = text;
    const stored = slot.*;
    if (stored == null or stored.?.ptr != text.ptr) assert.panic("read [infer] {s} = '{s}' but stored something else; readServerSetting() must store the value it read", .{ key, text });
    if (text.len > cursor.bytes.len) assert.panic("read [infer] {s} as {d} bytes from a {d}-byte file; readString() must return part of the file", .{ key, text.len, cursor.bytes.len });
}

/// Refuses a url that isn't http or https, doesn't parse, or names no host, so --infer is
/// only ever pointed at a server it can address.
fn checkServerUrl(cursor: *const Cursor, text: []const u8) Error!void {
    if (!(std.mem.startsWith(u8, text, "http://") or std.mem.startsWith(u8, text, "https://"))) return cursor.fail("url is '{s}'; it must start with http:// or https://, such as \"http://127.0.0.1:8009\".", .{text});
    const uri = std.Uri.parse(text) catch return cursor.fail("url is '{s}', which isn't a URL; write one such as \"http://127.0.0.1:8009\".", .{text});
    const host = uri.host orelse return cursor.fail("url is '{s}', which names no host; write one such as \"http://127.0.0.1:8009\".", .{text});
    if (host.isEmpty()) return cursor.fail("url is '{s}', which names no host; write one such as \"http://127.0.0.1:8009\".", .{text});
    if (firstOutside(text, server_forms[0].allowed) != null) assert.panic("checking url '{s}' before its characters; readServerSetting() must check them first", .{text});
    if (uri.query != null or uri.fragment != null) assert.panic("url '{s}' parsed with a query or fragment though '?' and '#' are refused; keep them out of the url's allowed characters", .{text});
}
