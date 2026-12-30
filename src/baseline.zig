//! Comparing a check with a saved snapshot of findings. Each finding gets an identity from its rule,
//! message and line text, so it survives lines moving, and is classified as new, unchanged or absent.
const triage = @import("triage.zig");
const std = @import("std");
const assert = @import("assert.zig");
pub const id_hex_length = @import("rows.zig").id_hex_length;
pub const PublishedFinding = @import("rows.zig").PublishedFinding;
pub const Review = @import("rows.zig").Review;

const Baseline = struct { schema_version: u32, identity_version: u32, findings: []const PublishedFinding };
const max_baseline_bytes = 128 * 1024 * 1024;
/// As many as a run can hold, so a run zanity checks can always be compared and saved.
const max_baseline_findings = (@import("memory.zig").Limits{}).findings;
const snapshot_schema_version = 1;
const snapshot_identity_version = 1;

/// A finding's identity: the hex SHA-256 of identity v1's parts, which are the path, rule, trimmed
/// source line and duplicate ordinal.
/// Locations are deliberately excluded. Identical anchors are numbered in source order.
pub fn identity(text: *@import("memory.zig").Text, row: PublishedFinding, anchor: []const u8, ordinal: usize) ![]const u8 {
    if (row.path.len == 0 or row.rule.len == 0) assert.panic("identity requires a file and rule", .{});
    if (ordinal == std.math.maxInt(usize)) assert.panic("identity ordinal overflow", .{});
    var hash = std.crypto.hash.sha2.Sha256.init(.{});
    for ([_][]const u8{
        row.path,
        row.rule,
        std.mem.trim(u8, anchor, " \t\r"),
    }) |part| {
        var length: [8]u8 = undefined;
        std.mem.writeInt(u64, &length, part.len, .little);
        hash.update(&length);
        hash.update(part);
    }
    var number: [8]u8 = undefined;
    std.mem.writeInt(u64, &number, ordinal, .little);
    hash.update(&number);
    return text.format("{x}", .{hash.finalResult()});
}

/// Gives each row an identity from its rule, message and the text of its line. Rows must be in
/// report.sortFindings() order, by path and then line, since each file is read once, forwards.
pub fn identify(gpa: std.mem.Allocator, ws: anytype) !void {
    const rows = ws.rows.items();
    for (rows[0..rows.len -| 1], rows[@min(1, rows.len)..]) |a, b| {
        const by_path = std.mem.order(u8, a.path, b.path);
        if (by_path == .gt or (by_path == .eq and a.line > b.line)) assert.panic("identity rows are out of order: {s}:{d} before {s}:{d}; sort the findings with report.sortFindings() first", .{ a.path, a.line, b.path, b.line });
    }
    if (rows.len > ws.limits.findings) assert.panic("identity input {d} exceeds capacity {d}", .{ rows.len, ws.limits.findings });
    if (ws.source.len == 0) assert.panic("identity needs a source buffer", .{});
    var duplicates: std.StringHashMapUnmanaged(usize) = .empty;
    duplicates = try initIdentityIndex(gpa, rows.len);
    defer duplicates.deinit(gpa);
    var path: []const u8 = "";
    var source: []const u8 = "";
    var split = std.mem.splitScalar(u8, source, '\n');
    var line: u32 = 0;
    var anchor: []const u8 = "";
    for (rows) |*row| {
        if (!std.mem.eql(u8, path, row.path)) {
            path = row.path;
            source = try std.Io.Dir.cwd().readFile(ws.io, path, ws.source);
            split = std.mem.splitScalar(u8, source, '\n');
            line = 0;
        }
        while (line < row.line) : (line += 1) anchor = split.next() orelse "";
        const key = try identity(&ws.text, row.*, anchor, 0);
        const entry = duplicates.getOrPutAssumeCapacity(key);
        if (!entry.found_existing) entry.value_ptr.* = 0;
        row.id = try identity(&ws.text, row.*, anchor, entry.value_ptr.*);
        entry.value_ptr.* += 1;
    }
}

