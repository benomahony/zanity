//! Error slots prove which result a discard loses. Bare call names are not evidence: a result
//! must be declared by an unshadowed function or documented by a resolved library contract.
const std = @import("std");
const assert = @import("assert.zig");
const captures = @import("captures.zig");
const ts = @import("ts.zig");
const File = @import("check.zig").File;

const rule = "discarded-error";
pub const success_rule = "error-as-success";
const max_slots = 32;

const Kinds = struct {
    assignment: captures.Id,
    targets: captures.Id,
    callee: captures.Id,
    import: ?captures.Id,
    import_name: ?captures.Id,
    import_path: ?captures.Id,
    receiver: ?captures.Id,
    member: ?captures.Id,
    declaration: ?captures.Id,
    result: ?captures.Id,
    result_list: ?captures.Id,
    slot_type: ?captures.Id,
    slot_name: ?captures.Id,
    builtin_error: ?captures.Id,
    type_name: ?captures.Id,
    local: ?captures.Id,
    scope: ?captures.Id,
    binding_statement: ?captures.Id,

    fn fromQuery(c: captures.Compiled) ?Kinds {
        if (c.names.len == 0) assert.panic("looking up a discard in a query with {d} captures; load its adapter first", .{c.names.len});
        const ids: Kinds = .{
            .assignment = c.id("error-flow.assignment") orelse return null,
            .targets = c.id("error-flow.targets") orelse return null,
            .callee = c.id("error-flow.callee") orelse return null,
            .import = c.id("error-flow.import"),
            .import_name = c.id("error-flow.import-name"),
            .import_path = c.id("error-flow.import-path"),
            .receiver = c.id("error-flow.receiver"),
            .member = c.id("error-flow.member"),
            .declaration = c.id("error-flow.declaration"),
            .result = c.id("error-flow.result"),
            .result_list = c.id("error-flow.result-list"),
            .slot_type = c.id("error-flow.slot-type"),
            .slot_name = c.id("error-flow.slot-name"),
            .builtin_error = c.id("error-flow.builtin-error"),
            .type_name = c.id("error-flow.type-name"),
            .local = c.id("local.definition.var"),
            .scope = c.id("local.scope"),
            .binding_statement = c.id("error-flow.binding-statement"),
        };
        if (ids.assignment == ids.targets or ids.assignment == ids.callee) assert.panic("capture {d} marks both an assignment and a part of it; use distinct captures", .{ids.assignment});
        return ids;
    }
};

const Shape = struct {
    count: usize,
    errors: u32,

    fn marksError(self: Shape, slot: usize) bool {
        if (self.count > max_slots) assert.panic("marking error slots among {d} results; the limit is {d}", .{ self.count, max_slots });
        if (slot >= self.count) assert.panic("looking for error slot {d} among {d} results", .{ slot, self.count });
        return self.errors & (@as(u32, 1) << @as(u5, @intCast(slot))) != 0;
    }
};

/// Well-documented error slots, keyed by the actual import and exported member, not its spelling
/// at the call. See https://pkg.go.dev/os#Open and https://pkg.go.dev/os#ReadFile.
const Package = struct { module: []const u8, binding: []const u8 };
const Contract = struct { package: Package, member: []const u8, shape: Shape };
const go_contracts = [_]Contract{
    .{ .package = .{ .module = "os", .binding = "os" }, .member = "Open", .shape = .{ .count = 2, .errors = 0b10 } },
    .{ .package = .{ .module = "os", .binding = "os" }, .member = "OpenFile", .shape = .{ .count = 2, .errors = 0b10 } },
    .{ .package = .{ .module = "os", .binding = "os" }, .member = "ReadFile", .shape = .{ .count = 2, .errors = 0b10 } },
    .{ .package = .{ .module = "os", .binding = "os" }, .member = "WriteFile", .shape = .{ .count = 1, .errors = 0b1 } },
};

pub fn checkDiscards(file: *File) !void {
    if (!file.checker.enabled.enabled(rule)) return;
    try checkProcessDiscards(file);
    try checkLuaDiscards(file);
    const k = Kinds.fromQuery(file.checker.compiled) orelse return;
    if (k.targets == k.callee) assert.panic("capture {d} marks both the target list and callee; capture each separately", .{k.targets});
    const triples = file.index.triples;
    for (triples) |item| {
        if (item.id != k.assignment) continue;
        const targets = file.index.within(item.node, k.targets) orelse continue;
        const callee = file.index.within(item.node, k.callee) orelse continue;
        if (ts.ts_node_end_byte(targets) > ts.ts_node_start_byte(callee)) assert.panic("discard targets {f} overlap call {f}; capture the left and right sides separately", .{ targets.where(), callee.where() });
        const shape = resolve(file, k, callee) orelse continue;
        try report(file, targets, callee, shape);
    }
}

