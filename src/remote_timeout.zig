//! In a known remote API, distinguish an absent deadline, a disabled deadline, and an
//! inherited default. The adapter supplies the call, binding and argument captures.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check_types = @import("check.zig");
const File = check_types.File;
const Context = check_types.Context;

const rule = "cwe-1088";
const Default = enum { bounded, unbounded };
const Option = enum { absent, disabled, provided, unknown };

pub fn checkRemoteTimeout(self: *File, ctx: Context) !void {
    if (ctx.family != .call) assert.panic("checking a remote timeout on {f}, which is not a call; dispatch from closeCall()", .{ctx.node.where()});
    if (self.v.timeout_arguments == null or !self.checker.enabled.enabled(rule)) return;
    const receiver = ctx.receiver orelse return;
    const args = self.index.within(ctx.node, self.v.timeout_arguments) orelse return;
    const parent = self.parentOf(args) orelse return;
    if (!parent.eql(ctx.node)) return;
    if (ts.ts_node_end_byte(receiver) > ts.ts_node_start_byte(args)) assert.panic("receiver {f} ends inside arguments {f}; capture the receiver before the argument list", .{ receiver.where(), args.where() });
    const api = try importedDefault(self, receiver) orelse return;
    const only_bounded_api = self.index.marks(ctx.node, self.v.timeout_bounded_api);
    switch (timeoutOption(self, args)) {
        .disabled => if (!only_bounded_api or api == .bounded) {
            _ = try self.report(ctx.node, rule, try self.say("This remote call explicitly disables its timeout.", .{}));
        },
        .absent => if (!only_bounded_api and api == .unbounded) {
            _ = try self.report(ctx.node, rule, try self.say("This remote call has no finite default timeout and none is supplied.", .{}));
        },
        .provided, .unknown => {},
    }
}

fn timeoutOption(self: *File, list: ts.Node) Option {
    if (list.id == null) assert.panic("looking for a timeout in a null argument list; use the captured list", .{});
    const arguments = self.index.capturesWithin(list);
    if (arguments.len == 0) assert.panic("argument list {f} has no captures; pass a list named by the adapter", .{list.where()});
    var option: Option = .absent;
    for (arguments) |t| {
        const is_option = self.v.timeout_option == t.id;
        if (!is_option and self.v.timeout_expanded != t.id) continue;
        const owner = self.parentOf(t.node) orelse continue;
        if (!owner.eql(list)) continue;
        if (!is_option or option != .absent) return .unknown;
        option = if (self.index.marks(t.node, self.v.timeout_disabled)) .disabled else .provided;
    }
    return option;
}

/// A direct module import or alias is proof only if no different binding in a scope enclosing
/// this use can change it. A binding in a sibling function cannot affect the result.
fn importedDefault(self: *File, receiver: ts.Node) !?Default {
    const name = receiver.text(self.source);
    if (name.len == 0) assert.panic("receiver {f} has no name; capture a non-empty receiver", .{receiver.where()});
    const at = ts.ts_node_start_byte(receiver);
    if (at >= self.source.len) assert.panic("receiver {f} starts past its file; use a captured receiver from this call", .{receiver.where()});
    for (try self.ancestorsOf(receiver)) |parent| {
        if (self.index.marks(parent, self.v.timeout_barrier)) return null;
    }
    var result: ?Default = null;
    for (self.index.triples) |t| {
        const capture = self.checker.compiled.names[t.id];
        if (!std.mem.eql(u8, capture.family, "local.definition")) continue;
        if (std.mem.eql(u8, capture.part, "field") or !std.mem.eql(u8, t.node.text(self.source), name)) continue;
        const owner = try bindingScope(self, t.node, capture.part) orelse continue;
        if (ts.ts_node_start_byte(owner) > at or ts.ts_node_end_byte(owner) <= at) continue;
        const current: Default = if (self.index.marks(t.node, self.v.timeout_bounded))
            .bounded
        else if (self.index.marks(t.node, self.v.timeout_unbounded))
            .unbounded
        else
            return null;
        if (t.key.start >= at or (result != null and result.? != current)) return null;
        result = current;
    }
    return result;
}

fn bindingScope(self: *File, binding: ts.Node, part: []const u8) !?ts.Node {
    if (part.len == 0) assert.panic("binding {f} has no capture part; use a local.definition capture", .{binding.where()});
    if (binding.id == null) assert.panic("looking up the scope of a null binding; use a recorded definition", .{});
    const declaration = std.mem.eql(u8, part, "function") or std.mem.eql(u8, part, "type") or std.mem.eql(u8, part, "method");
    const node = if (declaration) self.parentOf(binding) orelse return null else binding;
    const ancestors = try self.ancestorsOf(node);
    var i = ancestors.len;
    while (i > 0) {
        i -= 1;
        const candidate = ancestors[i];
        if (self.index.marks(candidate, self.v.timeout_scope) or self.index.marks(candidate, self.v.timeout_barrier)) return candidate;
    }
    return null;
}
