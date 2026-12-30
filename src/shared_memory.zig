//! Which expressions read memory that something outside the code reading it can change, such as
//! another process, so reading them again can give a new value.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const scope = @import("scope.zig");
const File = check.File;

/// The most names followed to find what a value views, as `raw` is from `cells` in
/// `cells = np.frombuffer(raw)`; a chain longer than this is taken not to be shared.
const max_followed = 16;
const name_bytes = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.";
const space = " \t\r\n";

/// One assignment: the text of its target and of its value.
const Assigned = struct { node: ts.Node, target: []const u8, value: []const u8 };

/// The names still to look up, each once.
const Followed = struct {
    names: [max_followed][]const u8 = undefined,
    len: usize = 0,

    fn follow(self: *Followed, name: []const u8) void {
        if (name.len == 0) assert.panic("following an unnamed value to shared memory", .{});
        if (self.len > max_followed) assert.panic("following {d} names in room for {d}", .{ self.len, max_followed });
        for (self.names[0..self.len]) |known| if (std.mem.eql(u8, known, name)) return;
        if (self.len == max_followed) return;
        self.names[self.len] = name;
        self.len += 1;
    }
};

/// Whether `word`, as `reader` reads it, holds shared memory, or is another name for it, a part of
/// it such as `.buf`, or a view made over it.
pub fn holdsShared(self: *File, word: []const u8, reader: ts.Node) bool {
    if (word.len == 0) assert.panic("{s}: asked whether an unnamed value is shared memory", .{self.work.facts.path});
    if (ts.ts_node_is_null(reader)) assert.panic("{s}: asked what a null node reads from '{s}'", .{ self.work.facts.path, word });
    if (self.tables.shared_memory.len == 0) return false;
    const values = self.checker.compiled.id("assignment.rhs") orelse return false;
    var followed: Followed = .{};
    followed.follow(word);
    for (0..max_followed) |next| {
        if (next >= followed.len) break;
        for (self.index.triples) |t| {
            if (t.id != values) continue;
            const made = assignedBy(self, t.node) orelse continue;
            if (!std.mem.eql(u8, made.target, followed.names[next]) or !visible(self, made, reader)) continue;
            if (startsWithAny(made.value, self.tables.shared_memory)) return true;
            if (viewsAnother(self, made.value)) followSources(self, made.value, &followed);
        }
    }
    return false;
}

/// Whether a value is the same memory as what it names rather than an element read out of it.
fn viewsAnother(self: *File, value: []const u8) bool {
    if (value.len == 0) assert.panic("{s}: an assignment has an empty value", .{self.work.facts.path});
    if (value.len > self.source.len) assert.panic("{s}: a value of {d} bytes is longer than the {d}-byte file", .{ self.work.facts.path, value.len, self.source.len });
    return std.mem.indexOfAny(u8, value, "([") == null or startsWithAny(value, self.tables.memory_views);
}

/// Adds each assigned name that `value` mentions.
fn followSources(self: *File, value: []const u8, followed: *Followed) void {
    if (value.len == 0) assert.panic("{s}: looking for names in an empty value", .{self.work.facts.path});
    if (followed.len == 0) assert.panic("{s}: following '{s}' before the name it is assigned to", .{ self.work.facts.path, value });
    const values = self.checker.compiled.id("assignment.rhs") orelse return;
    for (self.index.triples) |t| {
        if (t.id != values) continue;
        const source = assignedBy(self, t.node) orelse continue;
        if (scope.containsWord(value, source.target)) followed.follow(source.target);
    }
}

/// Whether `loop` reads a value into a name and then compares that name with a second read of the
/// same expression, as a sequence lock does. The comparison only makes sense if the value can
/// change in between, so neither that read nor any other of stored data gives the same value on
/// every pass. `text` is the expression asked about.
pub fn rereads(self: *File, loop: ts.Node, text: []const u8) bool {
    if (text.len == 0) assert.panic("{s}: asked whether the loop {f} rereads an empty expression", .{ self.work.facts.path, loop.where() });
    const end = ts.ts_node_end_byte(loop);
    if (end > self.source.len) assert.panic("{s}: the loop {f} ends past the {d}-byte file", .{ self.work.facts.path, loop.where(), self.source.len });
    const values = self.checker.compiled.id("assignment.rhs") orelse return false;
    for (self.index.capturesWithin(loop)) |t| {
        if (t.id != values) continue;
        const read = assignedBy(self, t.node) orelse continue;
        if (!comparedAgain(self.source[ts.ts_node_end_byte(t.node)..end], read)) continue;
        if (std.mem.eql(u8, read.value, text) or readsStorage(text)) return true;
    }
    return false;
}

