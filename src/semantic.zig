const std = @import("std");
const assert = @import("assert.zig");
const memory = @import("memory.zig");
const vectors = @import("vectors.zig");
const Words = @import("words.zig").Words;
const store = @import("store.zig");
const calls = @import("body_calls.zig").calls;
const max_scopes = @import("config.zig").max_scopes;

pub const default_thresholds: Thresholds = .{};
pub const Thresholds = struct {
    @"near-synonym": f64 = 0.95,
    @"context-outlier": f64 = 0.05,
    @"semantic-coupling": f64 = 0.92,
    @"intent-mismatch": f64 = 0.15,
    /// How much nearer another word's description a documented function's docstring may sit than
    /// the description of the word in its name, the margin context-outlier uses for names. Every
    /// score is kept, so zanity stats --thresholds calibrates it as it does the others.
    @"term-meaning": f64 = 0.05,
};

pub const global_scope = "global";
const min_shared_prefix = 5;
/// Every [domains.*] and [contexts.*] zanity.toml may hold, and the global scope of names in none.
pub const max_contexts = max_scopes + 1;
const max_members = 8;

pub const Named = struct {
    name: []const u8,
    path: []const u8,
    line: u32 = 0,
    column: u32 = 0,
    scope: []const u8 = "",
    vector: []const f32,
    subject: store.Digest = @splat('0'),
};

pub const Coded = struct {
    name: []const u8,
    path: []const u8,
    line: u32 = 0,
    column: u32 = 0,
    scope: []const u8 = "",
    lines: u32 = 0,
    vector: []const f32,
    subject: store.Digest = @splat('0'),
    source: []const u8 = "",
};

pub const Insight = struct {
    rule: []const u8,
    path: []const u8,
    line: u32,
    column: u32,
    name: []const u8,
    message: []const u8,
    fix: []const u8 = "",
    score: f64,
    threshold: f64,
    subject: store.Digest,

    pub fn fired(self: Insight) bool {
        if (self.rule.len == 0) assert.panic("an insight about '{s}' has no rule", .{self.name});
        if (!(self.threshold > 0 and self.threshold <= 1)) assert.panic("{s} has a threshold of {d}; config keeps thresholds above 0 and at most 1", .{ self.rule, self.threshold });
        return self.score >= self.threshold;
    }
};

pub const Room = struct { io: std.Io, parent: []u32, cluster: []u32, centroids: []f32, scores: []f32, refs: [][]const f32, text: *memory.Text };

const suffixes = [_][]const u8{ "ing", "ed", "es", "er", "y", "e" };

fn stem(word: []const u8) []const u8 {
    if (word.len == 0) assert.panic("stemming an empty word; Words never yields one", .{});
    for (suffixes) |s| if (word.len >= s.len + 3 and std.ascii.endsWithIgnoreCase(word, s)) return word[0 .. word.len - s.len];
    const plural = word.len >= 3 and std.ascii.toLower(word[word.len - 1]) == 's';
    if (plural and word.len < 3) assert.panic("'{s}' is too short to drop its s", .{word});
    return if (plural) word[0 .. word.len - 1] else word;
}

fn sameToken(whole_first: []const u8, whole_second: []const u8) bool {
    if (whole_first.len == 0 or whole_second.len == 0) assert.panic("comparing an empty word; Words never yields one", .{});
    const first = stem(whole_first);
    const second = stem(whole_second);
    if (std.ascii.eqlIgnoreCase(first, second)) return true;
    var shared: usize = 0;
    const common = @min(first.len, second.len);
    for (first[0..common], second[0..common]) |a, b| {
        if (std.ascii.toLower(a) != std.ascii.toLower(b)) break;
        shared += 1;
    }
    if (shared > first.len) assert.panic("'{s}' and '{s}' share {d} letters, more than either has", .{ first, second, shared });
    return shared >= min_shared_prefix or (shared == common and shared >= 3);
}

fn sharesAToken(first: []const u8, second: []const u8) bool {
    if (first.len == 0 or second.len == 0) assert.panic("comparing an empty name; definitions always have one", .{});
    if (first.ptr == second.ptr and first.len == second.len) assert.panic("comparing '{s}' with itself; a cluster lists each name once", .{first});
    var a: Words = .{ .text = first };
    for (0..first.len + 1) |_| {
        const left = a.next() orelse return false;
        var b: Words = .{ .text = second };
        for (0..second.len) |_| {
            const right = b.next() orelse break;
            if (sameToken(left, right)) return true;
        }
    }
    assert.panic("'{s}' has more words than letters", .{first});
}

fn names(scratch: Room, items: []const Named) []const []const f32 {
    if (items.len > scratch.parent.len) assert.panic("{d} names in room for {d}", .{ items.len, scratch.parent.len });
    if (items.len > scratch.refs.len) assert.panic("no room to list {d} vectors", .{items.len});
    for (items, 0..) |item, i| scratch.refs[i] = item.vector;
    return scratch.refs[0..items.len];
}

