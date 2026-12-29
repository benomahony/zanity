//! Services a test replaces. In a language whose tests choose the implementation of each service
//! the code under test uses, as Blood's `provide { std.sys.MemFs }` does, a call to a service
//! reaches whatever the test provides for it, so it touches the machine only when nothing around
//! the call provides a fake.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const words = @import("words.zig");
/// The most constructs a call can sit inside before the tree must be wrong.
const max_climb = 512;
/// The most layers one construct can provide.
const max_layers = 256;
const File = check.File;
const Context = check.Context;

/// What a layer does for one service.
const Provision = enum { nothing, real, fake };

/// Whether a construct around the call `ctx`, matched as `callee`, provides a fake for the service
/// it calls. The innermost one that provides the service decides.
fn fakesService(self: *File, ctx: Context, callee: []const u8) bool {
    if (ctx.family != .call) assert.panic("{s}: looking for a fake behind {f}, which is a {t}, not a call; call fakesService() only with a call context", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (callee.len == 0) assert.panic("{s}: looking for a fake behind the call {f} without its matched table entry; pass what calleeIn() returned", .{ self.work.facts.path, ctx.node.where() });
    const service = serviceOf(self, callee) orelse return false;
    const layer = self.checker.compiled.id("test.layer") orelse return false;
    var inside = ctx.node;
    for (0..max_climb) |_| {
        const around = inside.parent() orelse return false;
        switch (provisionBy(self, around, inside, .{ .service = service, .capture = layer })) {
            .nothing => inside = around,
            .real => return false,
            .fake => return true,
        }
    }
    return false;
}

/// A call to look up: its name, and the table of calls that reach the machine.
pub const Lookup = struct { name: []const u8, table: []const []const u8 };

/// The entry of `lookup.table` the call `ctx` matches, unless the test provides a fake for the
/// service it calls.
pub fn realCall(self: *File, ctx: Context, lookup: Lookup) ?[]const u8 {
    if (lookup.name.len == 0) assert.panic("{s}: looking up the call {f} by an empty name; capture the callee as @call.name in the language's zanity.scm", .{ self.work.facts.path, ctx.node.where() });
    const matched = self.calleeIn(ctx, lookup.name, lookup.table) orelse return null;
    if (matched.len == 0) assert.panic("{s}: the call {f} matched an empty table entry; remove it from languages/tables.zon", .{ self.work.facts.path, ctx.node.where() });
    return if (fakesService(self, ctx, matched)) null else matched;
}

const Wanted = struct { service: []const u8, capture: @import("captures.zig").Id };

/// What `around` provides for the wanted service, from the layers it lists before `inside`.
fn provisionBy(self: *File, around: ts.Node, inside: ts.Node, wanted: Wanted) Provision {
    if (wanted.service.len == 0) assert.panic("{s}: looking for an unnamed service around {f}; serviceOf() returns null instead of an empty name", .{ self.work.facts.path, inside.where() });
    if (ts.ts_node_start_byte(around) > ts.ts_node_start_byte(inside)) assert.panic("{s}: {f} starts after {f}, which it holds; pass a node's own parent", .{ self.work.facts.path, around.where(), inside.where() });
    const count = @min(ts.ts_node_named_child_count(around), max_layers);
    for (0..count) |i| {
        const child = ts.ts_node_named_child(around, @intCast(i));
        if (ts.ts_node_start_byte(child) >= ts.ts_node_start_byte(inside)) return .nothing;
        if (!self.index.marks(child, wanted.capture)) continue;
        const provision = provides(self.tables.real_layer_words, child.text(self.source), wanted.service);
        if (provision != .nothing) return provision;
    }
    return .nothing;
}

/// What the layer written as `layer` does for `service`: `std.sys.MemFs` fakes `Fs`, and
/// `std.sys.Net.Live` is the real `Net`. A layer named only for being real, such as `Host`,
/// provides every service.
fn provides(real_words: []const []const u8, layer: []const u8, service: []const u8) Provision {
    if (service.len == 0) assert.panic("asked what '{s}' provides for an unnamed service", .{layer});
    const provided = if (std.mem.indexOfScalar(u8, layer, '=')) |equals| layer[equals + 1 ..] else layer;
    const called = std.mem.indexOfAny(u8, provided, "(<") orelse provided.len;
    const name = typeName(std.mem.trim(u8, provided[0..called], " \t\r\n"));
    var real = false;
    var named = false;
    var others = false;
    var split: words.Words = .{ .text = name };
    while (split.next()) |word| {
        const real_word = for (real_words) |known| {
            if (std.ascii.eqlIgnoreCase(known, word)) break true;
        } else false;
        if (std.ascii.eqlIgnoreCase(word, service)) {
            named = true;
        } else if (real_word) {
            real = true;
        } else others = true;
    }
    if (split.at != name.len) assert.panic("splitting the layer '{s}' into words stopped at byte {d}", .{ name, split.at });
    if (real and !named and !others) return .real;
    if (!named) return .nothing;
    return if (real) .real else .fake;
}

/// The part of a dotted name from its first capitalised piece on: `Clock.Fixed` in
/// `std.sys.Clock.Fixed`, whose lowercase pieces are only the namespace.
fn typeName(name: []const u8) []const u8 {
    if (std.mem.indexOfAny(u8, name, "(<=") != null) assert.panic("'{s}' is more than a layer's name; provides() cuts it before its arguments", .{name});
    var from: usize = 0;
    for (0..name.len + 1) |_| {
        if (from >= name.len) return "";
        if (std.ascii.isUpper(name[from])) {
            if (from > 0 and name[from - 1] != '.') assert.panic("the type in '{s}' starts at byte {d}, inside a piece; each step must pass a dot", .{ name, from });
            return name[from..];
        }
        const dot = std.mem.indexOfScalarPos(u8, name, from, '.') orelse return "";
        from = dot + 1;
    }
    assert.panic("looking for the type in '{s}' didn't end; each step must pass a separator", .{name});
}

/// The service `callee` calls: the capitalised piece before the method, as `Fs` in
/// `std.sys.Fs.write`, or the one the tables give a function that wraps a service.
fn serviceOf(self: *File, callee: []const u8) ?[]const u8 {
    if (callee.len == 0) assert.panic("{s}: asked which service an empty callee calls", .{self.work.facts.path});
    for (self.tables.service_wrappers) |wrapper| if (check.contains(wrapper.calls, callee)) return wrapper.service;
    const method = std.mem.lastIndexOfScalar(u8, callee, '.') orelse return null;
    const start = if (std.mem.lastIndexOfScalar(u8, callee[0..method], '.')) |dot| dot + 1 else 0;
    if (start > method) assert.panic("the service in '{s}' starts at {d}, after it ends at {d}", .{ callee, start, method });
    const service = callee[start..method];
    return if (service.len > 0 and std.ascii.isUpper(service[0])) service else null;
}

test "a layer is real or fake for the service it names" {
    const real = [_][]const u8{ "live", "system", "host" };
    const cases = [_]struct { []const u8, []const u8, Provision }{
        .{ "std.sys.MemFs", "Fs", .fake },
        .{ "std.sys.SystemFs", "Fs", .real },
        .{ "std.sys.Clock.Fixed(3)", "Clock", .fake },
        .{ "std.sys.Net.Live", "Net", .real },
        .{ "std.sys.Host", "Clock", .real },
        .{ "std.sys.MemFs", "Clock", .nothing },
        .{ "std.sys.SystemFs", "Clock", .nothing },
        .{ "arena", "Fs", .nothing },
        .{ "Fs = std.sys.MemFs", "Fs", .fake },
        .{ "Tasks = PoolTasks", "Fs", .nothing },
    };
    for (cases) |case| try std.testing.expectEqual(case[2], provides(&real, case[0], case[1]));
}
