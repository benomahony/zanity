//! Source evidence for the selected application's generated API contract. See FastAPI's
//! additional-status-codes and additional-responses documentation for why a returned Response
//! bypasses the declared status and must be listed separately.
const std = @import("std");
const ts = @import("ts.zig");
const check = @import("check.zig");
const assert = @import("assert.zig");
const Fact = @import("api_fact.zig").Fact;
const File = check.File;
const eql = std.mem.eql;

pub const rule = "undocumented-response";

/// Captures come from the file's existing query and keep only proof: app bindings, direct
/// operations with literal routes, and a reason to withhold the entire generated contract.
pub fn gatherContractInputs(file: *File, root: ts.Node) error{LimitExceeded}!void {
    if (!file.checker.enabled.enabled(rule) or captureId(file, "api.operation") == null) return;
    if (ts.ts_node_start_byte(root) > ts.ts_node_end_byte(root)) assert.panic("API source span at {f} ends before it starts", .{root.where()});
    if (ts.ts_node_end_byte(root) > file.source.len) assert.panic("API evidence goes past the file's {d} source bytes", .{file.source.len});
    const captures = file.index.triples;
    const vocabulary = file.checker.compiled;
    if (file.index.within(root, vocabulary.id("api.unknown")) != null) try record(file, .{ .kind = .unknown, .path = sourcePath(file) });
    for (captures) |capture| {
        if (capture.id == vocabulary.id("api.binding")) try recordApp(file, root, capture.node);
        if (capture.id == vocabulary.id("api.operation")) try recordOperation(file, root, capture.node);
    }
}

fn recordApp(file: *File, root: ts.Node, node: ts.Node) error{LimitExceeded}!void {
    const app = named(file, node, "api.app") orelse return;
    const callee = named(file, node, "api.callee") orelse return;
    if (app.len == 0) assert.panic("the application binding at {f} has an empty name", .{node.where()});
    if (callee.len == 0) assert.panic("the application binding at {f} has no constructor", .{node.where()});
    const args = file.index.within(node, captureId(file, "api.constructor_args")) orelse return;
    if (ts.ts_node_named_child_count(args) != 0) return;
    if (countNamed(file, root, "api.constructor", callee) != 1 or countNamed(file, root, "api.import_symbol", callee) != 1) return;
    if (countNamed(file, root, "api.assigned", callee) != 0 or countNamed(file, root, "api.shadowed", callee) != 0) return;
    if (countNamed(file, root, "api.assigned", app) != 1) return;
    if (countNamed(file, root, "api.import_symbol", app) != 0 or countNamed(file, root, "api.shadowed", app) != 0) return;
    try record(file, .{ .kind = .app, .path = sourcePath(file), .symbol = app });
}

fn recordOperation(file: *File, root: ts.Node, operation: ts.Node) error{LimitExceeded}!void {
    const receiver = named(file, operation, "api.receiver") orelse return;
    const method = named(file, operation, "api.method") orelse return;
    if (!check.contains(&.{ "get", "post", "put", "patch", "delete", "head", "options", "trace" }, method)) return;
    const args = file.index.within(operation, captureId(file, "api.route_args")) orelse return;
    const body = file.index.within(operation, captureId(file, "api.body")) orelse return;
    if (ts.ts_node_end_byte(args) > ts.ts_node_start_byte(body)) assert.panic("route arguments at {f} overlap the body at {f}", .{ args.where(), body.where() });
    if (ts.ts_node_end_byte(body) > ts.ts_node_end_byte(operation)) assert.panic("body at {f} extends past its operation at {f}", .{ body.where(), operation.where() });
    const module = receiverModule(file, root, receiver) orelse return;
    const arguments = ts.ts_node_named_child_count(args);
    if (arguments == 0) return;
    const route = literal(ts.ts_node_named_child(args, 0).text(file.source)) orelse {
        // A computed route could replace another operation in this same generated contract.
        return record(file, .{ .kind = .unknown, .path = sourcePath(file), .module = module, .symbol = receiver });
    };
    if (!std.mem.startsWith(u8, route, "/")) return;
    var fact: Fact = .{ .kind = .operation, .path = sourcePath(file), .module = module, .symbol = receiver, .method = method, .route = route };
    if (responseStatus(file, root, operation, body)) |status| {
        if (status.code != validation_status) if (operationStatus(file, args, status.code)) |contract| {
            fact.status = status.code;
            fact.declared = contract.primary;
            fact.undocumented = !contract.documented;
            fact.line = status.line;
            fact.column = status.column;
        };
    }
    try record(file, fact);
}

