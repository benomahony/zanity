//! The [limits] table end to end: running out of room costs only the name, file or cache entry
//! that needed it, and names the setting to raise.

const std = @import("std");
const assert = @import("assert.zig");
const limit_settings = @import("limit_settings.zig");
const zanity_cli = @import("zanity_cli");
const golden = @import("golden_test.zig");
const session_test = @import("session_test.zig");

/// Checks app.py, holding `source`, under a config file of `settings`.
fn checkUnder(arena: std.mem.Allocator, config: struct { name: []const u8 = "zanity.toml", settings: []const u8 }, source: []const u8) !std.process.RunResult {
    if (source.len == 0) assert.panic("checking an empty app.py; give it code to check", .{});
    if (config.name.len == 0) assert.panic("writing a config file with no name; use one of config.file_names", .{});
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = config.name, .data = config.settings });
    try tmp.dir.writeFile(io, .{ .sub_path = "app.py", .data = source });
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    return zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "-q", "--plain", "." }, .cwd = .{ .path = work } });
}

/// A [limits] table with every setting at the most it may be.
pub fn everyLimitAtMost(arena: std.mem.Allocator) ![]const u8 {
    var settings: std.ArrayList(u8) = .empty;
    try settings.appendSlice(arena, "[limits]\n");
    for (limit_settings.category.options) |option| {
        const most = option.maximum orelse assert.panic("[limits] {s} has no maximum", .{option.key});
        try settings.print(arena, "{s} = {d}\n", .{ option.key, most });
    }
    if (settings.items.len == "[limits]\n".len) assert.panic("[limits] has no settings to raise", .{});
    return settings.items;
}

/// What zanity lsp writes when an editor opens and closes a project of app.py, holding `spin`,
/// under `settings`, sending `extra` before it closes.
fn editUnder(arena: std.mem.Allocator, settings: []const u8, extra: []const u8) ![]const u8 {
    if (settings.len == 0) assert.panic("editing under no settings; pass a zanity.toml", .{});
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "zanity.toml", .data = settings });
    try tmp.dir.writeFile(io, .{ .sub_path = "app.py", .data = spin });
    const root = try tmp.dir.realPathFileAlloc(io, ".", arena);
    const session = try session_test.openAndClose(arena, root);
    var environ = std.process.Environ.Map.init(arena);
    try environ.put("OTEL_SDK_DISABLED", "true");
    const output = try session_test.serve(arena, io, .{ .argv = &.{"lsp"}, .messages = &.{ session[0], session[1], extra, session[2], session[3] }, .environ = &environ, .cwd = root });
    if (output.len == 0) assert.panic("zanity lsp wrote nothing for {s}; initialize always has a reply", .{root});
    return output;
}

const closed_file = "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didClose\",\"params\":{}}";
const findings_published = "\"method\":\"textDocument/publishDiagnostics\"";

const sixteen_words = "a_b_c_d_e_f_g_h_i_j_k_l_m_n_o_p_";
const long_name = "def " ++ sixteen_words ++ sixteen_words ++ sixteen_words ++ sixteen_words ++ "end():\n    return 1\n";
const spin = "def spin():\n    while True:\n        pass\n";

test "a name with too many words is left out of name-drift, and the rest of the run is reported with the setting to raise" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const skipped = try checkUnder(arena, .{ .settings = "" }, spin ++ "\n\n" ++ long_name);
    try std.testing.expect(std.mem.find(u8, skipped.stdout, "rule=\"empty-block\"") != null);
    try std.testing.expect(std.mem.find(u8, skipped.stderr, "name-drift skipped 1 name with more than 64 words, the first at app.py:6. Raise name_words under [limits] in zanity.toml; it is 64 by default.") != null);
    const raised = try checkUnder(arena, .{ .settings = "[limits]\nname_words = 128\n" }, long_name);
    try std.testing.expect(std.mem.find(u8, raised.stderr, "in 1 of 1 file") != null);
    try std.testing.expectEqual(null, std.mem.find(u8, raised.stderr, "skipped"));
    const yaml = try checkUnder(arena, .{ .name = "zanity.yaml", .settings = "limits:\n  name_words: 128\n" }, long_name);
    try std.testing.expect(std.mem.find(u8, yaml.stderr, "in 1 of 1 file") != null);
    try std.testing.expectEqual(null, std.mem.find(u8, yaml.stderr, "skipped"));
}

