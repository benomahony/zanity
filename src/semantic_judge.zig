const std = @import("std");
const assert = @import("assert.zig");
const memory = @import("memory.zig");
const store = @import("store.zig");
const store_vectors = @import("store_vectors.zig");
const embed = @import("embed.zig");
const documentation = @import("documentation.zig");
const rules = @import("rules.zig");
const strings = @import("strings.zig");
const semantic = @import("semantic.zig");
const semantic_cache = @import("semantic_cache.zig");
const store_runs = @import("store_runs.zig");
const intent = @import("intent.zig");
const term_meaning = @import("term_meaning.zig");
const TermDescription = @import("config.zig").TermDescription;
const facts_module = @import("facts.zig");
const Unit = facts_module.Unit;
const Definition = facts_module.Definition;
const Finding = facts_module.Finding;
const Allocator = std.mem.Allocator;

pub const Embedded = struct {
    units: []const Unit,
    definitions: []const Definition,
    findings: *memory.Bounded(Finding),
    enabled: rules.RuleSet,
    thresholds: semantic.Thresholds,
    /// What zanity.toml says the project's words mean, which term-meaning holds names to.
    descriptions: []const TermDescription = &.{},
    /// The run's key, when it has one, under which its insights are read and kept.
    run: ?store_runs.RunScope = null,
    /// Whether to keep this run's insights for the next, which watched checks don't.
    keep: bool = false,
};

const Judging = struct {
    named: memory.Bounded(semantic.Named),
    bodies: memory.Bounded(semantic.Coded),
    described: memory.Bounded(intent.Described),
    insights: memory.Bounded(semantic.Insight),
    seen: std.DynamicBitSetUnmanaged,
    centroids: []f32,
    scores: []f32,
    refs: [][]const f32,

    fn initJudging(gpa: Allocator, texts: usize, dimensions: usize) !Judging {
        if (texts == 0 or dimensions == 0) assert.panic("judging {d} texts of {d} values; judge() returns before when nothing was embedded", .{ texts, dimensions });
        const judging: Judging = .{
            .named = try .initBounded(gpa, texts, "names to compare"),
            .bodies = try .initBounded(gpa, texts, "bodies to compare"),
            .described = try .initBounded(gpa, texts, "documented functions to compare"),
            .insights = try .initBounded(gpa, 4 * texts, "embedding insights"),
            .seen = try .initEmpty(gpa, texts),
            .centroids = &.{},
            .scores = try memory.reserveUninitialized(gpa, f32, texts),
            .refs = try memory.reserveUninitialized(gpa, []const f32, texts),
        };
        if (judging.scores.len != texts) assert.panic("reserved {d} scores for {d} texts", .{ judging.scores.len, texts });
        return judging;
    }
};

fn twinned(findings: []const Finding, unit: *const Unit) bool {
    if (unit.end_line < unit.line) assert.panic("{s}: '{s}' ends before it starts; facts.unit() records its first line first", .{ unit.path, unit.name });
    const found = for (findings) |f| {
        if (std.mem.eql(u8, f.rule, "structural-twins") and std.mem.eql(u8, f.path, unit.path) and f.line >= unit.line and f.line <= unit.end_line) break true;
    } else false;
    if (found and findings.len == 0) assert.panic("found a twin among no findings", .{});
    return found;
}

/// Gathers the bodies semantic-coupling compares and the functions intent-mismatch reads. A
/// function a framework or the operating system calls by a fixed name, such as `main`, has a
/// name its author didn't choose, which says nothing for its docstring and body to agree with.
fn collectFunctions(e: *const embed.Embedding, j: *Judging, settled: []const Finding) error{LimitExceeded}!void {
    if (e.dimensions == 0) assert.panic("collecting {d} functions to compare before any vector was fetched; fetch() runs first", .{e.units.len});
    const before = j.bodies.len + j.described.len;
    for (e.units.items()) |row| {
        const u = row.unit;
        const subject = e.entryHash(row.body);
        if (u.kind != .@"test" and u.end_line - u.line + 1 >= rules.min_twin_lines and !twinned(settled, u)) try j.bodies.add(.{ .name = u.name, .path = u.path, .line = u.line, .column = u.column, .vector = e.vector(row.body), .subject = subject, .source = u.source });
        const doc = row.doc orelse continue;
        if (strings.contains(&rules.entry_points, u.name)) continue;
        try j.described.add(.{ .name = u.name, .path = u.path, .line = u.line, .column = u.column, .vectors = .{ e.vector(row.name), e.vector(doc), e.vector(row.body) }, .doc = documentation.docOf(u.source), .subject = subject });
    }
    if (j.bodies.len + j.described.len - before > 2 * e.units.len) assert.panic("collected {d} functions to compare from {d}; each is added at most once to each list", .{ j.bodies.len + j.described.len - before, e.units.len });
}

pub fn judge(e: *embed.Embedding, run: Embedded) !void {
    if (run.enabled.len == 0) assert.panic("judging embeddings with no rules enabled; a check enables at least one", .{});
    if (e.entries.len != 0) assert.panic("judging {d} texts collected before; judge() collects them", .{e.entries.len});
    try e.collect(run.units, run.definitions);
    const description_texts: []u32 = if (run.descriptions.len > 0) try memory.reserveUninitialized(e.gpa, u32, run.descriptions.len) else &.{};
    try e.collectDescriptions(run.descriptions, description_texts);
    var cached = try cacheFor(e, run);
    if (cached) |*c| if (try semantic_cache.replay(&e.store, c.key, &c.room, &e.text)) |insights| {
        e.stats.replayed = true;
        return report(e, insights, run.findings);
    };
    try e.fetch();
    if (!e.judging or e.dimensions == 0 or e.entries.len == 0) return;
    const insights = try insightsOf(e, run, description_texts);
    if (run.keep) if (cached) |*c| try semantic_cache.keep(&e.store, c.key, &c.room, insights);
    try report(e, insights, run.findings);
}