/// Reads an operator-selected baseline into a caller-owned bounded region. The returned rows
/// remain valid until that region is reset; missing, malformed and incompatible files return errors.
pub fn initSnapshot(region: *std.heap.FixedBufferAllocator, io: std.Io, operator_baseline_path: []const u8) !Baseline {
    // The file's bytes and the parsed rows share the region's lifetime, so leaky parsing frees nothing early.
    const gpa = region.allocator();
    const path = operator_baseline_path;
    if (path.len == 0) return error.EmptyBaselinePath;
    const data = try std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(max_baseline_bytes));
    const versions = std.json.parseFromSliceLeaky(struct { schema_version: u32, identity_version: u32 }, gpa, data, .{ .ignore_unknown_fields = true }) catch return error.CorruptBaseline;
    if (versions.schema_version != snapshot_schema_version or versions.identity_version != snapshot_identity_version) return error.IncompatibleBaselineVersion;
    const snapshot = std.json.parseFromSliceLeaky(struct { schema_version: u32, identity_version: u32, findings: []PublishedFinding }, gpa, data, .{}) catch return error.CorruptBaseline;
    var ids: std.StringHashMapUnmanaged(void) = .empty;
    defer ids.deinit(gpa);
    if (snapshot.findings.len > max_baseline_findings) return error.BaselineTooLarge;
    try ids.ensureTotalCapacity(gpa, @intCast(snapshot.findings.len));
    if (ids.count() != 0) assert.panic("baseline validation map must start empty; build a fresh map for each snapshot", .{});
    for (snapshot.findings) |*row| {
        try validatePublishedFinding(row.*);
        // Baselines saved before 0.8.0 can quote a file as it was, in any encoding.
        row.message = try std.fmt.allocPrint(gpa, "{f}", .{std.unicode.fmtUtf8(row.message)});
        row.fix = try std.fmt.allocPrint(gpa, "{f}", .{std.unicode.fmtUtf8(row.fix)});
        const entry = ids.getOrPutAssumeCapacity(row.id);
        if (entry.found_existing) return error.DuplicateBaselineIdentity;
    }
    if (ids.count() != snapshot.findings.len) assert.panic("validated {d} identities among {d} rows; add every row's ID to the map in initSnapshot()", .{ ids.count(), snapshot.findings.len });
    return .{ .schema_version = snapshot.schema_version, .identity_version = snapshot.identity_version, .findings = snapshot.findings };
}

pub fn writeBaseline(gpa: std.mem.Allocator, io: std.Io, target: struct { path: []const u8, replace: bool }, rows: []const PublishedFinding) !void {
    if (target.path.len == 0) return error.EmptyBaselinePath;
    if (rows.len > max_baseline_findings) return error.BaselineTooLarge;
    const data = try std.json.Stringify.valueAlloc(gpa, Baseline{ .schema_version = 1, .identity_version = 1, .findings = rows }, .{ .whitespace = .indent_2 });
    defer gpa.free(data);
    var atomic = try std.Io.Dir.cwd().createFileAtomic(io, target.path, .{ .replace = target.replace });
    defer atomic.deinit(io);
    try atomic.file.writeStreamingAll(io, data);
    if (rows.len > data.len) assert.panic("serialized {d} findings into only {d} bytes; check what the JSON writer in writeBaseline() produced", .{ rows.len, data.len });
    if (data.len == 0) assert.panic("serialized baseline cannot be empty; write the snapshot's versions and findings before saving it", .{});
    if (target.replace) try atomic.replace(io) else try atomic.link(io);
}