/// Whether `rest`, the loop after an assignment, compares its target with its value read again.
fn comparedAgain(rest: []const u8, read: Assigned) bool {
    if (read.value.len == 0 or read.target.len == 0) assert.panic("comparing '{s}' with '{s}'; an assignment has both", .{ read.target, read.value });
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, rest, from, read.value)) |at| : (from = at + 1) {
        const after = std.mem.trimStart(u8, rest[at + read.value.len ..], space);
        const before = std.mem.trimEnd(u8, rest[0..at], space);
        for (equalities) |operator| {
            if (std.mem.startsWith(u8, after, operator) and startsWithName(std.mem.trimStart(u8, after[operator.len..], space), read.target)) return true;
            if (std.mem.endsWith(u8, before, operator) and endsWithName(std.mem.trimEnd(u8, before[0 .. before.len - operator.len], space), read.target)) return true;
        }
    }
    if (from > rest.len) assert.panic("searched to byte {d} of the {d} after the read", .{ from, rest.len });
    return false;
}

const equalities = [_][]const u8{ "===", "!==", "==", "!=", "~=" };

fn startsWithName(text: []const u8, name: []const u8) bool {
    if (name.len == 0) assert.panic("looking for an empty name at the start of '{s}'", .{text});
    if (!std.mem.startsWith(u8, text, name)) return false;
    if (text.len < name.len) assert.panic("'{s}' starts with the longer '{s}'", .{ text, name });
    return text.len == name.len or std.mem.indexOfScalar(u8, name_bytes, text[name.len]) == null;
}

fn endsWithName(text: []const u8, name: []const u8) bool {
    if (name.len == 0) assert.panic("looking for an empty name at the end of '{s}'", .{text});
    if (!std.mem.endsWith(u8, text, name)) return false;
    if (text.len < name.len) assert.panic("'{s}' ends with the longer '{s}'", .{ text, name });
    return text.len == name.len or std.mem.indexOfScalar(u8, name_bytes, text[text.len - name.len - 1]) == null;
}

/// Whether an expression reads an element or a member, not only local names and calls.
fn readsStorage(text: []const u8) bool {
    if (text.len == 0) assert.panic("asked whether an empty expression reads stored data", .{});
    if (std.mem.indexOfScalar(u8, text, '[') != null) return true;
    var from: usize = 0;
    while (std.mem.indexOfScalarPos(u8, text, from, '.')) |dot| : (from = dot + 1) {
        const end = std.mem.indexOfNonePos(u8, text, dot + 1, name_bytes[0 .. name_bytes.len - 1]) orelse text.len;
        if (end > dot + 1 and std.ascii.isAlphabetic(text[dot + 1]) and (end == text.len or text[end] != '(')) return true;
    }
    if (from > text.len) assert.panic("searched '{s}' to byte {d}, past its end", .{ text, from });
    return false;
}

/// The assignment `value` is the value of, or null when its target isn't captured.
fn assignedBy(self: *File, value: ts.Node) ?Assigned {
    const targets = self.checker.compiled.id("assignment.lhs") orelse return null;
    const node = self.parentOf(value) orelse return null;
    if (ts.ts_node_start_byte(value) < ts.ts_node_start_byte(node)) assert.panic("{s}: the value {f} starts before its assignment {f}", .{ self.work.facts.path, value.where(), node.where() });
    for (self.index.capturesWithin(node)) |t| {
        if (t.key.start >= ts.ts_node_start_byte(value)) break;
        if (t.id != targets) continue;
        const made: Assigned = .{ .node = node, .target = t.node.text(self.source), .value = value.text(self.source) };
        if (made.target.len == 0 or made.value.len == 0) assert.panic("{s}: the assignment {f} has an empty side", .{ self.work.facts.path, node.where() });
        return made;
    }
    return null;
}

/// Whether `reader` can see the assignment: one to a member, such as `self.version`, from
/// anywhere, and one to a plain name only from the function it is in, or from anywhere when it
/// is in none.
fn visible(self: *File, made: Assigned, reader: ts.Node) bool {
    if (made.target.len == 0) assert.panic("{s}: the assignment {f} has no target", .{ self.work.facts.path, made.node.where() });
    if (std.mem.indexOfScalar(u8, made.target, '.') != null) return true;
    const outer = self.checker.compiled.id("function.outer") orelse return true;
    var current = self.parentOf(made.node);
    while (current) |node| : (current = self.parentOf(node)) {
        if (ts.ts_node_start_byte(node) > ts.ts_node_start_byte(made.node)) assert.panic("{s}: {f} starts after {f}, which it holds", .{ self.work.facts.path, node.where(), made.node.where() });
        if (!self.index.marks(node, outer)) continue;
        return ts.ts_node_start_byte(node) <= ts.ts_node_start_byte(reader) and ts.ts_node_end_byte(reader) <= ts.ts_node_end_byte(node);
    }
    return true;
}

fn startsWithAny(text: []const u8, starts: []const []const u8) bool {
    if (text.len == 0) assert.panic("matching an empty value with {d} ways to make one", .{starts.len});
    for (starts) |start| {
        if (start.len == 0) assert.panic("an entry in shared_memory or memory_views is empty; remove it from languages/tables.zon", .{});
        if (std.mem.startsWith(u8, text, start)) return true;
    }
    return false;
}
