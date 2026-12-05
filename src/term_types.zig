//! term-without-type: a function whose name uses a word zanity.toml links to a type, but which
//! uses neither that type nor any type named for the word: no parameter, local, call or return
//! names one. A word a project ties to a type means that type; a function that borrows the word
//! without it means something else by it, or works on the meaning through a type not named for it.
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
    /// The type zanity.toml links each word to.
    types: []const TermType,
    text: *memory.Text,
    findings: *memory.Bounded(Finding),
};

/// The most types one run counts as terms' own: each term's type and the types named for it.
const max_own_types = 1 << 12;

/// A type a term counts as its own, by the term's index among the linked types and the type's name hash.
const OwnType = struct { term: u32, hash: u64 };

/// Each term's own types, sorted by term, with their hashes side by side and where each term's run starts.
const Owned = struct {
    types: []const TermType,
    hashes: []const u64,
    starts: []const usize,

    /// The hashes of term `i`'s own types: its linked type and the types named for its word.
    fn of(self: Owned, i: usize) []const u64 {
        if (i + 1 >= self.starts.len) assert.panic("asking for the types of term {d} of {d}", .{ i, self.starts.len - 1 });
        const run = self.hashes[self.starts[i]..self.starts[i + 1]];
        if (run.len == 0) assert.panic("term '{s}' owns no types, yet its linked type is always its own", .{self.types[i].word});
        return run;
    }
};

/// Reports each function whose name uses a linked word but which uses none of the word's own
/// types, the linked one and those named for the word, itself or through a type it uses that holds
/// one, as `self: *Batch` holds Batch's `*Facts`. A function is held to it only where its code names
/// its types: it declares a type for every parameter, or uses a type some word owns. Code that names
/// none is left to term-meaning.
pub fn termWithoutType(facts: *Facts, linked: Linked) error{LimitExceeded}!void {
    const types = linked.types;
    if (types.len == 0 or types.len > max_terms) assert.panic("checking {d} linked types; checkVocabulary() runs term-without-type only with 1 to {d}", .{ types.len, max_terms });
    var own_buffer: [max_own_types]OwnType = undefined;
    var own: memory.Bounded(OwnType) = .{ .buffer = &own_buffer, .what = "types the vocabulary's words own" };
    try collectOwnTypes(facts.definitions.items(), types, &own);
    var hashes: [max_own_types]u64 = undefined;
    var starts: [max_terms + 1]usize = undefined;
    const owned = splitByTerm(own.items(), types, &hashes, &starts);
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
        if (f.types.len == 0 and !reach.anyOf(owned.hashes)) continue;
        try checkFunction(f, reach, owned, linked);
    }
    if (at != uses.len) assert.panic("{d} uses belong to no recorded function; record a use only inside a recorded function", .{uses.len - at});
    if (linked.findings.len < before) assert.panic("term-without-type dropped findings from {d} to {d}; it may only add", .{ before, linked.findings.len });
}

/// Adds each term's linked type, and every type the project defines whose name uses the term's
/// word, such as PublishedFinding for finding, sorted by term and without repeats.
fn collectOwnTypes(definitions: []const facts_module.Definition, types: []const TermType, own: *memory.Bounded(OwnType)) error{LimitExceeded}!void {
    if (own.len != 0) assert.panic("collecting own types into a list already holding {d}", .{own.len});
    for (types, 0..) |t, i| try own.add(.{ .term = @intCast(i), .hash = facts_module.nameHash(t.type_name) });
    for (definitions) |d| {
        if (!facts_module.declaresType(d.kind)) continue;
        for (types, 0..) |t, i| if (nameUses(d.name, t.word)) try own.add(.{ .term = @intCast(i), .hash = facts_module.nameHash(d.name) });
    }
    const found = own.items();
    std.mem.sort(OwnType, found, {}, ownBefore);
    var kept: usize = 0;
    for (found) |o| {
        if (kept > 0 and std.meta.eql(found[kept - 1], o)) continue;
        found[kept] = o;
        kept += 1;
    }
    own.len = kept;
    if (kept < types.len) assert.panic("{d} own types for {d} terms; every term owns its linked type", .{ kept, types.len });
}

fn ownBefore(_: void, a: OwnType, b: OwnType) bool {
    if (a.hash == 0 or b.hash == 0) assert.panic("ordering an own type with the 0 hash; nameHash() never returns 0", .{});
    if (a.term >= max_terms or b.term >= max_terms) assert.panic("ordering own types of terms {d} and {d}; config links at most {d}", .{ a.term, b.term, max_terms });
    if (a.term != b.term) return a.term < b.term;
    return a.hash < b.hash;
}

/// Lays `own`, sorted by term, out as one array of hashes with each term's run starting at `starts`.
fn splitByTerm(own: []const OwnType, types: []const TermType, hashes: *[max_own_types]u64, starts: *[max_terms + 1]usize) Owned {
    if (own.len > hashes.len) assert.panic("{d} own types in room for {d}; collectOwnTypes() bounds them", .{ own.len, hashes.len });
    var at: usize = 0;
    for (0..types.len) |i| {
        starts[i] = at;
        while (at < own.len and own[at].term == i) : (at += 1) hashes[at] = own[at].hash;
    }
    starts[types.len] = at;
    if (at != own.len) assert.panic("laid out {d} of {d} own types; each belongs to one of the {d} terms", .{ at, own.len, types.len });
    return .{ .types = types, .hashes = hashes[0..at], .starts = starts[0 .. types.len + 1] };
}

