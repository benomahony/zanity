//! The [limits] table end to end: a run that runs out of room names the setting to raise, and
//! raising it lets the run finish.

const std = @import("std");
const assert = @import("assert.zig");
const limit_settings = @import("limit_settings.zig");
const zanity_cli = @import("zanity_cli");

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

const sixteen_words = "a_b_c_d_e_f_g_h_i_j_k_l_m_n_o_p_";
const long_name = "def " ++ sixteen_words ++ sixteen_words ++ sixteen_words ++ sixteen_words ++ "end():\n    return 1\n";
const spin = "def spin():\n    while True:\n        pass\n";

test "a name with too many words names the setting to raise, and raising it lets the run finish" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const stopped = try checkUnder(arena, .{ .settings = "" }, long_name);
    try std.testing.expect(stopped.term.exited != 0);
    try std.testing.expect(std.mem.find(u8, stopped.stderr, "more words in one name than zanity has room for") != null);
    try std.testing.expect(std.mem.find(u8, stopped.stderr, "Raise name_words under [limits] in zanity.toml; it is 64 by default.") != null);
    const raised = try checkUnder(arena, .{ .settings = "[limits]\nname_words = 128\n" }, long_name);
    try std.testing.expect(std.mem.find(u8, raised.stderr, "in 1 of 1 file") != null);
    const yaml = try checkUnder(arena, .{ .name = "zanity.yaml", .settings = "limits:\n  name_words: 128\n" }, long_name);
    try std.testing.expect(std.mem.find(u8, yaml.stderr, "in 1 of 1 file") != null);
}

test "a file past file_bytes is an oversized-file error whose fix names the setting" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const run = try checkUnder(arena_state.allocator(), .{ .settings = "[limits]\nfile_bytes = 16\n" }, spin);
    try std.testing.expect(std.mem.find(u8, run.stdout, "rule=\"oversized-file\"") != null);
    try std.testing.expect(std.mem.find(u8, run.stdout, "Raise file_bytes under [limits]") != null);
}

test "a file whose analysis is too large to cache is named, with the setting" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const run = try checkUnder(arena_state.allocator(), .{ .settings = "[limits]\nanalysis_bytes = 64\n" }, spin);
    try std.testing.expect(run.term.exited != 0);
    try std.testing.expect(std.mem.find(u8, run.stderr, "app.py has more bytes in one file's cached analysis than zanity has room for") != null);
    try std.testing.expect(std.mem.find(u8, run.stderr, "Raise analysis_bytes under [limits]") != null);
}

test "every limit at its most still starts and checks" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var settings: std.ArrayList(u8) = .empty;
    try settings.appendSlice(arena, "[limits]\n");
    for (limit_settings.category.options) |option| try settings.print(arena, "{s} = {d}\n", .{ option.key, option.maximum.? });
    const run = try checkUnder(arena, .{ .settings = settings.items }, spin);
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
