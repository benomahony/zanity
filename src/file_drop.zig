//! A deliberately discarded file handle cannot ever be closed by its caller.
const std = @import("std");
const assert = @import("assert.zig");
const captures = @import("captures.zig");
const File = @import("check.zig").File;

const python_rule = "discarded-python-file";
const node_rule = "discarded-node-file-descriptor";

const Factory = struct {
    rule: []const u8,
    dropped: []const u8,
    reference: []const u8,
    imported: ?[]const u8 = null,
};
const Finder = struct { rule: []const u8, finding: captures.Id, reference: captures.Id };

const factories = [_]Factory{
    .{ .rule = python_rule, .dropped = "file-drop.python", .reference = "file-drop.builtin-open" },
    .{ .rule = node_rule, .dropped = "file-drop.node", .reference = "file-drop.node-reference", .imported = "file-drop.open-import" },
    .{ .rule = node_rule, .dropped = "file-drop.node-member", .reference = "file-drop.node-member-reference", .imported = "file-drop.open-namespace" },
};

pub fn checkDiscardedFiles(file: *File) !void {
    const query = file.checker.compiled;
    const enabled = file.checker.enabled;
    const indexed = file.index.triples;
    if (indexed.len == 0) return;
    if (query.names.len == 0) assert.panic("file drop has {d} captures but no compiled names", .{indexed.len});
    if (file.source.len == 0) assert.panic("file drop indexed {d} captures in empty source", .{indexed.len});
    for (factories) |factory| {
        if (!enabled.enabled(factory.rule)) continue;
        const finding = query.id(factory.dropped) orelse continue;
        const reference = query.id(factory.reference) orelse continue;
        const finder: Finder = .{ .rule = factory.rule, .finding = finding, .reference = reference };
        if (factory.imported) |label| {
            const imported = query.id(label) orelse continue;
            for (indexed) |binding| {
                if (binding.id != imported) continue;
                const name = binding.node.text(file.source);
                if (hasCompetingBinding(file, name, binding.key.start)) continue;
                try reportFileDrops(file, finder, name, binding.key.start);
            }
        } else if (!hasCompetingBinding(file, "open", null)) {
            try reportFileDrops(file, finder, "open", null);
        }
    }
}

/// Check each proved spelling once, rather than searching all imports for every discarded call.
fn reportFileDrops(file: *File, finder: Finder, name: []const u8, after: ?u32) !void {
    if (finder.finding == finder.reference) assert.panic("file factory capture {d} is both a name and a finding", .{finder.finding});
    if (name.len == 0) assert.panic("looking for discarded {s} factories without a name", .{finder.rule});
    for (file.index.triples) |item| {
        if (item.id != finder.finding) continue;
        if (after) |position| if (item.key.start <= position) continue;
        const use = file.index.within(item.node, finder.reference) orelse continue;
        if (!std.mem.eql(u8, use.text(file.source), name)) continue;
        _ = try file.report(item.node, finder.rule, "The returned file handle is discarded before it can be closed.");
    }
}

/// Abstain if a file contains any same-name binding except the exact proved import.
fn hasCompetingBinding(file: *File, name: []const u8, origin: ?u32) bool {
    if (name.len == 0) assert.panic("checking a file factory with no binding name", .{});
    const query = file.checker.compiled;
    if (origin) |position| if (position >= file.source.len) assert.panic("file factory binding at {d} is outside its {d}-byte source", .{ position, file.source.len });
    for (file.index.triples) |item| {
        if (origin != null and item.key.start == origin.?) continue;
        const role = query.names[item.id];
        const definition = std.mem.eql(u8, role.family, "local.definition") or
            std.mem.eql(u8, role.full, "local.definition") or
            std.mem.eql(u8, role.full, "import.binding");
        if (definition and std.mem.eql(u8, item.node.text(file.source), name)) return true;
    }
    return false;
}
