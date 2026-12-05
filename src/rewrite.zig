//! Rewrites an assertion without a message into the language's explaining form, naming the
//! values its condition reads, for the advice and for `check --fix`.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const memory = @import("memory.zig");
const check = @import("check.zig");
const File = check.File;
const contains = check.contains;
const Edit = @import("facts.zig").Edit;
/// The most values one assertion's message can show.
pub const max_condition_values = 4;
/// The most candidates considered for an assertion's values.
const max_candidates = 8;

/// The values an assertion condition reads, outermost first, without callees: at most `out.len`.
pub fn conditionValues(self: *File, condition: ts.Node, out: *[max_condition_values][]const u8) []const []const u8 {
    const start = ts.ts_node_start_byte(condition);
    const end = ts.ts_node_end_byte(condition);
    if (start > end or end > self.source.len) assert.panic("{s}: the condition spans bytes {d}..{d} of a {d}-byte file; pass the @assertion.condition node from the tree parsed from this file", .{ self.work.facts.path, start, end, self.source.len });
    var widest: [max_candidates]ts.Node = undefined;
    const found = widestPaths(self, start, end, &widest);
    var count: usize = 0;
    for (widest[0..found]) |node| {
        const after = std.mem.trimStart(u8, self.source[ts.ts_node_end_byte(node)..end], " \t");
        if (after.len > 0 and after[0] == '(') continue;
        const text = shownValue(self, node, condition);
        if (text.len == 0 or !(std.ascii.isAlphabetic(text[0]) or text[0] == '_')) continue;
        if (boundInside(self, start, end, text)) continue;
        if (count == out.len or contains(out[0..count], text)) continue;
        out[count] = text;
        count += 1;
    }
    if (count > found) assert.panic("{s}: kept {d} values from only {d} candidates; conditionValues() must add at most one value per candidate", .{ self.work.facts.path, count, found });
    return out[0..count];
}

/// What a message can safely read again of `node`: all of it when the condition certainly
/// evaluated it, otherwise only the name it starts with. `d[k]` in `k in d and d[k] > 0` did not
/// run when `k in d` failed, so reading it in the message would raise where the condition didn't.
/// A path holding a double quote is cut to its name too, since the message may be a string that
/// uses that quote.
fn shownValue(self: *File, node: ts.Node, condition: ts.Node) []const u8 {
    const text = node.text(self.source);
    if (ts.ts_node_end_byte(node) > ts.ts_node_end_byte(condition)) assert.panic("{s}: the value {f} ends after its condition {f}; pass values found inside the condition, as widestPaths() does", .{ self.work.facts.path, node.where(), condition.where() });
    const root = text[0..rootLength(text)];
    if (std.mem.indexOfScalar(u8, text, '"') != null) return root;
    var current: ?ts.Node = node;
    while (current) |ancestor| : (current = self.parentOf(ancestor)) {
        if (self.index.marks(ancestor, self.v.expression_conditional)) return root;
        if (ancestor.eql(condition)) break;
    }
    if (root.len > text.len) assert.panic("{s}: the name '{s}' is longer than the path '{s}' it starts; rootLength() must stop inside the path", .{ self.work.facts.path, root, text });
    return text;
}

/// The length of the name a path starts with: `d` in `d['id']` or `self` in `self.items`.
fn rootLength(path: []const u8) usize {
    if (path.len == 0) assert.panic("asked for the name at the start of an empty path; captures always span some text, so skip an empty value before calling rootLength()", .{});
    const length = for (path, 0..) |c, i| {
        if (!(std.ascii.isAlphanumeric(c) or c == '_' or c == '$')) break i;
    } else path.len;
    if (length > path.len) assert.panic("the name at the start of '{s}' is {d} bytes long, past its end; rootLength() must stop at the end of the path", .{ path, length });
    return length;
}

/// Whether the name `path` starts with is defined between `start` and `end`, like the `e` in
/// `{e.id for e in q}`: it exists only inside the condition, so a message can't show it.
fn boundInside(self: *File, start: u32, end: u32, path: []const u8) bool {
    if (start > end) assert.panic("{s}: looking for definitions in bytes {d}..{d}, which run backwards; pass the condition's start before its end", .{ self.work.facts.path, start, end });
    const root_end = rootLength(path);
    if (root_end == 0) assert.panic("{s}: the value '{s}' does not start with a name; skip values that don't start with a name before calling boundInside()", .{ self.work.facts.path, path });
    const names = self.checker.compiled.names;
    const first = std.sort.lowerBound(captures.Triple, self.index.triples, start, captures.startsBefore);
    for (self.index.triples[first..]) |t| {
        if (t.key.start >= end) break;
        if (!std.mem.eql(u8, names[t.id].family, "local.definition")) continue;
        if (std.mem.eql(u8, t.node.text(self.source), path[0..root_end])) return true;
    }
    return false;
}

