//! Discarded Zig std.Io file values do not close their owned handles.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const File = @import("check.zig").File;

const rule = "discarded-zig-file";

pub fn checkZigFileDrop(file: *File) !void {
    if (!file.checker.enabled.enabled(rule)) return;
    const query = file.checker.compiled;
    const dropped = query.id("zig-file.dropped") orelse return;
    const origin = query.id("zig-file.std-origin") orelse return;
    if (dropped == origin) assert.panic("Zig file drop and std origin share capture {d}", .{dropped});
    const indexed = file.index.triples;
    if (indexed.len == 0) return;
    if (file.source.len == 0) assert.panic("Zig file drop indexed {d} captures from empty source", .{indexed.len});
    for (indexed) |item| {
        if (item.id != dropped) continue;
        const imported_std = file.index.within(item.node, origin) orelse continue;
        if (!isStandardIo(file, imported_std)) continue;
        _ = try file.report(item.node, rule, "The successful Zig openFile result is discarded; the owned file handle still needs File.close.");
    }
}

/// Accept an inline @import or one unique file-level std import, but not a
/// parameter, local replacement, or a similarly named user API.
fn isStandardIo(file: *File, reference: ts.Node) bool {
    if (reference.tree == null) assert.panic("checking a Zig file origin after tree deletion", .{});
    const query = file.checker.compiled;
    const inline_import = query.id("zig-file.inline-std") orelse return false;
    if (file.index.marks(reference, inline_import)) return true;
    const imported = query.id("zig-file.std-binding") orelse return false;
    const name = reference.text(file.source);
    if (name.len == 0) assert.panic("Zig file origin has an empty std binding", .{});
    const found = for (file.index.triples) |item| {
        if (item.id == imported and std.mem.eql(u8, item.node.text(file.source), name)) break item.node;
    } else return false;
    for (file.index.triples) |item| {
        if (item.node.eql(found)) continue;
        if (!std.mem.eql(u8, query.names[item.id].family, "local.definition")) continue;
        if (std.mem.eql(u8, item.node.text(file.source), name)) return false;
    }
    return true;
}
