//! Function parameters that flow, unchecked, straight into something that trusts them: a file
//! path, a format string, a URL opened in a window, or another sink a rule's table names.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const check = @import("check.zig");
const File = check.File;
const Context = check.Context;
const contains = check.contains;
const sameText = @import("strings.zig").sameText;

pub fn checkDirectParameterSinks(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: checking direct parameter sinks in {f}, which is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking direct parameter sinks for an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    const t = self.tables;
    try checkParameterFormatString(self, ctx, name);
    try checkDirectSinkParameter(self, ctx, name, .{
        .sink = .{ .first_calls = t.redirect_first_calls, .third_calls = t.redirect_third_calls, .first_methods = t.redirect_first_methods },
        .rule = "parameter-redirect-target",
        .problem = "flows directly into a redirect destination, so a caller can send users to an untrusted site",
    });
    try checkParameterFilePath(self, ctx, name);
    try checkTypedResponse(self, ctx, name);
    try checkTypedDestination(self, ctx, name);
    try checkHttpHeaderOptions(self, ctx, name);
    try checkTypedAllocation(self, ctx, name);
    try checkDirectSinkParameter(self, ctx, name, .{
        .sink = .{ .first_calls = t.xpath_first_calls, .second_calls = t.xpath_second_calls, .first_methods = t.xpath_first_methods },
        .rule = "parameter-xpath-expression",
        .problem = "flows directly into an XPath expression, so its operators can change which data the query selects",
    });
    try checkDirectSinkParameter(self, ctx, name, .{
        .sink = .{ .second_methods = t.ldap_second_methods, .third_methods = t.ldap_third_methods },
        .rule = "parameter-ldap-filter",
        .problem = "flows directly into an LDAP filter, so its operators can change which directory entries the query selects",
    });
    try checkDirectSinkParameter(self, ctx, name, .{
        .sink = .{ .second_methods = t.header_second_methods },
        .rule = "parameter-header-value",
        .problem = "flows directly into an HTTP header value, so carriage returns or line feeds can create additional headers or a response body",
    });
    try checkDirectSinkParameter(self, ctx, name, .{
        .sink = .{ .first_calls = t.template_first_calls, .first_methods = t.template_first_methods, .second_methods = t.template_second_methods },
        .rule = "parameter-template-source",
        .problem = "is compiled as template source, so template directives can execute or expose server-side data",
    });
    try checkDirectSinkParameter(self, ctx, name, .{
        .sink = .{ .first_methods = t.expression_first_methods },
        .rule = "parameter-expression-language",
        .problem = "is parsed as expression-language code, so its operators can access or invoke unintended application objects",
    });
    try checkDirectSinkParameter(self, ctx, name, .{
        .sink = .{ .first_calls = t.raw_html_first_calls },
        .rule = "parameter-raw-html",
        .problem = "is marked as already-safe HTML, so markup and script in it bypass automatic output escaping",
    });
    try checkDirectSinkParameter(self, ctx, name, .{
        .sink = .{ .first_calls = t.allocation_size_first_calls, .second_calls = t.allocation_size_second_calls },
        .rule = "parameter-allocation-size",
        .problem = "controls an allocation size without a visible bound, so a caller can exhaust memory",
    });
}

pub fn checkWindowOpener(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: checking a browser opener in {f}, which is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking a browser opener for an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    _ = self.calleeIn(ctx, name, self.tables.window_open_calls) orelse return;
    if (self.v.browser_opener != null and !browserOpener(self, ctx, name)) return;
    const url = ctx.arguments[0] orelse return;
    if (!directFunctionParameter(self, url)) return;
    const target = ctx.arguments[1] orelse return;
    if (!self.index.marks(target, self.v.literal_string)) return;
    if (!std.ascii.eqlIgnoreCase(std.mem.trim(u8, target.text(self.source), "\"'`"), "_blank")) return;
    if (ctx.arguments[2]) |features| {
        if (!self.index.marks(features, self.v.literal_string)) return;
        const text = features.text(self.source);
        var lowered: [256]u8 = undefined;
        if (text.len > lowered.len) return;
        const normalized = std.ascii.lowerString(lowered[0..text.len], text);
        if (std.mem.indexOf(u8, normalized, "noopener") != null or std.mem.indexOf(u8, normalized, "noreferrer") != null) return;
    }
    const url_name = url.text(self.source);
    if (try self.report(url, "parameter-window-opener", try self.say("Function parameter '{s}' opens in a new tab without noopener, so the opened site can navigate or replace the original page.", .{url_name}))) {
        self.s.diagnostics.last().?.fix = try self.say("When passing '{s}' to '{s}' with a new-tab target, enable noopener in its window features and preserve existing options.", .{ url_name, name });
    }
}

