//! The DOM matches teardown by event, callback identity, and capture mode.
const std = @import("std");
const assert = @import("assert.zig");
const File = @import("check.zig").File;

const rule = "browser-listener-capture-mismatch";

pub fn checkListenerCleanup(file: *File) !void {
    if (!file.checker.enabled.enabled(rule)) return;
    const query = file.checker.compiled;
    const mismatch = query.id("listener.capture-mismatch") orelse return;
    const target_id = query.id("listener.browser-target") orelse return;
    if (mismatch == target_id) assert.panic("DOM teardown and target both use capture {d}", .{mismatch});
    const indexed = file.index.triples;
    if (indexed.len == 0) return;
    if (file.source.len == 0) assert.panic("DOM listener teardown has {d} captures but no source", .{indexed.len});
    for (indexed) |candidate| {
        if (candidate.id != mismatch) continue;
        const target = file.index.within(candidate.node, target_id) orelse continue;
        if (isBrowserGlobal(file, target.text(file.source))) {
            _ = try file.report(candidate.node, rule, "The cleanup's capture flag differs from registration, so the browser keeps the listener.");
        }
    }
}

/// Do not infer DOM semantics for a same-named parameter or a user-supplied window.
fn isBrowserGlobal(file: *File, target: []const u8) bool {
    if (target.len == 0) assert.panic("checking a listener target without its name", .{});
    const query = file.checker.compiled;
    if (query.names.len == 0) assert.panic("checking the listener target '{s}' with no compiled capture names", .{target});
    for (file.index.triples) |found| {
        const name = query.names[found.id];
        const is_definition = std.mem.eql(u8, name.family, "local.definition") or
            std.mem.eql(u8, name.full, "local.definition") or
            std.mem.eql(u8, name.full, "import.binding");
        if (is_definition and std.mem.eql(u8, found.node.text(file.source), target)) return false;
    }
    return true;
}
