//! Lua file handles close at collection unless code closes them first.
const std = @import("std");
const assert = @import("assert.zig");
const File = @import("check.zig").File;
const rule = "discarded-lua-file";

pub fn checkLuaFileDrop(file: *File) !void {
    if (!file.checker.enabled.enabled(rule)) return;
    const query = file.checker.compiled;
    const dropped = query.id("lua-resource.dropped") orelse return;
    const changed = query.id("lua-resource.changed") orelse return;
    if (dropped == changed) assert.panic("Lua file drops and library changes share capture {d}", .{dropped});
    const indexed = file.index.triples;
    const any_drop = for (indexed) |item| {
        if (item.id == dropped) break true;
    } else false;
    if (!any_drop) return;
    if (file.source.len == 0) assert.panic("Lua indexed {d} file drop captures from empty source", .{indexed.len});
    for (indexed) |item| {
        if (item.id == changed) return;
        if (!std.mem.eql(u8, query.names[item.id].family, "local.definition")) continue;
        const name = item.node.text(file.source);
        if (std.mem.eql(u8, name, "io") or std.mem.eql(u8, name, "_ENV")) return;
    }
    for (indexed) |item| {
        if (item.id != dropped) continue;
        _ = try file.report(item.node, rule, "A successful Lua io.open handle is discarded, leaving it open until garbage collection.");
    }
}
