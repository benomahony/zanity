//! The fixed limits zanity runs within. Everything is reserved at startup, so going over a limit
//! is a reported error rather than an allocation failure partway through a check.
const std = @import("std");
const assert = @import("assert.zig");
const Allocator = std.mem.Allocator;

pub const Limits = struct {
    files: u32 = 1 << 16,
    file_bytes: u32 = 1 << 22,
    captures: u32 = 1 << 21,
    depth: u32 = 1 << 12,
    per_file: u32 = 1 << 16,
    /// Words in one name, as `retryFailedPayment` has three.
    name_words: u32 = 64,
    // The run-wide limits below hold about four times the most that zanity check --rules all
    // needed on dotnet/roslyn, kubernetes/kubernetes and microsoft/vscode, the largest codebases
    // zig build bench is run on; the counts are the most any of the three needed.
    /// 312,315 on kubernetes, which commits its vendor/ tree.
    findings: u32 = 1 << 20,
    /// 90 MB of names, paths and messages on roslyn.
    text_bytes: u32 = 1 << 28,
    /// 262,845 on roslyn.
    definitions: u32 = 1 << 20,
    /// 229,454 on roslyn.
    functions: u32 = 1 << 20,
    /// 543,780 on roslyn.
    calls: u32 = 1 << 21,
    /// Distinct names each file refers to, summed over all files, for dead-symbol: 2,981,595 on
    /// kubernetes.
    references: u32 = 1 << 24,
    /// 3,591,986 call targets on roslyn, where a call reaches every overload it could mean.
    edges: u32 = 1 << 24,
    /// Top-level imports across all files, for cyclic-import: 161,262 on vscode.
    imports: u32 = 1 << 20,
    ignore_patterns: u32 = 1 << 14,
    ignore_bytes: u32 = 1 << 20,
    /// SQLite's fixed heap: 46 MB at most on roslyn's first check, which keeps its 3 MB analyses.
    /// SQLite only touches the pages it uses, so a larger heap doesn't raise the resident size.
    store_bytes: usize = 1 << 28,
    /// One cached JSON result plus the fixed-buffer arena used to parse it.
    analysis_bytes: u32 = 1 << 25,
    /// Analyses the store keeps, most recently used first; at about 10 KB each, about 320 MB.
    cached_contexts: u32 = 16,
    /// Source and requests --infer sends in one run.
    infer_bytes: u32 = 1 << 26,
    /// Questions --infer asks in one run, across every function.
    questions: u32 = 1 << 22,
    embeddings: u32 = 1 << 17,
    embedding_values: u32 = 1 << 27,
    embedding_text_bytes: u32 = 1 << 27,
    // One zanity lsp session, whose buffers are reserved when it starts.
    /// The most bytes one message to or from the editor may hold.
    editor_message_bytes: u32 = 1 << 26,
    /// Room to parse one message, which JSON's tree takes several times the message's size for.
    editor_parse_bytes: u32 = 1 << 28,
    /// Room for the output of one `zanity check --json` and the findings parsed from it.
    editor_check_bytes: usize = 1 << 29,
    /// Room for one check's paths, URIs, sources and messages.
    editor_text_bytes: u32 = 1 << 28,
    editor_findings: u32 = 1 << 18,
    editor_files: u32 = 1 << 16,
    /// The most code actions one request is answered with.
    editor_actions: u32 = 1 << 12,
    /// Findings flagged as false positives in one session.
    editor_flags: u32 = 1 << 12,
};

/// Which limit ran out, for the thread whose add() or copy() returned error.LimitExceeded.
threadlocal var exceeded: []const u8 = "";

/// Sets the current worker's resource-limit label for its failure message.
pub fn setExceededLimit(limit: []const u8) void {
    if (limit.len == 0) assert.panic("recorded an empty exceeded limit '{s}'; name the resource the worker ran out of", .{limit});
    if (std.mem.indexOfScalar(u8, limit, '\n') != null) assert.panic("exceeded limit '{s}' spans more than one line; give the resource a single-line name", .{limit});
    exceeded = limit;
}

/// Returns the last limit exceeded by the current worker.
pub fn exceededLimit() []const u8 {
    if (std.mem.indexOfScalar(u8, exceeded, '\n') != null) assert.panic("exceeded limit '{s}' spans more than one line; keep its name on one line", .{exceeded});
    if (std.mem.indexOfScalar(u8, exceeded, 0) != null) assert.panic("exceeded limit '{s}' contains a NUL; pass its text without a terminator", .{exceeded});
    return exceeded;
}

