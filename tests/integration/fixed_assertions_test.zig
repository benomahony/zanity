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
