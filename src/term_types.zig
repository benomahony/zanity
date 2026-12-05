//! term-without-type: a function whose name uses a word zanity.toml links to types, but which
//! uses none of them anywhere: no parameter, local, call or return names one. A word a project
//! ties to its types means those types; a function that borrows the word without them means
//! something else by it, or works on the meaning through a type the vocabulary doesn't know yet.
const std = @import("std");
const assert = @import("assert.zig");
const memory = @import("memory.zig");
const config_module = @import("config.zig");
const facts_module = @import("facts.zig");
const usesTerm = @import("words.zig").usesTerm;
const Words = @import("words.zig").Words;
const Facts = facts_module.Facts;
const Finding = facts_module.Finding;
const Function = facts_module.Function;
const TermType = config_module.TermType;
const Use = facts_module.Use;
const Holding = facts_module.Holding;
const max_terms = config_module.max_terms;

/// Words of one name compared with the linked terms; longer names are cut, as the vocabulary
/// rules cut them.
const max_name_words = 16;

/// What term-without-type reads and where it reports.
pub const Linked = struct {
    /// The term types zanity.toml lists, each word's types side by side.
    types: []const TermType,
    text: *memory.Text,
    findings: *memory.Bounded(Finding),
};

/// Reports each function whose name uses a linked word but which uses none of the word's types,
/// itself or through a type it uses that holds one, as `self: *Batch` holds Batch's `*Facts`.
/// A function is held to it only where its code names its types: it declares a type for every
/// parameter, or uses a type the vocabulary links. Code that names none is left to term-meaning.
pub fn termWithoutType(facts: *Facts, linked: Linked) error{LimitExceeded}!void {
    const types = linked.types;
    if (types.len == 0 or types.len > max_terms) assert.panic("checking {d} linked types; checkVocabulary() runs term-without-type only with 1 to {d}", .{ types.len, max_terms });
    var hashes: [max_terms]u64 = undefined;
    for (types, 0..) |t, i| hashes[i] = facts_module.nameHash(t.type_name);
    const functions = facts.functions.items();
    const uses = facts.uses.items();
    const holds = facts.holds.items();
    std.mem.sort(Holding, holds, {}, Holding.before);
    const before = linked.findings.len;
    var at: usize = 0;
    for (functions, 0..) |f, i| {
        const start = at;
        while (at < uses.len and uses[at].function == i) at += 1;
        if (at < uses.len and uses[at].function < i) assert.panic("the use at {d} belongs to function {d}, before {d}; Facts.addUses() keeps uses sorted by function", .{ at, uses[at].function, i });
        const reach: Reach = .{ .used = uses[start..at], .holds = holds };
        if (f.types.len == 0 and !reach.anyOf(hashes[0..types.len])) continue;
        try checkFunction(f, reach, .{ .types = types, .hashes = hashes[0..types.len] }, linked);
    }
    if (at != uses.len) assert.panic("{d} uses belong to no recorded function; record a use only inside a recorded function", .{uses.len - at});
    if (linked.findings.len < before) assert.panic("term-without-type dropped findings from {d} to {d}; it may only add", .{ before, linked.findings.len });
}

/// The linked types and their name hashes, side by side.
const Hashed = struct { types: []const TermType, hashes: []const u64 };

/// What one function reaches: the names it uses, and every type's holdings, sorted by holder,
/// so a type it uses lends it what that type holds.
const Reach = struct {
    used: []const Use,
    holds: []const Holding,

    /// Whether the function uses any of `hashes`, itself or through a type it uses.
    fn anyOf(self: Reach, hashes: []const u64) bool {
        if (hashes.len == 0 or hashes.len > max_terms) assert.panic("looking for {d} type hashes; a word links 1 to {d} types", .{ hashes.len, max_terms });
        for (self.used) |u| {
            if (u.name == 0) assert.panic("function {d} uses the 0 hash; Facts.use() hashes a name, which is never 0", .{u.function});
            if (contains(hashes, u.name)) return true;
            for (heldBy(self.holds, u.name)) |h| if (contains(hashes, h.name)) return true;
        }
        return false;
    }
};

fn contains(hashes: []const u64, name: u64) bool {
    if (name == 0) assert.panic("looking for the 0 hash among {d} types; nameHash() never returns 0", .{hashes.len});
    if (hashes.len > max_terms) assert.panic("looking among {d} type hashes, more than the {d} config links", .{ hashes.len, max_terms });
    for (hashes) |h| if (h == name) return true;
    return false;
}

