//! A repository of one Python file in a temporary directory, for end-to-end tests to check.
const std = @import("std");
const assert = @import("assert.zig");
const zanity_cli = @import("zanity_cli");

/// The most flags a test passes to one check.
pub const max_flags = 8;

/// A repository with one directory, sub, that checks run in.
pub const Repository = struct {
    tmp: std.testing.TmpDir,
    arena: std.mem.Allocator,
    work: []const u8,
    /// The rule its checks run.
    rule: []const u8,

    pub fn initRepository(arena: std.mem.Allocator, rule: []const u8, source: []const u8) !Repository {
        if (source.len == 0) assert.panic("a repository whose a.py is empty has nothing to report", .{});
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();
        try tmp.dir.createDirPath(std.testing.io, ".git");
        try tmp.dir.createDirPath(std.testing.io, "sub");
        const work = try tmp.dir.realPathFileAlloc(std.testing.io, "sub", arena);
        if (!std.fs.path.isAbsolute(work)) assert.panic("the repository is at the relative path {s}", .{work});
        const repository: Repository = .{ .tmp = tmp, .arena = arena, .work = work, .rule = rule };
        try repository.write(source);
        return repository;
    }

    pub fn write(self: *const Repository, source: []const u8) !void {
        if (self.work.len == 0) assert.panic("writing a.py to no repository", .{});
        if (source.len == 0) assert.panic("writing an empty a.py; give it source to check", .{});
        try self.tmp.dir.writeFile(std.testing.io, .{ .sub_path = "sub/a.py", .data = source });
    }

    /// Checks sub, with a store of its own, and expects the exit status given.
    pub fn check(self: *const Repository, flags: []const []const u8, status: u8) !std.process.RunResult {
        if (flags.len > max_flags) assert.panic("{d} flags, past the {d} these tests need", .{ flags.len, max_flags });
        if (status > 2) assert.panic("expected exit status {d}; a check exits with 0, 1 or 2 here", .{status});
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.appendSlice(self.arena, &.{ "check", ".", "--rules", self.rule });
        try argv.appendSlice(self.arena, flags);
        var environ = std.process.Environ.Map.init(self.arena);
        try environ.put("ZANITY_STORE", try std.fs.path.join(self.arena, &.{ self.work, "store.sqlite" }));
        const run = try zanity_cli.runBuiltZanityFixture(self.arena, std.testing.io, .{ .argv = argv.items, .cwd = .{ .path = self.work }, .environ_map = &environ });
        if (run.term != .exited or run.term.exited != status) std.debug.print("unexpected check: {s}\n{s}\n", .{ run.stdout, run.stderr });
        try std.testing.expectEqual(std.process.Child.Term{ .exited = status }, run.term);
        return run;
    }
};
