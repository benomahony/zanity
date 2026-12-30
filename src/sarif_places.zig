//! Where a finding is, as SARIF writes it: files as URIs from the root of the repository, and
//! lines and columns counted in characters rather than bytes.
const std = @import("std");
const assert = @import("assert.zig");
const PublishedFinding = @import("rows.zig").PublishedFinding;

/// A file relative to the repository's root or, for one outside it, by its absolute URI alone.
pub const ArtifactLocation = struct { uri: []const u8, uriBaseId: ?[]const u8 = null };

/// A span of a file. Lines and columns count from 1, and the end column is the one after the last
/// character. With only a start, it runs to the end of that line.
pub const Region = struct { startLine: usize, startColumn: ?usize = null, endLine: ?usize = null, endColumn: ?usize = null };

const Position = struct { line: usize, column: usize };

/// Finds places in the files a check reported on, reading each file once while its findings
/// follow one another.
pub const Places = struct {
    arena: std.mem.Allocator,
    io: std.Io,
    /// Holds one file at a time.
    buffer: []u8,
    /// The directory paths are relative to, and the repository's root above it, with `/` between
    /// names on every system.
    directory: []const u8,
    root: []const u8,
    path: []const u8 = "",
    source: []const u8 = "",
    /// The line the last finding was on and where it starts, so a file's findings, which come in
    /// order, are found in one pass over it.
    line: usize = 1,
    line_start: usize = 0,

    /// Finds the repository around the working directory: the nearest directory holding .git, or
    /// the working directory itself when none does.
    pub fn initPlaces(arena: std.mem.Allocator, io: std.Io, buffer: []u8) !Places {
        if (buffer.len == 0) assert.panic("reading files into an empty buffer; pass the workspace's source buffer", .{});
        const cwd = std.Io.Dir.cwd();
        const native = try cwd.realPathFileAlloc(io, ".", arena);
        var root: []const u8 = native;
        var at: ?[]const u8 = native;
        while (at) |directory| : (at = std.fs.path.dirname(directory)) {
            cwd.access(io, try std.fs.path.join(arena, &.{ directory, ".git" }), .{}) catch continue;
            root = directory;
            break;
        }
        if (!std.mem.startsWith(u8, native, root)) assert.panic("the repository at '{s}' does not hold the working directory '{s}'; look only in its parents", .{ root, native });
        return .{ .arena = arena, .io = io, .buffer = buffer, .directory = try withSlashes(arena, native), .root = try withSlashes(arena, root) };
    }

    pub fn artifact(self: *Places, path: []const u8) !ArtifactLocation {
        if (path.len == 0) assert.panic("a finding has no file to locate", .{});
        const full = try std.fs.path.resolvePosix(self.arena, &.{ self.directory, try withSlashes(self.arena, path) });
        const root = std.mem.trimEnd(u8, self.root, "/");
        const inside = std.mem.startsWith(u8, full, root) and full.len > root.len + 1 and full[root.len] == '/';
        const name = if (inside) full[root.len + 1 ..] else full;
        if (name.len == 0) assert.panic("'{s}' names no file under '{s}'; findings are in files", .{ path, self.root });
        var uri: std.Io.Writer.Allocating = .init(self.arena);
        if (!inside) try uri.writer.writeAll(if (name[0] == '/') "file://" else "file:///");
        try std.Uri.Component.percentEncode(&uri.writer, name, isPathCharacter);
        return .{ .uri = uri.written(), .uriBaseId = if (inside) "%SRCROOT%" else null };
    }

    /// Where `row` starts. Its column counts bytes.
    pub fn finding(self: *Places, row: PublishedFinding) !Region {
        if (row.line == 0 or row.column == 0) assert.panic("the finding at {s}:{d}:{d} counts from 0; rows count from 1", .{ row.path, row.line, row.column });
        try self.open(row.path);
        if (row.line < self.line) {
            self.line = 1;
            self.line_start = 0;
        }
        while (self.line < row.line) : (self.line += 1) {
            const end = std.mem.indexOfScalarPos(u8, self.source, self.line_start, '\n') orelse break;
            self.line_start = end + 1;
        }
        // A file that shrank while it was checked no longer has the line.
        if (self.line < row.line) return .{ .startLine = row.line };
        const offset = @min(self.line_start + row.column - 1, self.source.len);
        if (offset < self.line_start) assert.panic("line {d} of {s} starts at byte {d}, past its finding at {d}", .{ row.line, row.path, self.line_start, offset });
        return .{ .startLine = row.line, .startColumn = 1 + characters(self.source[self.line_start..offset]) };
    }

    /// The span `row`'s edit replaces.
    pub fn replaced(self: *Places, row: PublishedFinding) !Region {
        const start = row.edit_start orelse assert.panic("the {s} finding at {s}:{d} has no edit to locate", .{ row.rule, row.path, row.line });
        const end = row.edit_end orelse assert.panic("the {s} finding at {s}:{d} has an edit with no end", .{ row.rule, row.path, row.line });
        try self.open(row.path);
        if (start > end) assert.panic("the {s} finding at {s}:{d} edits bytes {d} to {d}, which end before they start", .{ row.rule, row.path, row.line, start, end });
        const from = self.position(@min(start, self.source.len));
        const to = self.position(@min(end, self.source.len));
        if (to.line < from.line) assert.panic("the edit of {s} runs from line {d} back to {d}", .{ row.path, from.line, to.line });
        return .{ .startLine = from.line, .startColumn = from.column, .endLine = to.line, .endColumn = to.column };
    }

    fn position(self: *const Places, offset: usize) Position {
        if (offset > self.source.len) assert.panic("byte {d} is past the {d} of {s}", .{ offset, self.source.len, self.path });
        const before = self.source[0..offset];
        const start = if (std.mem.lastIndexOfScalar(u8, before, '\n')) |newline| newline + 1 else 0;
        if (start > offset) assert.panic("the line of byte {d} starts after it, at {d}", .{ offset, start });
        return .{ .line = 1 + std.mem.count(u8, before, "\n"), .column = 1 + characters(before[start..]) };
    }

    fn open(self: *Places, path: []const u8) !void {
        if (path.len == 0) assert.panic("a finding has no file to read", .{});
        if (std.mem.eql(u8, path, self.path)) return;
        self.source = try std.Io.Dir.cwd().readFile(self.io, path, self.buffer);
        self.path = path;
        self.line = 1;
        self.line_start = 0;
        if (self.source.len > self.buffer.len) assert.panic("read {d} bytes of {s} into {d}", .{ self.source.len, path, self.buffer.len });
    }
};

