//! Prove a Go HTTP route is registered on a directly served, unwrapped local mux.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const Syntax = @import("language.zig").Tables.DirectHttpSyntax;

const eql = std.mem.eql;
const Node = ts.Node;
const max_statements = 32;
const max_references = 256;

pub const MuxReader = struct {
    syntax: Syntax,
    source: []const u8,

    /// A supported proof starts in main with a net/http import and a local NewServeMux binding.
    /// Abandon the proof if the mux is aliased, assigned, passed anywhere else or served differently.
    pub fn servesNakedMux(self: MuxReader, route: Node, receiver: Node) bool {
        if (self.source.len == 0) assert.panic("checking a Go HTTP mux with no source", .{});
        if (route.tree != receiver.tree) assert.panic("mux receiver {f} does not belong to the route {f}", .{ receiver.where(), route.where() });
        if (!self.kind(receiver, .symbol)) return false;
        const statement = route.parent() orelse return false;
        if (!self.kind(statement, .action)) return false;
        const list = statement.parent() orelse return false;
        if (!self.kind(list, .sequence)) return false;
        const block = list.parent() orelse return false;
        const function = block.parent() orelse return false;
        if (!self.kind(block, .scope_body) or !self.kind(function, .callable)) return false;
        const name = ts.ts_node_named_child(function, 0);
        const parameters = ts.ts_node_named_child(function, 1);
        if (!self.kind(name, .symbol) or !eql(u8, name.text(self.source), self.syntax.program_entry)) return false;
        if (!self.kind(parameters, .parameters_node) or ts.ts_node_named_child_count(parameters) != 0) return false;
        const root = function.parent() orelse return false;
        if (!self.importsNetHttp(root)) return false;
        return self.nakedMuxFlow(list, statement, receiver.text(self.source));
    }

    /// A same-file function name can identify the passed handler only if nothing in main binds it first.
    pub fn namesPackageHandler(self: MuxReader, route: Node, handler: Node) bool {
        if (route.tree != handler.tree) assert.panic("Go handler {f} does not belong to the route {f}", .{ handler.where(), route.where() });
        if (self.source.len == 0) assert.panic("resolving a Go handler with no source", .{});
        if (!self.kind(handler, .symbol)) return false;
        const registration = route.parent() orelse return false;
        const list = registration.parent() orelse return false;
        if (!self.kind(list, .sequence)) return false;
        const count = ts.ts_node_named_child_count(list);
        if (count > max_statements) return false;
        for (0..count) |i| {
            const statement = ts.ts_node_named_child(list, @intCast(i));
            if (statement.eql(registration)) return true;
            if (self.mentionsName(statement, handler.text(self.source))) return false;
        }
        return false;
    }

    const MuxUse = enum { creates, registers, serves, unrelated, escapes };

    fn nakedMuxFlow(self: MuxReader, list: Node, registration: Node, mux: []const u8) bool {
        if (mux.len == 0) assert.panic("checking the Go listener's unnamed mux", .{});
        if (list.tree != registration.tree) assert.panic("the registration {f} is not in {f}", .{ registration.where(), list.where() });
        if (eql(u8, mux, self.syntax.package_alias)) return false;
        const count = ts.ts_node_named_child_count(list);
        if (count > max_statements) return false;
        var stage: MuxUse = .unrelated;
        for (0..count) |i| {
            const stmt = ts.ts_node_named_child(list, @intCast(i));
            if (self.kind(stmt, .remark)) continue;
            if (stage == .serves) return false;
            switch (self.muxUse(stmt, mux)) {
                .creates => if (stage == .unrelated) {
                    stage = .creates;
                } else return false,
                .registers => if (stage == .unrelated) return false else if (stmt.eql(registration)) {
                    stage = .registers;
                },
                .serves => if (stage == .registers) {
                    stage = .serves;
                } else return false,
                .escapes => return false,
                .unrelated => {},
            }
        }
        return stage == .serves;
    }

    fn muxUse(self: MuxReader, statement: Node, mux: []const u8) MuxUse {
        if (ts.ts_node_is_null(statement)) assert.panic("missing statement while checking Go mux {s}", .{mux});
        if (mux.len == 0) assert.panic("checking an unnamed Go mux at {f}", .{statement.where()});
        if (self.isMuxBinding(statement, mux)) return .creates;
        if (self.isMuxRegistration(statement, mux)) return .registers;
        if (self.isBareServer(statement, mux)) return .serves;
        return if (self.mentionsName(statement, mux) or self.shadowsNetHttp(statement)) .escapes else .unrelated;
    }

    fn importsNetHttp(self: MuxReader, root: Node) bool {
        if (ts.ts_node_is_null(root)) assert.panic("checking imports in Go source node with invalid tree ID {d}", .{@intFromPtr(root.id)});
        if (self.source.len == 0) assert.panic("checking net/http imports in empty source", .{});
        if (!self.kind(root, .module_root)) return false;
        const count = ts.ts_node_named_child_count(root);
        for (0..count) |i| {
            const declaration = ts.ts_node_named_child(root, @intCast(i));
            if (self.kind(declaration, .package_item) or self.kind(declaration, .remark)) continue;
            if (!self.kind(declaration, .imports)) return false;
            const spec = ts.ts_node_named_child(declaration, 0);
            if (self.matchesNetHttp(spec)) return true;
            if (!self.kind(spec, .import_group)) continue;
            const specs = ts.ts_node_named_child_count(spec);
            for (0..specs) |j| if (self.matchesNetHttp(ts.ts_node_named_child(spec, @intCast(j)))) return true;
        }
        return false;
    }

    fn matchesNetHttp(self: MuxReader, spec: Node) bool {
        if (self.source.len == 0) assert.panic("matching an import without its Go source", .{});
        if (!self.kind(spec, .import_entry) or ts.ts_node_named_child_count(spec) != 1) return false;
        const path = ts.ts_node_named_child(spec, 0);
        if (ts.ts_node_is_null(path)) assert.panic("Go import {f} has one named child but no path", .{spec.where()});
        return self.kind(path, .quoted) and eql(u8, path.text(self.source), self.syntax.package_path);
    }

    fn isMuxBinding(self: MuxReader, statement: Node, mux: []const u8) bool {
        if (ts.ts_node_is_null(statement)) assert.panic("Go mux {s} has no statement to inspect", .{mux});
        if (mux.len == 0) assert.panic("checking a statement {f} for an unnamed Go mux", .{statement.where()});
        if (!self.kind(statement, .introduces) or ts.ts_node_named_child_count(statement) != 2) return false;
        const lhs = ts.ts_node_named_child(statement, 0);
        const rhs = ts.ts_node_named_child(statement, 1);
        if (ts.ts_node_named_child_count(lhs) != 1 or ts.ts_node_named_child_count(rhs) != 1) return false;
        const name = ts.ts_node_named_child(lhs, 0);
        if (!self.kind(name, .symbol) or !eql(u8, name.text(self.source), mux)) return false;
        const arguments = self.netHttpCallArguments(ts.ts_node_named_child(rhs, 0), self.syntax.construct_mux) orelse return false;
        return ts.ts_node_named_child_count(arguments) == 0;
    }

    fn isMuxRegistration(self: MuxReader, statement: Node, mux: []const u8) bool {
        if (ts.ts_node_is_null(statement)) assert.panic("Go mux {s} has no statement to inspect", .{mux});
        if (mux.len == 0) assert.panic("checking a statement {f} for an unnamed Go mux", .{statement.where()});
        if (!self.kind(statement, .action) or ts.ts_node_named_child_count(statement) != 1) return false;
        const call = ts.ts_node_named_child(statement, 0);
        if (!self.kind(call, .invocation) or ts.ts_node_named_child_count(call) != 2) return false;
        const selector = ts.ts_node_named_child(call, 0);
        if (!self.kind(selector, .selection) or ts.ts_node_named_child_count(selector) != 2) return false;
        const receiver = ts.ts_node_named_child(selector, 0);
        const field = ts.ts_node_named_child(selector, 1);
        if (!self.kind(receiver, .symbol) or !eql(u8, receiver.text(self.source), mux)) return false;
        if (!self.kind(field, .member_name)) return false;
        const method = field.text(self.source);
        if (!check.contains(self.syntax.register_methods, method)) return false;
        const arguments = ts.ts_node_named_child(call, 1);
        return self.kind(arguments, .argument_group) and ts.ts_node_named_child_count(arguments) == 2 and !self.mentionsName(arguments, mux);
    }

    fn isBareServer(self: MuxReader, statement: Node, mux: []const u8) bool {
        if (ts.ts_node_is_null(statement)) assert.panic("Go mux {s} has no statement to inspect", .{mux});
        if (mux.len == 0) assert.panic("checking a statement {f} for an unnamed Go mux", .{statement.where()});
        if (!self.kind(statement, .action) or ts.ts_node_named_child_count(statement) != 1) return false;
        const arguments = self.netHttpCallArguments(ts.ts_node_named_child(statement, 0), self.syntax.serve_mux) orelse return false;
        if (ts.ts_node_named_child_count(arguments) != 2) return false;
        const handler = ts.ts_node_named_child(arguments, 1);
        return self.kind(handler, .symbol) and eql(u8, handler.text(self.source), mux);
    }

    fn netHttpCallArguments(self: MuxReader, call: Node, method: []const u8) ?Node {
        if (method.len == 0) assert.panic("looking for a net/http call without a method", .{});
        if (self.source.len == 0) assert.panic("looking for net/http.{s} in empty source", .{method});
        if (!self.kind(call, .invocation) or ts.ts_node_named_child_count(call) != 2) return null;
        const selector = ts.ts_node_named_child(call, 0);
        if (!self.kind(selector, .selection) or ts.ts_node_named_child_count(selector) != 2) return null;
        const package = ts.ts_node_named_child(selector, 0);
        const field = ts.ts_node_named_child(selector, 1);
        if (!self.kind(package, .symbol) or !eql(u8, package.text(self.source), self.syntax.package_alias)) return null;
        if (!self.kind(field, .member_name) or !eql(u8, field.text(self.source), method)) return null;
        const arguments = ts.ts_node_named_child(call, 1);
        return if (self.kind(arguments, .argument_group)) arguments else null;
    }

    /// Reject a local declaration of http. Other statement shapes cannot shadow a top-level name.
    fn shadowsNetHttp(self: MuxReader, statement: Node) bool {
        if (ts.ts_node_is_null(statement)) assert.panic("looking for a net/http shadow in a Go statement with invalid tree ID {d}", .{@intFromPtr(statement.id)});
        if (self.source.len == 0) assert.panic("checking {f} for shadowing without source", .{statement.where()});
        if (self.kind(statement, .introduces)) return self.mentionsName(ts.ts_node_named_child(statement, 0), self.syntax.package_alias);
        if (self.kind(statement, .value_decl) or self.kind(statement, .fixed_decl) or self.kind(statement, .type_decl)) return self.mentionsName(statement, self.syntax.package_alias);
        return false;
    }

    fn mentionsName(self: MuxReader, node: Node, name: []const u8) bool {
        if (name.len == 0) assert.panic("checking for an unnamed Go binding", .{});
        if (self.source.len == 0) assert.panic("checking for Go binding '{s}' without source", .{name});
        if (ts.ts_node_is_null(node)) return false;
        var stack: [max_references]Node = undefined;
        stack[0] = node;
        var used: usize = 1;
        for (0..max_references) |_| {
            if (used == 0) return false;
            used -= 1;
            const current = stack[used];
            if ((self.kind(current, .symbol) or self.kind(current, .type_symbol)) and eql(u8, current.text(self.source), name)) return true;
            const count = ts.ts_node_named_child_count(current);
            if (count > stack.len - used) return true;
            for (0..count) |i| stack[used + i] = ts.ts_node_named_child(current, @intCast(i));
            used += count;
        }
        return used != 0;
    }

    fn kind(self: MuxReader, node: Node, comptime which: std.meta.FieldEnum(Syntax)) bool {
        const expected = @field(self.syntax, @tagName(which));
        if (expected.len == 0) assert.panic("matching a Go syntax node against an empty kind", .{});
        if (ts.ts_node_is_null(node)) return false;
        if (node.tree == null) assert.panic("looked for a Go {s} node after its tree was released", .{expected});
        return eql(u8, std.mem.span(ts.ts_node_type(node)), expected);
    }
};
