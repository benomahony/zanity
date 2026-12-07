//! The buffers checking one file uses, allocated once per worker within memory.Limits and
//! cleared between files, so checking allocates nothing per file.
const std = @import("std");
const assert = @import("assert.zig");
const Allocator = std.mem.Allocator;
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const memory = @import("memory.zig");
const constructs = @import("constructs.zig");
const Spans = @import("spans.zig").Spans;
const NameCounts = @import("name_counts.zig").NameCounts;
const ImportNotes = @import("import_notes.zig").ImportNotes;
const Call = constructs.Call;
const Context = constructs.Context;
const Diagnostic = constructs.Diagnostic;
const Owned = constructs.Owned;
const Parameter = constructs.Parameter;
const Suppression = constructs.Suppression;
const Trail = constructs.Trail;
const Weak = constructs.Weak;

/// Whether any matching write falls outside an expression only depends on the first and
/// last offsets. The loop's text and capture table do not change while its candidates run.
pub const LoopWrites = struct {
    first: u32 = std.math.maxInt(u32),
    last: u32 = 0,

    pub fn add(range: *LoopWrites, at: u32) void {
        if (at == std.math.maxInt(u32)) assert.panic("a loop write begins at the reserved offset {d}; analyzed files are smaller", .{at});
        range.first = @min(range.first, at);
        range.last = @max(range.last, at);
        if (range.first > range.last) assert.panic("the loop write range {d}..{d} runs backwards", .{ range.first, range.last });
    }

    pub fn outside(range: LoopWrites, start: u32, end: u32) bool {
        if (start >= end) assert.panic("an expression spans bytes {d}..{d}; pass a nonempty expression", .{ start, end });
        if (range.first == std.math.maxInt(u32)) return false;
        if (range.first > range.last) assert.panic("the loop write range {d}..{d} runs backwards", .{ range.first, range.last });
        return range.first < start or range.last >= end;
    }
};

const MemoEntry = struct { name: []const u8, found: LoopWrites };

pub const LoopWriteMemo = struct {
    loop: u32 = 0,
    header_end: u32 = 0,
    captured_header_end: ?u32 = null,
    entries: [16]MemoEntry = undefined,
    len: usize = 0,

    pub fn lookup(memo: *const LoopWriteMemo, name: []const u8) ?LoopWrites {
        if (name.len == 0) assert.panic("looking up an empty loop name; readName() keeps only identifiers", .{});
        if (memo.len > memo.entries.len) assert.panic("loop memo has {d} entries in room for {d}", .{ memo.len, memo.entries.len });
        for (memo.entries[0..memo.len]) |entry| if (std.mem.eql(u8, entry.name, name)) return entry.found;
        return null;
    }

    /// Cache the first and last write offsets for one name in the current loop.
    /// Once the cache is full, other names still use the uncached scan.
    pub fn cacheWriteRange(memo: *LoopWriteMemo, name: []const u8, range: LoopWrites) void {
        if (name.len == 0) assert.panic("memoizing an empty loop name; readName() keeps only identifiers", .{});
        if (memo.len > memo.entries.len) assert.panic("loop memo has {d} entries in room for {d}", .{ memo.len, memo.entries.len });
        if (memo.len == memo.entries.len) return;
        memo.entries[memo.len] = .{ .name = name, .found = range };
        memo.len += 1;
    }
};