/// The holdings of the type whose name hashes to `holder`, from `holds` sorted by holder.
fn heldBy(holds: []const Holding, holder: u64) []const Holding {
    if (holder == 0) assert.panic("looking up what the 0 hash holds; nameHash() never returns 0", .{});
    var low: usize = 0;
    var high: usize = holds.len;
    while (low < high) {
        const mid = low + (high - low) / 2;
        if (holds[mid].holder < holder) low = mid + 1 else high = mid;
    }
    var end = low;
    while (end < holds.len and holds[end].holder == holder) end += 1;
    if (end < low) assert.panic("the holdings of {d} end at {d}, before they start at {d}", .{ holder, end, low });
    return holds[low..end];
}

/// Reports `f` once for each linked word its name uses whose types it doesn't use.
fn checkFunction(f: Function, reach: Reach, hashed: Hashed, linked: Linked) error{LimitExceeded}!void {
    if (f.name.len == 0) assert.panic("{s}:{d}: a function with no name; facts record only named functions", .{ f.path, f.line + 1 });
    var start: usize = 0;
    while (start < hashed.types.len) {
        const word = hashed.types[start].word;
        var end = start + 1;
        while (end < hashed.types.len and std.mem.eql(u8, hashed.types[end].word, word)) end += 1;
        if (nameUses(f.name, word) and !reach.anyOf(hashed.hashes[start..end])) try report(f, hashed.types[start..end], linked);
        start = end;
    }
    if (start != hashed.types.len) assert.panic("stopped at linked type {d} of {d}; each word's run of types must end inside the list", .{ start, hashed.types.len });
}

fn nameUses(name: []const u8, word: []const u8) bool {
    if (name.len == 0) assert.panic("asking whether an empty name uses '{s}'; facts record only named functions", .{word});
    if (word.len == 0) assert.panic("asking whether '{s}' uses an empty word; config refuses an empty term", .{name});
    var words: Words = .{ .text = name };
    for (0..max_name_words) |_| {
        const part = words.next() orelse return false;
        if (usesTerm(part, word)) return true;
    }
    return false;
}

fn report(f: Function, types: []const TermType, linked: Linked) error{LimitExceeded}!void {
    if (types.len == 0) assert.panic("reporting '{s}' against no types; checkFunction() passes each word's run of types", .{f.name});
    const word = types[0].word;
    const listed = try listTypes(linked.text, types);
    const message = try linked.text.format("'{s}' uses '{s}', but none of the types zanity.toml links '{s}' to: {s}.", .{ f.name, word, word, listed });
    const fix = try linked.text.format("If '{s}' works on a {s}, take, build or return a {s} in it; if it means something else by '{s}', rename it; if another type carries the meaning here, add it to [vocabulary.terms.{s}] types.", .{ f.name, word, types[0].type_name, word, word });
    try linked.findings.add(.{ .path = f.path, .line = f.line, .column = f.column, .rule = "term-without-type", .message = message, .fix = fix });
    if (linked.findings.items()[linked.findings.len - 1].message.ptr != message.ptr) assert.panic("reported '{s}' but read back another finding; Bounded.add() appends", .{f.name});
}

/// Writes the names of `types` into `text` as one list for a finding's message, "A", "A or B"
/// or "A, B or C", and returns it.
fn listTypes(text: *memory.Text, types: []const TermType) error{LimitExceeded}![]const u8 {
    if (types.len == 0) assert.panic("listing no types; report() passes a word's run of types", .{});
    const start = text.used;
    for (types, 0..) |t, i| {
        const separator = if (i == 0) "" else if (i + 1 == types.len) " or " else ", ";
        _ = try text.format("{s}{s}", .{ separator, t.type_name });
    }
    const listed = text.buffer[start..text.used];
    if (listed.len < types[0].type_name.len) assert.panic("listed {d} types in {d} bytes, fewer than the first type's name; each format call appends", .{ types.len, listed.len });
    return listed;
}

fn testFacts(arena: std.mem.Allocator, text: *memory.Text) !Facts {
    if (text.used != 0) assert.panic("building test facts on text already holding {d} bytes; pass a fresh Text", .{text.used});
    var facts = try Facts.initFacts(arena, .{ .definitions = 8, .functions = 8, .calls = 8, .references = 32 }, text);
    facts.path = "a.src";
    facts.language = "fixture";
    if (facts.functions.len != 0 or facts.uses.len != 0) assert.panic("fresh facts hold {d} functions and {d} uses", .{ facts.functions.len, facts.uses.len });
    return facts;
}

