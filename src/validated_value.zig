//! Proves a local Pydantic validation result is discarded before a matching typed sink.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const File = @import("check.zig").File;

const discarded_rule = "pydantic-validation-without-use";
const bypass_rule = "pydantic-validation-bypass";
const pydantic_json_rule = "pydantic-cast-json";
const typescript_json_rule = "typescript-asserted-json";
const default_rule = "pydantic-unvalidated-default";
const null_rule = "typescript-unsafe-null-assertion";
const fallback_rule = "javascript-lossy-parse-default";

const checks = [_]struct {
    rule: []const u8,
    capture: []const u8,
    report: *const fn (*File, ts.Node, []const u8) anyerror!void,
}{
    .{ .rule = discarded_rule, .capture = "validation.discard", .report = reportDiscard },
    .{ .rule = bypass_rule, .capture = "validation.bypass", .report = reportBypass },
    .{ .rule = bypass_rule, .capture = "validation.bypass-variable", .report = reportBypass },
    .{ .rule = typescript_json_rule, .capture = "validation.ts-json-cast", .report = reportTsBoundary },
    .{ .rule = pydantic_json_rule, .capture = "validation.python-json-cast", .report = reportPythonCast },
    .{ .rule = default_rule, .capture = "validation.default", .report = reportDefault },
    .{ .rule = null_rule, .capture = "validation.ts-json-null", .report = reportTsBoundary },
    .{ .rule = fallback_rule, .capture = "validation.silent-fallback", .report = reportFallback },
};

pub fn checkValidatedValue(file: *File) !void {
    const query = file.checker.compiled;
    const enabled = file.checker.enabled;
    const index = file.index;
    const indexed = index.triples;
    if (indexed.len == 0) return;
    if (file.source.len == 0) assert.panic("validation indexed {d} captures in empty source", .{indexed.len});
    if (indexed.len > file.source.len * query.captureCount()) assert.panic("validation indexed {d} captures from {d} bytes of source", .{ indexed.len, file.source.len });
    for (checks) |rule| {
        if (!enabled.enabled(rule.rule)) continue;
        const capture_id = query.id(rule.capture) orelse continue;
        for (indexed) |capture| {
            if (capture.id == capture_id) try rule.report(file, capture.node, rule.rule);
        }
    }
}

fn reportDiscard(file: *File, node: ts.Node, _: []const u8) !void {
    if (ts.ts_node_end_byte(node) > file.source.len) assert.panic("validation at byte {d} is outside its {d}-byte source", .{ ts.ts_node_end_byte(node), file.source.len });
    const pair = proveDiscard(file, node) orelse return;
    if (pair.model.len == 0) assert.panic("reporting a discarded validation with no model", .{});
    const message = try file.say("The original '{s}' reaches the typed boundary after discarding the validated '{s}' model.", .{ pair.payload, pair.model });
    _ = try file.report(pair.sink, discarded_rule, message);
}

fn reportBypass(file: *File, node: ts.Node, _: []const u8) !void {
    if (ts.ts_node_end_byte(node) > file.source.len) assert.panic("validation at byte {d} is outside its {d}-byte source", .{ ts.ts_node_end_byte(node), file.source.len });
    const query = file.checker.compiled;
    const receiver = file.index.within(node, query.id("validation.receiver")) orelse return;
    const decoder = decoderForConstruction(file, node) orelse return;
    const model = receiver.text(file.source);
    if (model.len == 0) assert.panic("validation bypass matched a call with no model name", .{});
    if (!pydanticModel(file, model, node)) return;
    if (uniqueBinding(file, decoder.text(file.source), query.id("validation.json-import"), node) == null) return;
    const message = try file.say("'{s}.model_construct' builds a model from decoded JSON without validating it.", .{model});
    _ = try file.report(node, bypass_rule, message);
}

fn decoderForConstruction(file: *File, construct: ts.Node) ?ts.Node {
    if (construct.tree == null) assert.panic("looking for decoded input in a deleted tree", .{});
    const query = file.checker.compiled;
    const index = file.index;
    const decoder = query.id("validation.decoder") orelse return null;
    if (index.within(construct, decoder)) |direct| return direct;
    const input = index.within(construct, query.id("validation.construct-input")) orelse return null;
    const name = input.text(file.source);
    if (name.len == 0) assert.panic("the construction input has an empty name", .{});
    var previous = ts.ts_node_prev_named_sibling(construct);
    while (!ts.ts_node_is_null(previous) and ts.ts_node_is_extra(previous)) previous = ts.ts_node_prev_named_sibling(previous);
    if (ts.ts_node_is_null(previous) or !index.marks(previous, query.id("validation.decoding"))) return null;
    const binding = index.within(previous, query.id("validation.decoded-name")) orelse return null;
    if (!std.mem.eql(u8, binding.text(file.source), name)) return null;
    return index.within(previous, decoder);
}