fn resolve(file: *const File, k: Kinds, callee: ts.Node) ?Shape {
    if (callee.tree == null) assert.panic("call at byte {d} has no source tree; resolve an anchored syntax capture", .{callee.context[0]});
    if (ts.ts_node_end_byte(callee) > file.source.len) assert.panic("callee {f} ends outside a {d}-byte file", .{ callee.where(), file.source.len });
    const receiver = file.index.within(callee, k.receiver);
    if (receiver) |owner| return contract(file, k, callee, owner);
    const name = callee.text(file.source);
    if (name.len == 0) return null;
    if (locallyReboundImport(file, k, callee, name)) return null;
    const declared = functionResult(file, k, name) orelse return null;
    return exactShape(file, k, declared);
}

fn functionResult(file: *const File, k: Kinds, name: []const u8) ?ts.Node {
    if (name.len == 0) assert.panic("function name has {d} bytes; pass the spelling at the call", .{name.len});
    if (k.declaration != null and k.result == null) assert.panic("declaration capture {d} has no corresponding result capture", .{k.declaration.?});
    var result: ?ts.Node = null;
    for (file.index.triples) |item| {
        if (item.id == k.type_name and std.mem.eql(u8, item.node.text(file.source), "error")) return null;
        if (item.id != k.declaration or !std.mem.eql(u8, item.node.text(file.source), name)) continue;
        if (result != null) return null;
        const function = file.parentOf(item.node) orelse return null;
        result = file.index.within(function, k.result);
    }
    return result;
}

fn exactShape(file: *const File, k: Kinds, results: ts.Node) ?Shape {
    if (ts.ts_node_end_byte(results) > file.source.len) assert.panic("return signature {f} ends outside a {d}-byte file", .{ results.where(), file.source.len });
    if (file.index.marks(results, k.builtin_error)) return .{ .count = 1, .errors = 1 };
    if (!file.index.marks(results, k.result_list)) return null;
    var shape: Shape = .{ .count = 0, .errors = 0 };
    const count = ts.ts_node_named_child_count(results);
    for (0..count) |i| {
        const parameter = ts.ts_node_named_child(results, @intCast(i));
        if (file.index.marks(parameter, file.v.comment)) continue;
        const @"type" = file.index.within(parameter, k.slot_type) orelse return null;
        if (ts.ts_node_end_byte(@"type") > ts.ts_node_end_byte(parameter)) assert.panic("result type {f} ends outside its parameter {f}", .{ @"type".where(), parameter.where() });
        var names: usize = 0;
        for (file.index.capturesWithin(parameter)) |item| {
            if (item.id == k.slot_name) names += 1;
        }
        const width = @max(names, 1);
        if (shape.count + width > max_slots) return null;
        if (file.index.marks(@"type", k.builtin_error)) {
            for (shape.count..shape.count + width) |j| shape.errors |= @as(u32, 1) << @as(u5, @intCast(j));
        }
        shape.count += width;
    }
    return if (shape.errors == 0) null else shape;
}

fn contract(file: *const File, k: Kinds, callee: ts.Node, owner: ts.Node) ?Shape {
    if (ts.ts_node_end_byte(owner) > ts.ts_node_end_byte(callee)) assert.panic("call receiver {f} ends outside its selector {f}", .{ owner.where(), callee.where() });
    const parent = file.parentOf(owner) orelse return null;
    if (!parent.eql(callee)) return null;
    const member = file.index.within(callee, k.member) orelse return null;
    if (ts.ts_node_start_byte(member) < ts.ts_node_end_byte(owner)) assert.panic("member {f} overlaps its receiver {f}", .{ member.where(), owner.where() });
    const binding = owner.text(file.source);
    if (locallyReboundImport(file, k, callee, binding)) return null;
    const name = member.text(file.source);
    for (go_contracts) |known| {
        if (std.mem.eql(u8, name, known.member) and imported(file, k, known.package, binding)) return known.shape;
    }
    return null;
}