fn receiverModule(file: *File, root: ts.Node, receiver: []const u8) ?[]const u8 {
    if (receiver.len == 0) assert.panic("resolving an empty application receiver; capture the receiver identifier", .{});
    if (countNamed(file, root, "api.shadowed", receiver) != 0) return null;
    if (ts.ts_node_end_byte(root) > file.source.len) assert.panic("application binding search extends past the {d}-byte file", .{file.source.len});
    const imports = countNamed(file, root, "api.import_symbol", receiver);
    if (imports == 0) return "";
    if (imports != 1 or countNamed(file, root, "api.assigned", receiver) != 0) return null;
    for (file.index.capturesWithin(root)) |capture| {
        if (capture.id != captureId(file, "api.import")) continue;
        if (countNamed(file, capture.node, "api.import_symbol", receiver) != 1) continue;
        const module = named(file, capture.node, "api.import_module") orelse return null;
        // No fallback to another directory or execution of the app's import machinery.
        if (module.len < 2 or module[0] != '.' or !@import("api_fact.zig").identifier(module[1..])) return null;
        return module[1..];
    }
    return null;
}

// FastAPI can add this status for parameter or body validation independently of route arguments.
const validation_status = 422;

const Status = struct { code: u16, line: u32, column: u32 };

fn responseStatus(file: *File, root: ts.Node, operation: ts.Node, body: ts.Node) ?Status {
    if (ts.ts_node_end_byte(body) > ts.ts_node_end_byte(operation)) assert.panic("response body at {f} ends after operation {f}", .{ body.where(), operation.where() });
    if (ts.ts_node_end_byte(operation) > ts.ts_node_end_byte(root)) assert.panic("operation at {f} ends after file {f}", .{ operation.where(), root.where() });
    const class = named(file, root, "api.response_class") orelse return null;
    if (countNamed(file, root, "api.response_class", class) != 1 or countNamed(file, root, "api.import_symbol", class) != 1) return null;
    if (countNamed(file, root, "api.assigned", class) != 0 or countNamed(file, root, "api.shadowed", class) != 0) return null;
    const parameters = file.index.within(operation, captureId(file, "api.parameters")) orelse return null;
    // A first, conservative slice does not decide if a parameter annotation rebinds the
    // response class. A token with that spelling anywhere in the signature is ambiguous.
    if (std.mem.indexOf(u8, parameters.text(file.source), class) != null) return null;
    const args = file.index.within(body, captureId(file, "api.return_args")) orelse return null;
    const call = args.parent() orelse return null;
    const ret = call.parent() orelse return null;
    if (ret.parent() == null or !ret.parent().?.eql(body)) return null;
    // A sole direct return cannot pick another branch or a nested function's response.
    if (ts.ts_node_named_child_count(body) != 1) return null;
    const status_arg = explicitStatusArgument(file, args) orelse return null;
    const value = file.index.within(status_arg, captureId(file, "api.value")) orelse return null;
    const code = statusCode(value.text(file.source)) orelse return null;
    const point = ts.ts_node_start_point(value);
    return .{ .code = code, .line = point.row, .column = point.column };
}

