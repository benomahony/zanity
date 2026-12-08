//! Decode and validate Tree-sitter predicates before the capture index evaluates them.
const std = @import("std");
const assert = @import("assert.zig");
const strings = @import("strings.zig");
const ts = @import("ts.zig");

const Allocator = std.mem.Allocator;
const max_predicate_args = 64;
pub const Id = u16;

/// How much of a text an `#any-of?` value must match: all of it, its start or its end.
pub const Affix = enum { whole, prefix, suffix };

pub const Predicate = union(enum) {
    eq_capture: struct { a: u32, b: u32, positive: bool, any: bool },
    eq_string: struct { capture: u32, value: []const u8, positive: bool, any: bool },
    /// `#any-of? @x value...`: `@x` is one of these; with `#any-suffix?`, ends with one of them, as
    /// C#'s decimal literal `0.1m` ends with `m`; with `#any-prefix?`, starts with one of them, as
    /// an XCTest method's name starts with `test`.
    any_of: struct { capture: u32, values: []const []const u8, positive: bool, affix: Affix = .whole },
    /// `#any-word? @x word...`: one of the words of `@x`, split as names are at `_` and case
    /// changes, is one of these, ignoring case, so `handle_except` and `onCatch` both match.
    any_word: struct { capture: u32, values: []const []const u8, positive: bool },
    ancestor: struct { capture: u32, kinds: []const []const u8, positive: bool },
    /// `#kind-eq? @x kind...`: `@x` is one of these node kinds. A wildcard child with this costs
    /// the query engine far less than an alternation of kinds, which it tracks one state per kind.
    kind: struct { capture: u32, kinds: []const []const u8, positive: bool },
    /// zanity's own `#empty? @x`: `@x` has no named children, not even a comment.
    empty: struct { capture: u32, positive: bool },

    /// The capture the predicate tests, the first of the two that #eq? compares.
    pub fn subject(self: Predicate) u32 {
        const capture = switch (self) {
            .eq_capture => |q| q.a,
            inline else => |q| q.capture,
        };
        if (self == .eq_capture and capture != self.eq_capture.a) assert.panic("#eq? compares capture {d} with {d} but its subject came out as {d}; subject() must return the first", .{ self.eq_capture.a, self.eq_capture.b, capture });
        if (capture > std.math.maxInt(Id)) assert.panic("the predicate tests capture {d}, more than a capture Id can number; it was read from a query that overflowed captures.Id", .{capture});
        return capture;
    }
};

pub fn initPatternPredicates(arena: Allocator, query: *const ts.Query, pattern: u32) ![]const Predicate {
    if (pattern >= ts.ts_query_pattern_count(query)) assert.panic("asked for the predicates of pattern {d}, but the query has {d}; loop only over the ts_query_pattern_count patterns", .{ pattern, ts.ts_query_pattern_count(query) });
    var count: u32 = 0;
    const steps = ts.ts_query_predicates_for_pattern(query, pattern, &count);
    if (count != 0 and steps[count - 1].type != .done) assert.panic("pattern {d}'s {d} predicate steps do not end with a terminator; tree-sitter's predicate list is malformed, so check that the grammar and vendor/tree-sitter/REVISION are versions that work together", .{ pattern, count });
    var out: std.ArrayList(Predicate) = .empty;
    var i: u32 = 0;
    while (i < count) {
        var len: u32 = 0;
        while (steps[i + len].type != .done) len += 1;
        const args = steps[i .. i + len];
        i += len + 1;
        if (try initPredicate(arena, query, pattern, args)) |predicate| try out.append(arena, predicate);
    }
    return out.items;
}