pub fn classifyFindings(gpa: std.mem.Allocator, rows: []PublishedFinding, old: []const PublishedFinding, absent: *std.ArrayList(PublishedFinding)) !Review {
    var prior: std.StringHashMapUnmanaged(PublishedFinding) = .empty;
    defer prior.deinit(gpa);
    if (absent.items.len != 0) assert.panic("comparison received {d} old absent findings; pass an empty list for classifyFindings() to fill", .{absent.items.len});
    prior = try initComparisonIndex(gpa, old, absent);

    var result: Review = .{};
    for (rows) |*row| {
        if (prior.fetchRemove(row.id) != null) {
            row.classification = "unchanged";
            result.unchanged += 1;
        } else {
            row.classification = "new";
            result.new += 1;
            if (std.mem.eql(u8, row.severity, "error")) result.new_counts.errors += 1 else result.new_counts.warnings += 1;
        }
    }
    var remaining = prior.valueIterator();
    while (remaining.next()) |value| {
        var row = value.*;
        row.classification = "absent";
        absent.appendAssumeCapacity(row);
    }
    result.absent = absent.items.len;
    if (result.new + result.unchanged != rows.len) assert.panic("comparison counted {d} new + {d} unchanged among {d} rows; count each row as exactly one of new or unchanged in classifyFindings()", .{ result.new, result.unchanged, rows.len });
    if (result.absent + result.unchanged != old.len) assert.panic("comparison counted {d} absent + {d} unchanged among {d} baseline rows; give every baseline row exactly one outcome in classifyFindings()", .{ result.absent, result.unchanged, old.len });
    return result;
}

pub fn prepare(ctx: anytype, ws: anytype, options: anytype) !void {
    try validateOptions(ctx, ws, options);
    if (ws.rows.len > ws.limits.findings) assert.panic("review input {d} exceeds limit {d}; cap ws.rows at limits.findings before prepare()", .{ ws.rows.len, ws.limits.findings });
    if (ws.baseline_buffer.len == 0) assert.panic("review requires its initialized buffer; allocate baseline_buffer in initWorkspace() first", .{});
    var arena = std.heap.FixedBufferAllocator.init(ws.baseline_buffer);
    const gpa = arena.allocator();
    try identify(gpa, ws);
    var absent: std.ArrayList(PublishedFinding) = .empty;
    defer absent.deinit(gpa);
    ws.review = .{};
    if (options.baseline) |path| {
        if (!options.@"capture-baseline") {
            const snapshot = initSnapshot(&arena, ws.io, path) catch |e| return ctx.fail(.usage, try ws.text.format("Cannot load baseline {s}: {t}.", .{ path, e }), "No findings were accepted. Restore a compatible baseline or explicitly capture a new file.");
            ws.review = try classifyFindings(gpa, ws.rows.items(), snapshot.findings, &absent);
        }
        if (options.@"capture-baseline") {
            ws.review.new = ws.rows.len;
            for (ws.rows.items()) |*row| row.classification = "new";
        }
        if (options.@"capture-baseline" or options.@"update-baseline") {
            writeBaseline(gpa, ws.io, .{ .path = path, .replace = options.@"update-baseline" }, ws.rows.items()) catch |e| return ctx.fail(.io, try ws.text.format("Cannot write baseline {s}: {t}.", .{ path, e }), "Capture refuses to overwrite; use --update-baseline deliberately to accept current findings.");
            const err = ctx.runtime.err;
            try err.writer.print("Baseline recorded: {d} findings; {d} added, {d} retained, {d} absent.\n", .{ ws.rows.len, ws.review.new, ws.review.unchanged, ws.review.absent });
        }
    }
    if (options.baseline != null) try ws.history.describeChanges(&ws.text, ws.rows.items());
    try triage.selectRows(ws, options, absent.items);
}

fn validatePublishedFinding(row: PublishedFinding) !void {
    if (row.id.len != id_hex_length or row.path.len == 0 or row.rule.len == 0 or row.line == 0 or row.column == 0) return error.CorruptBaseline;
    for (row.id) |c| if (!std.ascii.isHex(c)) return error.CorruptBaseline;
    if (!std.mem.eql(u8, row.severity, "error") and !std.mem.eql(u8, row.severity, "warning") and !std.mem.eql(u8, row.severity, "information")) return error.CorruptBaseline;
    if (row.id.len != id_hex_length) assert.panic("validated identity has {d} characters", .{row.id.len});
    if (row.line == 0) assert.panic("validated row has line {d}", .{row.line});
}

