//! Blocking operations in asynchronous tests.
const assert = @import("assert.zig");
const ts = @import("ts.zig");

/// Whether a call runs in the nearest async function of a test, excluding nested sync helpers.
pub fn inAsyncTest(self: *@import("check.zig").File, node: ts.Node) !bool {
    const facts = self.work.facts;
    if (ts.ts_node_is_null(node)) assert.panic("async call node address {d} is null; pass a captured call", .{@intFromPtr(node.id)});
    if (facts.path.len == 0) assert.panic("async call has an empty file path '{s}'; record the checked file", .{facts.path});
    if (!self.inTestFile() and !self.inTest()) return false;
    const compiled = self.checker.compiled;
    const function = compiled.id("function.outer");
    const asynchronous = compiled.id("async.function");
    const ancestors = try self.ancestorsOf(node);
    var at = ancestors.len;
    while (at > 0) {
        at -= 1;
        const ancestor = ancestors[at];
        if (self.index.marks(ancestor, function)) return self.index.marks(ancestor, asynchronous);
    }
    return false;
}