/// The outermost names and field accesses between `start` and `end`, in order: `a.len`, not `a`.
fn widestPaths(self: *File, start: u32, end: u32, widest: *[8]ts.Node) usize {
    if (start > end) assert.panic("{s}: looking for values in bytes {d}..{d}, which run backwards; pass the condition's start before its end", .{ self.work.facts.path, start, end });
    var found: usize = 0;
    const first = std.sort.lowerBound(captures.Triple, self.index.triples, start, captures.startsBefore);
    for (self.index.triples[first..]) |t| {
        if (t.key.start > end) break;
        if (t.id != self.v.expression_path or ts.ts_node_end_byte(t.node) > end) continue;
        if (found > 0) {
            const last = &widest[found - 1];
            if (t.key.start < ts.ts_node_end_byte(last.*)) {
                if (t.key.start == ts.ts_node_start_byte(last.*) and ts.ts_node_end_byte(t.node) > ts.ts_node_end_byte(last.*)) last.* = t.node;
                continue;
            }
        }
        if (found == widest.len) break;
        widest[found] = t.node;
        found += 1;
    }
    if (found > widest.len) assert.panic("{s}: kept {d} values in room for {d}; widestPaths() must stop at the buffer's length", .{ self.work.facts.path, found, widest.len });
    return found;
}

/// The assertion rewritten in the language's explaining form, naming the values that broke it.
pub fn assertionRewrite(self: *File, condition: ts.Node) ![]const u8 {
    const t = self.tables;
    if (t.assertion_form.len == 0) return "";
    var buffer: [4][]const u8 = undefined;
    const values = conditionValues(self, condition, &buffer);
    if (values.len > buffer.len) assert.panic("{s}: conditionValues returned {d} values into room for {d}; conditionValues() must stop at out.len", .{ self.work.facts.path, values.len, buffer.len });
    const form = if (values.len > 0) t.assertion_form else t.assertion_form_bare;
    const text = self.work.text;
    const start = text.used;
    var rest = form;
    while (std.mem.indexOfScalar(u8, rest, '$')) |at| {
        _ = try text.copy(rest[0..at]);
        rest = rest[at..];
        const placeholder = for ([_][]const u8{ "$condition", "$message", "$shown", "$values" }) |p| {
            if (std.mem.startsWith(u8, rest, p)) break p;
        } else "$";
        rest = rest[placeholder.len..];
        try writePlaceholder(self, placeholder, condition.text(self.source), values);
    }
    _ = try text.copy(rest);
    const code = text.buffer[start..text.used];
    if (std.mem.indexOf(u8, code, condition.text(self.source)) == null) assert.panic("expected the rewrite to contain the condition '{s}'; the assertion_form in languages/tables.zon must include $condition. Got: {s}", .{ condition.text(self.source), code });
    return code;
}

/// Advises the explaining form of an assertion and, where the language has
/// line comments, the edit that writes it with a TODO for the reason only a person knows.
pub fn explainAssertion(self: *File, node: ts.Node, condition: ts.Node) !void {
    const file_finding = self.s.file_findings.last() orelse unreachable;
    if (!std.mem.eql(u8, file_finding.rule, "assertion-message")) assert.panic("expected the assertion-message finding, got {s}; call explainAssertion() only right after reporting assertion-message", .{file_finding.rule});
    const code = try assertionRewrite(self, condition);
    if (code.len == 0) return;
    file_finding.fix = try self.say("Write it as `{s}`, so a failure says what broke and with which values.", .{code});
    if (self.tables.line_comment.len == 0) return;
    const edit = try explainingEdit(self, node, code);
    if (std.mem.indexOf(u8, edit.replacement, code) == null) assert.panic("the explaining edit '{s}' leaves out the rewritten assertion '{s}'; explainingEdit() must write it after the TODO", .{ edit.replacement, code });
    file_finding.edit = edit;
}

