//! The vocabulary's words as zanity.toml declares them: each word added to the vocabulary, and the
//! [vocabulary.terms.<word>] tables that describe a word beside the aliases it replaces. Kept apart
//! from the reader of the rest of the file, as it takes only the cursor and the config.
const std = @import("std");
const assert = @import("assert.zig");
const toml_values = @import("toml_values.zig");
const Cursor = toml_values.Cursor;
const config_module = @import("config.zig");
const Config = config_module.Config;
const Error = config_module.Error;
const Term = config_module.Term;
const max_terms = config_module.max_terms;

/// Adds one vocabulary word: banned when it has no canonical word, otherwise an alias of it.
pub fn addTerm(cursor: *const Cursor, config: *Config, term: Term) Error!void {
    if (term.scope > config.scopes_len) assert.panic("a term for scope {d} of {d}; scopeNamed() numbers each scope before its terms", .{ term.scope, config.scopes_len });
    if (term.word.len == 0) return cursor.fail("a vocabulary word is empty; remove it or write the word.", .{});
    if (config.terms_len == max_terms) return cursor.fail("the vocabulary has more than {d} words; keep the ones that matter most.", .{max_terms});
    config.terms[config.terms_len] = term;
    config.terms_len += 1;
    if (config.terms_len > max_terms) assert.panic("{d} terms in room for {d}; addTerm() must refuse more", .{ config.terms_len, max_terms });
}

/// The `<word>` of `[vocabulary.terms.<word>]`. Terms are only global: a word's meaning holds
/// across the whole project, so no domain or context may describe it differently.
pub fn readTermWord(cursor: *Cursor, config: *const Config) Error![]const u8 {
    if (cursor.peek() != '.') return cursor.fail("'[vocabulary.terms]' needs the word it describes, such as [vocabulary.terms.customer].", .{});
    cursor.at += 1;
    const word = toml_values.readKey(cursor) orelse return cursor.fail("expected a word after '[vocabulary.terms.', such as [vocabulary.terms.customer].", .{});
    if (cursor.at > cursor.bytes.len) assert.panic("reading a term word past the end of the file, at byte {d} of {d}", .{ cursor.at, cursor.bytes.len });
    for (config.termDescriptions()) |d| if (std.ascii.eqlIgnoreCase(d.word, word)) return cursor.fail("[vocabulary.terms.{s}] appears twice; describe each word in one table.", .{word});
    if (word.len == 0) assert.panic("read an empty term word; readKey() returns null rather than an empty key", .{});
    return word;
}

/// Reads `description`, `synonyms` or `types` in the [vocabulary.terms.<word>] table being read,
/// side by side, so a word's meaning, the aliases it replaces and the types that carry it are
/// written in one place.
pub fn readTermSetting(cursor: *Cursor, config: *Config, word: []const u8, key: []const u8) Error!void {
    if (word.len == 0 or key.len == 0) assert.panic("reading '{s}' as a setting of the term '{s}'; a term table has a word and each setting a key", .{ key, word });
    const at_line = cursor.line();
    if (std.mem.eql(u8, key, "synonyms")) {
        for (try toml_values.readStrings(cursor, key)) |alias| try addTerm(cursor, config, .{ .scope = 0, .word = alias, .canonical = word, .line = at_line });
        return;
    }
    if (std.mem.eql(u8, key, "types")) return readTermTypes(cursor, config, word, at_line);
    if (!std.mem.eql(u8, key, "description")) return cursor.fail("'{s}' isn't a term setting; [vocabulary.terms.{s}] takes description, synonyms and types.", .{ key, word });
    const text = try toml_values.readString(cursor, key);
    if (text.len == 0) return cursor.fail("the description of '{s}' is empty; say what the project means by it, or remove the line.", .{word});
    for (config.termDescriptions()) |d| if (std.ascii.eqlIgnoreCase(d.word, word)) return cursor.fail("'{s}' has two descriptions; keep the one the project means.", .{word});
    if (config.descriptions_len == max_terms) return cursor.fail("there are more than {d} term descriptions; describe the words names most often get wrong.", .{max_terms});
    config.descriptions[config.descriptions_len] = .{ .word = word, .text = text, .line = at_line };
    config.descriptions_len += 1;
    if (config.termDescriptions()[config.descriptions_len - 1].text.ptr != text.ptr) assert.panic("stored the description of '{s}' but read back another", .{word});
}

/// Links `word` to each type its `types` list names, copying each out of the reader's list,
/// which the next list read reuses.
fn readTermTypes(cursor: *Cursor, config: *Config, word: []const u8, at_line: u32) Error!void {
    if (word.len == 0 or at_line == 0) assert.panic("reading the types of '{s}' at line {d}; readTermSetting() passes the table's word and a line counted from 1", .{ word, at_line });
    for (config.termTypes()) |linked| if (std.ascii.eqlIgnoreCase(linked.word, word)) return cursor.fail("'{s}' has two types lists; list every type that carries its meaning in one.", .{word});
    const names = try toml_values.readStrings(cursor, "types");
    if (names.len == 0) return cursor.fail("the types of '{s}' are empty; name the types that carry its meaning, or remove the line.", .{word});
    for (names, 0..) |name, i| {
        if (name.len == 0) return cursor.fail("a type of '{s}' is empty; write the type's name as the code declares it.", .{word});
        for (names[0..i]) |earlier| if (std.mem.eql(u8, earlier, name)) return cursor.fail("'{s}' lists the type {s} twice; list it once.", .{ word, name });
        if (config.term_types_len == max_terms) return cursor.fail("there are more than {d} term types; link the types names most often get wrong.", .{max_terms});
        config.term_types[config.term_types_len] = .{ .word = word, .type_name = name, .line = at_line };
        config.term_types_len += 1;
    }
    if (config.termTypes()[config.term_types_len - 1].type_name.ptr != names[names.len - 1].ptr) assert.panic("linked '{s}' to its types but read back another", .{word});
}
