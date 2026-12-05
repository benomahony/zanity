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

/// Scores each documented function whose name uses a described term by how far its docstring sits
/// from the term's description, as one minus their cosine. Each pair is kept as an insight, so a
/// score below the threshold is still recorded for calibrating it.
pub fn termMeaning(scratch: semantic.Room, items: []const intent.Described, meanings: Meanings, out: *memory.Bounded(Insight)) !void {
    const terms = meanings.terms;
    const threshold = meanings.threshold;
    if (!(threshold > 0 and threshold <= 1)) assert.panic("term-meaning at a threshold of {d}; config keeps it above 0 and at most 1", .{threshold});
    if (terms.len > max_terms) assert.panic("{d} described terms, more than the {d} config keeps", .{ terms.len, max_terms });
    for (terms) |t| if (t.vector.len == 0 or t.text.len == 0) assert.panic("the term '{s}' has {d} vector values and a {d}-byte description; collectDescriptions() embeds every description", .{ t.word, t.vector.len, t.text.len });
    for (items) |item| {
        var words: Words = .{ .text = item.name };
        var used = std.StaticBitSet(max_terms).initEmpty();
        for (0..max_name_words) |_| {
            const word = words.next() orelse break;
            for (terms, 0..) |t, i| {
                if (used.isSet(i) or !usesTerm(word, t.word)) continue;
                used.set(i);
                const score: f64 = 1 - vectors.cosine(t.vector, item.vectors[1]);
                const message = try scratch.text.format("'{s}' uses '{s}', but its docstring is {d:.2} from what zanity.toml says {s} means: \"{s}\".", .{ item.name, t.word, score, t.word, t.text });
                const fix = try scratch.text.format("Rename '{s}' to a word for what it does, or, if it does mean {s} as described, say so in its docstring; when the description is what's out of date, change it in zanity.toml.", .{ item.name, t.word });
                try out.add(.{ .rule = "term-meaning", .path = item.path, .line = item.line, .column = item.column, .name = item.name, .score = score, .threshold = threshold, .subject = item.subject, .message = message, .fix = fix });
            }
        }
    }
}

test "term-meaning scores a function by how far its docstring is from the description of a word in its name" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var out = try memory.Bounded(Insight).initBounded(arena, 8, "insights");
    const meant = [_]f32{ 1, 0 };
    const other = [_]f32{ 0, 1 };
    const terms = [_]DescribedTerm{.{ .word = "diagnostic", .text = "A finding located within one document.", .vector = &meant }};
    const items = [_]intent.Described{
        .{ .name = "dismissDiagnostic", .path = "a.zig", .vectors = .{ &meant, &meant, &meant }, .doc = "/// Drops a finding from the document's list." },
        .{ .name = "client_diagnostics", .path = "a.zig", .vectors = .{ &other, &other, &other }, .doc = "/// What the HTTP client recorded when a request failed." },
        .{ .name = "parseHeader", .path = "a.zig", .vectors = .{ &other, &other, &other }, .doc = "/// Reads a header." },
    };
    try termMeaning(.{ .parent = &.{}, .cluster = &.{}, .centroids = &.{}, .scores = &.{}, .refs = &.{}, .text = &text }, &items, .{ .terms = &terms, .threshold = 0.3 }, &out);
    try std.testing.expectEqual(@as(usize, 2), out.len);
    try std.testing.expectApproxEqAbs(@as(f64, 0), out.items()[0].score, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 1), out.items()[1].score, 1e-6);
    try std.testing.expect(out.items()[1].fired());
    try std.testing.expect(!out.items()[0].fired());
}

test "term-meaning counts a word once per name, however often the name repeats it" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var out = try memory.Bounded(Insight).initBounded(arena, 8, "insights");
    const meant = [_]f32{ 1, 0 };
    const terms = [_]DescribedTerm{.{ .word = "store", .text = "zanity's own store of answers.", .vector = &meant }};
    const items = [_]intent.Described{.{ .name = "storeToStore", .path = "a.zig", .vectors = .{ &meant, &meant, &meant }, .doc = "/// Copies one store into another." }};
    try termMeaning(.{ .parent = &.{}, .cluster = &.{}, .centroids = &.{}, .scores = &.{}, .refs = &.{}, .text = &text }, &items, .{ .terms = &terms, .threshold = 0.3 }, &out);
    try std.testing.expectEqual(@as(usize, 1), out.len);
}