fn initIdentityIndex(gpa: std.mem.Allocator, capacity: usize) !std.StringHashMapUnmanaged(usize) {
    if (capacity > max_baseline_findings) return error.TooManyFindings;
    var index: std.StringHashMapUnmanaged(usize) = .empty;
    try index.ensureTotalCapacity(gpa, @intCast(capacity));
    if (index.count() != 0) assert.panic("new identity index contains {d} entries; build a fresh map in initIdentityIndex()", .{index.count()});
    if (index.capacity() < capacity) assert.panic("identity index capacity {d} is below {d}; reserve one entry per row in initIdentityIndex()", .{ index.capacity(), capacity });
    return index;
}

fn initComparisonIndex(gpa: std.mem.Allocator, old: []const PublishedFinding, absent: *std.ArrayList(PublishedFinding)) !std.StringHashMapUnmanaged(PublishedFinding) {
    if (old.len > max_baseline_findings) return error.TooManyBaselineFindings;
    var index: std.StringHashMapUnmanaged(PublishedFinding) = .empty;
    errdefer index.deinit(gpa);
    try index.ensureTotalCapacity(gpa, @intCast(old.len));
    try absent.ensureTotalCapacity(gpa, old.len);
    for (old) |row| index.putAssumeCapacity(row.id, row);
    if (index.count() != old.len) assert.panic("baseline has {d} unique IDs among {d} findings; reject duplicate IDs when loading, as initSnapshot() does", .{ index.count(), old.len });
    if (absent.capacity < old.len) assert.panic("capacity for {d} absent findings is below {d}; reserve one per baseline row in initComparisonIndex()", .{ absent.capacity, old.len });
    return index;
}

pub fn validateOptions(ctx: anytype, ws: anytype, options: anytype) !void {
    if (options.paths.len == 0) assert.panic("validation requires checked paths; pass at least one path to validateOptions()", .{});
    const text = &ws.text;
    if (text.used > text.buffer.len) assert.panic("validation text used {d} exceeds capacity; write to ws.text only through its copy() and format()", .{text.used});
    triage.validate(options) catch |e| return ctx.fail(.usage, try ws.text.format("Invalid baseline/triage options: {t}.", .{e}), "Use --baseline PATH; capture and update are explicit, separate actions without --watch.");
}

test "identifying duplicate findings releases its temporary index" {
    const memory = @import("memory.zig");
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "a.py", .data = "assert value\n" });
    const path = try tmp.dir.realPathFileAlloc(io, "a.py", gpa);
    defer gpa.free(path);
    var source: [1024]u8 = undefined;
    var ws: struct {
        rows: memory.Bounded(PublishedFinding),
        text: memory.Text,
        source: []u8,
        limits: memory.Limits,
        io: std.Io,
    } = .{
        .rows = try .initBounded(gpa, 2, "findings"),
        .text = try .initText(gpa, 4096),
        .source = &source,
        .limits = .{ .findings = 2 },
        .io = io,
    };
    defer gpa.free(ws.rows.buffer);
    defer gpa.free(ws.text.buffer);
    const row: PublishedFinding = .{ .path = path, .line = 1, .column = 1, .severity = "warning", .rule = "assertion-message", .message = "assertion needs context", .fix = "Add a message." };
    try ws.rows.add(row);
    try ws.rows.add(row);
    try identify(gpa, &ws);
    try std.testing.expectEqual(@as(usize, 64), ws.rows.items()[0].id.len);
    try std.testing.expectEqualStrings(try identity(&ws.text, row, "assert value", 0), ws.rows.items()[0].id);
    try std.testing.expectEqualStrings(try identity(&ws.text, row, "assert value", 1), ws.rows.items()[1].id);
}
