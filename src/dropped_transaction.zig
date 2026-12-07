//! A database transaction that is discarded cannot be committed or rolled back.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const File = @import("check.zig").File;

const rule = "discarded-go-transaction";

pub fn checkDroppedTransaction(file: *File) !void {
    if (!file.checker.enabled.enabled(rule)) return;
    const query = file.checker.compiled;
    const discarded = query.id("transaction.dropped") orelse return;
    const receiver = query.id("transaction.receiver") orelse return;
    if (discarded == receiver) assert.panic("transaction call and receiver have the same capture {d}", .{discarded});
    const facts = file.index;
    if (facts.triples.len == 0) return;
    if (file.source.len == 0) assert.panic("transaction indexed {d} captures in empty input", .{facts.triples.len});
    for (facts.triples) |found| {
        if (found.id != discarded) continue;
        const object = facts.within(found.node, receiver) orelse continue;
        if (ownsSqlTransaction(file, object)) {
            _ = try file.report(found.node, rule, "The returned database/sql transaction is discarded before it can commit or roll back.");
        }
    }
}

fn ownsSqlTransaction(file: *File, receiver: ts.Node) bool {
    if (receiver.tree == null) assert.panic("checking a transaction receiver without its tree", .{});
    const name = receiver.text(file.source);
    if (name.len == 0) assert.panic("transaction receiver has an empty name", .{});
    const query = file.checker.compiled;
    const scope = transactionFunction(file, receiver) orelse return false;
    const inputs = file.index.capturesWithin(scope);
    const typed = query.id("transaction.db-parameter") orelse return false;
    const parameter = for (inputs) |captured| {
        if (captured.id == typed and std.mem.eql(u8, captured.node.text(file.source), name)) break captured.node;
    } else return false;
    const declaration = parameter.parent() orelse return false;
    const package = file.index.within(declaration, query.id("transaction.db-package")) orelse return false;
    if (!importsDatabaseSql(file, package)) return false;
    for (inputs) |captured| {
        if (captured.node.eql(parameter)) continue;
        if (!std.mem.eql(u8, query.names[captured.id].family, "local.definition")) continue;
        if (std.mem.eql(u8, captured.node.text(file.source), name)) return false;
    }
    return true;
}

fn transactionFunction(file: *File, node: ts.Node) ?ts.Node {
    if (node.tree == null) assert.panic("finding a transaction's scope in a deleted tree", .{});
    const query = file.checker.compiled;
    const scope = query.id("transaction.function") orelse return null;
    const closure = query.id("transaction.closure") orelse return null;
    if (scope == closure) assert.panic("transaction function and closure share capture {d}", .{scope});
    var parent = node.parent();
    while (parent) |outer| : (parent = outer.parent()) {
        if (file.index.marks(outer, closure)) return null;
        if (file.index.marks(outer, scope)) return outer;
    }
    return null;
}

fn importsDatabaseSql(file: *File, qualifier: ts.Node) bool {
    if (qualifier.tree == null) assert.panic("checking a transaction package in a deleted tree", .{});
    const name = qualifier.text(file.source);
    if (name.len == 0) assert.panic("transaction qualifier has an empty package name", .{});
    const query = file.checker.compiled;
    const default = query.id("transaction.sql-import-default") orelse return false;
    const alias = query.id("transaction.sql-import") orelse return false;
    const conventional = std.mem.eql(u8, name, "sql");
    for (file.index.triples) |item| {
        if (item.id == default and conventional) return true;
        if (item.id == alias and std.mem.eql(u8, item.node.text(file.source), name)) return true;
    }
    return false;
}