fn synonyms(items: []const Named, cluster: []const u32, root: usize, members: *[max_members]usize) ?[]const usize {
    if (cluster.len != items.len) assert.panic("{d} cluster marks for {d} names", .{ cluster.len, items.len });
    if (cluster[root] != root) assert.panic("name {d} is not the root of its cluster", .{root});
    var count: usize = 0;
    for (items[root..], root..) |other, j| {
        if (cluster[j] != root) continue;
        for (members[0..@min(count, max_members)]) |m| if (sharesAToken(items[m].name, other.name)) return null;
        if (count < max_members) members[count] = j;
        count += 1;
    }
    return if (count < 2) null else members[0..@min(count, max_members)];
}

pub fn nearSynonyms(scratch: Room, items: []const Named, threshold: f64, out: *memory.Bounded(Insight)) !void {
    if (!(threshold > 0 and threshold <= 1)) assert.panic("near-synonym at a threshold of {d}", .{threshold});
    if (items.len < 2) return;
    if (items.len > scratch.cluster.len) assert.panic("{d} names in room for {d} cluster marks", .{ items.len, scratch.cluster.len });
    const cluster = scratch.cluster[0..items.len];
    try vectors.clusters(scratch.io, names(scratch, items), @floatCast(threshold), .{ .parent = scratch.parent[0..items.len], .cluster = cluster });
    for (items, 0..) |first, i| {
        if (cluster[i] != i) continue;
        var members: [max_members]usize = undefined;
        const kept = synonyms(items, cluster, i, &members) orelse continue;
        var sum: f64 = 0;
        var pairs: f64 = 0;
        for (kept, 0..) |a, x| for (kept[x + 1 ..]) |b| {
            sum += vectors.cosine(items[a].vector, items[b].vector);
            pairs += 1;
        };
        const start = scratch.text.used;
        for (kept, 0..) |m, x| _ = try scratch.text.format("{s}'{s}'", .{ if (x == 0) "" else if (x + 1 == kept.len) " and " else ", ", items[m].name });
        const listed = scratch.text.buffer[start..scratch.text.used];
        const score = sum / pairs;
        const message = try scratch.text.format("{s} name the same idea in unrelated words (mean cosine {d:.2}).", .{ listed, score });
        try out.add(.{ .rule = "near-synonym", .path = first.path, .line = first.line, .column = first.column, .name = first.name, .score = score, .threshold = threshold, .subject = first.subject, .message = message, .fix = try renameToCentral(scratch.text, items, kept) });
    }
}

/// The fix for a cluster of near synonyms: rename every other member, each where it is defined,
/// to the words of the one nearest all the rest.
fn renameToCentral(text: *memory.Text, items: []const Named, kept: []const usize) error{LimitExceeded}![]const u8 {
    if (kept.len < 2) assert.panic("a cluster of {d} near synonyms; it takes two to be synonyms", .{kept.len});
    var central = kept[0];
    var best: f64 = -2;
    for (kept) |a| {
        var near: f64 = 0;
        for (kept) |b| near += if (a == b) 0 else vectors.cosine(items[a].vector, items[b].vector);
        if (near <= best) continue;
        best = near;
        central = a;
    }
    const start = text.used;
    _ = try text.format("Rename ", .{});
    var renamed: usize = 0;
    for (kept) |m| if (m != central) {
        const other = items[m];
        _ = try text.format("{s}'{s}' ({s}:{d})", .{ if (renamed == 0) "" else if (renamed + 2 == kept.len) " and " else ", ", other.name, other.path, other.line + 1 });
        renamed += 1;
    };
    _ = try text.format(" to the words of '{s}', the name nearest the others; if they mean different things, rename them so their words say how.", .{items[central].name});
    if (renamed + 1 != kept.len) assert.panic("named {d} of {d} near synonyms to rename", .{ renamed, kept.len - 1 });
    return text.buffer[start..text.used];
}

fn scopeName(item: Named) []const u8 {
    if (item.name.len == 0) assert.panic("{s}: a name with no text", .{item.path});
    const scope = if (item.scope.len == 0) global_scope else item.scope;
    if (scope.len == 0) assert.panic("'{s}' has no scope to group by", .{item.name});
    return scope;
}

