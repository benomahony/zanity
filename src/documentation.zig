//! Source ranges for declarations and their attached documentation.
const std = @import("std");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const assert = @import("assert.zig");
const memory = @import("memory.zig");
const Doc = @import("facts.zig").Doc;

/// Includes contiguous standalone comments attached to a declaration, without moving its location.
pub fn sourceWithComments(span: ts.Node, source: []const u8, index: *const captures.Index, prefix: ?captures.Id) []const u8 {
    const end_byte = ts.ts_node_end_byte(span);
    if (end_byte > source.len) assert.panic("declaration ends at {d}, beyond its {d}-byte source; pass the source parsed for this node", .{ end_byte, source.len });
    var node = span;
    while (node.parent()) |parent| {
        if (ts.ts_node_start_byte(parent) != ts.ts_node_start_byte(node) and
            !(index.marks(parent, prefix) and ts.ts_node_end_byte(parent) == end_byte)) break;
        node = parent;
    }
    var start = ts.ts_node_start_byte(node);
    while (start > 0) {
        const previous = ts.ts_node_prev_named_sibling(node);
        if (ts.ts_node_is_null(previous)) break;
        const kind = std.mem.span(ts.ts_node_type(previous));
        if (std.mem.indexOf(u8, kind, "comment") == null and !index.marks(previous, prefix)) break;
        const end = ts.ts_node_end_byte(previous);
        const gap = source[end..start];
        if (std.mem.trim(u8, gap, " \t\r\n").len != 0 or std.mem.count(u8, gap, "\n") + @intFromBool(end > 0 and source[end - 1] == '\n') != 1) break;
        const before = ts.ts_node_start_byte(previous);
        const line = if (std.mem.lastIndexOfScalar(u8, source[0..before], '\n')) |at| at + 1 else 0;
        if (std.mem.trim(u8, source[line..before], " \t\r").len != 0) break;
        start = before;
        node = previous;
    }
    if (start > ts.ts_node_start_byte(span)) assert.panic("documentation starts at {d}, after declaration at {d}; only extend the source backwards", .{ start, ts.ts_node_start_byte(span) });
    return source[start..end_byte];
}

/// Markers a documentation line can open with, longest first so `///` is not read as `//`.
const line_markers = [_][]const u8{ "///", "//!", "//", "#", "--" };

/// The docstring that opens a declaration's body, or the attached comments if it has none.
pub fn docOf(source: []const u8) []const u8 {
    if (source.len == 0) assert.panic("looking for the doc of no source; facts.unit() records the function's source", .{});
    const block = commentBlock(source) orelse "";
    const declared = source[block.len..];
    const quoted = if (declared.len == 0) null else docstring(declared);
    if (quoted) |doc| {
        if (doc.len >= declared.len) assert.panic("a {d}-byte docstring in a {d}-byte declaration; its quotes and header are outside it", .{ doc.len, declared.len });
        return doc;
    }
    return std.mem.trim(u8, block, " \t\r\n");
}

/// The run of comment lines `source` opens with, from its first byte to the end of the last one.
fn commentBlock(source: []const u8) ?[]const u8 {
    if (source.len == 0) assert.panic("looking for comments opening an empty source; docOf() and typeDoc() pass a declaration", .{});
    var lines = std.mem.splitScalar(u8, source, '\n');
    var end: usize = 0;
    for (0..source.len + 1) |_| {
        const line = lines.next() orelse break;
        const trimmed = std.mem.trim(u8, line, " \t\r");
        const commented = std.mem.startsWith(u8, trimmed, "//") or std.mem.startsWith(u8, trimmed, "#") or std.mem.startsWith(u8, trimmed, "/*") or std.mem.startsWith(u8, trimmed, "*") or std.mem.startsWith(u8, trimmed, "--");
        if (!commented) break;
        end = @intFromPtr(line.ptr) - @intFromPtr(source.ptr) + std.mem.trimEnd(u8, line, "\r").len;
    }
    if (end > source.len) assert.panic("a comment block ends at byte {d} of {d}", .{ end, source.len });
    return if (end == 0) null else source[0..end];
}

/// The text of a triple-quoted docstring that opens a colon-delimited body.
/// A brace-delimited body can start with a multiline string that is not documentation.
fn docstring(source: []const u8) ?[]const u8 {
    const header_end = headerEnd(source) orelse return null;
    if (header_end == 0 or header_end > source.len) assert.panic("a header ends at byte {d} of a {d}-byte source", .{ header_end, source.len });
    if (source[header_end - 1] != ':') return null;
    const body = std.mem.trimStart(u8, source[header_end..], " \t\r\n");
    if (!std.mem.startsWith(u8, body, "\"\"\"") and !std.mem.startsWith(u8, body, "'''")) return null;
    const close = std.mem.indexOfPos(u8, body, 3, body[0..3]) orelse return null;
    if (close < 3) assert.panic("a docstring closes at byte {d}, before its opening quotes end", .{close});
    return std.mem.trim(u8, body[3..close], " \t\r\n");
}