fn explicitStatusArgument(file: *File, args: ts.Node) ?ts.Node {
    if (args.id == null) assert.panic("the response call has no argument node", .{});
    if (ts.ts_node_end_byte(args) > file.source.len) assert.panic("response arguments at {f} extend past the {d}-byte source", .{ args.where(), file.source.len });
    if (ts.ts_node_named_child_count(args) != 2) return null;
    const first = ts.ts_node_named_child(args, 0);
    const second = ts.ts_node_named_child(args, 1);
    const first_key = keyword(file, first);
    const second_key = keyword(file, second) orelse return null;
    return if (first_key) |key| switched: {
        if (eql(u8, key, "status_code") and eql(u8, second_key, "content")) break :switched first;
        if (eql(u8, key, "content") and eql(u8, second_key, "status_code")) break :switched second;
        return null;
    } else positional: {
        const content = first.text(file.source);
        if (content.len == 0 or content[0] == '*' or !eql(u8, second_key, "status_code")) return null;
        break :positional second;
    };
}

const Contract = struct { primary: u16 = 200, documented: bool = false };

fn operationStatus(file: *File, args: ts.Node, actual: u16) ?Contract {
    const argc = ts.ts_node_named_child_count(args);
    if (argc == 0) assert.panic("API arguments at {f} have no route path", .{args.where()});
    if (actual < 100 or actual > 599) assert.panic("checking API response status {d}; HTTP status codes are 100 through 599", .{actual});
    var contract: Contract = .{};
    var primary_seen = false;
    var responses_seen = false;
    for (1..argc) |i| {
        const arg = ts.ts_node_named_child(args, @intCast(i));
        const label = keyword(file, arg) orelse return null;
        const value = file.index.within(arg, captureId(file, "api.value")) orelse return null;
        if (eql(u8, label, "status_code") and !primary_seen) {
            contract.primary = statusCode(value.text(file.source)) orelse return null;
            primary_seen = true;
        } else if (eql(u8, label, "responses") and !responses_seen) {
            contract.documented = responsesContain(file, value, actual) orelse return null;
            responses_seen = true;
        } else return null; // No overrides, computed attributes, extra args or unpacking.
    }
    contract.documented = contract.documented or contract.primary == actual;
    return contract;
}

/// A keyword must be a direct argument, not a keyword inside another expression.
fn keyword(file: *File, arg: ts.Node) ?[]const u8 {
    if (arg.id == null) assert.panic("examining a null route or response argument", .{});
    if (ts.ts_node_end_byte(arg) > file.source.len) assert.panic("argument at {f} extends past the {d}-byte source", .{ arg.where(), file.source.len });
    const name = file.index.within(arg, captureId(file, "api.keyword")) orelse return null;
    const owner = name.parent() orelse return null;
    return if (owner.eql(arg)) name.text(file.source) else null;
}

fn responsesContain(file: *File, value: ts.Node, status: u16) ?bool {
    const text = value.text(file.source);
    if (text.len < 2 or text[0] != '{' or text[text.len - 1] != '}') return null;
    if (ts.ts_node_end_byte(value) > file.source.len) assert.panic("response map at {f} extends beyond its source file", .{value.where()});
    if (status < 100 or status > 599) assert.panic("checking the response map against invalid HTTP status {d}", .{status});
    if (ts.ts_node_named_child_count(value) == 0) return false;
    if (!file.index.marks(value, captureId(file, "api.responses"))) return null;
    var covers = false;
    for (0..ts.ts_node_named_child_count(value)) |i| {
        const entry = ts.ts_node_named_child(value, @intCast(i));
        const found = file.index.within(entry, captureId(file, "api.response_key")) orelse return null;
        if (found.parent() == null or !found.parent().?.eql(entry)) return null;
        const matches = responseKeyCovers(found.text(file.source), status) orelse return null;
        covers = covers or matches;
    }
    return covers;
}

