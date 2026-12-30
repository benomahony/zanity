//! Small comparisons of text that several checks share.
const std = @import("std");
const assert = @import("assert.zig");
const memory = @import("memory.zig");
/// The most prefixes one table in languages/tables.zon lists.
const max_prefixes = 16;

/// Whether `needle` is one of the names in `haystack`, such as a call in a language's name table.
pub fn contains(haystack: []const []const u8, needle: []const u8) bool {
    if (needle.len == 0) assert.panic("looked up an empty name in a table of {d} names; skip empty names before calling contains()", .{haystack.len});
    for (haystack) |h| {
        if (h.len == 0) assert.panic("a name table holds an empty entry while looking up '{s}'; remove it from the table", .{needle});
        if (std.mem.eql(u8, h, needle)) return true;
    }
    return false;
}

/// Whether `text` starts with one of `prefixes`, such as a test name with a test prefix.
pub fn startsWithAny(text: []const u8, prefixes: []const []const u8) bool {
    if (text.len == 0) assert.panic("asked whether an empty text starts with one of {d} prefixes; skip empty texts before calling startsWithAny()", .{prefixes.len});
    if (prefixes.len > max_prefixes) assert.panic("checking '{s}' against {d} prefixes; more than 16 means the table in languages/tables.zon is wrong", .{ text, prefixes.len });
    for (prefixes) |prefix| if (std.mem.startsWith(u8, text, prefix)) return true;
    return false;
}

/// Byte order, for sorting names, paths and lines, none of which may be empty.
pub fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    if (a.len == 0) assert.panic("sorting an empty text against '{s}'; drop empty texts before sorting", .{b});
    if (b.len == 0) assert.panic("sorting '{s}' against an empty text; drop empty texts before sorting", .{a});
    return std.mem.order(u8, a, b) == .lt;
}

/// Whether two texts are equal once whitespace is ignored, as `a . b` and `a.b` are.
pub fn sameText(a: []const u8, b: []const u8) bool {
    var i: usize = 0;
    var j: usize = 0;
    for (0..a.len + b.len + 1) |_| {
        while (i < a.len and std.ascii.isWhitespace(a[i])) i += 1;
        while (j < b.len and std.ascii.isWhitespace(b[j])) j += 1;
        if (i == a.len or j == b.len) return i == a.len and j == b.len;
        if (a[i] != b[j]) return false;
        i += 1;
        j += 1;
        if (i > a.len) assert.panic("comparing '{s}' with '{s}' ran past the first at byte {d}; the loop in sameText() must stop at the end of both strings", .{ a, b, i });
        if (j > b.len) assert.panic("comparing '{s}' with '{s}' ran past the second at byte {d}; the loop in sameText() must stop at the end of both strings", .{ a, b, j });
    }
    unreachable;
}

/// The first line of a node's text, without a trailing `{` or `:`: what a message quotes.
/// Whether what starts at `start`, or the line before it, is a decorator, annotation or attribute, such as `@app.route`,
/// `@Override` or `#[test]`, which registers or changes what follows, so something else fixes its
/// shape.
pub fn decoratedAt(source: []const u8, start: usize) bool {
    if (start > source.len) assert.panic("looking above byte {d} of a {d}-byte file; pass a function from this file", .{ start, source.len });
    const own = std.mem.trimStart(u8, source[start..], " \t");
    if (std.mem.startsWith(u8, own, "@") or std.mem.startsWith(u8, own, "#[")) return true;
    const line_start = if (std.mem.lastIndexOfScalar(u8, source[0..start], '\n')) |n| n else return false;
    const above_start = if (std.mem.lastIndexOfScalar(u8, source[0..line_start], '\n')) |n| n + 1 else 0;
    if (above_start > line_start) assert.panic("the line above byte {d} starts at {d}, after it ends at {d}", .{ start, above_start, line_start });
    const above = std.mem.trim(u8, source[above_start..line_start], " \t\r");
    return std.mem.startsWith(u8, above, "@") or std.mem.startsWith(u8, above, "#[");
}

/// Whether `name` is a dunder name such as `__init__`, which the language calls rather than the author.
pub fn dunder(name: []const u8) bool {
    if (name.len == 0) assert.panic("asked whether an empty name is a dunder name; skip empty names first", .{});
    const result = name.len > 4 and std.mem.startsWith(u8, name, "__") and std.mem.endsWith(u8, name, "__");
    if (result and name.len <= 4) assert.panic("'{s}' was taken for a dunder name, but those need at least 5 bytes, like __x__", .{name});
    return result;
}

test "a header drops the punctuation that opens a body, but is never empty" {
    try std.testing.expectEqualStrings("if (a)", header("if (a) {\n  b();\n}"));
    try std.testing.expectEqualStrings("with a", header("with a:\n    pass"));
    try std.testing.expectEqualStrings("{}", header("{}"));
    try std.testing.expectEqualStrings("{", header("{\n}"));
}