/// The byte after the first line of `source` that ends in `:` or `{`.
fn headerEnd(source: []const u8) ?usize {
    if (source.len == 0) assert.panic("looking for the header of an empty source; docstring() passes a declaration", .{});
    var start: usize = 0;
    while (start < source.len) {
        const end = std.mem.indexOfScalarPos(u8, source, start, '\n') orelse source.len;
        const line = std.mem.trimEnd(u8, source[start..end], " \t\r");
        if (std.mem.endsWith(u8, line, ":") or std.mem.endsWith(u8, line, "{")) return start + line.len;
        start = end + 1;
    }
    if (start < source.len) assert.panic("stopped looking for a header at byte {d} of {d}", .{ start, source.len });
    return null;
}

/// The doc of a type declared at `declared`, a slice of `source` from sourceWithComments(): its
/// words with comment markers dropped and spacing collapsed, copied into `text`. Where it is a run
/// of line comments that each open with the same indent and marker, also the bytes `--fix`
/// rewrites, whole lines, and that indent and marker.
pub fn typeDoc(text: *memory.Text, source: []const u8, declared: []const u8) error{LimitExceeded}!Doc {
    if (declared.len == 0) assert.panic("reading the doc of an empty declaration; sourceWithComments() returns at least the node", .{});
    const offset = @intFromPtr(declared.ptr) - @intFromPtr(source.ptr);
    if (offset + declared.len > source.len) assert.panic("a declaration at byte {d} runs past its {d}-byte source; pass a slice of it", .{ offset, source.len });
    if (commentBlock(declared)) |block| {
        const words = try docWords(text, block);
        if (words.len == 0) return .{};
        const line_start = if (std.mem.lastIndexOfScalar(u8, source[0..offset], '\n')) |at| at + 1 else 0;
        const indent = source[line_start..offset];
        if (std.mem.trim(u8, indent, " \t").len != 0) return .{ .words = words };
        const prefix = sharedPrefix(source[line_start .. offset + block.len], indent.len) orelse return .{ .words = words };
        return .{ .words = words, .start = @intCast(line_start), .end = @intCast(offset + block.len), .prefix = try text.copy(prefix) };
    }
    const quoted = docstring(declared) orelse return .{};
    return .{ .words = try docWords(text, quoted) };
}

/// The indent, line marker and space that open every line of `lines`, whose indent is `indent`
/// bytes, or null when the lines open differently or with no line marker.
fn sharedPrefix(lines: []const u8, indent: usize) ?[]const u8 {
    if (indent > lines.len) assert.panic("an indent of {d} bytes on {d} bytes of lines", .{ indent, lines.len });
    const marker = for (line_markers) |m| {
        if (std.mem.startsWith(u8, lines[indent..], m)) break m;
    } else return null;
    const with_space = indent + marker.len + 1;
    if (lines.len < with_space or lines[with_space - 1] != ' ') return null;
    const prefix = lines[0..with_space];
    var each = std.mem.splitScalar(u8, lines, '\n');
    while (each.next()) |line| if (!std.mem.startsWith(u8, line, prefix)) return null;
    if (prefix.len <= indent + marker.len) assert.panic("the prefix '{s}' ends inside its {d}-byte indent and marker", .{ prefix, indent + marker.len });
    return prefix;
}

/// The words of `doc`, its comment markers dropped, joined by single spaces and copied into `text`.
pub fn docWords(text: *memory.Text, doc: []const u8) error{LimitExceeded}![]const u8 {
    const start = text.used;
    var lines = std.mem.splitScalar(u8, doc, '\n');
    while (lines.next()) |raw| {
        var line = std.mem.trim(u8, raw, " \t\r");
        if (std.mem.endsWith(u8, line, "*/")) line = line[0 .. line.len - 2];
        for ([_][]const u8{ "///", "//!", "//", "/**", "/*", "#", "--", "*" }) |m| if (std.mem.startsWith(u8, line, m)) {
            line = line[m.len..];
            break;
        };
        var words = std.mem.tokenizeAny(u8, line, " \t\r");
        while (words.next()) |word| {
            if (text.used > start) _ = try text.copy(" ");
            _ = try text.copy(word);
        }
    }
    const written = text.buffer[start..text.used];
    if (written.len > doc.len) assert.panic("{d} bytes of words from a {d}-byte doc; dropping markers only shortens it", .{ written.len, doc.len });
    if (std.mem.indexOf(u8, written, "  ") != null) assert.panic("the doc's words '{s}' hold a double space; docWords() joins words with one", .{written});
    return written;
}
