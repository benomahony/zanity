const std = @import("std");
const report_totals_test = @import("report_totals_test.zig");
const zanity_cli = @import("zanity_cli");

test "relaxed CI diagnostics name the setting or flag to change" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const run = try zanity_cli.runBuiltZanityFixture(arena, std.testing.io, .{
        .argv = &.{ "check", "-q", "--plain", "--rules", "relaxed-check", "." },
        .cwd = .{ .path = "tests/golden/project_files/relaxed" },
    });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, run.term);
    try @import("golden_test.zig").expectOutput(run.stdout, &.{
        "remove `--exit-zero` so lint violations make the command fail",
        "remove `|| true` so the command's failure is not masked",
        "set `continue-on-error: false` so a failed step fails the job",
    }, &.{});
}

test "zanity init --yaml writes a config check uses and rejects an ambiguous second format" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "vendor");
    try tmp.dir.writeFile(io, .{ .sub_path = "app.py", .data = "LIMIT = 3\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "vendor/dep.py", .data = "LIMIT = 4\n" });
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    const cwd: std.process.Child.Cwd = .{ .path = work };
    const init = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "init", "--yaml" }, .cwd = cwd });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, init.term);
    const checked = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "." }, .cwd = cwd });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, checked.term);
    try std.testing.expectEqualStrings("zanity: checked 1 file, skipped 1 file, no issues found\n", try report_totals_test.withoutElapsed(arena, checked.stderr));
    const denied = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "init", "--force" }, .cwd = cwd });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 2 }, denied.term);
    try tmp.dir.writeFile(io, .{ .sub_path = "zanity.toml", .data = "[rules]\nselect = [\"all\"]\n" });
    const ambiguous = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "." }, .cwd = cwd });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 2 }, ambiguous.term);
    try std.testing.expect(std.mem.find(u8, ambiguous.stderr, "keep one configuration file") != null);
}

test "zanity check names directory and oversized configuration errors" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    const options: std.process.RunOptions = .{ .argv = &.{ "check", "." }, .cwd = .{ .path = work } };
    try tmp.dir.createDirPath(io, "zanity.yaml");
    const directory = try zanity_cli.runBuiltZanityFixture(arena, io, options);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 2 }, directory.term);
    try std.testing.expect(std.mem.find(u8, directory.stderr, "zanity.yaml: expected a configuration file, found a directory.") != null);
    try tmp.dir.deleteDir(io, "zanity.yaml");
    const too_large = try arena.alloc(u8, (1 << 20) + 1);
    @memset(too_large, ' ');
    try tmp.dir.writeFile(io, .{ .sub_path = "zanity.toml", .data = too_large });
    const oversized = try zanity_cli.runBuiltZanityFixture(arena, io, options);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 2 }, oversized.term);
    try std.testing.expect(std.mem.find(u8, oversized.stderr, "zanity.toml: the configuration file exceeds the 1048576-byte read limit.") != null);
}