/// How many characters `text` holds, counting each byte that is not UTF-8 as one, as a reader
/// that puts U+FFFD in its place does.
fn characters(text: []const u8) usize {
    var count: usize = 0;
    var at: usize = 0;
    while (at < text.len) : (count += 1) at += @max(characterLength(text[at..]), 1);
    if (at != text.len) assert.panic("counted {d} of {d} bytes; characterLength() must not pass the end", .{ at, text.len });
    if (count > text.len) assert.panic("counted {d} characters in {d} bytes", .{ count, text.len });
    return count;
}

/// The bytes the character `text` starts with takes, or 0 when it starts with none.
pub fn characterLength(text: []const u8) usize {
    if (text.len == 0) assert.panic("asked for the first character of no text", .{});
    const length = std.unicode.utf8ByteSequenceLength(text[0]) catch return 0;
    if (length > 4) assert.panic("a character of {d} bytes; UTF-8 has none over 4", .{length});
    return if (length <= text.len and std.unicode.utf8ValidateSlice(text[0..length])) length else 0;
}

fn withSlashes(arena: std.mem.Allocator, path: []const u8) ![]const u8 {
    if (path.len == 0) assert.panic("a finding or directory has an empty path", .{});
    if (std.fs.path.sep == '/') return path;
    const copy = try std.mem.replaceOwned(u8, arena, path, std.fs.path.sep_str, "/");
    if (copy.len != path.len) assert.panic("'{s}' changed length as its separators were replaced", .{path});
    return copy;
}

/// Whether a URI's path can hold `byte` as it is; the rest are percent-encoded.
fn isPathCharacter(byte: u8) bool {
    const plain = std.ascii.isAlphanumeric(byte) or std.mem.indexOfScalar(u8, "-._~/", byte) != null;
    if (plain and byte >= 0x80) assert.panic("byte {d} is not ASCII, so a URI must percent-encode it", .{byte});
    if (plain and byte == '%') assert.panic("a '%' in a name would read as the start of an encoded byte ({d})", .{byte});
    return plain;
}

test "columns and edits count characters, and an edit may span lines" {
    const source = "é = 1\nx = 'ü' + y\n";
    const places: Places = .{ .arena = std.testing.allocator, .io = std.testing.io, .buffer = &.{}, .directory = "/w", .root = "/w", .path = "a.py", .source = source };
    try std.testing.expectEqual(Position{ .line = 1, .column = 2 }, places.position(2));
    try std.testing.expectEqual(Position{ .line = 2, .column = 9 }, places.position(std.mem.indexOf(u8, source, "+").? - 1));
    try std.testing.expectEqual(Position{ .line = 3, .column = 1 }, places.position(source.len));
}

test "files are URIs from the repository's root, and absolute outside it" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    var places: Places = .{ .arena = arena_state.allocator(), .io = std.testing.io, .buffer = &.{}, .directory = "/home/me/repo/sub", .root = "/home/me/repo" };
    for ([_][2][]const u8{ .{ "a.py", "sub/a.py" }, .{ "./a b#1.py", "sub/a%20b%231.py" }, .{ "../é.py", "%C3%A9.py" }, .{ "/home/me/repo/x/a.py", "x/a.py" } }) |case| {
        const found = try places.artifact(case[0]);
        try std.testing.expectEqualStrings(case[1], found.uri);
        try std.testing.expectEqualStrings("%SRCROOT%", found.uriBaseId.?);
    }
    const outside = try places.artifact("../../repository/a.py");
    try std.testing.expectEqualStrings("file:///home/me/repository/a.py", outside.uri);
    try std.testing.expectEqual(null, outside.uriBaseId);
}