fn imported(file: *const File, k: Kinds, known: Package, binding: []const u8) bool {
    if (known.module.len == 0 or known.binding.len == 0) assert.panic("contract has import '{s}' and alias '{s}'; both are required", .{ known.module, known.binding });
    if (binding.len == 0) assert.panic("imported module '{s}' was checked against a binding of {d} bytes", .{ known.module, binding.len });
    for (file.index.triples) |item| {
        if (item.id != k.import) continue;
        const path = file.index.within(item.node, k.import_path) orelse continue;
        const spec = path.text(file.source);
        if (spec.len < 2 or !std.mem.eql(u8, spec[1 .. spec.len - 1], known.module)) continue;
        const alias = if (file.index.within(item.node, k.import_name)) |name| name.text(file.source) else known.binding;
        if (std.mem.eql(u8, alias, binding)) return true;
    }
    return false;
}

/// A preceding declaration can rebind an import, except within its own initializer.
fn locallyReboundImport(file: *const File, k: Kinds, call: ts.Node, name: []const u8) bool {
    if (name.len == 0) assert.panic("cannot resolve shadowing for call {f} with an empty name", .{call.where()});
    if (k.local != null and k.scope == null) assert.panic("local declaration capture {d} requires the adapter to capture lexical scopes", .{k.local.?});
    const start = ts.ts_node_start_byte(call);
    for (file.index.triples) |item| {
        if (item.key.start >= start) break;
        if (item.id != k.local or !std.mem.eql(u8, item.node.text(file.source), name)) continue;
        if (bindingVisible(file, k, call, item.node)) return true;
    }
    return false;
}

fn bindingVisible(file: *const File, k: Kinds, call: ts.Node, declaration: ts.Node) bool {
    const start = ts.ts_node_start_byte(call);
    if (ts.ts_node_start_byte(declaration) >= start) assert.panic("candidate shadow {f} starts after call {f}", .{ declaration.where(), call.where() });
    if (ts.ts_node_end_byte(declaration) > start) assert.panic("candidate shadow {f} overlaps call {f}", .{ declaration.where(), call.where() });
    var node = declaration;
    while (file.parentOf(node)) |parent| {
        if (file.index.marks(parent, k.scope)) return ts.ts_node_end_byte(parent) >= ts.ts_node_end_byte(call);
        if (file.index.marks(parent, k.binding_statement) and ts.ts_node_end_byte(parent) >= ts.ts_node_end_byte(call)) return false;
        node = parent;
    }
    return false;
}

/// Report only if the assignment has a target for each return value, preserving their order.
fn report(file: *File, targets: ts.Node, callee: ts.Node, shape: Shape) !void {
    if (shape.count == 0 or shape.count > max_slots) assert.panic("reporting a discard for {d} results; expected 1 through {d}", .{ shape.count, max_slots });
    if (ts.ts_node_end_byte(targets) > ts.ts_node_start_byte(callee)) assert.panic("targets {f} overlap callee {f}", .{ targets.where(), callee.where() });
    var names: [max_slots]ts.Node = undefined;
    var len: usize = 0;
    for (0..ts.ts_node_named_child_count(targets)) |i| {
        const child = ts.ts_node_named_child(targets, @intCast(i));
        if (file.index.marks(child, file.v.comment)) continue;
        if (len == names.len) return;
        names[len] = child;
        len += 1;
    }
    if (len != shape.count) return;
    for (names[0..len], 0..) |target, i| {
        if (!shape.marksError(i) or !std.mem.eql(u8, target.text(file.source), "_")) continue;
        _ = try file.report(target, rule, try file.say("Result {d} of '{s}' is an error, and '_' discards it.", .{ i + 1, callee.text(file.source) }));
    }
}

const Http = struct {
    call: captures.Id,
    selector: captures.Id,
    status: captures.Id,
};

const http_package: Package = .{ .module = "net/http", .binding = "http" };

