//! Resolve a direct import look-up, not an arbitrary value or inferred return type.
//! Adapters describe imports and scope with captures; incomplete evidence is unknown.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const captures = @import("captures.zig");
const eql = std.mem.eql;

pub const Identity = struct {
    package: []const u8,
    symbol: []const u8,

    pub fn matches(self: Identity, configured: []const u8) bool {
        if (self.package.len == 0) assert.panic("matching symbol {s} without a package", .{self.symbol});
        if (self.symbol.len == 0) assert.panic("matching package {s} without a resolved symbol", .{self.package});
        if (configured.len == 0) return false;
        if (eql(u8, self.package, configured)) return true;
        if (configured.len <= self.package.len or !std.mem.startsWith(u8, configured, self.package)) return false;
        return configured[self.package.len] == '.' and eql(u8, configured[self.package.len + 1 ..], self.symbol);
    }
};

const Ids = struct {
    binding: captures.Id,
    package: captures.Id,
    symbol: ?captures.Id,
    from: ?captures.Id,
    scope: ?captures.Id,
    barrier: ?captures.Id,
    opaque_scope: ?captures.Id,
    rebound: ?captures.Id,

    fn find(compiled: captures.Compiled) ?Ids {
        if (compiled.names.len == 0) assert.panic("looking for API captures in a query with {d} captures", .{compiled.names.len});
        const binding = compiled.id("api.binding") orelse return null;
        const package = compiled.id("api.package") orelse return null;
        if (binding == package) assert.panic("API bindings and packages share capture {d}; mark them separately", .{binding});
        return .{
            .binding = binding,
            .package = package,
            .symbol = compiled.id("api.symbol"),
            .from = compiled.id("api.from"),
            .scope = compiled.id("api.scope"),
            .barrier = compiled.id("api.barrier"),
            .opaque_scope = compiled.id("api.opaque"),
            .rebound = compiled.id("api.rebound"),
        };
    }
};

pub fn resolveCallApi(file: *check.File, call: check.Context) !?Identity {
    if (call.family != .call) assert.panic("resolving an API on a {t}, not a call", .{call.family});
    const checker = file.checker;
    const ids = Ids.find(checker.compiled) orelse return null;
    const callee = call.name orelse return null;
    const key = call.receiver orelse callee;
    const name = key.text(file.source);
    if (name.len == 0) assert.panic("expected a name or receiver, but {f} has no text", .{key.where()});
    if (file.index.marks(ts.ts_tree_root_node(key.tree.?), ids.opaque_scope)) return null;
    for (try file.ancestorsOf(key)) |ancestor| if (file.index.marks(ancestor, ids.barrier)) return null;
    return scan(file, ids, checker.compiled.names, call);
}

fn scan(file: *check.File, ids: Ids, tags: []const captures.Name, call: check.Context) !?Identity {
    const key = call.receiver orelse call.name.?;
    const name = key.text(file.source);
    const at = ts.ts_node_start_byte(key);
    if (tags.len == 0) assert.panic("scanning for {s} in a query with {d} capture names", .{ name, tags.len });
    if (at >= file.source.len) assert.panic("call receiver {f} starts outside its {d}-byte source", .{ key.where(), file.source.len });
    var found: ?Identity = null;
    for (file.index.triples) |capture| {
        const text = capture.node.text(file.source);
        if (!eql(u8, text, name)) continue;
        if (capture.id == ids.rebound) return null;
        const tag = tags[capture.id];
        if (!eql(u8, tag.family, "local.definition") or eql(u8, tag.part, "field")) continue;
        const binding = capture.node;
        if (!try affects(file, ids, .{ .node = binding, .kind = tag.part }, at)) continue;
        if (!file.index.marks(binding, ids.binding) or capture.key.start >= at or found != null) return null;
        found = origin(file, ids, call, binding) orelse return null;
    }
    return found;
}

const Declaration = struct { node: ts.Node, kind: []const u8 };

fn affects(file: *check.File, ids: Ids, definition: Declaration, at: u32) !bool {
    const binding = definition.node;
    const part = definition.kind;
    if (part.len == 0) assert.panic("a binding capture at {f} needs a definition kind", .{binding.where()});
    if (binding.tree == null) assert.panic("checking whether a binding with no live tree affects byte {d}", .{at});
    const declaration = eql(u8, part, "function") or eql(u8, part, "type") or eql(u8, part, "method");
    const start = if (declaration) file.parentOf(binding) orelse return false else binding;
    const chain = try file.ancestorsOf(start);
    var i = chain.len;
    while (i > 0) {
        i -= 1;
        const scope = chain[i];
        if (!file.index.marks(scope, ids.scope) and !file.index.marks(scope, ids.barrier)) continue;
        return ts.ts_node_start_byte(scope) <= at and ts.ts_node_end_byte(scope) > at;
    }
    return false;
}

fn origin(file: *check.File, ids: Ids, call: check.Context, binding: ts.Node) ?Identity {
    const parent = file.parentOf(binding) orelse return null;
    const statement = file.parentOf(parent) orelse return null;
    const from = file.index.marks(statement, ids.from);
    const holder = if (from) statement else parent;
    const package = file.index.within(holder, ids.package) orelse return null;
    const symbol = if (from and call.receiver == null)
        file.index.within(parent, ids.symbol) orelse return null
    else if (!from and call.receiver != null)
        call.name orelse return null
    else
        return null;
    const package_text = package.text(file.source);
    const symbol_text = symbol.text(file.source);
    if (package_text.len == 0) assert.panic("a resolved API package {f} has no text", .{package.where()});
    if (symbol_text.len == 0) assert.panic("a resolved API symbol {f} has no text", .{symbol.where()});
    return .{ .package = package_text, .symbol = symbol_text };
}

pub fn checkPolicy(file: *check.File, ctx: check.Context) !void {
    const policy = file.work.canonical_http orelse return;
    if (policy.use.len == 0) assert.panic("routing a call with no replacement for {d} forbidden APIs", .{policy.forbidden.len});
    if (policy.forbidden.len == 0) assert.panic("routing to {s} with no forbidden alternatives", .{policy.use});
    if (!file.checker.enabled.enabled("boundary-bypass")) return;
    const api = (try resolveCallApi(file, ctx)) orelse return;
    for (policy.forbidden) |symbol| {
        if (!api.matches(symbol)) continue;
        _ = try file.report(ctx.callee orelse ctx.node, "boundary-bypass", try file.say(
            "Use '{s}' instead of '{s}.{s}' in this source scope.",
            .{ policy.use, api.package, api.symbol },
        ));
        return;
    }
}