test "a header keeps a brace inside a string, which opens no body" {
    try std.testing.expectEqualStrings("run(f\"tar {folder}\", shell=True)", header("run(f\"tar {folder}\", shell=True)"));
    try std.testing.expectEqualStrings("run(f'a \\' {b}')", header("run(f'a \\' {b}')"));
    try std.testing.expectEqualStrings("if (a == \"b {c}\")", header("if (a == \"b {c}\") {\n  d();\n}"));
    try std.testing.expectEqualStrings("impl<'a> Lines<'a>", header("impl<'a> Lines<'a> {\n}"));
    try std.testing.expectEqualStrings("impl Lines<'a>", header("impl Lines<'a> {\n}"));
}

/// Where the body in `line` starts, at its ` {`, or null when no body starts there. A brace inside
/// a string, as in `f"tar {folder}"`, starts none. A quote that never closes, such as the one of
/// Rust's `'a`, starts no string.
fn bodyStart(line: []const u8) ?usize {
    if (std.mem.indexOfScalar(u8, line, '\n') != null) assert.panic("'{s}' spans lines, but a header is the first line only", .{line});
    var i: usize = 0;
    while (i < line.len) : (i += 1) switch (line[i]) {
        '"', '\'', '`' => i = closingQuote(line, i) orelse i,
        ' ' => if (i + 1 < line.len and line[i + 1] == '{') return i,
        else => {},
    };
    if (i < line.len) assert.panic("stopped looking for a brace at byte {d} of {d}; the loop must read the whole line", .{ i, line.len });
    return null;
}

/// Where the string opened by the quote at `open` closes, or null when it doesn't on this line.
fn closingQuote(line: []const u8, open: usize) ?usize {
    if (open >= line.len) assert.panic("a quote at byte {d} of a line of {d}; pass where the quote is", .{ open, line.len });
    var i = open + 1;
    while (i < line.len) : (i += 1) {
        if (line[i] == '\\') i += 1 else if (line[i] == line[open]) return i;
    }
    if (i < line.len) assert.panic("stopped looking for a closing quote at byte {d} of {d}; the loop must read the whole line", .{ i, line.len });
    return null;
}

/// The first line of a node's text, without the punctuation that opens its body, to quote in a
/// message. A line that is only that punctuation, such as an empty block's `{}`, is kept.
pub fn header(text: []const u8) []const u8 {
    if (text.len == 0) assert.panic("asked for the first line of an empty node; the capture matched no text", .{});
    const line_end = std.mem.indexOfScalar(u8, text, '\n') orelse text.len;
    var line = std.mem.trim(u8, text[0..line_end], " \t\r");
    if (bodyStart(line)) |brace| {
        const before = line[0..brace];
        if (before.len > 0 and (before[before.len - 1] == ')' or std.ascii.isAlphanumeric(before[before.len - 1]))) line = before;
    }
    const trimmed = std.mem.trimEnd(u8, line, " \t:{}");
    const result = if (trimmed.len == 0) line else trimmed;
    if (result.len > line_end) assert.panic("the first line of '{s}' came out longer than the line itself ({d} > {d}); header() must only trim the line, so check its slicing", .{ text[0..line_end], result.len, line_end });
    return result;
}

/// The most bytes bracketedHeader() will quote.
pub const max_bracketed_header = 160;

/// The whole header of a statement whose first line ends in an opening parenthesis or bracket,
/// through its matching closer, such as the parenthesised `with (` ... `):` of a Python statement
/// split over several lines, which header() would cut to `with (`. Null when the first line
/// doesn't end that way, or the closer is missing or more than max_bracketed_header bytes away,
/// so the caller falls back to header().
pub fn bracketedHeader(text: []const u8) ?[]const u8 {
    if (text.len == 0) assert.panic("asked for the bracketed header of an empty node; the capture matched no text", .{});
    const line_end = std.mem.indexOfScalar(u8, text, '\n') orelse return null;
    const line = std.mem.trimEnd(u8, text[0..line_end], " \t\r");
    if (line.len == 0 or (line[line.len - 1] != '(' and line[line.len - 1] != '[')) return null;
    var depth: usize = 0;
    for (text[0..@min(text.len, max_bracketed_header)], 0..) |c, i| switch (c) {
        '(', '[', '{' => depth += 1,
        ')', ']', '}' => {
            if (depth == 0) return null;
            depth -= 1;
            if (depth == 0) {
                if (i + 1 > max_bracketed_header) assert.panic("the bracketed header of '{s}' ends at byte {d}, past the {d} it may span; the loop stops at that limit", .{ text[0..line_end], i + 1, max_bracketed_header });
                return text[0 .. i + 1];
            }
        },
        else => {},
    };
    return null;
}

