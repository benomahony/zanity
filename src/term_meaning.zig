//! term-meaning: a documented function whose name uses a word zanity.toml describes, but whose
//! docstring means something else by it. A word kept for one meaning across the project lets a
//! reader trust it; a function that borrows the word for another sense breaks that trust quietly.
const std = @import("std");
const assert = @import("assert.zig");
const memory = @import("memory.zig");
const vectors = @import("vectors.zig");
const Words = @import("words.zig").Words;
const semantic = @import("semantic.zig");
const intent = @import("intent.zig");
const Insight = semantic.Insight;
const max_terms = @import("config.zig").max_terms;

/// A described word with the embedding of its description.
pub const DescribedTerm = struct {
    word: []const u8,
    text: []const u8,
    vector: []const f32,
};

/// What names are held to: the described terms, and how far a docstring may stray from a
/// description before term-meaning reports.
pub const Meanings = struct {
    terms: []const DescribedTerm,
    threshold: f64,
};

/// The most words of one name compared with the described terms; longer names are cut, as the
/// vocabulary rules cut them.
const max_name_words = 16;

/// Whether `word`, a word of a name, is `term` as written or with a plural s, so
/// `dismissDiagnostics` uses `diagnostic`.
fn usesTerm(word: []const u8, term: []const u8) bool {
    if (word.len == 0 or term.len == 0) assert.panic("comparing the word '{s}' with the term '{s}'; Words yields no empty word and config refuses an empty term", .{ word, term });
    if (std.ascii.eqlIgnoreCase(word, term)) return true;
    const plural = word.len == term.len + 1 and std.ascii.toLower(word[word.len - 1]) == 's';
    if (std.mem.indexOfNone(u8, word, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789") != null) assert.panic("'{s}' holds more than letters and digits; Words splits names on everything else", .{word});
    return plural and std.ascii.eqlIgnoreCase(word[0..term.len], term);
}

/// The terms one name uses, by their index among the described terms.
const UsedTerms = std.StaticBitSet(max_terms);

/// The described term the name doesn't use whose description sits nearest a docstring.
const NearestDescription = struct { index: usize, cosine: f64 };

fn nearestOtherDescription(terms: []const DescribedTerm, used: UsedTerms, doc: []const f32) NearestDescription {
    if (used.count() == 0 or used.count() >= terms.len) assert.panic("looking past {d} used terms of {d} for a nearer description; termMeaning() compares only names that leave a term unused", .{ used.count(), terms.len });
    var nearest: NearestDescription = .{ .index = terms.len, .cosine = -2 };
    for (terms, 0..) |t, i| {
        if (used.isSet(i)) continue;
        const c: f64 = vectors.cosine(t.vector, doc);
        if (c > nearest.cosine) nearest = .{ .index = i, .cosine = c };
    }
    if (nearest.index == terms.len) assert.panic("found no unused description among {d} terms with {d} used", .{ terms.len, used.count() });
    return nearest;
}

/// Scores each documented function whose name uses a word zanity.toml describes by how much
/// nearer its docstring reads to the description of a word the name doesn't use than to its own
/// word's, so `keepAnswer` may read like an answer. It compares as context-outlier scores a name
/// against the contexts: EmbeddingGemma packs cosines close together, so only the comparison says
/// anything, and it names the word the function more likely means. Every score goes to `out`,
/// below the threshold too, for calibrating it.
pub fn termMeaning(scratch: semantic.Room, items: []const intent.Described, meanings: Meanings, out: *memory.Bounded(Insight)) !void {
    const terms = meanings.terms;
    const threshold = meanings.threshold;
    if (!(threshold > 0 and threshold <= 1)) assert.panic("term-meaning at a margin of {d}; config keeps it above 0 and at most 1", .{threshold});
    if (terms.len > max_terms) assert.panic("{d} described terms, more than the {d} config keeps", .{ terms.len, max_terms });
    for (terms) |t| if (t.vector.len == 0 or t.text.len == 0) assert.panic("the term '{s}' has {d} vector values and a {d}-byte description; collectDescriptions() embeds every description", .{ t.word, t.vector.len, t.text.len });
    if (terms.len < 2) return;
    for (items) |item| {
        var words: Words = .{ .text = item.name };
        var used: UsedTerms = .empty;
        for (0..max_name_words) |_| {
            const word = words.next() orelse break;
            for (terms, 0..) |t, i| if (usesTerm(word, t.word)) used.set(i);
        }
        if (used.count() == 0 or used.count() == terms.len) continue;
        const nearest = nearestOtherDescription(terms, used, item.vectors[1]);
        const other = terms[nearest.index].word;
        var each = used.iterator(.{});
        while (each.next()) |i| {
            const t = terms[i];
            const score = nearest.cosine - vectors.cosine(t.vector, item.vectors[1]);
            const message = try scratch.text.format("'{s}' uses '{s}', but its docstring reads {d:.2} nearer what zanity.toml says {s} means than what it says {s} means.", .{ item.name, t.word, score, other, t.word });
            const fix = try scratch.text.format("If '{s}' means {s} as described, rename it to say {s}; if it means {s}, reword its docstring to say so; when a description is what's out of date, change it in zanity.toml.", .{ item.name, other, other, t.word });
            try out.add(.{ .rule = "term-meaning", .path = item.path, .line = item.line, .column = item.column, .name = item.name, .score = score, .threshold = threshold, .subject = item.subject, .message = message, .fix = fix });
        }
    }
}

test "term-meaning reports a function whose docstring reads nearer another word's description than its own" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var out = try memory.Bounded(Insight).initBounded(arena, 8, "insights");
    const diagnostic_meaning = [_]f32{ 1, 0 };
    const failure_meaning = [_]f32{ 0, 1 };
    const terms = [_]DescribedTerm{
        .{ .word = "diagnostic", .text = "A finding located within one document.", .vector = &diagnostic_meaning },
        .{ .word = "failure", .text = "Why a store call failed.", .vector = &failure_meaning },
    };
    const items = [_]intent.Described{
        .{ .name = "dismissDiagnostic", .path = "a.zig", .vectors = .{ &diagnostic_meaning, &diagnostic_meaning, &diagnostic_meaning }, .doc = "/// Drops a finding from the document's list." },
        .{ .name = "client_diagnostics", .path = "a.zig", .vectors = .{ &failure_meaning, &failure_meaning, &failure_meaning }, .doc = "/// What the HTTP client recorded when a request failed." },
        .{ .name = "parseHeader", .path = "a.zig", .vectors = .{ &failure_meaning, &failure_meaning, &failure_meaning }, .doc = "/// Reads a header." },
    };
    try termMeaning(.{ .parent = &.{}, .cluster = &.{}, .centroids = &.{}, .scores = &.{}, .refs = &.{}, .text = &text }, &items, .{ .terms = &terms, .threshold = 0.05 }, &out);
    try std.testing.expectEqual(@as(usize, 2), out.len);
    try std.testing.expect(!out.items()[0].fired());
    try std.testing.expect(out.items()[1].fired());
    try std.testing.expect(std.mem.indexOf(u8, out.items()[1].message, "failure") != null);
}

test "term-meaning needs two described words to compare a docstring against" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var out = try memory.Bounded(Insight).initBounded(arena, 8, "insights");
    const meant = [_]f32{ 1, 0 };
    const terms = [_]DescribedTerm{.{ .word = "store", .text = "zanity's own store of answers.", .vector = &meant }};
    const items = [_]intent.Described{.{ .name = "openStore", .path = "a.zig", .vectors = .{ &meant, &meant, &meant }, .doc = "/// Opens the store." }};
    try termMeaning(.{ .parent = &.{}, .cluster = &.{}, .centroids = &.{}, .scores = &.{}, .refs = &.{}, .text = &text }, &items, .{ .terms = &terms, .threshold = 0.05 }, &out);
    try std.testing.expectEqual(@as(usize, 0), out.len);
}

