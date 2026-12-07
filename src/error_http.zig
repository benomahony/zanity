//! Success statuses on syntax-proven failure paths in HTTP runtime contracts.
const std = @import("std");
const assert = @import("assert.zig");
const captures = @import("captures.zig");
const ts = @import("ts.zig");
const flow = @import("error_flow.zig");
const File = @import("check.zig").File;
const success_rule = flow.success_rule;

/// Report known HTTP failure responses that use a success status.
pub fn checkFailureResponseStatus(file: *File) !void {
    if (!file.checker.enabled.enabled(success_rule)) return;
    const scratch = file.s;
    const comment_slots = scratch.in_comment;
    const work = file.work;
    const facts = work.facts;
    const path = facts.path;
    if (file.source.len > comment_slots.len) assert.panic("HTTP response check received {d} bytes for {d} bytes of scan scratch", .{ file.source.len, comment_slots.len });
    if (path.len == 0) assert.panic("HTTP response check has an empty path for its {d}-byte input", .{file.source.len});
    const query = file.checker.compiled;
    try checkPythonHttp(file, query);
    try checkJsHttp(file, query);
    try checkLuaHttp(file, query);
    try flow.checkGoHttp(file);
}

const PythonBindings = struct {
    shadow: captures.Id,
    exception: captures.Id,
    factory: captures.Id,
    response: captures.Id,
    app: captures.Id,
    creator: captures.Id,
};

/// FastAPI documents HTTPException, JSONResponse and @app.exception_handler:
/// https://fastapi.tiangolo.com/tutorial/handling-errors/ .
fn checkPythonHttp(file: *File, query: captures.Compiled) !void {
    const p: PythonBindings = .{
        .shadow = query.id("error-flow.binding-shadow") orelse return,
        .exception = query.id("error-flow.py-exception") orelse return,
        .factory = query.id("error-flow.py-factory") orelse return,
        .response = query.id("error-flow.py-response") orelse return,
        .app = query.id("error-flow.py-app") orelse return,
        .creator = query.id("error-flow.py-creator") orelse return,
    };
    if (p.exception == p.response) assert.panic("Python exception and response share capture {d}; distinguish their imports", .{p.response});
    if (p.app == p.factory) assert.panic("Python app and constructor share capture {d}; distinguish the binding from its creator", .{p.app});
    const status = query.id("error-flow.http-status") orelse return;
    try checkPythonRaises(file, query, p, status);
    try checkPythonHandlers(file, query, p, status);
}

fn checkPythonRaises(file: *File, query: captures.Compiled, p: PythonBindings, status_id: captures.Id) !void {
    const raised = query.id("error-flow.py-raised") orelse return;
    const invoked = query.id("error-flow.py-invoked") orelse return;
    if (raised == invoked) assert.panic("Python raise and constructor share capture {d}; mark the statement and its callee separately", .{raised});
    if (status_id == invoked) assert.panic("Python exception status and constructor share capture {d}", .{status_id});
    for (file.index.triples) |item| {
        if (item.id != raised) continue;
        const called = file.index.within(item.node, invoked) orelse continue;
        _ = flow.declaredBinding(file, called, p.exception, p.shadow) orelse continue;
        try checkLiteralStatus(file, item.node, status_id);
    }
}

fn checkPythonHandlers(file: *File, query: captures.Compiled, p: PythonBindings, status_id: captures.Id) !void {
    const handler = query.id("error-flow.py-handler") orelse return;
    const target = query.id("error-flow.py-handler-app") orelse return;
    const returned = query.id("error-flow.py-returned") orelse return;
    const call = query.id("error-flow.py-response-call") orelse return;
    if (handler == target) assert.panic("handler and decorator receiver share capture {d}", .{handler});
    if (returned == call) assert.panic("HTTP return and its response constructor share capture {d}", .{returned});
    for (file.index.triples) |item| {
        if (item.id != handler) continue;
        const app = file.index.within(item.node, target) orelse continue;
        if (!isFastApiApp(file, p, app)) continue;
        for (file.index.capturesWithin(item.node)) |part| {
            if (part.id != returned) continue;
            const called = file.index.within(part.node, call) orelse continue;
            _ = flow.declaredBinding(file, called, p.response, p.shadow) orelse continue;
            try checkLiteralStatus(file, part.node, status_id);
        }
    }
}