fn reportTsBoundary(file: *File, node: ts.Node, rule: []const u8) !void {
    if (ts.ts_node_end_byte(node) > file.source.len) assert.panic("JSON assertion ends at byte {d} of a {d}-byte source", .{ ts.ts_node_end_byte(node), file.source.len });
    const message = if (std.mem.eql(u8, rule, typescript_json_rule))
        "A type assertion treats decoded JSON as an application object without checking its fields."
    else if (std.mem.eql(u8, rule, null_rule))
        "A postfix assertion treats this nullable JSON value as non-null without a runtime check."
    else
        assert.panic("'{s}' is not a TypeScript JSON boundary rule", .{rule});
    if (!hasBuiltinDecoder(file, node)) return;
    _ = try file.report(node, rule, message);
}

fn hasBuiltinDecoder(file: *File, owner: ts.Node) bool {
    if (owner.tree == null) assert.panic("checking JSON decoder bindings in a deleted tree", .{});
    const query = file.checker.compiled;
    const decoder = file.index.within(owner, query.id("validation.json-object")) orelse return false;
    const json = decoder.text(file.source);
    if (json.len == 0) assert.panic("checking a JSON receiver with no source text", .{});
    return !hasBinding(file, json);
}

fn reportPythonCast(file: *File, cast: ts.Node, _: []const u8) !void {
    if (ts.ts_node_end_byte(cast) > file.source.len) assert.panic("validation at byte {d} is outside its {d}-byte source", .{ ts.ts_node_end_byte(cast), file.source.len });
    const query = file.checker.compiled;
    const receiver = file.index.within(cast, query.id("validation.receiver")) orelse return;
    const decoder = file.index.within(cast, query.id("validation.decoder")) orelse return;
    const function = file.index.within(cast, query.id("validation.type-cast")) orelse return;
    const model = receiver.text(file.source);
    if (model.len == 0) assert.panic("checking a JSON cast with no destination model", .{});
    if (!pydanticModel(file, model, cast)) return;
    if (uniqueBinding(file, decoder.text(file.source), query.id("validation.json-import"), cast) == null) return;
    if (uniqueBinding(file, function.text(file.source), query.id("validation.cast-import"), cast) == null) return;
    const message = try file.say("A type cast treats decoded JSON as '{s}' without creating or validating that model.", .{model});
    _ = try file.report(cast, pydantic_json_rule, message);
}

fn reportDefault(file: *File, field: ts.Node, _: []const u8) !void {
    if (ts.ts_node_end_byte(field) > file.source.len) assert.panic("validation at byte {d} is outside its {d}-byte source", .{ ts.ts_node_end_byte(field), file.source.len });
    const query = file.checker.compiled;
    const body = field.parent() orelse return;
    const class = body.parent() orelse return;
    const name = file.index.within(class, query.id("validation.field-model")) orelse return;
    const model = name.text(file.source);
    if (model.len == 0) assert.panic("checking a Pydantic default on an unnamed model", .{});
    if (!pydanticModel(file, model, field)) return;
    const constructor = file.index.within(field, query.id("validation.field-call")) orelse return;
    if (uniqueBinding(file, constructor.text(file.source), query.id("validation.field-import"), field) == null) return;
    const annotation = file.index.within(field, query.id("validation.field-type")) orelse return;
    const type_name = annotation.text(file.source);
    if (hasBinding(file, type_name)) return;
    const value = file.index.within(field, query.id("validation.string-default")) orelse return;
    const message = try file.say("This '{s}' field keeps a string default because default validation is disabled.", .{type_name});
    _ = try file.report(value, default_rule, message);
}

fn reportFallback(file: *File, expression: ts.Node, _: []const u8) !void {
    if (ts.ts_node_end_byte(expression) > file.source.len) assert.panic("number fallback ends at byte {d} of a {d}-byte source", .{ ts.ts_node_end_byte(expression), file.source.len });
    const query = file.checker.compiled;
    const number = file.index.within(expression, query.id("validation.number-object")) orelse return;
    const name = number.text(file.source);
    if (name.len == 0) assert.panic("checking a numeric parser with an empty receiver", .{});
    if (hasBinding(file, name)) return;
    const fallback = file.index.within(expression, query.id("validation.fallback")) orelse return;
    const value = std.fmt.parseFloat(f64, fallback.text(file.source)) catch return;
    if (!std.math.isFinite(value) or value == 0) return;
    _ = try file.report(expression, fallback_rule, "A nonzero fallback silently replaces both a valid zero and a failed parse.");
}