test "term-meaning counts a word once per name, however often the name repeats it" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var out = try memory.Bounded(Insight).initBounded(arena, 8, "insights");
    const meant = [_]f32{ 1, 0 };
    const elsewhere = [_]f32{ 0, 1 };
    const terms = [_]DescribedTerm{
        .{ .word = "store", .text = "zanity's own store of answers.", .vector = &meant },
        .{ .word = "baseline", .text = "The findings a project has accepted.", .vector = &elsewhere },
    };
    const items = [_]intent.Described{.{ .name = "storeToStore", .path = "a.zig", .vectors = .{ &meant, &meant, &meant }, .doc = "/// Copies one store into another." }};
    try termMeaning(.{ .parent = &.{}, .cluster = &.{}, .centroids = &.{}, .scores = &.{}, .refs = &.{}, .text = &text }, &items, .{ .terms = &terms, .threshold = 0.05 }, &out);
    try std.testing.expectEqual(@as(usize, 1), out.len);
}

test "term-meaning lets a docstring read like another word its name uses" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var out = try memory.Bounded(Insight).initBounded(arena, 8, "insights");
    const keep_meaning = [_]f32{ 1, 0, 0 };
    const answer_meaning = [_]f32{ 0, 1, 0 };
    const baseline_meaning = [_]f32{ 0, 0, 1 };
    const doc = [_]f32{ 0.6, 0.8, 0 };
    const terms = [_]DescribedTerm{
        .{ .word = "keep", .text = "Save into zanity's own store.", .vector = &keep_meaning },
        .{ .word = "answer", .text = "How sure the model was.", .vector = &answer_meaning },
        .{ .word = "baseline", .text = "The findings a project has accepted.", .vector = &baseline_meaning },
    };
    const items = [_]intent.Described{.{ .name = "keepAnswer", .path = "a.zig", .vectors = .{ &doc, &doc, &doc }, .doc = "/// Keeps the model's answer in the store." }};
    try termMeaning(.{ .parent = &.{}, .cluster = &.{}, .centroids = &.{}, .scores = &.{}, .refs = &.{}, .text = &text }, &items, .{ .terms = &terms, .threshold = 0.05 }, &out);
    if (out.len != 2) assert.panic("expected an insight for each of keep and answer, got {d}", .{out.len});
    for (out.items()) |insight| if (insight.fired()) assert.panic("'{s}' fired at {d:.2}; its docstring is nearest answer, a word the name uses", .{ insight.message, insight.score });
    if (std.mem.indexOf(u8, out.items()[0].message, "baseline") == null) assert.panic("expected the comparison against baseline, the term the name doesn't use, got '{s}'", .{out.items()[0].message});
}