fn literal(text: []const u8) ?[]const u8 {
    if (text.len < 2 or (text[0] != '"' and text[0] != '\'') or text[text.len - 1] != text[0]) return null;
    const value = text[1 .. text.len - 1];
    if (value.len + 2 != text.len) assert.panic("the literal '{s}' did not leave exactly two delimiters", .{text});
    if (value.ptr != text.ptr + 1) assert.panic("the contents of '{s}' do not start after its opening delimiter", .{text});
    if (std.mem.indexOfAny(u8, value, "\\'\"\r\n") != null) return null;
    return value;
}

fn responseKeyCovers(raw: []const u8, status: u16) ?bool {
    if (raw.len == 0) assert.panic("a response mapping key has no text; capture a real dictionary key", .{});
    if (status < 100 or status > 599) assert.panic("response mapping looked up an invalid HTTP status {d}", .{status});
    const key = literal(raw) orelse raw;
    if (eql(u8, key, "default")) return true;
    if (key.len == 3 and eql(u8, key[1..], "XX") and key[0] >= '1' and key[0] <= '5') return status / 100 == key[0] - '0';
    const exact = statusCode(key) orelse return null;
    return exact == status;
}

fn statusCode(text: []const u8) ?u16 {
    if (text.len != 3 or std.mem.indexOfNone(u8, text, "0123456789") != null) return null;
    const code = std.fmt.parseInt(u16, text, 10) catch return null;
    if (code > 999) assert.panic("parsed three decimal digits as {d}", .{code});
    if (code < 100 or code > 599) return null;
    if (text[0] - '0' != code / 100) assert.panic("the leading digit of '{s}' does not match the hundreds in {d}", .{ text, code });
    return code;
}

fn named(file: *File, outer: ts.Node, comptime capture: []const u8) ?[]const u8 {
    const node = file.index.within(outer, captureId(file, capture)) orelse return null;
    if (ts.ts_node_start_byte(node) < ts.ts_node_start_byte(outer)) assert.panic("API capture {s} at {f} starts before its owner at {f}", .{ capture, node.where(), outer.where() });
    if (ts.ts_node_end_byte(node) > ts.ts_node_end_byte(outer)) assert.panic("API capture {s} at {f} ends after its owner at {f}", .{ capture, node.where(), outer.where() });
    const name = node.text(file.source);
    return if (name.len > 0) name else null;
}

fn countNamed(file: *File, stage: ts.Node, comptime capture: []const u8, name: []const u8) usize {
    if (name.len == 0) assert.panic("asked to count nameless API bindings at {f}", .{stage.where()});
    if (ts.ts_node_end_byte(stage) > file.source.len) assert.panic("API binding span at {f} exceeds the {d}-byte source", .{ stage.where(), file.source.len });
    const id = captureId(file, capture) orelse return 0;
    var count: usize = 0;
    for (file.index.capturesWithin(stage)) |hit| {
        if (hit.id == id and eql(u8, hit.node.text(file.source), name)) count += 1;
    }
    return count;
}

fn captureId(file: *File, comptime name: []const u8) ?@import("captures.zig").Id {
    if (name.len < "api.x".len) assert.panic("API capture name '{s}' is too short", .{name});
    if (!std.mem.startsWith(u8, name, "api.")) assert.panic("capture {s} does not belong to the API query family", .{name});
    const checker = file.checker;
    return checker.compiled.id(name);
}

fn sourcePath(file: *File) []const u8 {
    const work = file.work;
    const path = work.facts.path;
    if (path.len == 0) assert.panic("API evidence has no source path; the worker must set it before walking", .{});
    if (path[path.len - 1] == '/') assert.panic("API evidence was collected from directory '{s}', not a source file", .{path});
    return path;
}

fn record(file: *File, fact: Fact) error{LimitExceeded}!void {
    if (fact.path.len == 0) assert.panic("recording API evidence before assigning the file's path", .{});
    if (fact.kind == .operation and fact.route.len == 0) assert.panic("recording an operation without its route in {s}", .{fact.path});
    const work = file.work;
    const facts = work.facts;
    try facts.api.add(try fact.copyText(facts.text));
}