/// One predicate from its steps, `#name? @capture args...`; null for directives such as `#set!`.
fn initPredicate(arena: Allocator, query: *const ts.Query, pattern: u32, args: []const ts.PredicateStep) !?Predicate {
    if (args.len == 0) assert.panic("query pattern {d} has a predicate with no name; tree-sitter must record the name first", .{pattern});
    if (args[0].type != .string) assert.panic("query pattern {d} starts a predicate with a {t}; tree-sitter must record its name as a string", .{ pattern, args[0].type });
    const name = ts.stringValue(query, args[0].value_id);
    if (strings.contains(&.{ "set!", "offset!", "strip!", "set-adjacent!", "select-adjacent!" }, name)) return null;
    const shape = predicateShape(name) orelse {
        std.log.err("zanity does not evaluate the query predicate #{s}; rewrite the pattern with #eq?, #any-of?, #kind-eq?, #has-ancestor? or #empty?, or capture the construct structurally", .{name});
        return error.InvalidQuery;
    };
    validatePredicateArgs(query, pattern, args, shape) catch |err| {
        std.log.err("#{s} in query pattern at byte {d}: {s}", .{
            name, ts.ts_query_start_byte_for_pattern(query, pattern),
            switch (err) {
                error.MissingCapture => "every capture argument must be declared in the same pattern",
                error.InvalidSignature => switch (shape) {
                    .subject => "expected exactly one capture argument",
                    .compare => "expected a capture followed by a string or another capture",
                    .list => "expected a capture followed by one or more strings (at most 62)",
                },
            },
        });
        return error.InvalidQuery;
    };
    const capture = args[1].value_id;
    if (shape == .compare) {
        const positive = strings.contains(&.{ "eq?", "any-eq?" }, name);
        const any = std.mem.startsWith(u8, name, "any");
        if (args[2].type == .capture) return .{ .eq_capture = .{ .a = capture, .b = args[2].value_id, .positive = positive, .any = any } };
        return .{ .eq_string = .{ .capture = capture, .value = ts.stringValue(query, args[2].value_id), .positive = positive, .any = any } };
    }
    if (shape == .subject) return .{ .empty = .{ .capture = capture, .positive = name[0] != 'n' } };
    const values = try arena.alloc([]const u8, args.len - 2);
    for (args[2..], values) |arg, *v| v.* = ts.stringValue(query, arg.value_id);
    return listPredicate(name, capture, values);
}

const PredicateShape = enum { compare, list, subject };

fn predicateShape(name: []const u8) ?PredicateShape {
    if (name.len == 0) assert.panic("a tree-sitter predicate has no name", .{});
    const shape: PredicateShape = if (strings.contains(&.{ "eq?", "not-eq?", "any-eq?", "any-not-eq?" }, name))
        .compare
    else if (strings.contains(&.{ "any-of?", "not-any-of?", "any-word?", "not-any-word?", "any-suffix?", "not-any-suffix?", "any-prefix?", "not-any-prefix?", "has-ancestor?", "not-has-ancestor?", "kind-eq?", "not-kind-eq?" }, name))
        .list
    else if (strings.contains(&.{ "empty?", "not-empty?" }, name))
        .subject
    else
        return null;
    if (name[name.len - 1] != '?') assert.panic("#{s} is registered as a predicate but does not end in '?'; directives are not evaluated", .{name});
    return shape;
}

fn validatePredicateArgs(query: *const ts.Query, pattern: u32, args: []const ts.PredicateStep, shape: PredicateShape) error{ InvalidSignature, MissingCapture }!void {
    if (pattern >= ts.ts_query_pattern_count(query)) assert.panic("checking predicate arguments for pattern {d}, but the query has only {d} patterns", .{ pattern, ts.ts_query_pattern_count(query) });
    if (args.len < 2 or args[1].type != .capture) return error.InvalidSignature;
    const valid_signature = switch (shape) {
        .subject => args.len == 2,
        .compare => args.len == 3,
        .list => args.len >= 3 and args.len <= max_predicate_args,
    };
    if (!valid_signature) return error.InvalidSignature;
    // Tree-sitter resolves predicate references against the whole query, not this pattern.
    // An optional capture is fine; a capture declared only in another pattern can never match.
    for (args[1..], 1..) |arg, i| {
        if (arg.type != .capture) continue;
        if (shape == .list and i > 1) return error.InvalidSignature;
        if (arg.value_id >= ts.ts_query_capture_count(query)) assert.panic("pattern {d} refers to capture {d}, past its query's capture table", .{ pattern, arg.value_id });
        if (ts.ts_query_capture_quantifier_for_id(query, pattern, arg.value_id) == .zero) return error.MissingCapture;
    }
}