pub const FileScratch = struct {
    contexts: memory.Bounded(Context),
    opened: memory.Bounded(u8),
    diagnostics: memory.Bounded(Diagnostic),
    suppressions: memory.Bounded(Suppression),
    codes: memory.Bounded([]const u8),
    trail: memory.Bounded(Trail),
    calls: memory.Bounded(Call),
    signature: memory.Bounded(Parameter),
    weak: memory.Bounded(Weak),
    locals: memory.Bounded(Owned),
    spans: Spans,
    declared: memory.Bounded(constructs.Declared),
    /// A declared type waiting for the name it declares, which comes after it.
    pending_type: ?ts.Node = null,
    bare_calls: memory.Bounded(Owned),
    async_names: memory.Bounded([]const u8),
    statement_calls: memory.Bounded(ts.Node),
    repeats: memory.Bounded(constructs.Repeat),
    writes: memory.Bounded(constructs.Write),
    invariant_writes: LoopWriteMemo = .{},
    names: NameCounts,
    imports: ImportNotes,
    /// The nodes the walk is inside, outermost first, so their parents need no search.
    path: memory.Bounded(ts.Node),
    /// The chain from the root to a node, from ancestorsOf().
    ancestors: memory.Bounded(ts.Node),
    in_comment: []bool,
    code_lines: []bool,
    captures: captures.CaptureScratch,

    pub fn initCheckScratch(gpa: Allocator, limits: memory.Limits) Allocator.Error!FileScratch {
        if (limits.depth == 0 or limits.per_file == 0) assert.panic("memory.Limits.depth is {d} and per_file is {d}; both must be above 0 to check a file", .{ limits.depth, limits.per_file });
        if (limits.file_bytes == 0) assert.panic("memory.Limits.file_bytes is 0, so no file could be checked; set it above 0", .{});
        return .{
            .contexts = try .initBounded(gpa, limits.depth, "nested constructs in one file"),
            .opened = try .initBounded(gpa, limits.depth, "constructs opened per syntax node in one file"),
            .diagnostics = try .initBounded(gpa, limits.per_file, "findings in one file"),
            .suppressions = try .initBounded(gpa, limits.per_file, "suppression comments in one file"),
            .codes = try .initBounded(gpa, limits.per_file, "suppressed rule names in one file"),
            .trail = try .initBounded(gpa, limits.depth, "nested statements in one file"),
            .calls = try .initBounded(gpa, limits.captures, "calls in one file"),
            .signature = try .initBounded(gpa, limits.per_file, "parameters in one file"),
            .weak = try .initBounded(gpa, limits.per_file, "weak assertions in one file"),
            .locals = try .initBounded(gpa, limits.per_file, "local names in one file"),
            .spans = try .initSpans(gpa, limits.per_file),
            .declared = try .initBounded(gpa, limits.per_file, "declared names in one file"),
            .bare_calls = try .initBounded(gpa, limits.per_file, "unqualified calls in one file"),
            .async_names = try .initBounded(gpa, limits.per_file, "async functions in one file"),
            .statement_calls = try .initBounded(gpa, limits.per_file, "calls made as statements in one file"),
            .repeats = try .initBounded(gpa, limits.per_file, "repeatable expressions in one function"),
            .writes = try .initBounded(gpa, limits.per_file, "assignments in one file"),
            .names = try .initNameCounts(gpa, limits.per_file),
            .imports = try .initImportNotes(gpa, limits),
            .path = try .initBounded(gpa, limits.depth, "syntax nodes on the walk's path in one file"),
            .ancestors = try .initBounded(gpa, limits.depth, "ancestors of one syntax node"),
            .in_comment = try memory.reserveUninitialized(gpa, bool, limits.file_bytes),
            .code_lines = try memory.reserveUninitialized(gpa, bool, std.math.add(usize, limits.file_bytes, 1) catch return error.OutOfMemory),
            .captures = try .initCaptureScratch(gpa, limits),
        };
    }

    pub fn clearFile(self: *FileScratch) void {
        inline for (.{ "contexts", "opened", "diagnostics", "suppressions", "codes", "trail", "calls", "signature", "weak", "locals", "spans", "declared", "bare_calls", "async_names", "statement_calls", "repeats", "writes", "path", "ancestors" }) |field| {
            @field(self, field).clear();
        }
        self.names.reset();
        self.imports.clear();
        self.pending_type = null;
        self.invariant_writes.loop = 0;
        self.invariant_writes.len = 0;
        if (self.contexts.len != 0) assert.panic("clearing the per-file scratch left {d} open constructs; clearFile() must clear contexts, so add it to the field list there", .{self.contexts.len});
        if (self.diagnostics.len != 0) assert.panic("clearing the per-file scratch left {d} findings; clearFile() must clear diagnostics, so add it to the field list there", .{self.diagnostics.len});
    }
};

test "loop write extrema exclude only writes inside the expression" {
    var range: LoopWrites = .{};
    try std.testing.expect(!range.outside(1, 9));
    range.add(4);
    range.add(7);
    range.add(5);
    try std.testing.expect(!range.outside(4, 8));
    try std.testing.expect(range.outside(5, 8));
    try std.testing.expect(range.outside(4, 7));
}

test "loop memo fullness leaves additional names to an uncached scan" {
    var memo: LoopWriteMemo = .{};
    inline for (0..memo.entries.len) |index| {
        memo.cacheWriteRange(std.fmt.comptimePrint("word_{d}", .{index}), .{ .first = 4, .last = 7 });
    }
    memo.cacheWriteRange("overflow", .{ .first = 1, .last = 2 });
    try std.testing.expectEqual(memo.entries.len, memo.len);
    try std.testing.expectEqual(@as(?LoopWrites, null), memo.lookup("overflow"));
    try std.testing.expectEqual(@as(u32, 4), memo.lookup("word_0").?.first);
}