/// An imported browser binding, not just a local function with the same name.
fn browserOpener(self: *File, ctx: Context, name: []const u8) bool {
    if (ctx.family != .call) assert.panic("{s}: a browser binding lookup needs a call", .{self.work.facts.path});
    if (name.len == 0) assert.panic("{s}: a browser binding lookup needs the callee name", .{self.work.facts.path});
    if (ctx.receiver != null) return false;
    const marker = self.v.browser_opener orelse return false;
    for (self.index.triples) |capture| {
        if (capture.id == marker and std.mem.eql(u8, capture.node.text(self.source), name)) return true;
    }
    return false;
}

fn checkTypedResponse(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: the typed response check needs a call", .{self.work.facts.path});
    if (name.len == 0) assert.panic("{s}: the typed response check needs a named callee", .{self.work.facts.path});
    if (!self.index.marks(ctx.node, self.v.http_html_response)) return;
    if (!typedReceiverCall(self, ctx, name, self.tables.http_response_option_calls)) return;
    const body = ctx.arguments[0] orelse return;
    if (!directFunctionParameter(self, body)) return;
    _ = try self.report(body, "parameter-raw-html", try self.say("Function parameter '{s}' is sent as an HTML response without output escaping.", .{body.text(self.source)}));
}

/// The exact Zig request APIs put a supplied destination in an options field or argument.
fn checkTypedDestination(self: *File, ctx: Context, name: []const u8) !void {
    if (!self.checker.enabled.enabled("parameter-network-target")) return;
    if (ctx.family != .call) assert.panic("{s}: checking the destination of {f}, which is not a call", .{ self.work.facts.path, ctx.node.where() });
    if (name.len == 0) assert.panic("{s}: destination call {f} has no method name; capture its callee", .{ self.work.facts.path, ctx.node.where() });
    const destination = if (typedReceiverCall(self, ctx, name, self.tables.http_uri_second_calls))
        ctx.arguments[1]
    else if (typedReceiverCall(self, ctx, name, self.tables.http_options_calls))
        self.index.within(ctx.arguments[0] orelse return, self.checker.compiled.id("http.destination"))
    else
        null;
    const target = destination orelse return;
    if (!directFunctionParameter(self, target)) return;
    try reportNetworkDestination(self, target, name, .typed_request);
}

pub const DestinationEvidence = enum { direct_argument, typed_request };

/// Report both reviewed sink shapes at the supplied destination, preserving why
/// each path knows that the parameter can choose where the request is sent.
pub fn reportNetworkDestination(self: *File, target: ts.Node, callee: []const u8, evidence: DestinationEvidence) !void {
    if (ts.ts_node_end_byte(target) > self.source.len) assert.panic("{s}: network destination {f} ends past {d} bytes of source", .{ self.work.facts.path, target.where(), self.source.len });
    const parameter = target.text(self.source);
    if (parameter.len == 0) assert.panic("{s}: network destination {f} has no parameter spelling", .{ self.work.facts.path, target.where() });
    if (callee.len == 0) assert.panic("{s}: a network destination fix for '{s}' needs the matched call name", .{ self.work.facts.path, parameter });
    const detail = switch (evidence) {
        .direct_argument => "flows directly into a server-side network target, so a caller can choose the scheme, host or port.",
        .typed_request => "chooses the network destination. Allow only expected schemes, hosts and ports.",
    };
    if (!try self.report(target, "parameter-network-target", try self.say("Function parameter '{s}' {s}", .{ parameter, detail }))) return;
    self.s.diagnostics.last().?.fix = try self.say("Before passing '{s}' as the destination to '{s}', check it against an allowlist of intended schemes, hosts and ports. Apply the same check to redirects if the client follows them.", .{ parameter, callee });
}