/// net/http.Error writes the status supplied by its caller, even a success status.
/// https://pkg.go.dev/net/http#Error and RFC 9110 §15.3 define the contract.
pub fn checkGoHttp(file: *File) !void {
    if (!file.checker.enabled.enabled(success_rule)) return;
    const query = file.checker.compiled;
    const k = Kinds.fromQuery(query) orelse return;
    const http: Http = .{
        .call = query.id("error-flow.http-call") orelse return,
        .selector = query.id("error-flow.http-selector") orelse return,
        .status = query.id("error-flow.http-status") orelse return,
    };
    if (http.call == http.selector) assert.panic("capture {d} marks both an HTTP call and its selector", .{http.call});
    if (http.status == http.selector) assert.panic("capture {d} marks both an HTTP selector and status", .{http.status});
    for (file.index.triples) |item| {
        if (item.id != http.call) continue;
        const callee = file.index.within(item.node, http.selector) orelse continue;
        const status = file.index.within(item.node, http.status) orelse continue;
        if (!importedSelector(file, k, callee, http_package) or !isSuccessStatus(file, k, status)) continue;
        _ = try file.report(item.node, success_rule, try file.say("'{s}' responds to a failure with success status '{s}'.", .{ callee.text(file.source), status.text(file.source) }));
    }
}

fn importedSelector(file: *const File, k: Kinds, node: ts.Node, pkg: Package) bool {
    if (ts.ts_node_end_byte(node) > file.source.len) assert.panic("HTTP selector {f} ends outside its {d}-byte file", .{ node.where(), file.source.len });
    const owner = file.index.within(node, k.receiver) orelse return false;
    const parent = file.parentOf(owner) orelse return false;
    if (!parent.eql(node)) return false;
    const binding = owner.text(file.source);
    if (binding.len == 0) return false;
    if (ts.ts_node_start_byte(owner) != ts.ts_node_start_byte(node)) assert.panic("package receiver {f} does not start selector {f}", .{ owner.where(), node.where() });
    return imported(file, k, pkg, binding) and !locallyReboundImport(file, k, node, binding);
}

const success_constants = [_][]const u8{
    "StatusOK",             "StatusCreated",     "StatusAccepted",        "StatusNonAuthoritativeInfo", "StatusNoContent", "StatusResetContent",
    "StatusPartialContent", "StatusMultiStatus", "StatusAlreadyReported", "StatusIMUsed",
};

fn isSuccessStatus(file: *const File, k: Kinds, node: ts.Node) bool {
    if (ts.ts_node_end_byte(node) > file.source.len) assert.panic("HTTP status {f} ends outside its {d}-byte file", .{ node.where(), file.source.len });
    if (isDecimalSuccessCode(file, node)) return true;
    const member = file.index.within(node, k.member) orelse return false;
    if (ts.ts_node_start_byte(member) < ts.ts_node_start_byte(node)) assert.panic("HTTP status member {f} starts outside {f}", .{ member.where(), node.where() });
    for (success_constants) |value| {
        if (std.mem.eql(u8, member.text(file.source), value) and importedSelector(file, k, node, http_package)) return true;
    }
    return false;
}

/// An unadorned decimal literal in the HTTP success range.
pub fn isDecimalSuccessCode(file: *const File, node: ts.Node) bool {
    if (ts.ts_node_is_null(node)) assert.panic("HTTP status syntax node has ID {d}; pass its literal capture", .{@intFromPtr(node.id)});
    if (ts.ts_node_end_byte(node) > file.source.len) assert.panic("HTTP status {f} ends outside its {d}-byte file", .{ node.where(), file.source.len });
    const spelling = node.text(file.source);
    if (spelling.len != 3 or spelling[0] != '2') return false;
    return std.ascii.isDigit(spelling[1]) and std.ascii.isDigit(spelling[2]);
}

/// Decline when the file contains a different declaration with the same spelling;
/// this does not guess whether a same-spelled constructor is the imported one.
pub fn declaredBinding(file: *const File, alias: ts.Node, proof: captures.Id, shadow: captures.Id) ?ts.Node {
    if (proof == shadow) assert.panic("capture {d} is both a proven and a conflicting binding marker", .{proof});
    const name = alias.text(file.source);
    if (name.len == 0) return null;
    var binding: ?ts.Node = null;
    for (file.index.triples) |item| {
        if (item.id != proof and item.id != shadow) continue;
        if (!std.mem.eql(u8, item.node.text(file.source), name)) continue;
        if (item.id == shadow and !file.index.marks(item.node, proof)) return null;
        if (item.id == proof) {
            if (binding != null) return null;
            binding = item.node;
        }
    }
    if (binding) |found| if (found.eql(alias)) assert.panic("reference {f} is also the declaration that proves it", .{alias.where()});
    return binding;
}

