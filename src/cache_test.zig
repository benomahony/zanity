const std = @import("std");
const Io = std.Io;
const paths = @import("paths");
const assert = @import("assert.zig");
/// The exit status zclig gives a command that failed on input or output.
const io_status = 74;

fn checkWithStore(arena: std.mem.Allocator, work: []const u8, store_path: []const u8) !std.process.RunResult {
    const exe = try Io.Dir.cwd().realPathFileAlloc(std.testing.io, paths.zanity, arena);
    if (!std.fs.path.isAbsolute(exe) or !std.fs.path.isAbsolute(work)) assert.panic("checking {s} with {s}; resolve both to absolute paths first", .{ work, exe });
    var environ = std.process.Environ.Map.init(arena);
    try environ.put("OTEL_SDK_DISABLED", "true");
    try environ.put("ZANITY_STORE", store_path);
    return std.process.run(arena, std.testing.io, .{ .argv = &.{ exe, "check", "--no-color", "--plain", "." }, .cwd = .{ .path = work }, .environ_map = &environ });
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
    const stored = try checkWithStore(arena, work, store_path);
    if (stored.term != .exited or stored.term.exited > 1) std.debug.print("the first check failed: {s}\n", .{stored.stderr});
    try std.testing.expect(stored.term == .exited and stored.term.exited <= 1);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "work/a.py", .data = "def second(y):\n    return y\n" });
    var store_file = try tmp.dir.openFile(std.testing.io, "store.db", .{});
    try store_file.setPermissions(std.testing.io, .fromMode(0o444));
    store_file.close(std.testing.io);
    const refused = try checkWithStore(arena, work, store_path);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = io_status }, refused.term);
    try std.testing.expect(std.mem.indexOf(u8, refused.stderr, "Could not use the analysis cache for a.py") != null);
}

test "canonical HTTP resolves imports, exempts the wrapper and invalidates cached findings on policy changes" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    try tmp.dir.createDirPath(io, "work/app");
    try tmp.dir.createDirPath(io, "work/outside");
    const work = try tmp.dir.realPathFileAlloc(io, "work", arena);
    const store_path = try std.fs.path.join(arena, &.{ try tmp.dir.realPathFileAlloc(io, ".", arena), "store.db" });
    const source =
        \\import requests as req
        \\from httpx import get as raw_get
        \\from app.http import get as approved
        \\def fetch(url):
        \\    req.get(url)
        \\    raw_get(url)
        \\    approved(url)
        \\def same_name(req, raw_get, url):
        \\    req.get(url)
        \\    raw_get(url)
        \\
    ;
    try tmp.dir.writeFile(io, .{ .sub_path = "work/app/orders.py", .data = source });
    try tmp.dir.writeFile(io, .{ .sub_path = "work/app/http.py", .data = source });
    try tmp.dir.writeFile(io, .{ .sub_path = "work/outside/example.py", .data = source });
    const settings = "work/zanity.toml";
    const policy =
        \\rules = ["boundary-bypass"]
        \\[canonical.http]
        \\use = "app.http.get"
        \\include = "app/**"
        \\wrapper = "app/http.py"
        \\
    ;
    const enabled = policy ++ "forbid = [\"requests\", \"httpx.get\"]\n";
    try tmp.dir.writeFile(io, .{ .sub_path = settings, .data = enabled });
    const routed = try checkWithStore(arena, work, store_path);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, routed.term);
    try std.testing.expect(std.mem.indexOf(u8, routed.stdout, "path=\"app/orders.py\"\tline=5\t") != null);
    try std.testing.expect(std.mem.indexOf(u8, routed.stdout, "path=\"app/orders.py\"\tline=6\t") != null);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, routed.stdout, "boundary-bypass"));
    try std.testing.expect(std.mem.indexOf(u8, routed.stdout, "Use 'app.http.get' instead of 'httpx.get'") != null);
    try tmp.dir.writeFile(io, .{ .sub_path = settings, .data = policy });
    const cleared = try checkWithStore(arena, work, store_path);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, cleared.term);
    try std.testing.expectEqual(@as(usize, 0), std.mem.count(u8, cleared.stdout, "boundary-bypass"));
}