/// What one function reaches: the names it uses, and every type's holdings, sorted by holder,
/// so a type it uses lends it what that type holds.
const Reach = struct {
    used: []const Use,
    holds: []const Holding,

    /// Whether the function uses any of `hashes`, itself or through a type it uses.
    fn anyOf(self: Reach, hashes: []const u64) bool {
        if (hashes.len == 0 or hashes.len > max_own_types) assert.panic("looking for {d} type hashes; a run counts 1 to {d} as the words' own", .{ hashes.len, max_own_types });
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
    if (hashes.len > max_own_types) assert.panic("looking among {d} type hashes, more than the {d} a run counts", .{ hashes.len, max_own_types });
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

/// Reports `f` once for each linked word its name uses whose own types it doesn't use.
fn checkFunction(f: Function, reach: Reach, owned: Owned, linked: Linked) error{LimitExceeded}!void {
    if (f.name.len == 0) assert.panic("{s}:{d}: a function with no name; facts record only named functions", .{ f.path, f.line + 1 });
    if (owned.types.len + 1 != owned.starts.len) assert.panic("{d} terms with {d} run starts; splitByTerm() gives one more start than terms", .{ owned.types.len, owned.starts.len });
    for (owned.types, 0..) |t, i| {
        if (nameUses(f.name, t.word) and !reach.anyOf(owned.of(i))) try report(f, t, linked);
    }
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

fn report(f: Function, linked_type: TermType, linked: Linked) error{LimitExceeded}!void {
    const word = linked_type.word;
    if (word.len == 0 or linked_type.type_name.len == 0) assert.panic("reporting '{s}' against the term '{s}' and type '{s}'; config refuses an empty word or type", .{ f.name, word, linked_type.type_name });
    const message = try linked.text.format("'{s}' uses '{s}', but not its type {s}, or any type named for '{s}'.", .{ f.name, word, linked_type.type_name, word });
    const fix = try linked.text.format("If '{s}' works on a {s}, take, build or return a {s} in it; if it means something else by '{s}', rename it; if another type carries the meaning here, name that type for '{s}'.", .{ f.name, word, linked_type.type_name, word, word });
    try linked.findings.add(.{ .path = f.path, .line = f.line, .column = f.column, .rule = "term-without-type", .message = message, .fix = fix });
    if (linked.findings.items()[linked.findings.len - 1].message.ptr != message.ptr) assert.panic("reported '{s}' but read back another finding; Bounded.add() appends", .{f.name});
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
    try facts.arity(counts, 1, "[]PublishedFinding");
    var found = [_]Use{
        .{ .function = sorts, .name = facts_module.nameHash("Finding") },
        .{ .function = counts, .name = facts_module.nameHash("PublishedFinding") },
    };
    try facts.addUses(&found, 0);
    const types = [_]TermType{
        .{ .word = "finding", .type_name = "Finding", .line = 1 },
        .{ .word = "store", .type_name = "Store", .line = 2 },
    };
    try termWithoutType(&facts, .{ .types = &types, .text = &text, .findings = &findings });
    if (findings.len != 1) assert.panic("expected only countFindings reported, got {d} findings", .{findings.len});
    const expected = "'countFindings' uses 'finding', but not its type Finding, or any type named for 'finding'.";
    if (!std.mem.eql(u8, findings.items()[0].message, expected)) assert.panic("expected \"{s}\", got \"{s}\"", .{ expected, findings.items()[0].message });
}

test "term-without-type counts a type named for the word as the word's own" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var text = try memory.Text.initText(arena, 1 << 14);
    var findings = try memory.Bounded(Finding).initBounded(arena, 8, "findings");
    var facts = try testFacts(arena, &text);
    try facts.define("PublishedFinding", "class", .{ .at = .{ 0, 0 }, .public = true });
    const reads = try facts.function("readFindings", .{ 2, 0 }, false);
    try facts.arity(reads, 1, "Reader");
    const drops = try facts.function("dropFinding", .{ 4, 0 }, false);
    try facts.arity(drops, 1, "u32");
    var found = [_]Use{.{ .function = reads, .name = facts_module.nameHash("PublishedFinding") }};
    try facts.addUses(&found, 0);
    const types = [_]TermType{.{ .word = "finding", .type_name = "Finding", .line = 1 }};
    try termWithoutType(&facts, .{ .types = &types, .text = &text, .findings = &findings });
    if (findings.len != 1) assert.panic("expected only dropFinding reported, got {d} findings", .{findings.len});
    if (!std.mem.eql(u8, findings.items()[0].message, "'dropFinding' uses 'finding', but not its type Finding, or any type named for 'finding'.")) assert.panic("expected dropFinding reported, got \"{s}\"", .{findings.items()[0].message});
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
