//! term-doc-mismatch: a type zanity.toml links a word to, whose docstring says something other
//! than the word's description. The type is the word's meaning in code, so where it documents
//! itself it says exactly what the vocabulary says, word for word; spacing and comment markers
//! aside, any difference is two definitions of one word.
const std = @import("std");
const assert = @import("assert.zig");
const memory = @import("memory.zig");
const config_module = @import("config.zig");
const facts_module = @import("facts.zig");
const Definition = facts_module.Definition;
const Finding = facts_module.Finding;
const Edit = facts_module.Edit;
const TermType = config_module.TermType;
const TermDescription = config_module.TermDescription;

/// Columns a rewritten docstring line fills before it wraps, its prefix included.
const wrap_columns = 100;

/// What term-doc-mismatch reads and where it reports.
pub const Documented = struct {
    types: []const TermType,
    descriptions: []const TermDescription,
    text: *memory.Text,
    findings: *memory.Bounded(Finding),
};

/// Reports each documented definition of a linked type whose docstring's words differ from its
/// word's description.
pub fn termDocMismatch(definitions: []const Definition, documented: Documented) error{LimitExceeded}!void {
    if (documented.types.len == 0) assert.panic("checking type docstrings with no linked types; checkVocabulary() runs term-doc-mismatch only when a term has a type", .{});
    const before = documented.findings.len;
    for (documented.types) |linked| {
        const description = describe(documented.descriptions, linked.word) orelse continue;
        for (definitions) |d| {
            const doc = d.doc;
            if (doc.words.len == 0 or !std.mem.eql(u8, d.name, linked.type_name) or !facts_module.declaresType(d.kind)) continue;
            if (sameWords(doc.words, description.text)) continue;
            try report(d, description, documented);
        }
    }
    if (documented.findings.len < before) assert.panic("term-doc-mismatch dropped findings from {d} to {d}; it may only add", .{ before, documented.findings.len });
}

/// The description of `word`, if zanity.toml gives it one.
fn describe(descriptions: []const TermDescription, word: []const u8) ?TermDescription {
    if (word.len == 0) assert.panic("looking up the description of an empty word; config refuses an empty term", .{});
    if (descriptions.len > config_module.max_terms) assert.panic("{d} descriptions, more than the {d} config holds", .{ descriptions.len, config_module.max_terms });
    for (descriptions) |d| if (std.ascii.eqlIgnoreCase(d.word, word)) return d;
    return null;
}

/// Whether `a` and `b` hold the same words in the same order, however they are spaced.
fn sameWords(a: []const u8, b: []const u8) bool {
    if (a.len == 0 or b.len == 0) assert.panic("comparing the words of an empty text; only documented types and described terms are compared", .{});
    if (std.mem.indexOf(u8, a, "  ") != null) assert.panic("the doc words '{s}' hold a double space; docWords() joins words with one", .{a});
    var left = std.mem.tokenizeAny(u8, a, " \t\r\n");
    var right = std.mem.tokenizeAny(u8, b, " \t\r\n");
    for (0..a.len + 1) |_| {
        const l = left.next();
        const r = right.next();
        if (l == null or r == null) return l == null and r == null;
        if (!std.mem.eql(u8, l.?, r.?)) return false;
    }
    assert.panic("compared more words than the {d} bytes of '{s}' hold", .{ a.len, a });
}

fn report(d: Definition, description: TermDescription, documented: Documented) error{LimitExceeded}!void {
    const text = documented.text;
    const word = description.word;
    const doc = d.doc;
    if (doc.words.len == 0 or doc.end < doc.start) assert.panic("reporting {s}, whose doc is empty or spans {d}..{d}; termDocMismatch() reports documented types", .{ d.name, doc.start, doc.end });
    const message = try text.format("{s}'s docstring says something other than what zanity.toml says '{s}' means.", .{ d.name, word });
    const fix = try text.format("Make {s}'s docstring read exactly as [vocabulary.terms.{s}] description does: \"{s}\"; if the docstring says it better, put its words in the description instead.", .{ d.name, word, description.text });
    const edit: ?Edit = if (doc.end > 0) .{ .start = doc.start, .end = doc.end, .replacement = try wrapped(text, description.text, doc.prefix) } else null;
    try documented.findings.add(.{ .path = d.path, .line = d.line, .column = d.column, .rule = "term-doc-mismatch", .message = message, .fix = fix, .edit = edit });
    if (documented.findings.items()[documented.findings.len - 1].message.ptr != message.ptr) assert.panic("reported {s} but read back another finding; Bounded.add() appends", .{d.name});
}

