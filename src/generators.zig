//! Which yield that never runs is there to make its function a generator, so it isn't dead code.
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const File = @import("check.zig").File;

/// Whether `node`, captured `@generator.marker`, is what makes its function a generator: the
/// function has no `@generator.yield` of its own but this one and later markers. In a function
/// that yields elsewhere, deleting the marker changes nothing, so it is dead code.
pub fn makesGenerator(self: *File, node: ts.Node) bool {
    if (ts.ts_node_is_null(node)) assert.panic("{s}: asked whether a null node makes a generator; pass the finding's node", .{self.work.facts.path});
    const marker = self.checker.compiled.id("generator.marker") orelse return false;
    if (!self.index.marks(node, marker)) return false;
    const yield = self.checker.compiled.id("generator.yield") orelse assert.panic("{s}: the query captures @generator.marker but no @generator.yield; capture every yield in the language's zanity.scm", .{self.work.facts.path});
    const function = ownerOf(self, node) orelse return false;
    const end = ts.ts_node_end_byte(node);
    if (end > ts.ts_node_end_byte(function)) assert.panic("{s}: {f} ends after its function {f}; ownerOf() returns a function that holds it", .{ self.work.facts.path, node.where(), function.where() });
    for (self.index.capturesWithin(function)) |t| {
        if (t.id != yield) continue;
        if (t.key.start >= ts.ts_node_start_byte(node) and ts.ts_node_end_byte(t.node) <= end) continue;
        if (t.key.start >= end and inMarker(self, t.node, marker)) continue;
        const owner = ownerOf(self, t.node) orelse continue;
        if (owner.eql(function)) return false;
    }
    return true;
}

/// Whether a yield is a marker itself, or the one statement of a marker's block.
fn inMarker(self: *File, yield: ts.Node, marker: captures.Id) bool {
    if (ts.ts_node_is_null(yield)) assert.panic("{s}: asked whether a null yield is a marker; pass a captured yield", .{self.work.facts.path});
    if (marker >= self.checker.compiled.captureCount()) assert.panic("{s}: @generator.marker has id {d}, past the query's {d} captures; pass an id from this language's Compiled.id()", .{ self.work.facts.path, marker, self.checker.compiled.captureCount() });
    if (self.index.marks(yield, marker)) return true;
    const block = self.parentOf(yield) orelse assert.panic("{s}: the yield {f} has no parent; a yield is always inside a block", .{ self.work.facts.path, yield.where() });
    const statement = self.parentOf(block) orelse return false;
    return self.index.marks(statement, marker);
}

/// The innermost function that holds `node`, so a yield in a nested function counts for that one.
fn ownerOf(self: *File, node: ts.Node) ?ts.Node {
    const outer = self.checker.compiled.id("function.outer") orelse assert.panic("{s}: the query captures yields but no @function.outer; capture functions in the language's zanity.scm", .{self.work.facts.path});
    if (ts.ts_node_is_null(node)) assert.panic("{s}: asked which function holds a null node; pass a captured node", .{self.work.facts.path});
    var current = self.parentOf(node);
    while (current) |candidate| : (current = self.parentOf(candidate)) {
        if (ts.ts_node_start_byte(candidate) > ts.ts_node_start_byte(node)) assert.panic("{s}: {f} starts after {f}, which it holds; parentOf() returns an ancestor", .{ self.work.facts.path, candidate.where(), node.where() });
        if (self.index.marks(candidate, outer)) return candidate;
    }
    return null;
}
