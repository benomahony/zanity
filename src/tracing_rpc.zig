//! Prove a directly registered RPC implementation and distinguish server from client instrumentation.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const facts_module = @import("facts.zig");
const memory = @import("memory.zig");
const language = @import("language.zig");

pub const entry_kind = "rpc-handler";
const max_proof_captures = 8_192;
const eql = std.mem.eql;

/// Find only a named synchronous implementation on a locally bound, directly registered server.
pub fn needsRpcSpan(file: *const check.File, handler: ts.Node) bool {
    if (!file.index.marks(handler, file.v.rpc_handler)) return false;
    if (file.source.len == 0) assert.panic("checking RPC handler {f} without its source", .{handler.where()});
    if (ts.ts_node_end_byte(handler) > file.source.len) assert.panic("RPC handler {f} ends past its {d} bytes of source", .{ handler.where(), file.source.len });
    const root = ts.ts_tree_root_node(handler.tree.?);
    const index = file.index;
    const compiled = file.checker.compiled;
    if (index.triples.len > max_proof_captures or index.within(root, compiled.id("rpc.dynamic")) != null) return false;
    const server = provenRpcServer(file, root, handler) orelse return false;
    return serverSetup(file, root, server) == .absent;
}

fn provenRpcServer(file: *const check.File, root: ts.Node, handler: ts.Node) ?ts.Node {
    if (handler.tree != root.tree) assert.panic("RPC handler {f} belongs to a different module than {f}", .{ handler.where(), root.where() });
    if (handler.eql(root)) assert.panic("RPC handler {f} is its own module", .{handler.where()});
    const server = uniqueRpcRole(file, root, "rpc.server-owner") orelse return null;
    if (!rpcLifecycle(file, root, server)) return null;
    const imported = uniqueRpcRole(file, root, "rpc.package-import") orelse return null;
    if (ts.ts_node_start_byte(imported) >= ts.ts_node_start_byte(server)) return null;
    const name = uniqueRpcRole(file, handler, "rpc.handler-name") orelse return null;
    if (!rpcUsesOnly(file, root, name, &.{ "rpc.handler-name", "rpc.handler-ref" })) return null;
    if (!rpcUsesOnly(file, root, server, &.{ "rpc.server-owner", "rpc.server-use" })) return null;
    if (!rpcUsesOnly(file, root, imported, &.{ "rpc.package-import", "rpc.package-use" })) return null;
    return server;
}

fn rpcLifecycle(file: *const check.File, root: ts.Node, server: ts.Node) bool {
    if (server.tree != root.tree) assert.panic("server {f} doesn't belong to module {f}", .{ server.where(), root.where() });
    const name = server.text(file.source);
    if (name.len == 0) assert.panic("RPC server at {f} has no name", .{server.where()});
    const attached = uniqueRpcRole(file, root, "rpc.attached-server") orelse return false;
    const started = uniqueRpcRole(file, root, "rpc.server-start") orelse return false;
    if (!eql(u8, name, attached.text(file.source)) or !eql(u8, name, started.text(file.source))) return false;
    const at = ts.ts_node_start_byte(attached);
    return ts.ts_node_start_byte(server) < at and at < ts.ts_node_start_byte(started);
}

const Setup = enum { absent, proved, uncertain };

fn serverSetup(file: *const check.File, root: ts.Node, server: ts.Node) Setup {
    if (ts.ts_node_is_null(root)) assert.panic("checking RPC server setup below node ID {d}, expected a module", .{@intFromPtr(root.id)});
    if (server.tree != root.tree) assert.panic("server {f} and module {f} do not belong to the same tree", .{ server.where(), root.where() });
    const comp = file.checker.compiled;
    if (file.index.within(root, comp.id("rpc.unknown-setup")) != null) return .uncertain;
    const imported = file.index.within(root, comp.id("rpc.instrumentor-import")) orelse return .absent;
    if (rpcUsesOnly(file, root, imported, &.{"rpc.instrumentor-import"})) return .absent;
    const setup_call = uniqueRpcRole(file, root, "rpc.instrumentor") orelse return .uncertain;
    if (!rpcUsesOnly(file, root, imported, &.{ "rpc.instrumentor-import", "rpc.instrumentor" })) return .uncertain;
    if (ts.ts_node_start_byte(imported) > ts.ts_node_start_byte(setup_call)) return .uncertain;
    return if (ts.ts_node_start_byte(setup_call) < ts.ts_node_start_byte(server)) .proved else .absent;
}