/// `words` as comment lines that each open with `prefix` and end before `wrap_columns`, unless a
/// single word is longer.
fn wrapped(text: *memory.Text, words: []const u8, prefix: []const u8) error{LimitExceeded}![]const u8 {
    if (prefix.len == 0) assert.panic("wrapping a docstring with no line prefix; Doc.prefix is set wherever Doc.end is", .{});
    const start = text.used;
    var column: usize = 0;
    var each = std.mem.tokenizeAny(u8, words, " \t\r\n");
    while (each.next()) |word| {
        if (column > prefix.len and column + 1 + word.len > wrap_columns) {
            _ = try text.copy("\n");
            column = 0;
        }
        if (column == 0) {
            _ = try text.copy(prefix);
            column = prefix.len;
        } else {
            _ = try text.copy(" ");
            column += 1;
        }
        _ = try text.copy(word);
        column += word.len;
    }
    const lines = text.buffer[start..text.used];
    if (!std.mem.startsWith(u8, lines, prefix)) assert.panic("the rewritten docstring '{s}' doesn't open with '{s}'", .{ lines, prefix });
    return lines;
}

fn testDefinition(doc: facts_module.Doc) Definition {
    if (doc.words.len == 0) assert.panic("a test type with no doc words; term-doc-mismatch compares only documented types", .{});
    if (doc.end < doc.start or (doc.end > 0 and doc.prefix.len == 0)) assert.panic("a test doc spanning {d}..{d} without the prefix a span needs", .{ doc.start, doc.end });
    return .{ .path = "a.src", .language = "fixture", .name = "Finding", .kind = "class", .line = 3, .column = 4, .doc = doc };
}

test "term-doc-mismatch leaves a type whose docstring says the description, however it wraps" {
    var buffer: [4096]u8 = undefined;
    var text: memory.Text = .{ .buffer = &buffer };
    var found: [4]Finding = undefined;
    var findings: memory.Bounded(Finding) = .{ .buffer = &found, .what = "findings" };
    const types = [_]TermType{.{ .word = "finding", .type_name = "Finding", .line = 1 }};
    const descriptions = [_]TermDescription{.{ .word = "finding", .text = "Something a rule reports about the code.", .line = 2 }};
    const definitions = [_]Definition{testDefinition(.{ .words = "Something a rule reports\n about the code." })};
    try termDocMismatch(&definitions, .{ .types = &types, .descriptions = &descriptions, .text = &text, .findings = &findings });
    if (findings.len != 0) assert.panic("expected no findings for a matching docstring, got \"{s}\"", .{findings.items()[0].message});
}

test "term-doc-mismatch rewrites a differing docstring to the description, line by line" {
    var buffer: [4096]u8 = undefined;
    var text: memory.Text = .{ .buffer = &buffer };
    var found: [4]Finding = undefined;
    var findings: memory.Bounded(Finding) = .{ .buffer = &found, .what = "findings" };
    const types = [_]TermType{.{ .word = "finding", .type_name = "Finding", .line = 1 }};
    const description = "Something a rule reports about the code: where it is, which rule found it, what is wrong and how to fix it.";
    const descriptions = [_]TermDescription{.{ .word = "finding", .text = description, .line = 2 }};
    const definitions = [_]Definition{testDefinition(.{ .words = "One problem in a file.", .start = 10, .end = 40, .prefix = "    /// " })};
    try termDocMismatch(&definitions, .{ .types = &types, .descriptions = &descriptions, .text = &text, .findings = &findings });
    if (findings.len != 1) assert.panic("expected 1 finding, got {d}", .{findings.len});
    const f = findings.items()[0];
    if (!std.mem.eql(u8, f.message, "Finding's docstring says something other than what zanity.toml says 'finding' means.")) assert.panic("expected the mismatch reported, got \"{s}\"", .{f.message});
    const edit = f.edit orelse assert.panic("expected an edit for a docstring of line comments, got none", .{});
    const expected = "    /// Something a rule reports about the code: where it is, which rule found it, what is wrong and\n    /// how to fix it.";
    if (edit.start != 10 or edit.end != 40 or !std.mem.eql(u8, edit.replacement, expected)) assert.panic("expected bytes 10..40 rewritten as\n{s}\ngot {d}..{d}\n{s}", .{ expected, edit.start, edit.end, edit.replacement });
}
