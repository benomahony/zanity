const std = @import("std");
const zclig = @import("zclig");
const collect = @import("collect.zig");
const Workspace = @import("workspace.zig").Workspace;
const workspace_init = @import("workspace_init.zig");

test "discovery only charges checked files to the source-file budget" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(io, ".git", .default_dir);
    try tmp.dir.writeFile(io, .{ .sub_path = ".gitignore", .data = "ignored.py\n" });
    for ([_][]const u8{ "one.txt", "two.txt", "three.txt", "four.txt", "ignored.py", "source.py" }) |name| {
        try tmp.dir.writeFile(io, .{ .sub_path = name, .data = "" });
    }
    const dir = try tmp.dir.realPathFileAlloc(io, ".", arena);
    const ws = try workspaceWithFileLimit(arena, io, 2);
    var output_buffer: [256]u8 = undefined;
    var output = std.Io.Writer.fixed(&output_buffer);
    const stream: zclig.Stream = .{ .writer = &output };
    var ctx: zclig.Context = .{ .allocator = arena, .runtime = .{ .out = stream, .err = stream }, .format = .plain };
    try collect.collect(&ctx, ws, dir);
    try std.testing.expectEqual(@as(usize, 1), ws.files.len);
    try std.testing.expectEqualStrings(try std.fs.path.join(arena, &.{ dir, "source.py" }), ws.files.items()[0]);
    try std.testing.expectEqual(@as(usize, 1), ws.dirs.len);
}

test "discovery fails when checked files exceed the source-file budget" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "first.py", .data = "" });
    try tmp.dir.writeFile(io, .{ .sub_path = "second.py", .data = "" });
    const dir = try tmp.dir.realPathFileAlloc(io, ".", arena);
    const ws = try workspaceWithFileLimit(arena, io, 1);
    var output_buffer: [256]u8 = undefined;
    var output = std.Io.Writer.fixed(&output_buffer);
    const stream: zclig.Stream = .{ .writer = &output };
    var ctx: zclig.Context = .{ .allocator = arena, .runtime = .{ .out = stream, .err = stream }, .format = .plain };
    try std.testing.expectError(error.LimitExceeded, collect.collect(&ctx, ws, dir));
    try std.testing.expectEqual(@as(usize, 1), ws.files.len);
}

fn workspaceWithFileLimit(arena: std.mem.Allocator, io: std.Io, files: u32) !*Workspace {
    return workspace_init.initWorkspace(Workspace, arena, io, .{
        .files = files,
        .file_bytes = 4096,
        .findings = 64,
        .text_bytes = 65536,
        .definitions = 64,
        .functions = 64,
        .calls = 64,
        .references = 64,
        .edges = 64,
        .imports = 64,
        .analysis_bytes = 4096,
    });
}
