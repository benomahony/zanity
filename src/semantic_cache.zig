//! A run's semantic insights, kept under the run's key and the embedding model. A run whose
//! files, zanity.toml and zanity are unchanged reports them again without reading a vector.
//! Every insight is kept, fired or not, so reporting them still records each observation and
//! still honours what `zanity mark` says about it.

const std = @import("std");
const Io = std.Io;
const assert = @import("assert.zig");
const memory = @import("memory.zig");
const store = @import("store.zig");
const store_runs = @import("store_runs.zig");
const semantic = @import("semantic.zig");
const rules = @import("rules.zig");
const Insight = semantic.Insight;
const Allocator = std.mem.Allocator;

const format = "semantic-insights-1";

/// The scopes the store keeps insights for, as many as it keeps runs of files for.
const kept_runs = 16;

/// Insights in each run_chunks row, so a fix that names many places can't outgrow a chunk.
const chunk_items = 64;

/// Room to write or parse one chunk of insights.
const chunk_bytes = 1 << 20;

/// What parsing a chunk takes beyond its JSON: the slices std.json makes for its strings.
const parse_bytes = 4 * chunk_bytes;

/// The bytes one chunk's digest takes in the list of a run's chunks, with its quotes and comma.
const listed_bytes = @sizeOf(store.Digest) + 3;

const Chunk = struct { format: []const u8, insights: []const Insight };

/// The working memory for keeping or reading one run's insights.
pub const CacheRoom = struct {
    json: []u8,
    parsed: []u8,
    names: []u8,
    insights: memory.Bounded(Insight),

    /// Room for up to `insights` insights, which judge() caps at four per text.
    pub fn initCacheRoom(gpa: Allocator, insights: usize) !CacheRoom {
        if (insights == 0) assert.panic("making room for no insights; judge() keeps none when it embedded nothing", .{});
        const chunks = insights / chunk_items + 2;
        const room: CacheRoom = .{
            .json = try memory.reserveUninitialized(gpa, u8, chunk_bytes),
            .parsed = try memory.reserveUninitialized(gpa, u8, parse_bytes),
            .names = try memory.reserveUninitialized(gpa, u8, chunks * listed_bytes + 2),
            .insights = try .initBounded(gpa, insights, "semantic insights kept from the last run"),
        };
        if (room.names.len < 2 * listed_bytes) assert.panic("room to list {d} bytes of chunk names; a run lists at least one", .{room.names.len});
        return room;
    }

    /// How many insights the room holds, which bounds what one run keeps.
    pub fn capacity(self: *const CacheRoom) usize {
        const held = self.insights.capacity();
        if (held == 0) assert.panic("a cache room for no insights; initCacheRoom() refuses that", .{});
        if (self.json.len < chunk_bytes) assert.panic("a cache room with {d} bytes to write a chunk of up to {d}", .{ self.json.len, chunk_bytes });
        return held;
    }
};

/// The key a run's insights are kept under: the run's own, told apart by the model that embedded
/// it, since another model's vectors give other insights.
pub fn keyOf(run: store_runs.RunScope, model: []const u8) store_runs.RunScope {
    if (model.len == 0) assert.panic("keying insights under no model; initEmbedding() names one", .{});
    if (std.mem.eql(u8, &run.scope, &run.state)) assert.panic("a run's scope and state are both {s}; one was passed as the other", .{&run.scope});
    return .{ .scope = store.digest(&.{ format, &run.scope, model }), .state = run.state };
}

/// The insights kept for `key`, copied into `text`; null when none were kept or a chunk no longer
/// reads as this zanity's, so the run is judged again.
pub fn replay(st: *const store.Store, key: store_runs.RunScope, room: *CacheRoom, text: *memory.Text) !?[]const Insight {
    if (room.insights.len != 0) assert.panic("replaying into {d} insights already read; each CacheRoom reads one run", .{room.insights.len});
    if (room.parsed.len < chunk_bytes) assert.panic("{d} bytes to parse a chunk of up to {d}; initCacheRoom() reserves more", .{ room.parsed.len, chunk_bytes });
    var reading: Reading = .{ .room = room, .text = text, .text_start = text.used };
    const kept = store_runs.eachRunChunk(st, key, &reading, Reading.add) catch |err| switch (err) {
        error.InvalidCache => null,
        else => return err,
    };
    if (kept == null or kept.? != room.insights.len) {
        reading.forget();
        return null;
    }
    return room.insights.items();
}