test "a file past file_bytes is an oversized-file error whose fix names the setting" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const run = try checkUnder(arena_state.allocator(), .{ .settings = "[limits]\nfile_bytes = 16\n" }, spin);
    try std.testing.expect(std.mem.find(u8, run.stdout, "rule=\"oversized-file\"") != null);
    try std.testing.expect(std.mem.find(u8, run.stdout, "Raise file_bytes under [limits]") != null);
}

test "a file whose analysis is too large to cache is still reported, and named with the setting" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const run = try checkUnder(arena_state.allocator(), .{ .settings = "[limits]\nanalysis_bytes = 64\n" }, spin);
    try std.testing.expect(std.mem.find(u8, run.stdout, "rule=\"empty-block\"") != null);
    try std.testing.expect(std.mem.find(u8, run.stderr, "the analysis of app.py is too large to cache, so every run checks it again. Raise analysis_bytes under [limits]") != null);
}

test "every limit at its most still starts and checks" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const run = try checkUnder(arena, .{ .settings = try everyLimitAtMost(arena) }, spin);
    try std.testing.expect(std.mem.find(u8, run.stderr, "in 1 of 1 file") != null);
    try std.testing.expect(std.mem.find(u8, run.stdout, "rule=\"empty-block\"") != null);
}

test "a limit that is 0, past its most or unknown is refused, and says what is allowed" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const zero = try checkUnder(arena, .{ .settings = "[limits]\ndepth = 0\n" }, spin);
    try std.testing.expect(std.mem.find(u8, zero.stderr, "depth is 0; it must be between 1 and 32768") != null);
    const past = try checkUnder(arena, .{ .settings = "[limits]\nname_words = 513\n" }, spin);
    try std.testing.expect(std.mem.find(u8, past.stderr, "name_words is 513; it must be between 1 and 512") != null);
    const unknown = try checkUnder(arena, .{ .settings = "[limits]\nwords = 5\n" }, spin);
    try std.testing.expect(std.mem.find(u8, unknown.stderr, "'words' isn't a [limits] setting; the settings are file_bytes") != null);
}

test "an editor check past a limit names the setting to raise and keeps the session open" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for ([_][]const u8{ "editor_findings", "editor_text_bytes" }) |key| {
        const output = try editUnder(arena, try std.fmt.allocPrint(arena, "[limits]\n{s} = 1\n", .{key}), closed_file);
        try golden.expectOutput(output, &.{ "\"method\":\"window/showMessage\"", try std.fmt.allocPrint(arena, "Raise {s} under [limits]", .{key}), "Then restart the language server.", "\"id\":2" }, &.{findings_published});
    }
}

test "an editor message past editor_message_bytes is refused and the ones after it are answered" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const filler = try arena.alloc(u8, 5000);
    @memset(filler, 'x');
    const long = try std.fmt.allocPrint(arena, "{{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didChange\",\"params\":\"{s}\"}}", .{filler});
    const output = try editUnder(arena, "[limits]\neditor_message_bytes = 4096\n", long);
    try golden.expectOutput(output, &.{ findings_published, "The message is longer than the 4096 bytes", "Raise editor_message_bytes under [limits]", "\"id\":2" }, &.{});
}

test "the language server starts and checks with every limit at its most" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    try golden.expectOutput(try editUnder(arena, try everyLimitAtMost(arena), closed_file), &.{findings_published}, &.{"\"method\":\"window/showMessage\""});
}