test "term-without-type reports a typed function named for a word that uses none of its types" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var findings = try memory.Bounded(Finding).initBounded(arena, 8, "findings");
    var facts = try testFacts(arena, &text);
    const sorts = try facts.function("sortFindings", .{ 0, 0 }, false);
    try facts.arity(sorts, 1, "[]Finding");
    const counts = try facts.function("countFindings", .{ 4, 0 }, false);
    try facts.arity(counts, 1, "[]Row");
    var found = [_]Use{
        .{ .function = sorts, .name = facts_module.nameHash("Finding") },
        .{ .function = counts, .name = facts_module.nameHash("Row") },
    };
    try facts.addUses(&found, 0);
    const types = [_]TermType{
        .{ .word = "finding", .type_name = "Finding", .line = 1 },
        .{ .word = "store", .type_name = "Store", .line = 2 },
    };
    try termWithoutType(&facts, .{ .types = &types, .text = &text, .findings = &findings });
    if (findings.len != 1) assert.panic("expected only countFindings reported, got {d} findings", .{findings.len});
    const expected = "'countFindings' uses 'finding', but none of the types zanity.toml links 'finding' to: Finding.";
    if (!std.mem.eql(u8, findings.items()[0].message, expected)) assert.panic("expected \"{s}\", got \"{s}\"", .{ expected, findings.items()[0].message });
}

test "term-without-type accepts any of a word's types, and lists them all when none is used" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var findings = try memory.Bounded(Finding).initBounded(arena, 8, "findings");
    var facts = try testFacts(arena, &text);
    const reads = try facts.function("readFindings", .{ 0, 0 }, false);
    try facts.arity(reads, 1, "Reader");
    const drops = try facts.function("dropFinding", .{ 4, 0 }, false);
    try facts.arity(drops, 1, "u32");
    var found = [_]Use{.{ .function = reads, .name = facts_module.nameHash("Row") }};
    try facts.addUses(&found, 0);
    const types = [_]TermType{
        .{ .word = "finding", .type_name = "Finding", .line = 1 },
        .{ .word = "finding", .type_name = "Row", .line = 1 },
        .{ .word = "finding", .type_name = "Diagnostic", .line = 1 },
    };
    try termWithoutType(&facts, .{ .types = &types, .text = &text, .findings = &findings });
    if (findings.len != 1) assert.panic("expected only dropFinding reported, got {d} findings", .{findings.len});
    const message = findings.items()[0].message;
    if (std.mem.indexOf(u8, message, "Finding, Row or Diagnostic.") == null) assert.panic("expected every type of 'finding' listed, got \"{s}\"", .{message});
}

test "term-without-type leaves a function alone when its code names no types" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var findings = try memory.Bounded(Finding).initBounded(arena, 8, "findings");
    var facts = try testFacts(arena, &text);
    const sorts = try facts.function("sort_findings", .{ 0, 0 }, false);
    var found = [_]Use{.{ .function = sorts, .name = facts_module.nameHash("sorted") }};
    try facts.addUses(&found, 0);
    const types = [_]TermType{.{ .word = "finding", .type_name = "Finding", .line = 1 }};
    try termWithoutType(&facts, .{ .types = &types, .text = &text, .findings = &findings });
    if (findings.len != 0) assert.panic("expected an untyped function left to term-meaning, got \"{s}\"", .{findings.items()[0].message});
}

test "term-without-type counts a linked type that a type the function uses holds" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var findings = try memory.Bounded(Finding).initBounded(arena, 8, "findings");
    var facts = try testFacts(arena, &text);
    const merges = try facts.function("mergeFindings", .{ 0, 0 }, false);
    try facts.arity(merges, 1, "*Batch");
    var found = [_]Use{.{ .function = merges, .name = facts_module.nameHash("Batch") }};
    try facts.addUses(&found, 0);
    try facts.hold("Batch", "Finding");
    const types = [_]TermType{.{ .word = "finding", .type_name = "Finding", .line = 1 }};
    try termWithoutType(&facts, .{ .types = &types, .text = &text, .findings = &findings });
    if (findings.len != 0) assert.panic("expected mergeFindings to reach Finding through Batch, got \"{s}\"", .{findings.items()[0].message});
}