/// A predicate that tests a capture against a list: of texts, words, node kinds or ancestor kinds.
fn listPredicate(name: []const u8, capture: u32, values: []const []const u8) Predicate {
    if (values.len == 0) assert.panic("#{s} lists nothing to compare capture {d} with", .{ name, capture });
    if (name.len < 2 or name[name.len - 1] != '?') assert.panic("#{s} is not a predicate name; they end in '?'", .{name});
    const positive = name[0] != 'n';
    if (std.mem.endsWith(u8, name, "any-of?")) return .{ .any_of = .{ .capture = capture, .values = values, .positive = positive } };
    if (std.mem.endsWith(u8, name, "any-word?")) return .{ .any_word = .{ .capture = capture, .values = values, .positive = positive } };
    if (std.mem.endsWith(u8, name, "any-suffix?")) return .{ .any_of = .{ .capture = capture, .values = values, .positive = positive, .affix = .suffix } };
    if (std.mem.endsWith(u8, name, "any-prefix?")) return .{ .any_of = .{ .capture = capture, .values = values, .positive = positive, .affix = .prefix } };
    if (std.mem.endsWith(u8, name, "kind-eq?")) return .{ .kind = .{ .capture = capture, .kinds = values, .positive = positive } };
    return .{ .ancestor = .{ .capture = capture, .kinds = values, .positive = positive } };
}

test "Tree-sitter predicate arguments use captures local to their pattern and the right signature" {
    const adapters = @import("adapters");
    const adapter = for (adapters.all) |*candidate| {
        if (strings.contains(candidate.extensions, "js")) break candidate;
    } else return error.SkipZigTest;
    const source =
        \\ (identifier) @outside
        \\ ((number) @inside (#eq? @outside "one"))
        \\ ((number) @inside (#eq? @inside @outside))
        \\ ((number) @inside (#any-of? @inside @inside))
        \\ ((number) @inside (#empty? @inside "extra"))
        \\ ((number) @inside (#eq? @inside))
        \\ ((number) @inside (#any-of? @inside "0" "1"))
        \\ ((arguments (identifier)? @optional) (#eq? @optional "one"))
    ;
    var offset: u32 = 0;
    var status: ts.QueryError = .none;
    const query = ts.ts_query_new(@ptrCast(adapter.grammar()), source.ptr, source.len, &offset, &status) orelse {
        std.debug.print("test query did not compile: {t} at byte {d}\n", .{ status, offset });
        return error.InvalidQuery;
    };
    defer ts.ts_query_delete(query);
    const expected: []const ?error{ MissingCapture, InvalidSignature } = &.{
        error.MissingCapture,   error.MissingCapture, error.InvalidSignature, error.InvalidSignature,
        error.InvalidSignature, null,                 null,
    };
    try std.testing.expectEqual(expected.len + 1, ts.ts_query_pattern_count(query));
    for (expected, 1..) |want, p| {
        const pattern: u32 = @intCast(p);
        var count: u32 = undefined;
        const steps = ts.ts_query_predicates_for_pattern(query, pattern, &count);
        try std.testing.expect(count > 0);
        try std.testing.expectEqual(ts.PredicateStepType.done, steps[count - 1].type);
        const name = ts.stringValue(query, steps[0].value_id);
        const shape = predicateShape(name) orelse return error.InvalidQuery;
        const result = validatePredicateArgs(query, pattern, steps[0 .. count - 1], shape);
        if (want) |err| try std.testing.expectError(err, result) else try result;
    }
}