fn hasBinding(file: *File, name: []const u8) bool {
    if (name.len == 0) assert.panic("looking for a binding with no identifier", .{});
    const query = file.checker.compiled;
    const names = query.names;
    if (names.len == 0) assert.panic("checking local bindings without compiled capture names", .{});
    for (file.index.triples) |t| {
        if ((isLocalBindingCapture(names[t.id]) or std.mem.eql(u8, names[t.id].full, "import.binding")) and std.mem.eql(u8, t.node.text(file.source), name)) return true;
    }
    return false;
}

/// Some grammars name ordinary parameters `local.definition`, not a dotted subtype.
fn isLocalBindingCapture(name: captures.Name) bool {
    if (name.full.len == 0) assert.panic("checking an empty capture name for a binding", .{});
    if (name.family.len > name.full.len) assert.panic("capture family '{s}' is longer than its full name '{s}'", .{ name.family, name.full });
    return std.mem.eql(u8, name.full, "local.definition") or std.mem.eql(u8, name.family, "local.definition");
}

const Pair = struct { model: []const u8, payload: []const u8, sink: ts.Node };

fn proveDiscard(file: *File, discard: ts.Node) ?Pair {
    const query = file.checker.compiled;
    const receiver = file.index.within(discard, query.id("validation.receiver")) orelse return null;
    const input = file.index.within(discard, query.id("validation.payload")) orelse return null;
    const receiver_name = receiver.text(file.source);
    const payload = input.text(file.source);
    if (receiver_name.len == 0) assert.panic("validation captured an empty model receiver", .{});
    if (payload.len == 0) assert.panic("validation captured an empty payload identifier", .{});
    if (!pydanticModel(file, receiver_name, discard)) return null;
    var next = ts.ts_node_next_named_sibling(discard);
    while (!ts.ts_node_is_null(next) and ts.ts_node_is_extra(next)) next = ts.ts_node_next_named_sibling(next);
    if (ts.ts_node_is_null(next)) return null;
    const sink = if (file.index.marks(next, query.id("validation.call")))
        typedCall(file, next, payload, receiver_name)
    else if (file.index.marks(next, query.id("validation.return")))
        typedReturn(file, next, payload, receiver_name)
    else
        null;
    return .{ .model = receiver_name, .payload = payload, .sink = sink orelse return null };
}

fn pydanticModel(file: *File, name: []const u8, at: ts.Node) bool {
    if (name.len == 0) assert.panic("looking for a Pydantic model with no name", .{});
    const query = file.checker.compiled;
    const model = uniqueBinding(file, name, query.id("validation.model"), at) orelse return false;
    const class = model.parent() orelse return false;
    const base = file.index.within(class, query.id("validation.base")) orelse return false;
    if (base.eql(model)) assert.panic("the base and declaration of '{s}' are the same node", .{name});
    return uniqueBinding(file, base.text(file.source), query.id("validation.import"), class) != null;
}

/// Require one captured declaration before its use and no competing binding in the file. This
/// abstains rather than guessing when a local, another import or another declaration shadows it.
fn uniqueBinding(file: *File, name: []const u8, declaration: ?captures.Id, use: ts.Node) ?ts.Node {
    if (name.len == 0) assert.panic("resolving an empty name at {f}", .{use.where()});
    if (use.tree == null) assert.panic("resolving '{s}' in a deleted syntax tree", .{name});
    const index = file.index;
    const bound = uniqueIn(file, index.triples, name, declaration) orelse return null;
    return if (ts.ts_node_start_byte(bound) < ts.ts_node_start_byte(use)) bound else null;
}