fn isFastApiApp(file: *const File, p: PythonBindings, alias: ts.Node) bool {
    if (ts.ts_node_end_byte(alias) > file.source.len) assert.panic("decorator receiver {f} ends outside its {d}-byte file", .{ alias.where(), file.source.len });
    const binding = flow.declaredBinding(file, alias, p.app, p.shadow) orelse return false;
    const initializer = file.parentOf(binding) orelse return false;
    const constructor = file.index.within(initializer, p.creator) orelse return false;
    if (ts.ts_node_start_byte(constructor) <= ts.ts_node_end_byte(binding)) assert.panic("app initializer {f} does not follow its binding {f}", .{ constructor.where(), binding.where() });
    return flow.declaredBinding(file, constructor, p.factory, p.shadow) != null;
}

fn checkLiteralStatus(file: *File, statement: ts.Node, status_id: captures.Id) !void {
    const status = file.index.within(statement, status_id) orelse return;
    if (ts.ts_node_start_byte(status) <= ts.ts_node_start_byte(statement)) assert.panic("status {f} starts before its response {f}", .{ status.where(), statement.where() });
    if (ts.ts_node_end_byte(status) > ts.ts_node_end_byte(statement)) assert.panic("status {f} ends outside its response {f}", .{ status.where(), statement.where() });
    const spelling = status.text(file.source);
    if (spelling.len != 3 or spelling[0] != '2' or !std.ascii.isDigit(spelling[1]) or !std.ascii.isDigit(spelling[2])) return;
    _ = try file.report(statement, success_rule, try file.say("This exception response uses success status '{s}'.", .{spelling}));
}

/// Undici's runtime Response export is a Fetch response, whether imported by
/// its API name or an alias. It can carry a literal HTTP success status.
fn checkJsHttp(file: *File, query: captures.Compiled) !void {
    const returned = query.id("error-flow.js-returned") orelse return;
    const invoked = query.id("error-flow.js-response-call") orelse unreachable;
    const proof = query.id("error-flow.js-response") orelse unreachable;
    const shadow = query.id("error-flow.binding-shadow") orelse unreachable;
    const status = query.id("error-flow.http-status") orelse unreachable;
    if (returned == invoked) assert.panic("capture {d} marks both the HTTP return and its constructor", .{returned});
    if (status == proof) assert.panic("capture {d} marks both the HTTP status and a binding", .{status});
    for (file.index.triples) |item| {
        if (item.id != returned) continue;
        const callee = file.index.within(item.node, invoked) orelse continue;
        const binding = flow.declaredBinding(file, callee, proof, shadow) orelse continue;
        if (flow.erasedImport(file, binding, query.id("error-flow.type-only-import"))) continue;
        try checkLiteralStatus(file, item.node, status);
    }
}

/// For a proven OpenResty runtime, ngx.exit(ngx.HTTP_OK) writes client HTTP
/// status 200, unlike the distinct internal control code ngx.OK.
fn checkLuaHttp(file: *File, query: captures.Compiled) !void {
    const returned = query.id("error-flow.lua-http-success") orelse return;
    const env = query.id("error-flow.lua-env-write") orelse unreachable;
    const write = query.id("error-flow.lua-http-write") orelse unreachable;
    if (returned == env or returned == write) assert.panic("capture {d} marks both an HTTP exit and a mutation", .{returned});
    for (file.index.triples) |item| {
        if (item.id == env or item.id == write) return;
    }
    for (file.index.triples) |item| {
        if (item.id != returned) continue;
        if (ts.ts_node_end_byte(item.node) > file.source.len) assert.panic("Lua HTTP exit {f} lies outside its source", .{item.node.where()});
        _ = try file.report(item.node, success_rule, "This protected-call failure sends HTTP 200 through OpenResty.");
    }
}
