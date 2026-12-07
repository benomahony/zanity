const std = @import("std");
const Io = std.Io;
const paths = @import("paths");
const assert = @import("assert.zig");
/// The exit status zclig gives a command that failed on input or output.
const io_status = 74;

fn checkWithStore(arena: std.mem.Allocator, work: []const u8, store_path: []const u8, format: enum { plain, agent }) !std.process.RunResult {
    const exe = try Io.Dir.cwd().realPathFileAlloc(std.testing.io, paths.zanity, arena);
    if (!std.fs.path.isAbsolute(exe) or !std.fs.path.isAbsolute(work)) assert.panic("checking {s} with {s}; resolve both to absolute paths first", .{ work, exe });
    var environ = std.process.Environ.Map.init(arena);
    try environ.put("OTEL_SDK_DISABLED", "true");
    try environ.put("ZANITY_STORE", store_path);
    const argv: []const []const u8 = switch (format) {
        .plain => &.{ exe, "check", "--no-color", "." },
        .agent => &.{ exe, "check", "--no-color", "--agent", "--all", "." },
    };
    return std.process.run(arena, std.testing.io, .{ .argv = argv, .cwd = .{ .path = work }, .environ_map = &environ });
}

test "a check whose analysis cache can't be written fails and says why" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(std.testing.io, "work");
    const work = try tmp.dir.realPathFileAlloc(std.testing.io, "work", arena);
    const store_path = try std.fs.path.join(arena, &.{ try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena), "store.db" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "work/a.py", .data = "def first(x):\n    return x\n" });
    const stored = try checkWithStore(arena, work, store_path, .plain);
    if (stored.term != .exited or stored.term.exited > 1) std.debug.print("the first check failed: {s}\n", .{stored.stderr});
    try std.testing.expect(stored.term == .exited and stored.term.exited <= 1);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "work/a.py", .data = "def second(y):\n    return y\n" });
    var store_file = try tmp.dir.openFile(std.testing.io, "store.db", .{});
    try store_file.setPermissions(std.testing.io, .fromMode(0o444));
    store_file.close(std.testing.io);
    const refused = try checkWithStore(arena, work, store_path, .plain);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = io_status }, refused.term);
    try std.testing.expect(std.mem.indexOf(u8, refused.stderr, "Could not use the analysis cache for a.py") != null);
}

test "failure policy changes apply to reused analysis and nested paths can opt out" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "work/strict/legacy");
    try tmp.dir.createDirPath(io, "work/.git");
    const work = try tmp.dir.realPathFileAlloc(io, "work", arena);
    const store = try std.fs.path.join(arena, &.{ try tmp.dir.realPathFileAlloc(io, ".", arena), "store.db" });
    const source = "def load_records():\n    try:\n        return read_records()\n    except OSError:\n        return []\n";
    try tmp.dir.writeFile(io, .{ .sub_path = "work/strict/records.py", .data = source });
    try tmp.dir.writeFile(io, .{ .sub_path = "work/strict/legacy/records.py", .data = source });

    const absent = try checkWithStore(arena, work, store, .agent);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, absent.term);
    try std.testing.expectEqual(@as(usize, 0), std.mem.count(u8, absent.stdout, "ambiguous-failure-value"));

    const config = "work/zanity.toml";
    try tmp.dir.writeFile(io, .{ .sub_path = config, .data =
        \\[paths."strict/**"]
        \\failure_policy = "propagate"
        \\[paths."strict/legacy/**"]
        \\failure_policy = "allow"
        \\
    });
    const opted_in = try checkWithStore(arena, work, store, .agent);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, opted_in.term);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, opted_in.stdout, "ambiguous-failure-value"));
    try std.testing.expect(std.mem.indexOf(u8, opted_in.stdout, "strict/records.py") != null);
    try std.testing.expect(std.mem.indexOf(u8, opted_in.stderr, "reused cached deterministic analysis for 2 of 2 source files") != null);

    try tmp.dir.writeFile(io, .{ .sub_path = config, .data =
        \\[paths."strict/**"]
        \\failure_policy = "allow"
        \\[paths."strict/legacy/**"]
        \\failure_policy = "propagate"
        \\
    });
    const reversed = try checkWithStore(arena, work, store, .agent);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, reversed.term);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, reversed.stdout, "ambiguous-failure-value"));
    try std.testing.expect(std.mem.indexOf(u8, reversed.stdout, "legacy/records.py") != null);
    try std.testing.expect(std.mem.indexOf(u8, reversed.stderr, "reused cached deterministic analysis for 2 of 2 source files") != null);
}
