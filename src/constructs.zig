//! The records the walk keeps while it checks one file: each construct open around it, the calls,
//! parameters and assertions it has seen, and the findings it reports.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const facts_module = @import("facts.zig");
const Rule = @import("rule.zig").Rule;

/// A finding located within one document, by position, rule and message, before it is tied to a
/// file. It is what the language server protocol means by a diagnostic.
pub const Diagnostic = struct {
    line: u32,
    column: u32,
    rule: []const u8,
    message: []const u8,
    /// How to fix this particular finding; empty means the rule's general advice.
    fix: []const u8 = "",
    /// The change that makes `fix` happen, when zanity can make it.
    edit: ?facts_module.Edit = null,
    /// See `Finding.subject`.
    subject: u64 = 0,

    /// Whether `a` is reported before `b`: by line, then column, then rule name.
    pub fn reportedBefore(_: void, a: Diagnostic, b: Diagnostic) bool {
        if (a.rule.len == 0) assert.panic("a finding at {d}:{d} has no rule name; report() always passes one", .{ a.line + 1, a.column + 1 });
        if (b.rule.len == 0) assert.panic("a finding at {d}:{d} has no rule name; report() always passes one", .{ b.line + 1, b.column + 1 });
        if (a.line != b.line) return a.line < b.line;
        if (a.column != b.column) return a.column < b.column;
        return std.mem.order(u8, a.rule, b.rule) == .lt;
    }
};

pub const Family = captures.Family;

pub const Parameter = struct { name: ts.Node, type: ?ts.Node = null };

pub const Summary = union(enum) {
    none,
    assignment: struct { lhs: ts.Node, rhs: ts.Node },
    assertion: struct { node: ts.Node, condition: ts.Node },
};

/// A condition known to hold or not where a statement starts: false after a guard, an `if C` whose
/// body always leaves, and true after an assertion of it.
pub const Known = struct { condition: ts.Node, holds: bool, only_in_assertions: bool = false };

/// What the guards and assertions before a statement in its block settle, when nothing since
/// could have changed what they read.
pub const Guards = struct {
    pub const capacity = 4;
    conditions: [capacity]Known = undefined,
    len: u8 = 0,

    pub fn items(self: *const Guards) []const Known {
        if (self.len > capacity) assert.panic("{d} guards recorded in room for {d}; add() must drop the oldest when full", .{ self.len, capacity });
        const held = self.conditions[0..self.len];
        for (held, 0..) |known, i| if (ts.ts_node_is_null(known.condition)) assert.panic("guard {d} of {d} holds a null node; add() records only the condition a query captured", .{ i, held.len });
        return held;
    }

    /// Records what the guard or assertion just closed settles, dropping the oldest when full.
    pub fn add(self: *Guards, known: Known) void {
        if (self.len > capacity) assert.panic("{d} guards recorded in room for {d}; add() must drop the oldest when full", .{ self.len, capacity });
        if (self.len == capacity) {
            std.mem.copyForwards(Known, self.conditions[0 .. capacity - 1], self.conditions[1..capacity]);
            self.len -= 1;
        }
        self.conditions[self.len] = known;
        self.len += 1;
        if (!self.conditions[self.len - 1].condition.eql(known.condition)) assert.panic("the condition {f} just added is not the last of {d} recorded; add() must append it", .{ known.condition.where(), self.len });
    }
};

pub const Call = struct {
    key: ts.Node.Key,
    name: ?ts.Node,
    receiver: bool,
    arguments: [4]?ts.Node,
    count: u32,
};

pub const Context = struct {
    family: Family,
    node: ts.Node,
    span: ts.Node,
    serial: u32,
    body: bool = false,
    /// Where this function's expressions start in the file's list, for duplicated-expression.
    repeat_mark: usize = 0,
    /// Where the body starts, from its @inner capture; parameters are declared before it.
    body_start: u32 = std.math.maxInt(u32),
    /// The first node of the body, from its @inner capture.
    inner: ?ts.Node = null,
    name: ?ts.Node = null,
    callee: ?ts.Node = null,
    receiver: ?ts.Node = null,
    condition: ?ts.Node = null,
    message: ?ts.Node = null,
    iterable: ?ts.Node = null,
    /// A loop's stop condition, such as Lua's `until`, which ends the loop when it holds.
    until: ?ts.Node = null,
    lhs: ?ts.Node = null,
    rhs: ?ts.Node = null,
    arguments: [4]?ts.Node = .{ null, null, null, null },
    argument_count: u32 = 0,
    parameter_start: usize = 0,
    parameter_count: u32 = 0,
    asserts: u32 = 0,
    formal_parameters: u32 = 0,
    owned_start: usize = 0,
    trail_mark: usize = 0,
    fact: ?u32 = null,
    is_test: bool = false,
    has_sleep: bool = false,
    /// Whether the function reports an error anywhere in its body.
    has_message: bool = false,
    /// A branch or loop that continues its parent at the same depth, like an `else if`.
    chained: bool = false,
    /// Checks a test makes: its assertions and its test framework's checks.
    checks: u32 = 0,
    /// Decision points in the function, for its cyclomatic complexity.
    decisions: u32 = 0,
    /// Whether the function's nesting was already reported, so it is reported once.
    nesting_reported: bool = false,
    kind: []const u8 = "",
    previous: Summary = .none,
    summary: Summary = .none,
    /// The guards in force where a statement starts, from the statements before it in its block.
    guards: Guards = .{},
};

/// Something a function owns, such as a local or an unqualified call and how many arguments it passes.
pub const Owned = struct { owner: u32, text: []const u8, arguments: u32 = 0, types: []const u8 = "" };
/// The first proven mutation in a writer, retained with its source line.
pub const ModuleWriter = struct {
    owner: u32,
    line: u32,
    name: []const u8,
    operation: []const u8,
    callback: bool,
};
pub const Weak = struct { owner: u32, line: u32 };
pub const Trail = struct { parent: ts.Node.Key, summary: Summary, guards: Guards = .{} };
/// A zanity: ignore comment, such as # zanity: ignore[long-function], which silences the rules it
/// names on its line.
pub const Suppression = struct {
    line: u32,
    /// Where its rule names start in the list it was parsed into, and how many; none for a bare
    /// `zanity: ignore`.
    start: usize,
    len: usize,

    /// Whether it silences `rule`: a bare `zanity: ignore` silences every rule, and a list only
    /// the rules it names.
    pub fn silences(self: Suppression, codes: []const []const u8, rule: Rule) bool {
        if (self.start + self.len > codes.len) assert.panic("a suppression on line {d} names codes {d} to {d} of {d}; parseIgnore() adds each code it counts", .{ self.line + 1, self.start, self.start + self.len, codes.len });
        if (rule.name.len == 0) assert.panic("asking whether line {d}'s suppression silences a rule with no name; pass a rule from rules.all", .{self.line + 1});
        if (self.len == 0) return true;
        for (codes[self.start..][0..self.len]) |code| if (rule.isCalled(code)) return true;
        return false;
    }
};
pub const Assertion = struct { function: *Context, node: ts.Node, condition: ts.Node };
pub const Note = struct { node: ts.Node, rule: []const u8, message: []const u8 };

pub const Repeat = struct { node: ts.Node, hash: u64, size: u32 };

/// Something the code writes to, by the name it starts with: `self` for `self.at += 1`.
pub const Write = struct { at: u32, root: []const u8 };

/// A parameter or local named `name` in function `owner`, with its declared type when the code
/// states one: `byte[] data` does, `var data = Load()` doesn't.
pub const Declared = struct { owner: u32, name: ts.Node, type: ?ts.Node = null };
