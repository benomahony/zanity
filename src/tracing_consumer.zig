//! Recognize directly registered queue consumers and the local worker signal that covers them.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const facts_module = @import("facts.zig");
const memory = @import("memory.zig");
const language = @import("language.zig");

pub const entry_kind = "queue-consumer";
const max_proof_captures = 8_192;
const eql = std.mem.eql;

/// A single proven local worker binding, without a matching initialization hook in this module.
pub fn needsConsumerSpan(file: *const check.File, handler: ts.Node) bool {
    const comp = file.checker.compiled;
    if (!file.index.marks(handler, file.v.consumer_task)) return false;
    const tree = handler.tree orelse assert.panic("checking consumer {f} after its tree was released", .{handler.where()});
    if (file.source.len == 0) assert.panic("checking {f} without source", .{handler.where()});
    if (ts.ts_node_end_byte(handler) > file.source.len) assert.panic("handler {f} ends past its {d} bytes of source", .{ handler.where(), file.source.len });
    const root = ts.ts_tree_root_node(tree);
    const index = file.index;
    if (index.triples.len > max_proof_captures or file.index.within(root, comp.id("consumer.dynamic")) != null) return false;
    if (!provesLocalTask(file, handler, root)) return false;
    return workerHook(file, root) == .absent;
}

fn provesLocalTask(file: *const check.File, handler: ts.Node, root: ts.Node) bool {
    if (handler.eql(root)) assert.panic("consumer {f} is its own module", .{handler.where()});
    if (handler.tree != root.tree) assert.panic("consumer {f} does not belong to module {f}", .{ handler.where(), root.where() });
    const receiver = uniqueQueueRole(file, handler, "consumer.receiver") orelse return false;
    const owner = uniqueQueueRole(file, root, "consumer.owner") orelse return false;
    if (ts.ts_node_start_byte(owner) >= ts.ts_node_start_byte(receiver)) return false;
    if (!eql(u8, owner.text(file.source), receiver.text(file.source))) return false;
    const package = uniqueQueueRole(file, root, "consumer.factory-import") orelse return false;
    const factory = uniqueQueueRole(file, root, "consumer.factory") orelse return false;
    if (!orderedImport(package, factory) or ts.ts_node_start_byte(factory) >= ts.ts_node_start_byte(receiver)) return false;
    return onlyReferences(file, root, package, &.{ "consumer.factory-import", "consumer.factory" }) and
        onlyReferences(file, root, owner, &.{ "consumer.owner", "consumer.receiver" });
}

const Hook = enum { absent, proved, uncertain };

fn workerHook(file: *const check.File, root: ts.Node) Hook {
    if (ts.ts_node_is_null(root)) assert.panic("checking worker hook below node ID {d}, expected a module", .{@intFromPtr(root.id)});
    if (ts.ts_node_end_byte(root) > file.source.len) assert.panic("module {f} ends past its {d} bytes of source", .{ root.where(), file.source.len });
    const comp = file.checker.compiled;
    const imported = file.index.within(root, comp.id("consumer.instrumentor-import")) orelse return .absent;
    if (onlyReferences(file, root, imported, &.{"consumer.instrumentor-import"})) return .absent;
    const signal_import = uniqueQueueRole(file, root, "consumer.signal-import") orelse return .uncertain;
    const register = uniqueQueueRole(file, root, "consumer.signal") orelse return .uncertain;
    const instrumentor = uniqueQueueRole(file, root, "consumer.instrumentor") orelse return .uncertain;
    if (!orderedImport(imported, instrumentor) or !orderedImport(signal_import, register)) return .uncertain;
    if (!onlyReferences(file, root, imported, &.{ "consumer.instrumentor-import", "consumer.instrumentor" })) return .uncertain;
    return if (onlyReferences(file, root, signal_import, &.{ "consumer.signal-import", "consumer.signal" })) .proved else .uncertain;
}

fn orderedImport(origin: ts.Node, used: ts.Node) bool {
    if (origin.tree != used.tree) assert.panic("import {f} and use {f} are in different modules", .{ origin.where(), used.where() });
    if (origin.eql(used)) assert.panic("import {f} is also its own use", .{origin.where()});
    return ts.ts_node_start_byte(origin) < ts.ts_node_start_byte(used);
}