/// Resolves the options of a known HTTP call before looking at its supplied header fields.
fn checkHttpHeaderOptions(self: *File, ctx: Context, name: []const u8) !void {
    const item_id = self.checker.compiled.id("http.header_item") orelse return;
    const rules = self.checker.enabled;
    if (!rules.enabled("parameter-header-value") and !rules.enabled("parameter-redirect-target")) return;
    if (ctx.family != .call) assert.panic("{s}: checking headers on {f}, which is not a call", .{ self.work.facts.path, ctx.node.where() });
    if (name.len == 0) assert.panic("{s}: a header-options call at {f} has no method name", .{ self.work.facts.path, ctx.node.where() });
    const response = typedReceiverCall(self, ctx, name, self.tables.http_response_option_calls);
    const options = if (response)
        ctx.arguments[1]
    else if (typedReceiverCall(self, ctx, name, self.tables.http_uri_second_calls))
        ctx.arguments[2]
    else if (typedReceiverCall(self, ctx, name, self.tables.http_options_calls))
        ctx.arguments[0]
    else
        null;
    const argument = options orelse return;
    const redirect = response and self.index.marks(argument, self.checker.compiled.id("http.redirect_options"));
    for (self.index.capturesWithin(argument)) |item| {
        if (item.id == item_id) try checkSuppliedHeader(self, item.node, redirect);
    }
}

/// A Location header only redirects a client when the response actually has redirect status.
fn checkSuppliedHeader(self: *File, item: ts.Node, redirect: bool) !void {
    if (ts.ts_node_end_byte(item) > self.source.len) assert.panic("{s}: header {f} ends outside the {d}-byte source", .{ self.work.facts.path, item.where(), self.source.len });
    const value = self.index.within(item, self.checker.compiled.id("http.header_value")) orelse return;
    if (ts.ts_node_end_byte(value) > ts.ts_node_end_byte(item)) assert.panic("{s}: header value {f} ends outside header {f}", .{ self.work.facts.path, value.where(), item.where() });
    if (!directFunctionParameter(self, value)) return;
    const parameter = value.text(self.source);
    if (self.checker.enabled.enabled("parameter-header-value")) {
        _ = try self.report(value, "parameter-header-value", try self.say("Function parameter '{s}' goes directly into an HTTP header. Reject embedded line breaks first.", .{parameter}));
    }
    if (!redirect or !self.checker.enabled.enabled("parameter-redirect-target")) return;
    const header = self.index.within(item, self.checker.compiled.id("http.header_name")) orelse return;
    if (!std.ascii.eqlIgnoreCase(std.mem.trim(u8, header.text(self.source), "\""), "location")) return;
    _ = try self.report(value, "parameter-redirect-target", try self.say("Function parameter '{s}' chooses the redirect destination. Restrict redirects to trusted URLs.", .{parameter}));
}

fn checkTypedAllocation(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: the typed allocation check needs a call", .{self.work.facts.path});
    if (name.len == 0) assert.panic("{s}: the typed allocation check needs a named callee", .{self.work.facts.path});
    if (!typedReceiverCall(self, ctx, name, self.tables.typed_allocation_size_second_calls)) return;
    const size = ctx.arguments[1] orelse return;
    if (!directFunctionParameter(self, size)) return;
    _ = try self.report(size, "parameter-allocation-size", try self.say("Function parameter '{s}' controls an allocation size without a visible bound.", .{size.text(self.source)}));
}

/// Matches a method on a receiver with a declared parameter or field type.
pub fn typedReceiverCall(self: *File, ctx: Context, name: []const u8, calls: []const []const u8) bool {
    if (calls.len == 0) return false;
    if (ctx.family != .call) assert.panic("{s}: typed receiver lookup needs a call", .{self.work.facts.path});
    if (name.len == 0) assert.panic("{s}: typed receiver lookup needs a method name", .{self.work.facts.path});
    const receiver = ctx.receiver orelse return false;
    var resolved: ?[]const u8 = null;
    for (calls) |call| {
        const dot = std.mem.lastIndexOfScalar(u8, call, '.') orelse continue;
        if (!std.mem.eql(u8, call[dot + 1 ..], name)) continue;
        if (resolved == null) {
            const declared = receiverType(self, receiver) orelse return false;
            resolved = typeName(declared.text(self.source));
        }
        if (sameText(call[0..dot], resolved.?)) return true;
    }
    return false;
}

