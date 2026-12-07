//! Resource diagnostics limited to a proven factory and a definite local drop.
const std = @import("std");
const assert = @import("assert.zig");
const captures = @import("captures.zig");
const ts = @import("ts.zig");
const File = @import("check.zig").File;

const httpx_rule = "unclosed-httpx-client";

pub fn checkOwnedClients(file: *File) !void {
    if (!file.checker.enabled.enabled(httpx_rule)) return;
    const query = file.checker.compiled;
    const discarded = query.id("lifetime.discarded-client") orelse return;
    const terminal = query.id("lifetime.terminal-client") orelse return;
    if (discarded == terminal) assert.panic("discarded and assigned client captures must be distinct", .{});
    const imported_module = query.id("lifetime.httpx-module") orelse return;
    const imported_factory = query.id("lifetime.httpx-factory") orelse return;
    if (imported_module == imported_factory) assert.panic("module and factory imports share one client capture", .{});
    const has_import = for (file.index.triples) |found| {
        if (found.id == imported_module or found.id == imported_factory) break true;
    } else false;
    if (!has_import) return;
    for (file.index.triples) |found| {
        if (found.id != discarded and found.id != terminal) continue;
        if (!isHttpxFactory(file, found.node, imported_module, imported_factory)) continue;
        if (found.id == terminal and !isLocalTarget(file, found.node)) continue;
        _ = try file.report(found.node, httpx_rule, "This locally created HTTPX client reaches no close, managed scope, or ownership transfer.");
    }
}

fn isHttpxFactory(file: *File, call: ts.Node, imported_module: captures.Id, imported_factory: captures.Id) bool {
    if (call.tree == null) assert.panic("proving ownership of a factory call from a deleted tree", .{});
    const query = file.checker.compiled;
    const direct = file.index.within(call, query.id("lifetime.direct-factory"));
    const reference = direct orelse file.index.within(call, query.id("lifetime.qualified-module")) orelse return false;
    const name = reference.text(file.source);
    if (name.len == 0) assert.panic("ownership proof captured an empty factory name", .{});
    const required = if (direct != null) imported_factory else imported_module;
    return provesImport(file, reference, name, required);
}

/// Require an earlier top-level import and no shadowing definition, rather than assuming that
/// any same-named constructor or parameter binds the library API.
fn provesImport(file: *File, reference: ts.Node, name: []const u8, required: captures.Id) bool {
    if (name.len == 0) assert.panic("looking up a factory import with no binding name", .{});
    const earlier = ts.ts_node_start_byte(reference);
    const query = file.checker.compiled;
    const names = query.names;
    if (required >= names.len) assert.panic("owned client import capture {d} is outside its query", .{required});
    const source_import = for (file.index.triples) |found| {
        if (found.key.start >= earlier) return false;
        if (found.id == required and std.mem.eql(u8, found.node.text(file.source), name)) break found.key.start;
    } else return false;
    for (file.index.triples) |found| {
        if (found.key.start == source_import) continue;
        if (!std.mem.eql(u8, names[found.id].family, "local.definition")) continue;
        if (std.mem.eql(u8, found.node.text(file.source), name)) return false;
    }
    return true;
}

/// Require an end-of-body assignment without earlier references that could capture its binding,
/// as when an escaping closure returns the client created at the end of the outer function.
fn isLocalTarget(file: *File, call: ts.Node) bool {
    if (call.tree == null) assert.panic("checking an owned target without its syntax tree", .{});
    const query = file.checker.compiled;
    const assignment = call.parent() orelse return false;
    var next = ts.ts_node_next_named_sibling(assignment);
    while (!ts.ts_node_is_null(next) and ts.ts_node_is_extra(next)) next = ts.ts_node_next_named_sibling(next);
    if (!ts.ts_node_is_null(next)) return false;
    const target = file.index.within(assignment, query.id("lifetime.local-target")) orelse return false;
    const name = target.text(file.source);
    if (name.len == 0) assert.panic("an owned resource assignment has an empty target", .{});
    const external = query.id("lifetime.external-binding") orelse return false;
    const reference = query.id("local.reference") orelse return false;
    const body = assignment.parent() orelse return false;
    const owner = body.parent() orelse return false;
    const written_at = ts.ts_node_start_byte(assignment);
    for (file.index.capturesWithin(owner)) |found| {
        if (found.key.start >= written_at) break;
        if (found.id == reference and std.mem.eql(u8, found.node.text(file.source), name)) return false;
    }
    for (file.index.triples) |found| {
        if (found.id == external and std.mem.eql(u8, found.node.text(file.source), name)) return false;
    }
    return true;
}
