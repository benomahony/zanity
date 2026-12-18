//! Tests of the store against a real SQLite file: digests that stay stable, answers and source
//! analyses found again, and observations and runs kept as they should be.
const std = @import("std");
const assert = @import("assert.zig");
const sqlite = @import("sqlite.zig");
const store_module = @import("store.zig");
const Observation = store_module.Observation;
const Store = store_module.Store;
const digest = store_module.digest;
const store_vectors = @import("store_vectors.zig");
const store_runs = @import("store_runs.zig");

test "digests stay the same, so answers already in a store keep matching" {
    const unit = digest(&.{ "lang-a", "def f():\n    return 1\n" });
    try std.testing.expectEqualStrings("307f739720f5a61cf9920d8646b0f444", &unit);
    const question = digest(&.{"Does the function raise, assert, return or log an error message too vague to identify the problem, for example \"something went wrong\" or \"invalid input\" without saying which input, which value or what was expected?"});
    try std.testing.expectEqualStrings("11cea346266196eca9ef54648779f8fb", &question);
}

test "an answer kept in the store is found again" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena);
    var environ: std.process.Environ.Map = .init(arena);
    try environ.put("ZANITY_STORE", try std.fs.path.join(arena, &.{ dir, "store.db" }));
    const store = try Store.initStore(std.heap.page_allocator, std.testing.io, &environ, 8 << 20);
    const unit = digest(&.{ "lang-a", "fn f() void {}" });
    const question = digest(&.{"Is it fine?"});
    try std.testing.expectEqual(@as(?f64, null), try store.cached("jev-1", question, unit));
    try store.keepAnswer(.{ .model = "jev-1", .question = question, .unit = unit, .language = "lang-a", .source = "fn f() void {}", .probability = 0.25 });
    try std.testing.expectEqual(@as(?f64, 0.25), try store.cached("jev-1", question, unit));
    try std.testing.expectEqual(@as(?f64, null), try store.cached("jev-2", question, unit));
}

test "a vector kept in the store comes back as float16 kept it, under its model and kind only" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena);
    var environ: std.process.Environ.Map = .init(arena);
    try environ.put("ZANITY_STORE", try std.fs.path.join(arena, &.{ dir, "store.db" }));
    const store = try Store.initStore(std.heap.page_allocator, std.testing.io, &environ, 8 << 20);
    const key: store_vectors.Key = .{ .model = "google/embeddinggemma-2", .kind = "body", .text = digest(&.{"def f(): pass"}) };
    var out: [4]f32 = undefined;
    try std.testing.expectEqual(@as(?usize, null), try store_vectors.cachedVector(&store, key, &out));
    try store_vectors.keepVector(&store, key, &.{ 0.5, -0.25, 1 });
    try std.testing.expectEqual(@as(?usize, 3), try store_vectors.cachedVector(&store, key, &out));
    try std.testing.expectEqualSlices(f32, &.{ 0.5, -0.25, 1 }, out[0..3]);
    try std.testing.expectEqual(@as(?usize, null), try store_vectors.cachedVector(&store, .{ .model = key.model, .kind = "name", .text = key.text }, &out));
}

test "a vector batch takes the write lock as it begins, so a write after its reads waits for other writers instead of failing" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = try openStore(arena, try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena));
    try store_vectors.batched(&store, .begin);
    try std.testing.expectEqual(sqlite.txn_write, sqlite.sqlite3_txn_state(store.db, null));
    try store_vectors.batched(&store, .commit);
    try std.testing.expectEqual(@as(c_int, 0), sqlite.sqlite3_txn_state(store.db, null));
}

fn openStore(arena: std.mem.Allocator, dir: []const u8) !Store {
    var environ: std.process.Environ.Map = .init(arena);
    try environ.put("ZANITY_STORE", try std.fs.path.join(arena, &.{ dir, "store.db" }));
    return Store.initStore(std.heap.page_allocator, std.testing.io, &environ, 8 << 20);
}

test "a source analysis is queryable JSON, and reading it back writes nothing" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = try openStore(arena, try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena));
    const key = digest(&.{"analysis"});
    const source = digest(&.{"source"});
    try store.keepAnalysis(.{ .key = key, .context = digest(&.{"context"}), .source = source, .path = "src/a.py", .language = "lang-a", .result = "{\"findings\":[{\"rule\":\"unbounded-loop\"}]}" });
    const written = try scalar(store.db, "SELECT total_changes()");
    var buffer: [1024]u8 = undefined;
    const result = (try store.cachedAnalysis(&buffer, key, source)).?;
    try std.testing.expectEqualStrings("{\"findings\":[{\"rule\":\"unbounded-loop\"}]}", result);
    try std.testing.expectEqual(null, try store.cachedAnalysis(&buffer, key, digest(&.{"changed"})));
    try std.testing.expectEqual(written, try scalar(store.db, "SELECT total_changes()"));
    try std.testing.expectEqual(@as(f64, 1), try scalar(store.db, "SELECT json_array_length(result, '$.findings') FROM source_analyses"));
}