/// Looks through one declared field, as in self.client, not through a field name alone.
fn receiverType(self: *File, receiver: ts.Node) ?ts.Node {
    if (ts.ts_node_end_byte(receiver) > self.source.len) assert.panic("{s}: receiver {f} ends outside the file", .{ self.work.facts.path, receiver.where() });
    if (readInputBinding(self, receiver)) |parameter| return parameter.type;
    const aggregate_id = self.checker.compiled.id("layout.named_aggregate") orelse return null;
    if (!self.index.marks(receiver, self.v.chain_link)) return null;
    if (ts.ts_node_named_child_count(receiver) != 2) return null;
    const base = ts.ts_node_named_child(receiver, 0);
    const field = ts.ts_node_named_child(receiver, 1);
    if (ts.ts_node_end_byte(base) > ts.ts_node_start_byte(field)) assert.panic("{s}: receiver owner {f} overlaps its field {f}; capture the field access", .{ self.work.facts.path, base.where(), field.where() });
    const owner = readInputBinding(self, base) orelse return null;
    const declared = owner.type orelse return null;
    const aggregate = visibleAggregate(self, declared, aggregate_id) orelse return null;
    return declaredFieldType(self, aggregate, field.text(self.source));
}

/// Looks for a type in the lexical namespaces that can see its annotation.
fn visibleAggregate(self: *File, annotation: ts.Node, type_id: captures.Id) ?ts.Node {
    const aggregate_id = self.checker.compiled.id("layout.aggregate") orelse return null;
    const name = typeName(annotation.text(self.source));
    if (name.len == 0) assert.panic("{s}: type annotation {f} has no base type", .{ self.work.facts.path, annotation.where() });
    const parents = self.ancestorsOf(annotation) catch return null;
    if (parents.len == 0) assert.panic("{s}: type annotation {f} has no enclosing scope", .{ self.work.facts.path, annotation.where() });
    var best: ?ts.Node = null;
    var depth: usize = 0;
    for (self.index.triples) |candidate| {
        if (candidate.id != type_id or !sameText(candidate.node.text(self.source), name)) continue;
        const declaration = candidate.node.parent() orelse continue;
        const scope = declaration.parent() orelse continue;
        for (parents[depth..], depth..) |owner, i| {
            if (!scope.eql(owner)) continue;
            const aggregate = self.index.within(declaration, aggregate_id) orelse continue;
            best = aggregate;
            depth = i + 1;
            break;
        }
    }
    return best;
}

fn declaredFieldType(self: *File, aggregate: ts.Node, name: []const u8) ?ts.Node {
    const query = self.checker.compiled;
    const member_id = query.id("layout.member") orelse return null;
    const type_id = query.id("layout.field") orelse return null;
    if (name.len == 0) assert.panic("{s}: field lookup in {f} was given an empty name", .{ self.work.facts.path, aggregate.where() });
    if (ts.ts_node_end_byte(aggregate) > self.source.len) assert.panic("{s}: receiver container {f} ends outside the file", .{ self.work.facts.path, aggregate.where() });
    for (self.index.capturesWithin(aggregate)) |candidate| {
        if (candidate.id != member_id or ts.ts_node_named_child_count(candidate.node) < 2) continue;
        const field_name = ts.ts_node_named_child(candidate.node, 0);
        if (!sameText(field_name.text(self.source), name)) continue;
        const owner = candidate.node.parent() orelse continue;
        if (!owner.eql(aggregate)) continue;
        const declared = self.index.within(candidate.node, type_id) orelse continue;
        if (!field_name.eql(declared)) return declared;
    }
    return null;
}

fn typeName(declared: []const u8) []const u8 {
    if (declared.len == 0) assert.panic("cannot normalize an empty type annotation '{s}'", .{declared});
    const bare = std.mem.trimStart(u8, declared, "* \t");
    const name = if (std.mem.startsWith(u8, bare, "const ")) bare["const ".len..] else bare;
    if (name.len == 0) assert.panic("type annotation '{s}' contains qualifiers but no type name", .{declared});
    return name;
}

fn checkParameterFormatString(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: checking a format string in {f}, which is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking a format string for an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    const position: usize = if (self.calleeIn(ctx, name, self.tables.format_first_calls) != null)
        0
    else if (self.calleeIn(ctx, name, self.tables.format_second_calls) != null)
        1
    else
        return;
    const format = ctx.arguments[position] orelse return;
    if (!directFunctionParameter(self, format)) return;
    const format_name = format.text(self.source);
    if (try self.report(format, "parameter-format-string", try self.say("Function parameter '{s}' is used as the format string, so its format directives control how later values are interpreted.", .{format_name}))) {
        self.s.diagnostics.last().?.fix = try self.say("Pass '{s}' to '{s}' as a value rather than as its format. Supply a fixed format whose placeholders match the values.", .{ format_name, name });
    }
}