/// Room for `n` items, left as the allocator returned it. `Allocator.alloc` fills memory in Debug
/// builds, touching every page; zanity's buffers are sized for the largest input it accepts, so that
/// fill cost a Debug run 800 MB however little it checked. Callers write each item before reading it.
pub fn reserveUninitialized(gpa: Allocator, comptime T: type, n: usize) Allocator.Error![]T {
    if (n == 0) assert.panic("reserving no {s}; size the buffer from a memory.Limits field above 0", .{@typeName(T)});
    comptime if (@sizeOf(T) == 0) @compileError("reserveUninitialized() needs a nonzero-sized type; zero-sized values need no backing storage");
    if (n > std.math.maxInt(usize) / @sizeOf(T)) return error.OutOfMemory;
    const bytes = @sizeOf(T) * n;
    // This allocator primitive deliberately returns uninitialized backing storage. Every caller
    // tracks its initialized prefix separately and writes an item before exposing it to readers.
    const raw = gpa.rawAlloc(bytes, .of(T), @returnAddress()) orelse return error.OutOfMemory;
    const items = @as([*]T, @ptrCast(@alignCast(raw)))[0..n];
    if (@intFromPtr(items.ptr) % @alignOf(T) != 0) assert.panic("reserved {d} {s} at 0x{x}, not {d}-byte aligned; rawAlloc must honour the alignment it is given", .{ n, @typeName(T), @intFromPtr(items.ptr), @alignOf(T) });
    return items;
}

pub fn Bounded(comptime T: type) type {
    comptime if (@sizeOf(T) == 0) @compileError("Bounded(" ++ @typeName(T) ++ ") holds a zero-sized type; it needs no storage, so count items instead");
    comptime if (@alignOf(T) == 0) @compileError("Bounded(" ++ @typeName(T) ++ ") has zero alignment, which Zig types never have");
    return struct {
        const Self = @This();

        buffer: []T,
        len: usize = 0,
        what: []const u8,

        pub fn initBounded(gpa: Allocator, room: usize, what: []const u8) Allocator.Error!Self {
            if (room == 0) assert.panic("Bounded buffer for {s} was given capacity 0; check the matching field in memory.Limits", .{what});
            if (what.len == 0) assert.panic("Bounded buffer of capacity {d} has no description; pass what it holds so a full buffer can say which limit to raise", .{room});
            return .{ .buffer = try reserveUninitialized(gpa, T, room), .len = 0, .what = what };
        }

        pub fn add(self: *Self, item: T) error{LimitExceeded}!void {
            if (self.len > self.buffer.len) assert.panic("{s}: {d} items recorded but only {d} slots exist; something set len without add()", .{ self.what, self.len, self.buffer.len });
            if (self.len == self.buffer.len) {
                exceeded = self.what;
                return error.LimitExceeded;
            }
            self.buffer[self.len] = item;
            self.len += 1;
            if (self.len > self.buffer.len) assert.panic("{s}: add() left {d} items in {d} slots; add() must refuse to add past the buffer", .{ self.what, self.len, self.buffer.len });
        }

        /// How many items it has room for.
        pub fn capacity(self: *const Self) usize {
            if (self.buffer.len == 0) assert.panic("{s}: the buffer was never allocated; call initBounded before capacity()", .{self.what});
            if (self.len > self.buffer.len) assert.panic("{s}: {d} items recorded but only {d} slots exist; something set len without add()", .{ self.what, self.len, self.buffer.len });
            return self.buffer.len;
        }

        pub fn items(self: *const Self) []T {
            if (self.len > self.buffer.len) assert.panic("{s}: {d} items recorded but only {d} slots exist; something set len without add()", .{ self.what, self.len, self.buffer.len });
            if (self.buffer.len == 0) assert.panic("{s}: the buffer was never allocated; call initBounded before items()", .{self.what});
            return self.buffer[0..self.len];
        }

        pub fn last(self: *const Self) ?*T {
            if (self.len > self.buffer.len) assert.panic("{s}: {d} items recorded but only {d} slots exist; something set len without add()", .{ self.what, self.len, self.buffer.len });
            if (self.len == 0) return null;
            if (self.buffer.len == 0) assert.panic("{s}: holds {d} items in an unallocated buffer; call initBounded first", .{ self.what, self.len });
            return &self.buffer[self.len - 1];
        }

        pub fn drop(self: *Self) ?T {
            if (self.len > self.buffer.len) assert.panic("{s}: {d} items recorded but only {d} slots exist; something set len without add()", .{ self.what, self.len, self.buffer.len });
            if (self.len == 0) return null;
            self.len -= 1;
            if (self.len >= self.buffer.len) assert.panic("{s}: drop() left {d} items in {d} slots; drop() must take one item off", .{ self.what, self.len, self.buffer.len });
            return self.buffer[self.len];
        }

        pub fn clear(self: *Self) void {
            if (self.len > self.buffer.len) assert.panic("{s}: {d} items recorded but only {d} slots exist; something set len without add()", .{ self.what, self.len, self.buffer.len });
            self.len = 0;
            if (self.items().len != 0) assert.panic("{s}: clear() left {d} items; clear() must set len to 0", .{ self.what, self.items().len });
        }
    };
}