const Reading = struct {
    room: *CacheRoom,
    text: *memory.Text,
    /// Where the text stood before the replay, so one that fails part of the way leaves none behind.
    text_start: usize,

    fn forget(self: *Reading) void {
        if (self.text_start > self.text.used) assert.panic("forgetting a replay back to byte {d} of {d} used", .{ self.text_start, self.text.used });
        if (self.room.insights.len > self.room.capacity()) assert.panic("read {d} insights into room for {d}", .{ self.room.insights.len, self.room.capacity() });
        self.room.insights.len = 0;
        self.text.used = self.text_start;
    }

    fn add(self: *Reading, json: []const u8) !void {
        if (json.len == 0) assert.panic("a run_chunks row is empty; the table's JSON check rejects that", .{});
        if (self.room.parsed.len == 0) assert.panic("parsing a chunk of insights into no memory; initCacheRoom() reserves it", .{});
        var fixed = std.heap.FixedBufferAllocator.init(self.room.parsed);
        const chunk = std.json.parseFromSliceLeaky(Chunk, fixed.allocator(), json, .{}) catch return error.InvalidCache;
        if (!std.mem.eql(u8, chunk.format, format)) return error.InvalidCache;
        for (chunk.insights) |i| {
            const rule = (rules.find(i.rule) orelse return error.InvalidCache).name;
            if (i.message.len == 0 or !(i.threshold > 0 and i.threshold <= 1)) return error.InvalidCache;
            try self.room.insights.add(.{
                .rule = rule,
                .path = try self.text.copy(i.path),
                .line = i.line,
                .column = i.column,
                .name = try self.text.copy(i.name),
                .message = try self.text.copy(i.message),
                .fix = try self.text.copy(i.fix),
                .score = i.score,
                .threshold = i.threshold,
                .subject = i.subject,
            });
        }
    }
};

/// Keeps `insights` under `key`, writing only the chunks no kept run already has.
pub fn keep(st: *const store.Store, key: store_runs.RunScope, room: *CacheRoom, insights: []const Insight) !void {
    if (insights.len > room.capacity()) assert.panic("keeping {d} insights in room for {d}; size the CacheRoom from the run's texts", .{ insights.len, room.capacity() });
    if (room.json.len < chunk_bytes) assert.panic("{d} bytes to write a chunk of up to {d}; initCacheRoom() reserves more", .{ room.json.len, chunk_bytes });
    const count = std.math.cast(u32, insights.len) orelse assert.panic("{d} insights in one run; judge() makes at most four per text", .{insights.len});
    var writing: Writing = .{ .out = room.json, .insights = insights };
    try store_runs.keepRunAnalysis(st, .{ .run = key, .checked = count, .keep = kept_runs, .chunks = room.names }, &writing, Writing.next);
}

const Writing = struct {
    out: []u8,
    insights: []const Insight,
    at: usize = 0,
    ended: bool = false,

    /// The next chunk's JSON; the run's last chunk is empty, so a run with no insights still has one.
    fn next(self: *Writing) !?[]const u8 {
        if (self.at > self.insights.len) assert.panic("the insight writer is at {d} of {d}", .{ self.at, self.insights.len });
        if (self.out.len == 0) assert.panic("writing insights into no memory; initCacheRoom() reserves it", .{});
        if (self.ended) return null;
        const end = @min(self.at + chunk_items, self.insights.len);
        if (end == self.at) self.ended = true;
        var out: Io.Writer = .fixed(self.out);
        std.json.Stringify.value(Chunk{ .format = format, .insights = self.insights[self.at..end] }, .{}, &out) catch {
            memory.setExceededLimit("bytes in one chunk of semantic insights");
            return error.LimitExceeded;
        };
        self.at = end;
        return out.buffered();
    }
};