test "trimming the analysis cache keeps the analyses of the most recently used contexts and drops the rest" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = try openStore(arena, try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena));
    const old = "00000000000000000000000000000000";
    const used = "11111111111111111111111111111111";
    const contexts = [_]store_module.Digest{ old.*, used.*, "22222222222222222222222222222222".* };
    for (contexts) |context| for ([_][]const u8{ "src/a.py", "src/b.py" }) |path| {
        try store.keepAnalysis(.{ .key = digest(&.{ &context, path }), .context = context, .source = digest(&.{"source"}), .path = path, .language = "lang-a", .result = "{\"findings\":[]}" });
    };
    try store.useContexts(&contexts, 3);
    try std.testing.expectEqual(@as(f64, 6), try scalar(store.db, "SELECT count(*) FROM source_analyses"));
    const stamps = "UPDATE analysis_contexts SET used_at = CASE context_hash WHEN '" ++ old ++ "' THEN '2026-01-01T00:00:00+00:00' WHEN '" ++ used ++ "' THEN '2026-01-03T00:00:00+00:00' ELSE '2026-01-02T00:00:00+00:00' END";
    if (sqlite.sqlite3_exec(store.db, stamps, null, null, null) != sqlite.ok) return sqlite.captureDatabaseFailure(store.db);
    try store.useContexts(&.{}, 2);
    try std.testing.expectEqual(@as(f64, 2), try scalar(store.db, "SELECT count(*) FROM analysis_contexts"));
    try std.testing.expectEqual(@as(f64, 4), try scalar(store.db, "SELECT count(*) FROM source_analyses"));
    try std.testing.expectEqual(@as(f64, 0), try scalar(store.db, "SELECT count(*) FROM source_analyses WHERE context_hash = '" ++ old ++ "'"));
    try store.useContexts(&.{}, 2);
    try std.testing.expectEqual(@as(f64, 4), try scalar(store.db, "SELECT count(*) FROM source_analyses"));
}

test "a store from before schema versions drops its old analyses and keeps working" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena);
    const old = try openStore(arena, dir);
    const before = "DROP TABLE source_analyses; CREATE TABLE source_analyses (analysis_hash TEXT PRIMARY KEY, used_at TEXT NOT NULL); INSERT INTO source_analyses VALUES ('a', 'b'); PRAGMA user_version = 0;";
    if (sqlite.sqlite3_exec(old.db, before, null, null, null) != sqlite.ok) return sqlite.captureDatabaseFailure(old.db);
    const store = try openStore(arena, dir);
    try std.testing.expectEqual(@as(f64, @import("store_sql.zig").schema_version), try scalar(store.db, "SELECT user_version FROM pragma_user_version"));
    try std.testing.expectEqual(@as(f64, 0), try scalar(store.db, "SELECT count(*) FROM source_analyses"));
    try store.keepAnalysis(.{ .key = digest(&.{"analysis"}), .context = digest(&.{"context"}), .source = digest(&.{"source"}), .path = "src/a.py", .language = "lang-a", .result = "{\"findings\":[]}" });
    try std.testing.expectEqual(@as(f64, 1), try scalar(store.db, "SELECT count(*) FROM source_analyses WHERE context_hash != ''"));
}

const Chunks = struct {
    parts: []const []const u8,
    encoded: usize = 0,
    seen: usize = 0,

    fn encode(self: *Chunks) !?[]const u8 {
        if (self.encoded > self.parts.len) assert.panic("asked for chunk {d} after {d} chunks ran out", .{ self.encoded, self.parts.len });
        if (self.seen != 0) assert.panic("encoding chunks after reading {d} back", .{self.seen});
        if (self.encoded == self.parts.len) return null;
        self.encoded += 1;
        return self.parts[self.encoded - 1];
    }

    fn visit(self: *Chunks, json: []const u8) !void {
        if (self.seen >= self.parts.len) assert.panic("read back {d} chunks of {d} kept", .{ self.seen + 1, self.parts.len });
        if (json.len == 0) assert.panic("read back an empty chunk; the table's JSON check rejects that", .{});
        try std.testing.expectEqualStrings(self.parts[self.seen], json);
        self.seen += 1;
    }
};

fn keepRun(store: *const Store, scope: []const u8, parts: []const []const u8) !void {
    if (scope.len == 0 or parts.len == 0) assert.panic("keeping a test run needs a scope and chunks, not '{s}' and {d}", .{ scope, parts.len });
    var chunks: Chunks = .{ .parts = parts };
    var names: [4096]u8 = undefined;
    try store_runs.keepRunAnalysis(store, .{ .run = .{ .scope = digest(&.{scope}), .state = digest(&.{"files"}) }, .checked = 7, .keep = 2, .chunks = &names }, &chunks, Chunks.encode);
    if (chunks.encoded != parts.len) assert.panic("the store encoded {d} of {d} chunks; it asks until encode() returns null", .{ chunks.encoded, parts.len });
}