fn uniqueRpcRole(file: *const check.File, outer: ts.Node, role: []const u8) ?ts.Node {
    if (role.len == 0) assert.panic("searching for an unnamed RPC syntax role", .{});
    if (ts.ts_node_is_null(outer)) assert.panic("searching for RPC role {s} below a missing syntax node", .{role});
    const comp = file.checker.compiled;
    const id = comp.id(role) orelse return null;
    var result: ?ts.Node = null;
    for (file.index.capturesWithin(outer)) |element| {
        if (element.id != id or ts.ts_node_end_byte(element.node) > ts.ts_node_end_byte(outer)) continue;
        if (result) |previous| {
            if (!previous.eql(element.node)) return null;
        } else result = element.node;
    }
    return result;
}

fn rpcUsesOnly(file: *const check.File, root: ts.Node, binding: ts.Node, roles: []const []const u8) bool {
    if (roles.len == 0) assert.panic("no allowed RPC binding roles at {f}", .{binding.where()});
    if (binding.tree != root.tree) assert.panic("RPC binding {f} and module {f} belong to different trees", .{ binding.where(), root.where() });
    const comp = file.checker.compiled;
    const wanted = binding.text(file.source);
    const reference = comp.id("reference.name") orelse return false;
    for (file.index.capturesWithin(root)) |element| {
        if (element.id != reference or !eql(u8, element.node.text(file.source), wanted)) continue;
        if (file.index.marks(element.node, comp.id("import.used")) or file.index.marks(element.node, comp.id("rpc.namespace-member"))) continue;
        for (roles) |role| {
            if (file.index.marks(element.node, comp.id(role))) break;
        } else return false;
    }
    return true;
}

/// An in-code instrumentor for a client or another server cannot cover these implementations.
pub fn reportRpcHandlers(facts: *facts_module.Facts, findings: *memory.Bounded(facts_module.Finding), files: []const []const u8) error{LimitExceeded}!void {
    for (facts.untraced.items()) |handler| {
        if (eql(u8, handler.kind, entry_kind)) break;
    } else return;
    if (hasLocalGrpc(files)) return;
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
    for (facts.untraced.items()) |handler| {
        if (!eql(u8, handler.kind, entry_kind)) continue;
        const adapter = language.adapterNamed(handler.language) orelse assert.panic("unknown RPC language {s} at {s}", .{ handler.language, handler.path });
        const index = language.indexOf(adapter);
        if (!enabled[index] or launched[index]) continue;
        try addRpcFinding(facts, findings, handler);
    }
    if (findings.len < before) assert.panic("reported from {d} down to {d} findings instead of adding RPC handlers", .{ before, findings.len });
    if (findings.len - before > facts.untraced.len) assert.panic("reported {d} RPC handlers from {d} possible entries; each handler reports once", .{ findings.len - before, facts.untraced.len });
}

/// An absolute import of grpc is not package evidence if project code can shadow it.
fn hasLocalGrpc(files: []const []const u8) bool {
    for (files) |path| {
        if (path.len == 0) assert.panic("checking for a local gRPC module in an empty path", .{});
        const base = std.fs.path.basename(path);
        if (base.len == 0) assert.panic("checked file '{s}' has no base name", .{path});
        if (eql(u8, base, "grpc.py")) return true;
        if (!eql(u8, base, "__init__.py")) continue;
        const dir = std.fs.path.dirname(path) orelse continue;
        if (eql(u8, std.fs.path.basename(dir), "grpc")) return true;
    }
    return false;
}

fn addRpcFinding(facts: *facts_module.Facts, findings: *memory.Bounded(facts_module.Finding), handler: facts_module.Definition) error{LimitExceeded}!void {
    if (!eql(u8, handler.kind, entry_kind)) assert.panic("reporting {s} as a gRPC handler, but its evidence is {s}", .{ handler.name, handler.kind });
    if (handler.path.len == 0 or handler.name.len == 0) assert.panic("gRPC handler '{s}' has no name or source: {s}", .{ handler.name, handler.path });
    try findings.add(.{
        .path = handler.path,
        .line = handler.line,
        .column = handler.column,
        .rule = "untraced-entry-point",
        .message = try facts.text.format("gRPC handler '{s}' starts no span, and its registered server has no recognized tracing setup.", .{handler.name}),
        .fix = "Start an operation span in the handler or call GrpcInstrumentorServer().instrument() before creating the grpc.server.",
    });
}