/// errors.New creates a fresh value from a string; it has no underlying error.
pub fn checkGoCause(file: *File) !void {
    const rule_name = "lost-error-cause";
    if (!file.checker.enabled.enabled(rule_name)) return;
    const query = file.checker.compiled;
    const k = Kinds.fromQuery(query) orelse return;
    const returned = query.id("error-flow.go-cause-loss") orelse return;
    const constructor = query.id("error-flow.go-cause-constructor") orelse return;
    const pkg: Package = .{ .module = "errors", .binding = "errors" };
    if (returned == constructor) assert.panic("capture {d} marks both a return statement and its constructor", .{returned});
    for (file.index.triples) |item| {
        if (item.id != returned) continue;
        const callee = file.index.within(item.node, constructor) orelse continue;
        if (ts.ts_node_start_byte(callee) <= ts.ts_node_start_byte(item.node)) assert.panic("replacement {f} starts before its return {f}", .{ callee.where(), item.node.where() });
        if (!importedSelector(file, k, callee, pkg)) continue;
        _ = try file.report(item.node, rule_name, try file.say("'{s}' creates a new error without retaining the failure this branch just checked.", .{callee.text(file.source)}));
    }
}

/// Lua pcall returns the original error object, and error replaces it with its argument.
pub fn checkLuaCause(file: *File) !void {
    const rule_name = "lost-error-cause";
    if (!file.checker.enabled.enabled(rule_name)) return;
    const query = file.checker.compiled;
    const rewrite = query.id("error-flow.lua-cause-loss") orelse return;
    const rebinding = query.id("error-flow.lua-env-write") orelse unreachable;
    if (rewrite == rebinding) assert.panic("capture {d} marks both a new Lua error and an environment mutation", .{rewrite});
    if (file.source.len == 0) return;
    for (file.index.triples) |item| {
        if (item.id == rebinding) return;
    }
    for (file.index.triples) |item| {
        if (item.id != rewrite) continue;
        if (ts.ts_node_end_byte(item.node) > file.source.len) assert.panic("Lua replacement {f} lies outside the source file", .{item.node.where()});
        _ = try file.report(item.node, rule_name, "This literal replacement error drops the original error object from pcall.");
    }
}

/// Node child_process.spawnSync and Python subprocess.call report subprocess
/// failure through the return value. A standalone call never reads that result.
fn checkProcessDiscards(file: *File) !void {
    const query = file.checker.compiled;
    const proof = query.id("error-flow.process-call") orelse return;
    const call = query.id("error-flow.discard-call") orelse unreachable;
    const discarded = query.id("error-flow.discarded") orelse unreachable;
    const shadow = query.id("error-flow.binding-shadow") orelse unreachable;
    if (proof == call) assert.panic("capture {d} marks both an imported function and a call", .{proof});
    if (discarded == shadow) assert.panic("capture {d} marks both a discarded result and a shadow", .{shadow});
    for (file.index.triples) |item| {
        if (item.id != discarded) continue;
        const callee = file.index.within(item.node, call) orelse continue;
        const binding = declaredBinding(file, callee, proof, shadow) orelse continue;
        if (erasedImport(file, binding, query.id("error-flow.type-only-import"))) continue;
        _ = try file.report(item.node, rule, try file.say("'{s}' discards the subprocess result that would expose a failure.", .{callee.text(file.source)}));
    }
}

pub fn erasedImport(file: *const File, binding: ts.Node, marker: ?captures.Id) bool {
    const id = marker orelse return false;
    if (binding.tree == null) assert.panic("import binding has no source tree; pass its anchored capture", .{});
    var current = binding;
    while (file.parentOf(current)) |parent| {
        if (current.eql(parent)) assert.panic("import binding {f} is also its own parent", .{current.where()});
        if (file.index.marks(parent, id)) return true;
        current = parent;
    }
    return false;
}

fn checkLuaDiscards(file: *File) !void {
    const query = file.checker.compiled;
    const discarded = query.id("error-flow.lua-discarded") orelse return;
    const env = query.id("error-flow.lua-env-write") orelse unreachable;
    const io = query.id("error-flow.lua-io-write") orelse unreachable;
    if (discarded == env or discarded == io) assert.panic("capture {d} marks both an ignored close result and a rebinding", .{discarded});
    for (file.index.triples) |item| {
        if (item.id == env or item.id == io) return;
    }
    for (file.index.triples) |item| {
        if (item.id != discarded) continue;
        if (ts.ts_node_end_byte(item.node) > file.source.len) assert.panic("Lua close {f} lies outside the source file", .{item.node.where()});
        _ = try file.report(item.node, rule, "This standalone io.close call discards the failure result.");
    }
}
