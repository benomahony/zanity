//! Resolve the checked source facts against the project-selected generated API contract.
const std = @import("std");
const assert = @import("assert.zig");
const config = @import("config.zig");
const memory = @import("memory.zig");
const facts_module = @import("facts.zig");
const Fact = @import("api_fact.zig").Fact;
const rule = @import("api_contract.zig").rule;
const eql = std.mem.eql;

/// An explicit app selection both gates the check and tells it which contract is authoritative.
pub fn report(facts: *facts_module.Facts, findings: *memory.Bounded(facts_module.Finding), anchor: config.Anchor) error{LimitExceeded}!void {
    const app = anchor.config.api_application orelse return;
    if (app.path.len == 0 or app.symbol.len == 0) assert.panic("the selected application has no source path or symbol; config validates both", .{});
    const all = facts.api.items();
    var selected = false;
    for (all) |fact| {
        if (fact.kind == .unknown and (fact.symbol.len == 0 or belongsTo(anchor, app, fact))) return;
        if (fact.kind != .app or !eql(u8, fact.symbol, app.symbol)) continue;
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        if (!eql(u8, anchor.relative(fact.path, &buffer), app.path)) continue;
        if (selected) return; // The configured binding is not unique.
        selected = true;
    }
    if (!selected) return;
    if (all.len == 0) assert.panic("resolved application {s} from no API facts", .{app.path});
    for (all) |operation| {
        if (!operation.undocumented or !belongsTo(anchor, app, operation)) continue;
        if (!uniqueOperation(anchor, app, all, operation)) continue;
        try reportStatus(facts, findings, operation);
    }
}

fn belongsTo(anchor: config.Anchor, app: config.Application, operation: Fact) bool {
    if (operation.kind == .app or !eql(u8, operation.symbol, app.symbol)) return false;
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const source = anchor.relative(operation.path, &buffer);
    if (source.len == 0) return false;
    if (source[source.len - 1] == '/') assert.panic("API operation path {s} names a directory", .{source});
    if (operation.module.len == 0) return eql(u8, source, app.path);
    if (!eql(u8, std.fs.path.dirname(source) orelse "", std.fs.path.dirname(app.path) orelse "")) return false;
    const base = std.fs.path.basename(app.path);
    if (base.len < 4) assert.panic("configured application file '{s}' has no module name", .{app.path});
    return eql(u8, std.fs.path.stem(base), operation.module);
}

fn uniqueOperation(anchor: config.Anchor, app: config.Application, all: []const Fact, operation: Fact) bool {
    if (operation.route.len == 0 or operation.method.len == 0) assert.panic("an operation at {s}:{d} has no method or path", .{ operation.path, operation.line + 1 });
    var count: usize = 0;
    for (all) |other| {
        if (!eql(u8, other.method, operation.method) or !eql(u8, other.route, operation.route)) continue;
        if (!belongsTo(anchor, app, other)) continue;
        count += 1;
        if (count > 1) return false;
    }
    if (count == 0) assert.panic("the operation {s} {s} was not in the selected application's evidence", .{ operation.method, operation.route });
    return true;
}

fn reportStatus(facts: *facts_module.Facts, findings: *memory.Bounded(facts_module.Finding), operation: Fact) error{LimitExceeded}!void {
    if (!operation.undocumented) assert.panic("reporting an API response without proof that its status is missing from the contract", .{});
    if (operation.status < 100 or operation.status > 599 or operation.declared < 100 or operation.declared > 599) assert.panic("actual status {d} and declared status {d} must both be valid HTTP statuses", .{ operation.status, operation.declared });
    try findings.add(.{
        .path = operation.path,
        .line = operation.line,
        .column = operation.column,
        .rule = rule,
        .message = try facts.text.format("The {s} {s} handler returns status {d}, which its generated API contract does not declare (primary response: {d}).", .{ operation.method, operation.route, operation.status, operation.declared }),
        .fix = try facts.text.format("Declare {d} in the operation's responses, or return its documented status if {d} was not intended.", .{ operation.status, operation.status }),
    });
}
