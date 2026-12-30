//! Parameters put into a page as markup by something other than a named call: a DOM property such
//! as `innerHTML`, a DOM method, or React's dangerouslySetInnerHTML. A language's query marks the
//! markup `@markup.value`; the parameter can be all of it or a piece of text built around it.

const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const File = @import("check.zig").File;
const directFunctionParameter = @import("parameter_sinks.zig").directFunctionParameter;

/// Checks a node captured `@markup.value`, reporting each parameter that becomes part of it as it
/// is; any other capture `id` is ignored.
pub fn checkMarkupCapture(self: *File, value: ts.Node, id: captures.Id) !void {
    if (self.v.markup_value != id) return;
    const triples = self.index.triples;
    const end = ts.ts_node_end_byte(value);
    if (end > self.source.len) assert.panic("{s}: the markup {f} ends past the {d} bytes of source; pass a node from this file's tree", .{ self.work.facts.path, value.where(), self.source.len });
    const first = std.sort.lowerBound(captures.Triple, triples, ts.ts_node_start_byte(value), captures.startsBefore);
    for (triples[first..]) |t| {
        if (t.key.start >= end) break;
        if (t.id != self.v.expression_path) continue;
        if (!directFunctionParameter(self, t.node) or !unescaped(self, t.node, value)) continue;
        _ = try self.report(t.node, "parameter-raw-html", try self.say("Function parameter '{s}' becomes part of the page's HTML without escaping, so a script in it runs in the reader's browser.", .{t.node.text(self.source)}));
    }
    if (first > triples.len) assert.panic("{s}: the captures of the markup {f} start at {d}, past the {d} recorded; take the start from lowerBound", .{ self.work.facts.path, value.where(), first, triples.len });
}

/// Whether `piece` reaches `value` through nothing but text being joined, so no call escaped it.
/// Every node between them must be marked `@string.built` or `@markup.part`.
fn unescaped(self: *File, piece: ts.Node, value: ts.Node) bool {
    if (ts.ts_node_start_byte(piece) < ts.ts_node_start_byte(value)) assert.panic("{s}: {f} starts before the markup {f} it should be part of", .{ self.work.facts.path, piece.where(), value.where() });
    if (ts.ts_node_end_byte(piece) > self.source.len) assert.panic("{s}: {f} ends past the {d} bytes of source; pass a node from this file's tree", .{ self.work.facts.path, piece.where(), self.source.len });
    if (isScalar(self, piece)) return false;
    var node = piece;
    while (!node.eql(value)) {
        node = node.parent() orelse return false;
        if (!self.index.marks(node, self.v.string_built) and !self.index.marks(node, self.v.markup_part)) return false;
    }
    return true;
}

/// Whether `piece` names a parameter declared a number or a boolean, marked `@markup.scalar`,
/// which can't hold a tag.
fn isScalar(self: *File, piece: ts.Node) bool {
    const function = self.innermost(.function) orelse return false;
    const signature = self.s.signature.items();
    if (function.parameter_start + function.parameter_count > signature.len) assert.panic("{s}: function {f} owns parameters {d}..{d}, past the {d} recorded", .{ self.work.facts.path, function.node.where(), function.parameter_start, function.parameter_start + function.parameter_count, signature.len });
    const name = piece.text(self.source);
    if (name.len == 0) assert.panic("{s}: the markup {f} has no text; capture an expression path", .{ self.work.facts.path, piece.where() });
    for (signature[function.parameter_start..][0..function.parameter_count]) |parameter| {
        if (std.mem.eql(u8, parameter.name.text(self.source), name)) return self.index.marks(parameter.name, self.v.markup_scalar);
    }
    return false;
}