fn uniqueQueueRole(file: *const check.File, outer: ts.Node, role: []const u8) ?ts.Node {
    if (role.len == 0) assert.panic("searching for an unnamed queue syntax role", .{});
    if (ts.ts_node_is_null(outer)) assert.panic("searching for {s} below a missing syntax node", .{role});
    const comp = file.checker.compiled;
    const id = comp.id(role) orelse return null;
    var node: ?ts.Node = null;
    for (file.index.capturesWithin(outer)) |element| {
        if (element.id != id or ts.ts_node_end_byte(element.node) > ts.ts_node_end_byte(outer)) continue;
        if (node) |first| {
            if (!first.eql(element.node)) return null;
        } else node = element.node;
    }
    return node;
}

fn onlyReferences(file: *const check.File, root: ts.Node, binding: ts.Node, roles: []const []const u8) bool {
    if (roles.len == 0) assert.panic("no allowed queue binding roles at {f}", .{binding.where()});
    if (binding.tree != root.tree) assert.panic("binding {f} and root {f} belong to different modules", .{ binding.where(), root.where() });
    const comp = file.checker.compiled;
    const wanted = binding.text(file.source);
    const reference = comp.id("reference.name") orelse return false;
    for (file.index.capturesWithin(root)) |element| {
        if (element.id != reference or !eql(u8, element.node.text(file.source), wanted)) continue;
        for (roles) |role| {
            if (file.index.marks(element.node, comp.id(role))) break;
        } else return false;
    }
    return true;
}

/// Report queue entry points only when their language already traces. In-source instrumentation
/// for other frameworks is not a worker hook; an explicit deployment launcher may cover tasks.
pub fn reportConsumers(facts: *facts_module.Facts, findings: *memory.Bounded(facts_module.Finding)) error{LimitExceeded}!void {
    var enabled: [language.count]bool = @splat(false);
    var launched: [language.count]bool = @splat(false);
    for (facts.tracing.items()) |signal| {
        const adapter = language.adapterNamed(signal.language) orelse assert.panic("unknown tracing language {s} at {s}", .{ signal.language, signal.path });
        const index = language.indexOf(adapter);
        if (!eql(u8, signal.kind, "instrumentation")) {
            enabled[index] = true;
            continue;
        }
        for (adapter.tables.instrumentation_markers) |marker| {
            if (std.mem.startsWith(u8, signal.name, marker)) launched[index] = true;
        }
    }
    const before = findings.len;
    for (facts.untraced.items()) |task| {
        if (!eql(u8, task.kind, entry_kind)) continue;
        const adapter = language.adapterNamed(task.language) orelse assert.panic("unknown consumer language {s} at {s}", .{ task.language, task.path });
        const index = language.indexOf(adapter);
        if (!enabled[index] or launched[index]) continue;
        try addConsumerFinding(facts, findings, task);
    }
    if (findings.len < before) assert.panic("reported from {d} down to {d} findings instead of adding consumers", .{ before, findings.len });
    if (findings.len - before > facts.untraced.len) assert.panic("reported {d} consumers from {d} possible entries; each task reports once", .{ findings.len - before, facts.untraced.len });
}

fn addConsumerFinding(facts: *facts_module.Facts, findings: *memory.Bounded(facts_module.Finding), task: facts_module.Definition) error{LimitExceeded}!void {
    if (!eql(u8, task.kind, entry_kind)) assert.panic("reporting {s} as a Celery task, but its evidence is {s}", .{ task.name, task.kind });
    if (task.path.len == 0 or task.name.len == 0) assert.panic("Celery task '{s}' has no name or source: {s}", .{ task.name, task.path });
    try findings.add(.{
        .path = task.path,
        .line = task.line,
        .column = task.column,
        .rule = "untraced-entry-point",
        .message = try facts.text.format("Celery task '{s}' starts no span, and its module has no recognized worker tracing hook.", .{task.name}),
        .fix = "Start an operation span in the task or call CeleryInstrumentor().instrument() in the worker_process_init hook.",
    });
}