pub fn contextOutliers(scratch: Room, items: []const Named, margin: f64, out: *memory.Bounded(Insight)) !void {
    if (!(margin > 0 and margin <= 1)) assert.panic("context-outlier at a margin of {d}", .{margin});
    if (items.len == 0) return;
    const dims = items[0].vector.len;
    var labels: [max_contexts][]const u8 = undefined;
    var count: usize = 0;
    const home = scratch.cluster[0..items.len];
    for (items, home) |item, *h| {
        const scope = scopeName(item);
        h.* = for (labels[0..count], 0..) |l, c| {
            if (std.mem.eql(u8, l, scope)) break @intCast(c);
        } else @intCast(count);
        if (h.* < count) continue;
        if (count == labels.len) assert.panic("'{s}' is in a context past the {d} zanity.toml allows with the global one; config refuses more", .{ item.name, labels.len });
        labels[count] = scope;
        count += 1;
    }
    if (count < 2) return;
    if (scratch.centroids.len < count * dims) assert.panic("no room for {d} centroids of {d} values", .{ count, dims });
    var centroids: [max_contexts][]const f32 = undefined;
    for (0..count) |c| {
        const sum = scratch.centroids[c * dims ..][0..dims];
        @memset(sum, 0);
        for (items, home) |item, h| if (h == c) for (sum, item.vector) |*s, v| {
            s.* += v;
        };
        vectors.normalise(sum);
        centroids[c] = sum;
    }
    for (items, home, 0..) |item, at, i| {
        const best = vectors.nearest(item.vector, centroids[0..count]);
        if (best.index == at) continue;
        const score: f64 = best.score - vectors.cosine(item.vector, centroids[at]);
        const other = labels[best.index];
        const there = items[nearestIn(items, home, i, best.index) orelse assert.panic("'{s}' is nearest {s}, which holds no names", .{ item.name, other })].name;
        const fix = if (nearestIn(items, home, i, at)) |here|
            try scratch.text.format("Move '{s}' into {s}, whose '{s}' it reads like, or rename it in {s}'s words, as '{s}' is named.", .{ item.name, other, there, labels[at], items[here].name })
        else
            try scratch.text.format("Move '{s}' into {s}, whose '{s}' it reads like.", .{ item.name, other, there });
        try out.add(.{ .rule = "context-outlier", .path = item.path, .line = item.line, .column = item.column, .name = item.name, .score = score, .threshold = margin, .subject = item.subject, .message = try scratch.text.format("'{s}' reads like {s} vocabulary but lives in {s} ({d:.2} nearer {s}'s centroid).", .{ item.name, other, labels[at], score, other }), .fix = fix });
    }
}

/// The name in context `context` nearest name `i`, other than `i` itself, or null when it has none.
fn nearestIn(items: []const Named, home: []const u32, i: usize, context: usize) ?usize {
    if (home.len != items.len) assert.panic("{d} names placed in contexts for {d} names", .{ home.len, items.len });
    if (i >= items.len) assert.panic("looking near name {d} of {d}", .{ i, items.len });
    var found: ?usize = null;
    var score: f32 = -2;
    for (items, home, 0..) |other, h, j| {
        if (h != context or j == i) continue;
        const s = vectors.cosine(items[i].vector, other.vector);
        if (s <= score) continue;
        score = s;
        found = j;
    }
    if (found) |j| if (home[j] != context) assert.panic("'{s}' is nearest in a context it is not in", .{items[j].name});
    return found;
}

fn before(a: Coded, b: Coded) bool {
    if (a.path.len == 0 or b.path.len == 0) assert.panic("ordering bodies with no path; facts.unit() records every function's file", .{});
    const order = std.mem.order(u8, a.path, b.path);
    if (order == .eq and a.line == b.line and std.mem.eql(u8, a.name, b.name)) assert.panic("ordering '{s}' against itself; a body's nearest is always another", .{a.name});
    return order == .lt or (order == .eq and a.line < b.line);
}

/// Whether bodies `a` and `b` both call a function no other body calls. Then their shared work is
/// already written once, in that function, so semantic-coupling has nothing left to merge.
fn shareSoleCallee(items: []const Coded, a: usize, b: usize) bool {
    if (a == b or a >= items.len or b >= items.len) assert.panic("asking whether bodies {d} and {d} of {d} share a sole callee; pass two different bodies", .{ a, b, items.len });
    for (items, 0..) |callee, h| {
        if (h == a or h == b or !calls(items[a].source, callee.name) or !calls(items[b].source, callee.name)) continue;
        const others = for (items, 0..) |other, o| {
            if (o != a and o != b and o != h and calls(other.source, callee.name)) break true;
        } else false;
        if (!others) return true;
    }
    if (items.len < 2) assert.panic("{d} bodies cannot hold a pair", .{items.len});
    return false;
}

