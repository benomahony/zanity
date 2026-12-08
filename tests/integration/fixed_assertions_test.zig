const std = @import("std");
const zanity_cli = @import("zanity_cli");

test "--fix writes Lua assertion messages that run: a holding assertion passes and a failing one names its values" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "assertions.lua", .data = @embedFile("lua_assertions") });
    const work = try tmp.dir.realPathFileAlloc(io, ".", arena);
    const fixed = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "--fix", "--rules", "assertion-message", "assertions.lua" }, .cwd = .{ .path = work } });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, fixed.term);

    // Run the checked-in probe from the repository, passing the isolated output as data.
    var probe = try std.process.spawn(io, .{ .argv = &.{ "./tests/fixtures/behaviour/fixed_assertions.lua", work } });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, try probe.wait(io));
}

test "--fix leaves a Python assertion's failure and property reads unchanged" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const name = "assertions.py";
    const source = try std.Io.Dir.cwd().readFileAlloc(io, "tests/fixtures/behaviour/assertion_failure.py.txt", arena, .limited(16 * 1024));
    try tmp.dir.writeFile(io, .{ .sub_path = name, .data = source });
    const work = try tmp.dir.realPathFileAlloc(io, ".", arena);
    const fixed = try zanity_cli.runBuiltZanityFixture(arena, io, .{
        .argv = &.{ "check", "--fix", "--fail-on", "warning", "--rules", "assertion-message", name },
        .cwd = .{ .path = work },
    });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 1 }, fixed.term);
    try std.testing.expectEqualStrings(source, try tmp.dir.readFileAlloc(io, name, arena, .limited(16 * 1024)));
    const output = try std.fs.path.join(arena, &.{ work, name });
    var probe = try std.process.spawn(io, .{ .argv = &.{ "./tests/fixtures/behaviour/python_assertion_probe.py", output } });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, try probe.wait(io));
}