/// Where a run's insights are read from and kept, and the memory that takes.
const Cached = struct { key: store_runs.RunScope, room: semantic_cache.CacheRoom };

/// Where this run's insights are kept, or null when it judges nothing or has no key to keep them
/// under, as when --fix rewrites the files it read.
fn cacheFor(e: *embed.Embedding, run: Embedded) !?Cached {
    if (e.model.len == 0) assert.panic("caching insights under no model; initEmbedding() names one", .{});
    if (e.stats.texts != e.entries.len) assert.panic("caching insights with {d} of {d} texts counted; collect them first", .{ e.stats.texts, e.entries.len });
    if (!e.judging or e.entries.len == 0) return null;
    const r = run.run orelse return null;
    return .{ .key = semantic_cache.keyOf(r, e.model), .room = try semantic_cache.CacheRoom.initCacheRoom(e.gpa, 4 * e.entries.len) };
}

/// What each enabled rule finds in the vectors fetch() filled, fired or not.
fn insightsOf(e: *embed.Embedding, run: Embedded, description_texts: []const u32) ![]const semantic.Insight {
    if (e.dimensions == 0 or e.entries.len == 0) assert.panic("judging {d} texts of {d} values; judge() returns before when nothing was embedded", .{ e.entries.len, e.dimensions });
    if (description_texts.len != run.descriptions.len) assert.panic("{d} description texts for {d} descriptions", .{ description_texts.len, run.descriptions.len });
    var j = try Judging.initJudging(e.gpa, e.entries.len, e.dimensions);
    j.centroids = try memory.reserveUninitialized(e.gpa, f32, @max(semantic.max_contexts * e.dimensions, e.entries.len));
    for (e.names.items()) |row| {
        if (j.seen.isSet(row.name)) continue;
        j.seen.set(row.name);
        const d = row.definition;
        try j.named.add(.{ .name = d.name, .path = d.path, .line = d.line, .column = d.column, .scope = d.scope, .vector = e.vector(row.name), .subject = e.entryHash(row.name) });
    }
    try collectFunctions(e, &j, run.findings.items());
    const scratch: semantic.Room = .{ .io = e.io, .parent = e.parent, .cluster = e.cluster, .centroids = j.centroids, .scores = j.scores, .refs = j.refs, .text = &e.text };
    const t = run.thresholds;
    if (run.enabled.enabled("near-synonym")) try semantic.nearSynonyms(scratch, j.named.items(), t.@"near-synonym", &j.insights);
    if (run.enabled.enabled("context-outlier")) try semantic.contextOutliers(scratch, j.named.items(), t.@"context-outlier", &j.insights);
    if (run.enabled.enabled("semantic-coupling")) try semantic.semanticCoupling(scratch, j.bodies.items(), t.@"semantic-coupling", &j.insights);
    if (run.enabled.enabled("intent-mismatch")) try intent.intentMismatch(scratch, j.described.items(), t.@"intent-mismatch", &j.insights);
    if (run.enabled.enabled("term-meaning") and run.descriptions.len > 0) try term_meaning.termMeaning(scratch, j.described.items(), .{ .terms = try describedTerms(e, run.descriptions, description_texts), .threshold = t.@"term-meaning" }, &j.insights);
    return j.insights.items();
}

/// Each described term with its description's embedding, which fetch() has filled.
fn describedTerms(e: *const embed.Embedding, descriptions: []const TermDescription, texts: []const u32) error{OutOfMemory}![]const term_meaning.DescribedTerm {
    if (descriptions.len == 0 or texts.len != descriptions.len) assert.panic("pairing {d} descriptions with {d} embedded texts; judge() embeds one per description", .{ descriptions.len, texts.len });
    const terms = try memory.reserveUninitialized(e.gpa, term_meaning.DescribedTerm, descriptions.len);
    for (descriptions, texts, terms) |d, text, *term| term.* = .{ .word = d.word, .text = d.text, .vector = e.vector(text) };
    if (terms[0].vector.len != e.dimensions) assert.panic("the description of '{s}' has {d} values, not the {d} every vector has", .{ terms[0].word, terms[0].vector.len, e.dimensions });
    return terms;
}

fn report(e: *embed.Embedding, insights: []const semantic.Insight, findings: *memory.Bounded(Finding)) !void {
    if (e.model.len == 0) assert.panic("observing embedding rules under no model; initEmbedding() names it", .{});
    const before = findings.len;
    try store_vectors.batched(&e.store, .begin);
    for (insights) |i| {
        const p = std.math.clamp(i.score, 0, 1);
        const fired = p >= i.threshold;
        try e.store.observe(.{ .path = i.path, .rule = i.rule, .unit = i.subject, .unit_name = i.name, .line = i.line + 1, .language = "", .model = e.model, .question = store.digest(&.{i.rule}), .probability = p, .threshold = i.threshold, .fired = fired });
        if (!fired or try e.store.labelled(i.rule, i.subject) == false) continue;
        try findings.add(.{ .path = i.path, .line = i.line, .column = i.column, .rule = i.rule, .message = i.message, .fix = i.fix });
    }
    try store_vectors.batched(&e.store, .commit);
    if (findings.len - before > insights.len) assert.panic("{d} findings from {d} insights", .{ findings.len - before, insights.len });
}