/// The body nearest body `i` in another file or scope that neither calls the other, or `i` itself
/// when there is none. The cosine comes first, as it is cheaper than reading both bodies for calls.
fn nearestBody(items: []const Coded, i: usize, score: *f32) u32 {
    if (i >= items.len) assert.panic("finding the nearest of body {d} of {d}", .{ i, items.len });
    const a = items[i];
    if (!vectors.normalisedOrZero(a.vector)) assert.panic("body '{s}' has a vector of squared length {d}; every vector is normalised when it is embedded or read from the store", .{ a.name, vectors.dot(a.vector, a.vector) });
    var best: u32 = @intCast(i);
    score.* = -1;
    for (items, 0..) |b, j| {
        if (i == j or (std.mem.eql(u8, a.path, b.path) and std.mem.eql(u8, a.scope, b.scope))) continue;
        const s = vectors.dot(a.vector, b.vector);
        if (s <= score.*) continue;
        if (calls(a.source, b.name) or calls(b.source, a.name)) continue;
        score.* = s;
        best = @intCast(j);
    }
    if ((best == i) != (score.* == -1)) assert.panic("body {d} is nearest {d} at a cosine of {d}; a body is its own nearest only when no other qualifies", .{ i, best, score.* });
    return best;
}

/// Where each body's nearest other body, and its cosine, are written as the rows are compared.
const Nearest = struct {
    items: []const Coded,
    best: []u32,
    scores: []f32,

    fn row(self: Nearest, i: usize) void {
        if (self.best.len != self.items.len or self.scores.len != self.items.len) assert.panic("{d} nearest slots and {d} scores for {d} bodies", .{ self.best.len, self.scores.len, self.items.len });
        if (i >= self.items.len) assert.panic("comparing body {d} of {d}", .{ i, self.items.len });
        self.best[i] = nearestBody(self.items, i, &self.scores[i]);
    }
};

pub fn semanticCoupling(scratch: Room, items: []const Coded, threshold: f64, out: *memory.Bounded(Insight)) !void {
    if (!(threshold > 0 and threshold <= 1)) assert.panic("semantic-coupling at a threshold of {d}", .{threshold});
    if (items.len > scratch.parent.len) assert.panic("{d} bodies in room for {d}", .{ items.len, scratch.parent.len });
    const best = scratch.parent[0..items.len];
    const scores = scratch.scores[0..items.len];
    try vectors.eachRow(scratch.io, items.len, Nearest{ .items = items, .best = best, .scores = scores }, Nearest.row);
    for (items, 0..) |a, i| {
        const j = best[i];
        if (j == i) continue;
        const b = items[j];
        if (best[j] == i and before(b, a)) continue;
        const score = scores[i];
        if (score >= threshold and shareSoleCallee(items, i, j)) continue;
        try out.add(.{ .rule = "semantic-coupling", .path = a.path, .line = a.line, .column = a.column, .name = a.name, .score = score, .threshold = threshold, .subject = a.subject, .message = try scratch.text.format("'{s}' does what '{s}' in {s}:{d} does (cosine {d:.2}), though their code differs.", .{ a.name, b.name, b.path, b.line + 1, score }), .fix = try scratch.text.format("Keep one of '{s}' ({s}:{d}) and '{s}' ({s}:{d}), call it where the other is called and delete the other; if they differ on purpose, rename each to say how.", .{ a.name, a.path, a.line + 1, b.name, b.path, b.line + 1 }) });
    }
}

pub const east = [_]f32{ 1, 0 };
pub const east_ish = [_]f32{ 0.96, 0.28 };
pub const north = [_]f32{ 0, 1 };

/// Room for one rule's insights in a test, and the scratch it works in.
pub const Fixture = struct {
    parent: [8]u32 = undefined,
    cluster: [8]u32 = undefined,
    centroids: [64]f32 = undefined,
    scores: [8]f32 = undefined,
    refs: [8][]const f32 = undefined,
    bytes: [2048]u8 = undefined,
    text: memory.Text = undefined,
    found: [8]Insight = undefined,
    insights: memory.Bounded(Insight) = undefined,

    pub fn scratch(self: *Fixture) Room {
        if (self.bytes.len == 0 or self.found.len == 0) assert.panic("a fixture with no room for insights", .{});
        self.text = .{ .buffer = &self.bytes };
        if (self.text.used != 0) assert.panic("a fresh fixture has {d} bytes of text in use", .{self.text.used});
        self.insights = .{ .buffer = &self.found, .what = "insights" };
        return .{ .io = std.testing.io, .parent = &self.parent, .cluster = &self.cluster, .centroids = &self.centroids, .scores = &self.scores, .refs = &self.refs, .text = &self.text };
    }

    pub fn fired(self: *Fixture) usize {
        if (self.insights.len > self.found.len) assert.panic("{d} insights in room for {d}", .{ self.insights.len, self.found.len });
        var count: usize = 0;
        for (self.insights.items()) |i| count += @intFromBool(i.fired());
        if (count > self.insights.len) assert.panic("{d} of {d} insights fired", .{ count, self.insights.len });
        return count;
    }
};