test "a run's chunks are found again in order while its files are unchanged, and runs share them" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = try openStore(arena, try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena));
    const parts = [_][]const u8{ "{\"n\":0}", "{\"n\":1}", "{\"n\":2}" };
    try keepRun(&store, "scope", &parts);
    var chunks: Chunks = .{ .parts = &parts };
    const run: store_runs.RunScope = .{ .scope = digest(&.{"scope"}), .state = digest(&.{"files"}) };
    try std.testing.expectEqual(@as(?u32, 7), try store_runs.eachRunChunk(&store, run, &chunks, Chunks.visit));
    try std.testing.expectEqual(@as(usize, 3), chunks.seen);
    try std.testing.expectEqual(@as(?u32, null), try store_runs.eachRunChunk(&store, .{ .scope = run.scope, .state = digest(&.{"edited"}) }, &chunks, Chunks.visit));
    try keepRun(&store, "other", &parts);
    try std.testing.expectEqual(@as(f64, 3), try scalar(store.db, "SELECT count(*) FROM run_chunks"));
    try keepRun(&store, "another", &.{"{\"n\":3}"});
    try std.testing.expectEqual(@as(f64, 2), try scalar(store.db, "SELECT count(*) FROM run_analyses"));
    try std.testing.expectEqual(@as(f64, 4), try scalar(store.db, "SELECT count(*) FROM run_chunks"));
    try keepRun(&store, "other", &.{"{\"n\":3}"});
    try std.testing.expectEqual(@as(f64, 1), try scalar(store.db, "SELECT count(*) FROM run_chunks"));
}

test "a run whose chunk the store has lost is checked again" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const store = try openStore(arena, try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena));
    const parts = [_][]const u8{ "{\"n\":0}", "{\"n\":1}" };
    try keepRun(&store, "scope", &parts);
    if (sqlite.sqlite3_exec(store.db, "DELETE FROM run_chunks WHERE result = '{\"n\":1}'", null, null, null) != sqlite.ok) return sqlite.captureDatabaseFailure(store.db);
    var chunks: Chunks = .{ .parts = &parts };
    try std.testing.expectEqual(@as(?u32, null), try store_runs.eachRunChunk(&store, .{ .scope = digest(&.{"scope"}), .state = digest(&.{"files"}) }, &chunks, Chunks.visit));
}

/// The first column of the first row `sql` returns, for reading back what a test kept.
fn scalar(db: *sqlite.sqlite3, comptime sql: []const u8) !f64 {
    if (!std.mem.startsWith(u8, sql, "SELECT ")) assert.panic("'{s}' is not a query; scalar() only reads back what a test kept", .{sql});
    const stmt = try sqlite.prepareStatement(db, sql);
    defer _ = sqlite.sqlite3_reset(stmt);
    if (sqlite.sqlite3_step(stmt) != sqlite.row) return sqlite.captureDatabaseFailure(db);
    const value = sqlite.sqlite3_column_double(stmt, 0);
    if (std.math.isNan(value)) assert.panic("'{s}' read back NaN; SQLite reads NULL as 0, so check the column holds numbers", .{sql});
    return value;
}

test "every observation is kept, the latest per place, and each run adds a row" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena);
    var environ: std.process.Environ.Map = .init(arena);
    try environ.put("ZANITY_STORE", try std.fs.path.join(arena, &.{ dir, "store.db" }));
    const store = try Store.initStore(std.heap.page_allocator, std.testing.io, &environ, 8 << 20);
    const seen: Observation = .{ .path = "a.py", .rule = "hollow-test", .unit = digest(&.{"u"}), .unit_name = "test_a", .line = 3, .language = "lang-a", .model = "jev-1", .question = digest(&.{"q"}), .probability = 0.4, .threshold = 0.8, .fired = false };
    try store.observe(seen);
    var again = seen;
    again.probability = 0.9;
    again.fired = true;
    try store.observe(again);
    try store.keepRunTotals(.{ .path = dir, .units = 2, .asked = 1, .cached = 1, .input_tokens = 300, .output_tokens = 30 });
    try store.keepRunTotals(.{ .path = dir, .units = 2, .asked = 0, .cached = 2, .input_tokens = 0, .output_tokens = 0 });
    try std.testing.expectEqual(@as(f64, 1), try scalar(store.db, "SELECT count(*) FROM observations"));
    try std.testing.expectEqual(@as(f64, 0.9), try scalar(store.db, "SELECT probability FROM observations WHERE fired = 1"));
    try std.testing.expectEqual(@as(f64, 300), try scalar(store.db, "SELECT sum(input_tokens) FROM runs"));
}