fn checkParameterFilePath(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: checking a file path in {f}, which is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking a file path for an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    if (self.inTest() or self.inTestFile()) return;
    const target = if (self.calleeIn(ctx, name, self.tables.filesystem_calls) != null)
        ctx.arguments[0]
    else if (ctx.receiver != null and contains(self.tables.filesystem_methods, name))
        ctx.receiver
    else
        null;
    const path = target orelse return;
    if (!directFunctionParameter(self, path)) return;
    const path_name = path.text(self.source);
    if (try self.report(path, "parameter-file-path", try self.say("Function parameter '{s}' flows directly into file access, so absolute paths, parent traversal or symlinks can escape the intended directory.", .{path_name}))) {
        self.s.diagnostics.last().?.fix = try self.say("Resolve '{s}' under a trusted directory before calling '{s}'. Reject absolute paths and paths or symlinks that escape that directory.", .{ path_name, name });
    }
}

const ParameterSink = struct {
    first_calls: []const []const u8 = &.{},
    second_calls: []const []const u8 = &.{},
    third_calls: []const []const u8 = &.{},
    first_methods: []const []const u8 = &.{},
    second_methods: []const []const u8 = &.{},
    third_methods: []const []const u8 = &.{},
};

const DirectParameterRule = struct {
    sink: ParameterSink,
    rule: []const u8,
    problem: []const u8,
};

fn checkDirectSinkParameter(self: *File, ctx: Context, name: []const u8, spec: DirectParameterRule) !void {
    if (spec.rule.len == 0) assert.panic("{s}: checking a direct sink parameter without a rule name", .{self.work.facts.path});
    if (spec.problem.len == 0) assert.panic("{s}: checking direct sink rule '{s}' without explaining the problem", .{ self.work.facts.path, spec.rule });
    const argument = directSinkParameter(self, ctx, name, spec.sink) orelse return;
    _ = try self.report(argument, spec.rule, try self.say("Function parameter '{s}' {s}.", .{ argument.text(self.source), spec.problem }));
}

fn directSinkParameter(self: *File, ctx: Context, name: []const u8, sink: ParameterSink) ?ts.Node {
    if (ctx.family != .call) assert.panic("{s}: checking a direct sink parameter in {f}, which is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking a direct sink parameter for an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    const has_receiver = ctx.receiver != null;
    const position: usize = if (self.calleeIn(ctx, name, sink.first_calls) != null)
        0
    else if (self.calleeIn(ctx, name, sink.second_calls) != null)
        1
    else if (self.calleeIn(ctx, name, sink.third_calls) != null)
        2
    else if (has_receiver and contains(sink.first_methods, name))
        0
    else if (has_receiver and contains(sink.second_methods, name))
        1
    else if (has_receiver and contains(sink.third_methods, name))
        2
    else
        return null;
    const argument = ctx.arguments[position] orelse return null;
    return if (directFunctionParameter(self, argument)) argument else null;
}

pub fn directFunctionParameter(self: *File, node: ts.Node) bool {
    if (ts.ts_node_is_null(node)) assert.panic("{s}: looking for a parameter at a null node", .{self.work.facts.path});
    if (ts.ts_node_end_byte(node) > self.source.len) assert.panic("{s}: the parameter use is past the end of its source", .{self.work.facts.path});
    return readInputBinding(self, node) != null;
}

/// Look up a source expression in the already recorded signature; this does not change the walk.
fn readInputBinding(self: *File, node: ts.Node) ?check.Parameter {
    if (!self.index.marks(node, self.v.expression_path)) return null;
    const function = self.innermost(.function) orelse return null;
    const signature = self.s.signature.items();
    if (function.parameter_start + function.parameter_count > signature.len) assert.panic("{s}: function {f} owns parameters {d}..{d}, past the {d} recorded", .{ self.work.facts.path, function.node.where(), function.parameter_start, function.parameter_start + function.parameter_count, signature.len });
    const candidate = node.text(self.source);
    if (candidate.len == 0) assert.panic("{s}: direct parameter candidate {f} has no text; capture an expression path", .{ self.work.facts.path, node.where() });
    for (signature[function.parameter_start..][0..function.parameter_count]) |parameter| {
        if (std.mem.eql(u8, parameter.name.text(self.source), candidate)) return parameter;
    }
    return null;
}