test "a header split over lines is quoted through its closing bracket, and any other is left to header()" {
    try std.testing.expectEqualStrings("with (\n    a(),\n    b(),\n)", bracketedHeader("with (\n    a(),\n    b(),\n):\n    pass").?);
    try std.testing.expectEqualStrings("call([\n  1,\n])", bracketedHeader("call([\n  1,\n])\nnext").?);
    try std.testing.expectEqual(null, bracketedHeader("with a():\n    pass"));
    try std.testing.expectEqual(null, bracketedHeader("with ("));
    try std.testing.expectEqual(null, bracketedHeader("f(\n" ++ "x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, " ++ ")"));
    try std.testing.expectEqualStrings("f(\n)", bracketedHeader("f(\n)\n)").?);
    try std.testing.expectEqual(null, bracketedHeader("f(\n    unclosed"));
}

/// Copies `code` into `text` on one line: a header split over lines, such as `with (` ... `)`,
/// has each run of whitespace made one space, none after an opening bracket or before a closing
/// one, and a trailing comma before the closer dropped, so `with (\n    a(),\n    b(),\n)` reads
/// `with (a(), b())`. Code on one line is copied as it is.
pub fn copyOnOneLine(text: *memory.Text, code: []const u8) error{LimitExceeded}!void {
    if (code.len == 0) assert.panic("copying an empty header into a message; the capture matched no text", .{});
    if (std.mem.indexOfScalar(u8, code, '\n') == null) {
        _ = try text.copy(code);
        return;
    }
    const start = text.used;
    var words = std.mem.tokenizeAny(u8, code, " \t\r\n");
    while (words.next()) |word| try joinWord(text, start, word);
    if (text.used == start) assert.panic("collapsing '{s}' onto one line left nothing; it holds only whitespace", .{code});
}

/// Appends `word` to what copyOnOneLine() has written since `start`, spaced from it as that fn says.
fn joinWord(text: *memory.Text, start: usize, word: []const u8) error{LimitExceeded}!void {
    if (word.len == 0) assert.panic("joining an empty word; tokenizeAny() never yields one, so check the caller's delimiters", .{});
    if (start > text.used) assert.panic("the header began at byte {d} but the text holds {d}; start is where copyOnOneLine() began writing", .{ start, text.used });
    const closes = word[0] == ')' or word[0] == ']';
    const written = text.buffer[start..text.used];
    if (closes and std.mem.endsWith(u8, written, ",")) text.used -= 1;
    const after_opener = std.mem.endsWith(u8, written, "(") or std.mem.endsWith(u8, written, "[");
    if (text.used > start and !closes and !after_opener) _ = try text.copy(" ");
    _ = try text.copy(word);
}

test "a header split over lines is copied onto one line, and one line is copied as it is" {
    var text = try memory.Text.initText(std.testing.allocator, 128);
    defer std.testing.allocator.free(text.buffer);
    try copyOnOneLine(&text, "with (\n    a(x),\n    b(y, z),\n)");
    try std.testing.expectEqualStrings("with (a(x), b(y, z))", text.buffer[0..text.used]);
    text.used = 0;
    try copyOnOneLine(&text, "with  a(  x )");
    try std.testing.expectEqualStrings("with  a(  x )", text.buffer[0..text.used]);
}

/// One line's value without its trailing comment: a `#` after whitespace, as YAML, TOML and INI
/// write one. A quote counts only when it opens the value, as in `"a #b"`; in `it's # done` the
/// apostrophe is part of the text, so the comment is still found.
pub fn withoutComment(value: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, value, '\n') != null) assert.panic("'{s}' spans lines, but comments are stripped one line at a time", .{value});
    const lead = value.len - std.mem.trimStart(u8, value, " \t").len;
    const opening = if (lead < value.len) value[lead] else 0;
    var from = lead;
    if (opening == '"' or opening == '\'') {
        from = if (std.mem.indexOfScalarPos(u8, value, lead + 1, opening)) |close| close + 1 else value.len;
    }
    if (from > value.len) assert.panic("looking for a comment past the end of '{s}', at byte {d}", .{ value, from });
    while (std.mem.indexOfScalarPos(u8, value, from, '#')) |hash| {
        if (hash > 0 and std.ascii.isWhitespace(value[hash - 1])) return std.mem.trimEnd(u8, value[0..hash], " \t");
        from = hash + 1;
    }
    return std.mem.trimEnd(u8, value, " \t");
}

test "a comment is cut after whitespace, but not inside a value that opens with a quote" {
    try std.testing.expectEqualStrings("needs: build", withoutComment("needs: build # after the build"));
    try std.testing.expectEqualStrings("\"a #b\"", withoutComment("\"a #b\" # a comment"));
    try std.testing.expectEqualStrings("echo it's done", withoutComment("echo it's done # the apostrophe is text"));
    try std.testing.expectEqualStrings("issue#12", withoutComment("issue#12"));
}