pub const Text = struct {
    buffer: []u8,
    used: usize = 0,
    /// What a full buffer is reported as holding; null for a run's own names, paths and messages.
    what: ?[]const u8 = null,

    /// Room for text other than a run's names, paths and messages, saying what so a full buffer
    /// names the limit that sizes it.
    pub fn initNamedText(gpa: Allocator, capacity: usize, what: []const u8) Allocator.Error!Text {
        if (what.len == 0) assert.panic("a text buffer of {d} bytes has no description; pass what it holds so a full buffer can say which limit to raise", .{capacity});
        var text = try initText(gpa, capacity);
        text.what = what;
        if (text.used != 0) assert.panic("a new buffer for {s} has {d} bytes in use", .{ what, text.used });
        return text;
    }

    /// Records that this buffer is full, as `general` when it has no description of its own.
    pub fn refuse(self: *const Text, general: []const u8) error{LimitExceeded} {
        if (general.len == 0) assert.panic("refusing text for no reason; say what ran out", .{});
        if (self.used > self.buffer.len) assert.panic("Text buffer: {d} bytes marked used out of {d}; something moved used past the end", .{ self.used, self.buffer.len });
        exceeded = self.what orelse general;
        return error.LimitExceeded;
    }

    pub fn initText(gpa: Allocator, capacity: usize) Allocator.Error!Text {
        if (capacity == 0) assert.panic("Text buffer was given capacity 0; check memory.Limits.text_bytes", .{});
        const buffer = try reserveUninitialized(gpa, u8, capacity);
        if (buffer.len != capacity) assert.panic("Text buffer: asked for {d} bytes, the allocator returned {d}; check the allocator passed to initText()", .{ capacity, buffer.len });
        return .{ .buffer = buffer, .used = 0 };
    }

    pub fn format(self: *Text, comptime fmt: []const u8, args: anytype) error{LimitExceeded}![]const u8 {
        if (self.used > self.buffer.len) assert.panic("Text buffer: {d} bytes marked used out of {d}; something moved used past the end", .{ self.used, self.buffer.len });
        const written = std.fmt.bufPrint(self.buffer[self.used..], fmt, args) catch return self.refuse("bytes of message text");
        self.used += written.len;
        if (self.used > self.buffer.len) assert.panic("Text buffer: format() left {d} bytes used out of {d}; format() must refuse to write past the buffer", .{ self.used, self.buffer.len });
        return written;
    }

    /// `bytes` as UTF-8, which JSON has to be: itself, or a copy with U+FFFD, the replacement
    /// character, where a file in another encoding was quoted.
    pub fn readable(self: *Text, bytes: []const u8) error{LimitExceeded}![]const u8 {
        if (std.unicode.utf8ValidateSlice(bytes)) return bytes;
        const replaced = try self.format("{f}", .{std.unicode.fmtUtf8(bytes)});
        if (replaced.len == 0) assert.panic("replacing what is not UTF-8 in {d} bytes left nothing", .{bytes.len});
        if (!std.unicode.utf8ValidateSlice(replaced)) assert.panic("{d} bytes are still not UTF-8 after replacing what was not", .{replaced.len});
        return replaced;
    }

    pub fn copy(self: *Text, bytes: []const u8) error{LimitExceeded}![]const u8 {
        if (self.used > self.buffer.len) assert.panic("Text buffer: {d} bytes marked used out of {d}; something moved used past the end, so only copy() and format() may move used forward", .{ self.used, self.buffer.len });
        if (self.buffer.len - self.used < bytes.len) return self.refuse("bytes of names and paths");
        const out = self.buffer[self.used .. self.used + bytes.len];
        @memcpy(out, bytes);
        self.used += bytes.len;
        if (!std.mem.eql(u8, out, bytes)) assert.panic("Text buffer: copied '{s}' but the buffer holds '{s}'; the source overlaps the buffer, so copy from outside the buffer, or use the slice already in it", .{ bytes, out });
        return out;
    }
};

test "text that is not UTF-8 is copied with U+FFFD in place of what is not, and other text is itself" {
    var buffer: [32]u8 = undefined;
    var text: Text = .{ .buffer = &buffer };
    try std.testing.expectEqualStrings("café", try text.readable("café"));
    try std.testing.expectEqual(0, text.used);
    try std.testing.expectEqualStrings("caf\u{FFFD} \"x\"", try text.readable("caf\xe9 \"x\""));
}

test "a full text buffer is reported as what it holds" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    var general = try Text.initText(arena_state.allocator(), 2);
    try std.testing.expectError(error.LimitExceeded, general.copy("abc"));
    try std.testing.expectEqualStrings("bytes of names and paths", exceeded);
    var named = try Text.initNamedText(arena_state.allocator(), 2, "bytes of text to embed");
    try std.testing.expectError(error.LimitExceeded, named.copy("abc"));
    try std.testing.expectEqualStrings("bytes of text to embed", exceeded);
}

test "bounded containers refuse to grow past their limit" {
    var numbers = try Bounded(u32).initBounded(std.testing.allocator, 2, "numbers");
    defer std.testing.allocator.free(numbers.buffer);
    try numbers.add(1);
    try numbers.add(2);
    try std.testing.expectError(error.LimitExceeded, numbers.add(3));
    try std.testing.expectEqualStrings("numbers", exceeded);
    try std.testing.expectEqual(@as(?u32, 2), numbers.drop());
}