fn typedCall(file: *File, call: ts.Node, payload: []const u8, model: []const u8) ?ts.Node {
    if (payload.len == 0) assert.panic("matching a typed call with no payload name", .{});
    if (model.len == 0) assert.panic("matching a typed call with no model name", .{});
    const query = file.checker.compiled;
    const argument = file.index.within(call, query.id("validation.argument")) orelse return null;
    if (!std.mem.eql(u8, argument.text(file.source), payload)) return null;
    const sink = if (file.index.within(call, query.id("validation.callee"))) |callee|
        uniqueBinding(file, callee.text(file.source), query.id("validation.sink"), call)
    else
        receiverMethod(file, call);
    const declared = sink orelse return null;
    const definition = declared.parent() orelse return null;
    const annotation = file.index.within(definition, query.id("validation.parameter")) orelse return null;
    return if (std.mem.eql(u8, annotation.text(file.source), model)) argument else null;
}

fn receiverMethod(file: *File, call: ts.Node) ?ts.Node {
    if (call.tree == null) assert.panic("looking up a method on a deleted syntax tree", .{});
    const query = file.checker.compiled;
    const receiver = file.index.within(call, query.id("validation.method-receiver")) orelse return null;
    const method = file.index.within(call, query.id("validation.method")) orelse return null;
    const scope = enclosingFunction(file, call) orelse return null;
    const annotation = receiverType(file, scope, receiver.text(file.source)) orelse return null;
    const owner = uniqueBinding(file, annotation.text(file.source), query.id("validation.owner"), call) orelse return null;
    const class = owner.parent() orelse return null;
    const name = method.text(file.source);
    if (name.len == 0) assert.panic("the typed receiver has a method with no name", .{});
    const members = file.index.capturesWithin(class);
    return uniqueIn(file, members, name, query.id("validation.method-sink"));
}

fn receiverType(file: *File, scope: ts.Node, name: []const u8) ?ts.Node {
    if (scope.tree == null) assert.panic("checking a receiver's annotation in a deleted syntax tree", .{});
    if (name.len == 0) assert.panic("looking for a typed receiver with no name", .{});
    const query = file.checker.compiled;
    const members = file.index.capturesWithin(scope);
    const declared = uniqueIn(file, members, name, query.id("validation.receiver-binding")) orelse return null;
    const parameter = declared.parent() orelse return null;
    if (!file.index.marks(parameter, query.id("validation.typed-binding"))) return null;
    const parameters = parameter.parent() orelse return null;
    const owner = parameters.parent() orelse return null;
    if (!owner.eql(scope)) return null;
    return file.index.within(parameter, query.id("validation.receiver-annotation"));
}

fn uniqueIn(file: *File, members: []const captures.Triple, name: []const u8, declaration: ?captures.Id) ?ts.Node {
    if (name.len == 0) assert.panic("looking for an empty name in a local scope", .{});
    const id = declaration orelse return null;
    const query = file.checker.compiled;
    const names = query.names;
    if (id >= names.len) assert.panic("checking declaration capture {d} in a table of {d}", .{ id, names.len });
    const proof = for (members) |t| {
        if (t.id == id and std.mem.eql(u8, t.node.text(file.source), name)) break t.node;
    } else return null;
    for (members) |t| {
        if (t.id != id and !isLocalBindingCapture(names[t.id])) continue;
        if (t.node.eql(proof)) continue;
        if (std.mem.eql(u8, t.node.text(file.source), name)) return null;
    }
    return proof;
}

fn enclosingFunction(file: *File, starting: ts.Node) ?ts.Node {
    if (starting.tree == null) assert.panic("looking for an enclosing function in a deleted tree", .{});
    const query = file.checker.compiled;
    const function = query.id("function.outer") orelse return null;
    if (function >= query.captureCount()) assert.panic("function capture {d} is outside the query with {d} captures", .{ function, query.captureCount() });
    var scope = starting;
    while (scope.parent()) |parent| {
        if (file.index.marks(parent, function)) return parent;
        scope = parent;
    }
    return null;
}

fn typedReturn(file: *File, statement: ts.Node, payload: []const u8, model: []const u8) ?ts.Node {
    if (payload.len == 0) assert.panic("matching a typed return with no payload name", .{});
    if (model.len == 0) assert.panic("matching a typed return with no model name", .{});
    const query = file.checker.compiled;
    const returned = file.index.within(statement, query.id("validation.returned")) orelse return null;
    if (!std.mem.eql(u8, returned.text(file.source), payload)) return null;
    const scope = enclosingFunction(file, statement) orelse return null;
    const annotation = file.index.within(scope, query.id("validation.return-type")) orelse return null;
    const annotation_type = annotation.parent() orelse return null;
    const owner = annotation_type.parent() orelse return null;
    if (!owner.eql(scope)) return null;
    return if (std.mem.eql(u8, annotation.text(file.source), model)) returned else null;
}