/// The edit that replaces the assertion with `code`, under a TODO comment at its indentation.
/// It takes the assertion's trailing punctuation too when `code` ends with the same.
fn explainingEdit(self: *File, node: ts.Node, code: []const u8) !Edit {
    const comment = self.tables.line_comment;
    if (comment.len == 0 or code.len == 0) assert.panic("writing an explained assertion with comment '{s}' and code '{s}'; explainAssertion() must check both first", .{ comment, code });
    const start = ts.ts_node_start_byte(node);
    var end = ts.ts_node_end_byte(node);
    if (end < self.source.len and self.source[end] == code[code.len - 1] and std.ascii.isPunctuation(self.source[end])) end += 1;
    const line_start = if (std.mem.lastIndexOfScalar(u8, self.source[0..start], '\n')) |newline| newline + 1 else 0;
    const before = self.source[line_start..start];
    const indent = before[0 .. before.len - std.mem.trimStart(u8, before, " \t").len];
    const replacement = try self.work.text.format("{s}{s} TODO: say why this must hold and what to look at when it fails.\n{s}{s}", .{ indent, comment, before, code });
    if (!(line_start <= start and start < end)) assert.panic("expected the edit to cover the assertion, got {d}..{d} around {d}; the edit must start at the assertion's line and end after it", .{ line_start, end, start });
    return .{ .start = @intCast(line_start), .end = end, .replacement = replacement };
}

pub fn writePlaceholder(self: *File, placeholder: []const u8, condition: []const u8, values: []const []const u8) !void {
    const t = self.tables;
    const text = self.work.text;
    if (placeholder.len == 0 or placeholder[0] != '$') assert.panic("expected a placeholder starting with '$', got '{s}'; pass a placeholder from the language's assertion_form in languages/tables.zon", .{placeholder});
    if (std.mem.eql(u8, placeholder, "$condition")) {
        _ = try text.copy(condition);
    } else if (std.mem.eql(u8, placeholder, "$message")) {
        try quote(text, condition, .{ .braces = t.assertion_braces_doubled and values.len > 0, .percent = t.assertion_percent_doubled and values.len > 0 });
    } else if (std.mem.eql(u8, placeholder, "$shown")) {
        for (values, 0..) |v, i| {
            if (i > 0) _ = try text.copy(", ");
            var parts = std.mem.splitSequence(u8, t.assertion_value, "$name");
            _ = try text.copy(parts.first());
            var shown_name = true;
            while (parts.next()) |part| : (shown_name = false) {
                if (shown_name) try quote(text, v, .{ .braces = t.assertion_braces_doubled, .percent = t.assertion_percent_doubled }) else _ = try text.copy(v);
                _ = try text.copy(part);
            }
        }
    } else if (std.mem.eql(u8, placeholder, "$values")) {
        for (values, 0..) |v, i| _ = try text.format("{s}{s}", .{ if (i > 0) ", " else "", v });
    } else {
        _ = try text.copy(placeholder);
    }
    if (text.used > text.buffer.len) assert.panic("expected the text buffer to hold {d} bytes, got {d}; only copy() and format() may move used forward", .{ text.buffer.len, text.used });
}

/// Copies `code` into a string literal: quotes become apostrophes, whitespace runs one space,
/// and braces or `%` double when the string is a format string that reads them.
pub fn quote(text: *memory.Text, code: []const u8, doubled: Doubled) !void {
    const before = text.used;
    if (before > text.buffer.len) assert.panic("expected the text buffer to hold its {d} used bytes, got {d} bytes of room; only copy() and format() may move used forward", .{ before, text.buffer.len });
    var spaced = false;
    for (code, 0..) |c, i| {
        const space = c == ' ' or c == '\n' or c == '\r' or c == '\t';
        defer spaced = space;
        if (space and spaced) continue;
        _ = try text.copy(quoted(code[i..][0..1], doubled));
    }
    if (text.used - before > 2 * code.len) assert.panic("expected at most {d} quoted bytes for {d} of code, got {d}; quote() writes at most two bytes per byte of code, so check quoted()", .{ 2 * code.len, code.len, text.used - before });
}

/// Which characters a format string reads, so a literal one must be written twice.
pub const Doubled = struct { braces: bool, percent: bool };

/// What one byte of code becomes inside a string literal; `byte` is a slice of the code, so the
/// byte returned unchanged outlives the call.
fn quoted(byte: *const [1]u8, doubled: Doubled) []const u8 {
    const out: []const u8 = switch (byte[0]) {
        '"' => "'",
        '{' => if (doubled.braces) "{{" else "{",
        '}' => if (doubled.braces) "}}" else "}",
        '%' => if (doubled.percent) "%%" else "%",
        '\n', '\r', '\t' => " ",
        else => byte,
    };
    if (out.len == 0 or out.len > 2) assert.panic("quoted the byte 0x{x} as {d} bytes; a byte becomes one byte or itself written twice", .{ byte[0], out.len });
    if (out.len == 2 and !(out[0] == byte[0] and out[1] == byte[0])) assert.panic("quoted the byte '{c}' as '{s}'; only a byte the format string reads is written twice, as itself", .{ byte[0], out });
    return out;
}
