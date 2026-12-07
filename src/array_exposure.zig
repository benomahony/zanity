//! Checks whether a public constant's captured array view permits writes to its elements.
const std = @import("std");
const assert = @import("assert.zig");
const File = @import("check.zig").File;
const ts = @import("ts.zig");
const captures = @import("captures.zig");

/// Languages with direct finding patterns need no extra proof. A language with independent
/// pointer and binding qualifiers supplies captures for the exposed type or its inferred backing.
pub fn permitsElementWrites(file: *const File, declaration: ts.Node) bool {
    if (ts.ts_node_end_byte(declaration) > file.source.len) assert.panic("array declaration {f} ends outside the {d}-byte source; pass a capture from the file being checked", .{ declaration.where(), file.source.len });
    const query = file.checker.compiled;
    const view_id = query.id("array-exposure.view") orelse return true;
    const readonly_id = query.id("array-exposure.readonly") orelse assert.panic("array exposure has a view capture but no read-only qualifier capture; define array-exposure.readonly in the same query", .{});
    if (view_id == readonly_id) assert.panic("array view and read-only qualifier share capture {d}; use a different capture for each", .{view_id});
    if (file.index.within(declaration, view_id)) |view| return !file.index.marks(view, readonly_id);
    const reference = file.index.within(declaration, query.id("array-exposure.reference")) orelse return false;
    return refersToArrayStorage(file, declaration, reference, query.id("array-exposure.storage") orelse return false);
}

/// Resolves a bare name only to a mutable array in the same namespace. Zig namespace
/// declarations can appear in either order, unlike locals.
fn refersToArrayStorage(file: *const File, declaration: ts.Node, reference: ts.Node, storage_id: captures.Id) bool {
    const scope = declaration.parent() orelse return false;
    const name = reference.text(file.source);
    if (name.len == 0) assert.panic("array reference at {f} has an empty name; capture its identifier", .{reference.where()});
    if (ts.ts_node_end_byte(reference) > ts.ts_node_end_byte(declaration)) assert.panic("array reference {f} ends outside its declaration {f}; capture the initializer's referent", .{ reference.where(), declaration.where() });
    for (file.index.capturesWithin(scope)) |candidate| {
        if (candidate.id != storage_id or !std.mem.eql(u8, name, candidate.node.text(file.source))) continue;
        const storage = candidate.node.parent() orelse continue;
        const owner = storage.parent() orelse continue;
        if (scope.eql(owner)) return true;
    }
    return false;
}
