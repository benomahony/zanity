const std = @import("std");
const assert = @import("assert.zig");
const Allocator = std.mem.Allocator;
const memory = @import("memory.zig");
const rules = @import("rules.zig");
/// The most arguments or parameters one call is compared across.
const max_call_arguments = 1 << 16;

/// A type's docstring as term-doc-mismatch reads it: its words, comment markers dropped and
/// spacing collapsed. Where it is a run of line comments that open alike, `start` to `end` are the
/// whole lines `--fix` rewrites and `prefix` the indent and marker each rewritten line opens with;
/// `end` is 0 where it can't.
pub const Doc = struct { words: []const u8 = "", start: u32 = 0, end: u32 = 0, prefix: []const u8 = "" };

pub const Definition = struct {
    path: []const u8,
    language: []const u8,
    name: []const u8,
    kind: []const u8,
    line: u32,
    column: u32,
    /// Whether code outside the module can use it: exported, `pub`, `public`, or capitalised in Go.
    public: bool = false,
    /// The domain or context of zanity.toml it belongs to; empty for none.
    scope: []const u8 = "",
    /// Whether it is a method, or lives inside a function or class, so code reaches it only
    /// through what holds it.
    member: bool = false,
    /// Whether another file can name it: `pub`, exported or `public`, capitalised in Go, or without
    /// Python's leading `_`.
    importable: bool = false,
    /// Its spelling without language-specific privacy marks.
    unmarked: []const u8 = "",
    /// Whether only its own file can name it, so references elsewhere to the same name are to
    /// something else.
    local: bool = false,
    /// The bytes `--fix` deletes to remove it, whole lines; none when `delete_end` is 0.
    delete_start: u32 = 0,
    delete_end: u32 = 0,
    /// Its docstring, for a type that has one, recorded only while term-doc-mismatch runs.
    doc: Doc = .{},

    /// The hash its references are recorded under: its name's, mixed with its file's when it is local.
    pub fn key(self: Definition) u64 {
        if (self.name.len == 0) assert.panic("{s}:{d}: keying a definition with no name; the @name capture matched an empty node", .{ self.path, self.line + 1 });
        const hash = if (self.local) localHash(self.path, nameHash(self.name)) else nameHash(self.name);
        if (hash == 0) assert.panic("{s}: '{s}' keyed to 0, which NameCounts reserves for empty slots; both hashes map 0 away", .{ self.path, self.name });
        return hash;
    }

    pub fn sourceOrder(_: void, a: Definition, b: Definition) bool {
        if (a.name.len == 0) assert.panic("a definition at {s}:{d} has no name; the @name capture matched an empty node", .{ a.path, a.line + 1 });
        if (b.name.len == 0) assert.panic("a definition at {s}:{d} has no name; the @name capture matched an empty node", .{ b.path, b.line + 1 });
        const by_path = std.mem.order(u8, a.path, b.path);
        if (by_path != .eq) return by_path == .lt;
        if (a.line != b.line) return a.line < b.line;
        return a.column < b.column;
    }
};

/// An import a file makes at its top level, before it is resolved to a file: the module as
/// written, where the import starts, and how many distinct names the file uses through it.
pub const Import = struct {
    path: []const u8,
    language: []const u8,
    spec: []const u8,
    line: u32,
    column: u32,
    names: u32,
    /// Up to three of those names, separated by ", ", for a finding to quote.
    shown: []const u8 = "",
    /// Whether `spec` joins a module to a name taken from it, which is an import only where that
    /// name is a module's own file, as `from . import billing` imports billing.py.
    submodule: bool = false,
    /// Whether it binds the whole module to a name, as `import billing` does, rather than only
    /// taking names from it.
    bound: bool = false,
    /// Where `spec` is written in the file, as bytes `spec_start..spec_end`, so a fix can rewrite it.
    spec_start: u32 = 0,
    spec_end: u32 = 0,
};

pub const Function = struct {
    path: []const u8,
    name: []const u8,
    method: bool,
    line: u32,
    column: u32,
    /// How many parameters it declares, so a call can tell overloads of one name apart.
    parameters: u32 = 0,
    /// Its parameters' declared types, separated by `;`, when every one declares one.
    types: []const u8 = "",
    shape: ParameterShape = .{},
    /// Whether it or its decorators start a span, for untraced-entry-point.
    traced: bool = false,
};

/// A change that fixes a finding: a span of bytes in its file and the text that replaces them,
/// which check --fix applies and an editor offers as a code action.
pub const Edit = struct {
    start: u32,
    end: u32,
    replacement: []const u8,
};

pub const Finding = struct {
    path: []const u8,
    line: u32,
    column: u32,
    rule: []const u8,
    message: []const u8,
    fix: []const u8 = "",
    edit: ?Edit = null,
    /// The hash of a function name that cancels the finding when any file passes the function as
    /// a value, as an unused parameter whose signature a callback type fixes; 0 for none.
    subject: u64 = 0,
    /// Set once `--fix` has applied `edit`, so the finding is no longer reported.
    fixed: bool = false,
    /// Nonzero when `--fix` renames a name everywhere it is written: the number shared by the
    /// finding and the edit of each use, which are made together or not at all.
    rename: u32 = 0,
    /// Whether this is the edit of one use in a rename, which `--fix` makes and nothing reports.
    companion: bool = false,

    /// Whether `--fix` changes the code for it.
    pub fn fixable(self: Finding) bool {
        if (self.companion) assert.panic("asked whether one use's edit in rename {d} is fixable; only the finding asking for the rename is reported", .{self.rename});
        const fixes = self.edit != null or self.rename != 0;
        if (self.fixed and !fixes) assert.panic("a {s} finding at {s}:{d} is marked fixed with nothing to fix it", .{ self.rule, self.path, self.line + 1 });
        return fixes;
    }

    pub fn advice(self: Finding) []const u8 {
        const rule = rules.find(self.rule) orelse unreachable;
        if (rule.advice.len == 0) assert.panic("rule {s} has no advice; add it in src/rules.zig", .{rule.name});
        if (self.message.len == 0) assert.panic("a {s} finding at {s}:{d} has no message; the check that reported it must say what is wrong", .{ self.rule, self.path, self.line + 1 });
        return if (self.fix.len > 0) self.fix else rule.advice;
    }
};

pub const Reach = enum { any, functions, methods };

/// A function's body reduced to the kinds of its syntax nodes, so bodies that differ only in their
/// names and values hash the same.
/// A function body's structure, and the bytes of its file it spans, so twins can be compared.
/// Tests have shapes only under --infer, for the clusters it asks about; twins leave them out.
pub const Shape = struct { function: u32, hash: u64, size: u32, start: u32 = 0, end: u32 = 0, is_test: bool = false };

/// A name, by hash, that one function refers to anywhere in it: a parameter's or the return's
/// type, a local, a call. Methods also use the class they are declared in. term-without-type reads
/// these to tell whether a function named for a term touches any of the term's types.
pub const Use = struct {
    function: u32,
    name: u64,

    pub const before = orderBy(Use, "function", "name");
};

/// A name, by hash, that a type's own body uses outside its functions, such as a field's type,
/// keyed by the type's name hash. A function that uses the type works on what it holds, so
/// term-without-type counts these one level deep.
pub const Holding = struct {
    holder: u64,
    name: u64,

    pub const before = orderBy(Holding, "holder", "name");
};

/// The hash of a name in one language, so a Python and a Java `Logger` count apart.
pub fn typeHash(language: []const u8, name: []const u8) u64 {
    if (language.len == 0) assert.panic("hashing '{s}' with no language; facts record each file's language before its types", .{name});
    const hash = std.hash.Wyhash.hash(nameHash(language), name);
    if (name.len == 0) assert.panic("hashing an empty type name in {s}; skip empty names before calling typeHash()", .{language});
    return hash;
}

/// The hash of a name, for comparing names across files without keeping their text.
/// A name a file refers to, by hash, and the hash of the top-level definition the reference sits
/// in, or 0 at module level, so dead-symbol can tell a name only dead code refers to.
pub const Reference = struct {
    name: u64,
    holder: u64 = 0,

    pub const before = orderBy(Reference, "name", "holder");
};

/// Sorts `list` by `T.before` and drops repeated entries.
fn compact(comptime T: type, list: *memory.Bounded(T)) void {
    const found = list.items();
    std.mem.sort(T, found, {}, T.before);
    var kept: usize = 0;
    for (found) |entry| {
        if (kept > 0 and std.meta.eql(found[kept - 1], entry)) continue;
        found[kept] = entry;
        kept += 1;
    }
    if (kept > found.len) assert.panic("kept {d} of {d} {s}; compacting only drops repeats", .{ kept, found.len, @typeName(T) });
    if (kept == 0 and found.len > 0) assert.panic("compacted {d} {s} to none; the first is always kept", .{ found.len, @typeName(T) });
    list.len = kept;
}

/// Whether a definition of `kind` declares a type: a class, interface or type.
pub fn declaresType(kind: []const u8) bool {
    if (kind.len == 0) assert.panic("asking whether a definition with no kind declares a type; openFamilies() sets every definition's kind", .{});
    if (std.mem.indexOfScalar(u8, kind, '.') != null) assert.panic("the kind '{s}' still holds its capture prefix; definitionCaptureKind() strips @definition.", .{kind});
    for ([_][]const u8{ "class", "interface", "type" }) |k| if (std.mem.eql(u8, kind, k)) return true;
    return false;
}

/// Orders `T` by its field `major`, then `minor`, for sorting hashed name facts. Every such fact
/// has a `name`, and the 0 hash is never a name's, so seeing it means a fact was never filled in.
fn orderBy(comptime T: type, comptime major: []const u8, comptime minor: []const u8) fn (void, T, T) bool {
    if (std.mem.eql(u8, major, minor)) assert.panic("ordering {s} by {s} twice; name two different fields", .{ @typeName(T), major });
    if (!@hasField(T, "name")) assert.panic("ordering {s}, which has no name to check for the 0 hash; orderBy() is for hashed name facts", .{@typeName(T)});
    return struct {
        fn before(_: void, a: T, b: T) bool {
            if (a.name == 0) assert.panic("ordering a {s} with no name, {s} {d}; nameHash() never returns 0", .{ @typeName(T), minor, @field(a, minor) });
            if (b.name == 0) assert.panic("ordering a {s} with no name, {s} {d}; nameHash() never returns 0", .{ @typeName(T), minor, @field(b, minor) });
            if (@field(a, major) != @field(b, major)) return @field(a, major) < @field(b, major);
            return @field(a, minor) < @field(b, minor);
        }
    }.before;
}

/// The hash of a name, by its `name_hash`, that only the file at `path` can refer to, so it counts
/// apart from the same name in every other file.
pub fn localHash(path: []const u8, name_hash: u64) u64 {
    if (path.len == 0) assert.panic("hashing local name {d} with no file; a local name belongs to the file defining it", .{name_hash});
    if (name_hash == 0) assert.panic("hashing a local name in {s} with the 0 hash; nameHash() never returns 0 for a name", .{path});
    const hash = std.hash.Wyhash.hash(name_hash, path);
    return if (hash == 0) 1 else hash;
}

pub fn nameHash(name: []const u8) u64 {
    if (name.len == 0) assert.panic("hashing an empty name; skip empty names before calling nameHash()", .{});
    const hash = std.hash.Wyhash.hash(0, name);
    if (hash == 0 and name.len > 64) assert.panic("'{s}' hashed to 0; Wyhash returns a well-mixed hash for any input", .{name});
    return hash;
}

/// Separates one argument's or parameter's type from the next in `Function.types` and `Edge.types`.
pub const type_separator = ';';

/// Whether the call's argument types `arguments` match a function's parameter types `parameters`:
/// both known, as many of each, and every argument whose type shows is of its parameter's type.
pub fn typesAgree(arguments: []const u8, parameters: []const u8) bool {
    if (arguments.len == 0 or parameters.len == 0) return false;
    if (arguments.len > max_call_arguments or parameters.len > max_call_arguments) assert.panic("comparing {d} bytes of argument types with {d} of parameter types; lists of types are bounded far below that", .{ arguments.len, parameters.len });
    if (std.mem.count(u8, arguments, &.{type_separator}) != std.mem.count(u8, parameters, &.{type_separator})) return false;
    var given = std.mem.splitScalar(u8, arguments, type_separator);
    var taken = std.mem.splitScalar(u8, parameters, type_separator);
    while (given.next()) |argument| {
        const parameter = taken.next() orelse unreachable;
        if (argument.len > 0 and !std.mem.eql(u8, argument, parameter)) return false;
    }
    const extra = taken.next();
    if (extra != null) assert.panic("parameter types '{s}' outnumber argument types '{s}' after both counted alike; split both by type_separator", .{ parameters, arguments });
    return true;
}

pub const ParameterShape = struct { required: u32 = 0, variadic: bool = false, exact: bool = false, shadowed: bool = false };

/// A call from function `caller` to a function named `callee` with `arguments` arguments, and
/// the `types` they plainly have, separated by `;`, empty where one doesn't show.
pub const Edge = struct { caller: u32, callee: []const u8, reach: Reach, arguments: u32 = 0, types: []const u8 = "" };

/// What a unit of code is, which decides the questions `check --infer` asks about it.
pub const UnitKind = enum { function, fixture, @"test", setting, project, cluster, file };

/// A function, fixture, test, setting, file, project or cluster of functions, kept whole so check
/// --infer can ask questions about it.
pub const Unit = struct {
    kind: UnitKind = .function,
    /// Whether it raises, logs or asserts with a message, so the error-message questions apply.
    reports_error: bool = false,
    path: []const u8,
    language: []const u8,
    name: []const u8,
    line: u32,
    column: u32,
    end_line: u32,
    source: []const u8,
    /// How to fix what a judgement about the unit finds, when zanity knows more than the rule's advice.
    fix: []const u8 = "",
};

pub const Facts = struct {
    text: *memory.Text,
    path: []const u8 = "",
    language: []const u8 = "",
    definitions: memory.Bounded(Definition),
    /// The fields of types and the members of enums, whose names the vocabulary checks read.
    fields: memory.Bounded(Definition),
    functions: memory.Bounded(Function),
    calls: memory.Bounded(Edge),
    units: memory.Bounded(Unit),
    /// The names each file refers to, other than where they are defined, with the top-level
    /// definition each reference sits in.
    references: memory.Bounded(Reference),
    shapes: memory.Bounded(Shape),
    /// The names each function uses, once each, sorted by function.
    uses: memory.Bounded(Use),
    /// The names each type's body uses outside its functions, once each per file.
    holds: memory.Bounded(Holding),
    /// Interfaces, traits, protocols and abstract classes, for single-impl-abstraction.
    abstractions: memory.Bounded(Definition),
    /// Hashes of the names types implement or extend, once per implementing type.
    implemented: memory.Bounded(u64),
    /// Hashes of the functions passed as values, such as Java's `Calculator::cost`.
    passed: memory.Bounded(u64),
    /// Each file's top-level imports, for cyclic-import.
    imports: memory.Bounded(Import),
    /// Request handlers that start no span, for untraced-entry-point.
    untraced: memory.Bounded(Definition),
    /// The names of functions registered as request handlers, where they are registered.
    routes: memory.Bounded(Definition),
    /// Each file's first call getting a tracer, kind "tracer", starting a span, kind "span", and
    /// registering instrumentation, kind "instrumentation".
    tracing: memory.Bounded(Definition),
    /// Whether to keep `units`; only `check --infer` needs them.
    collect_units: bool = false,
    /// Whether to keep `fields`; only a project that sets a vocabulary needs them.
    collect_fields: bool = false,

    pub fn initFacts(gpa: Allocator, limits: memory.Limits, text: *memory.Text) Allocator.Error!Facts {
        if (limits.definitions == 0 or limits.functions == 0 or limits.calls == 0) assert.panic("memory.Limits allows {d} definitions, {d} functions and {d} calls; each must be above 0", .{ limits.definitions, limits.functions, limits.calls });
        if (text.buffer.len == 0) assert.panic("Facts was given an unallocated text buffer; call Text.initText first", .{});
        return .{
            .text = text,
            .definitions = try .initBounded(gpa, limits.definitions, "definitions across all files"),
            .fields = try .initBounded(gpa, limits.definitions, "fields across all files"),
            .functions = try .initBounded(gpa, limits.functions, "functions across all files"),
            .calls = try .initBounded(gpa, limits.calls, "calls across all files"),
            .units = try .initBounded(gpa, limits.functions, "functions with error messages across all files"),
            .references = try .initBounded(gpa, limits.references, "names referred to across all files"),
            .shapes = try .initBounded(gpa, limits.functions, "function shapes across all files"),
            .uses = try .initBounded(gpa, limits.references, "names functions use across all files"),
            .holds = try .initBounded(gpa, limits.references, "names types hold across all files"),
            .abstractions = try .initBounded(gpa, limits.definitions, "interfaces and abstract types across all files"),
            .implemented = try .initBounded(gpa, limits.definitions, "implemented interfaces across all files"),
            .passed = try .initBounded(gpa, limits.references, "functions passed as values across all files"),
            .imports = try .initBounded(gpa, limits.imports, "top-level imports across all files"),
            .untraced = try .initBounded(gpa, limits.functions, "request handlers that start no span across all files"),
            .routes = try .initBounded(gpa, limits.functions, "request handlers registered by name across all files"),
            .tracing = try .initBounded(gpa, limits.functions, "files that trace or register instrumentation"),
        };
    }

    /// Empties one run's facts while retaining their allocations.
    pub fn reset(self: *Facts) void {
        inline for (.{ "definitions", "fields", "functions", "calls", "units", "references", "shapes", "uses", "holds", "abstractions", "implemented", "passed", "imports", "untraced", "routes", "tracing" }) |field| @field(self, field).clear();
        self.path = "";
        self.language = "";
        self.collect_units = false;
        self.collect_fields = false;
        if (self.definitions.len != 0 or self.units.len != 0) assert.panic("reset facts left {d} definitions and {d} units; reset() must empty every collection", .{ self.definitions.len, self.units.len });
        if (self.path.len != 0 or self.language.len != 0) assert.panic("reset facts kept path '{s}' or language '{s}'; both belong to one file", .{ self.path, self.language });
    }

    /// Where a definition is and whether code outside its module can use it.
    pub const Place = struct { at: [2]u32, public: bool, member: bool = false, importable: bool = false, unmarked: []const u8 = "", local: bool = false, delete: [2]u32 = .{ 0, 0 }, doc: Doc = .{} };

    /// Adds `found`, sorted and without repeats, as one file's references.
    pub fn addReferences(self: *Facts, found: []Reference) error{LimitExceeded}!void {
        for (found) |r| if (r.name == 0) assert.panic("adding a reference to the 0 hash, held by {d}; nameHash() never returns 0 for a name", .{r.holder});
        const before = self.references.len;
        std.mem.sort(Reference, found, {}, Reference.before);
        var previous: ?Reference = null;
        for (found) |r| {
            if (previous) |p| if (p.name == r.name and p.holder == r.holder) continue;
            previous = r;
            try self.references.add(r);
        }
        if (self.references.len - before > found.len) assert.panic("added {d} references from {d}; each is added at most once", .{ self.references.len - before, found.len });
    }

    /// Notes that function `id`, recorded in this file, uses `name` anywhere in it.
    pub fn use(self: *Facts, id: u32, name: []const u8) error{LimitExceeded}!void {
        if (id >= self.functions.len) assert.panic("{s}: '{s}' is used in function {d} of {d} recorded; record a function before its uses", .{ self.path, name, id, self.functions.len });
        if (name.len == 0) assert.panic("{s}: function {d} uses an empty name; note only captures with text", .{ self.path, id });
        try self.uses.add(.{ .function = id, .name = nameHash(name) });
    }

    /// Notes that the type named `holder` uses `name` in its own body, outside its functions.
    pub fn hold(self: *Facts, holder: []const u8, name: []const u8) error{LimitExceeded}!void {
        if (holder.len == 0) assert.panic("{s}: a type with no name holds '{s}'; note only named types", .{ self.path, name });
        if (name.len == 0) assert.panic("{s}: '{s}' holds an empty name; note only captures with text", .{ self.path, holder });
        try self.holds.add(.{ .holder = nameHash(holder), .name = nameHash(name) });
    }

    /// Sorts the walked file's uses and holdings and drops repeats, so a function using a name a
    /// hundred times is cached and merged with one use of it.
    pub fn compactNames(self: *Facts) void {
        for (self.uses.items()) |u| if (u.function >= self.functions.len) assert.panic("{s}: a use by function {d} of {d} recorded; use() takes only recorded functions", .{ self.path, u.function, self.functions.len });
        for (self.holds.items()) |h| if (h.holder == 0 or h.name == 0) assert.panic("{s}: a holding of {d} by {d}; hold() hashes two names, never 0", .{ self.path, h.name, h.holder });
        compact(Use, &self.uses);
        compact(Holding, &self.holds);
    }

    /// Adds one file's `found` uses, whose functions start at `first` among all functions, sorted
    /// and without repeats.
    pub fn addUses(self: *Facts, found: []Use, first: usize) error{LimitExceeded}!void {
        if (first > self.functions.len) assert.panic("adding uses for functions from {d}, past the {d} recorded; add a file's functions before its uses", .{ first, self.functions.len });
        const before = self.uses.len;
        std.mem.sort(Use, found, {}, Use.before);
        var previous: ?Use = null;
        for (found) |u| {
            if (previous) |p| if (p.function == u.function and p.name == u.name) continue;
            previous = u;
            const index = first + u.function;
            if (index >= self.functions.len) assert.panic("a use of name {d} by function {d}, past the {d} recorded; record a use only inside a recorded function", .{ u.name, index, self.functions.len });
            try self.uses.add(.{ .function = @intCast(index), .name = u.name });
        }
        if (self.uses.len - before > found.len) assert.panic("added {d} uses from {d}; each is added at most once", .{ self.uses.len - before, found.len });
    }

    pub fn define(self: *Facts, name: []const u8, kind: []const u8, place: Place) error{LimitExceeded}!void {
        const at = place.at;
        if (self.path.len == 0 or self.language.len == 0) assert.panic("defining '{s}' before the file is known (path '{s}', language '{s}'); set facts.path and facts.language first", .{ name, self.path, self.language });
        if (name.len == 0) assert.panic("a {s} in {s} at {d}:{d} has an empty name; the query's @name capture matched an empty node", .{ kind, self.path, at[0] + 1, at[1] + 1 });
        try self.definitions.add(.{
            .path = self.path,
            .language = self.language,
            .name = try self.text.copy(name),
            .kind = kind,
            .line = at[0],
            .column = at[1],
            .public = place.public,
            .member = place.member,
            .importable = place.importable,
            .unmarked = place.unmarked,
            .local = place.local,
            .delete_start = place.delete[0],
            .delete_end = place.delete[1],
            .doc = .{ .words = try self.text.copy(place.doc.words), .start = place.doc.start, .end = place.doc.end, .prefix = try self.text.copy(place.doc.prefix) },
        });
    }

    /// Records a field of a type, or a member of an enum, by its name.
    pub fn addField(self: *Facts, name: []const u8, at: [2]u32) error{LimitExceeded}!void {
        if (self.path.len == 0 or self.language.len == 0) assert.panic("recording field '{s}' before the file is known; set facts.path and facts.language first", .{name});
        if (name.len == 0) assert.panic("a field in {s} at {d}:{d} has an empty name; check the @field.name capture", .{ self.path, at[0] + 1, at[1] + 1 });
        try self.fields.add(.{ .path = self.path, .language = self.language, .name = try self.text.copy(name), .kind = "field", .line = at[0], .column = at[1] });
    }

    /// Records an interface, trait, protocol or abstract class by its name.
    pub fn abstraction(self: *Facts, name: []const u8, at: [2]u32) error{LimitExceeded}!void {
        if (self.path.len == 0 or self.language.len == 0) assert.panic("recording abstraction '{s}' before the file is known; set facts.path and facts.language first", .{name});
        if (name.len == 0) assert.panic("an abstraction in {s} at {d}:{d} has an empty name; check the @abstraction.name capture", .{ self.path, at[0] + 1, at[1] + 1 });
        try self.abstractions.add(.{ .path = self.path, .language = self.language, .name = try self.text.copy(name), .kind = "abstraction", .line = at[0], .column = at[1] });
    }

    /// Request handlers, routes and tracing calls from one file, for `addTracing`.
    pub const Tracing = struct { untraced: []const Definition, routes: []const Definition, tracing: []const Definition };

    /// Adds one file's request handlers, routes and tracing calls, for untraced-entry-point, each
    /// as `keeper.keep(fact, list)` makes it outlive the memory it came from.
    pub fn addTracing(self: *Facts, from: Tracing, keeper: anytype) !void {
        if (from.untraced.ptr == self.untraced.items().ptr and from.untraced.len > 0) assert.panic("adding {s}'s tracing facts to the facts they came from; add a file's facts to the run's", .{self.path});
        const before = self.untraced.len + self.routes.len + self.tracing.len;
        inline for (.{ "untraced", "routes", "tracing" }) |list| {
            for (@field(from, list)) |fact| try @field(self, list).add(try keeper.keep(fact, list));
        }
        const added = self.untraced.len + self.routes.len + self.tracing.len - before;
        const given = from.untraced.len + from.routes.len + from.tracing.len;
        if (added != given) assert.panic("added {d} tracing facts of {d}; addTracing() adds each once", .{ added, given });
    }

    /// Records a request handler that starts no span: a function by its name, kind "handler", or
    /// one passed inline by its route, kind "route".
    pub fn recordUntracedHandler(self: *Facts, kind: []const u8, name: []const u8, at: [2]u32) error{LimitExceeded}!void {
        if (self.path.len == 0 or self.language.len == 0) assert.panic("recording handler '{s}' before the file is known; set facts.path and facts.language first", .{name});
        if (name.len == 0) assert.panic("a handler in {s} at {d}:{d} has an empty name; check the @function.name capture", .{ self.path, at[0] + 1, at[1] + 1 });
        if (!std.mem.eql(u8, kind, "handler") and !std.mem.eql(u8, kind, "route")) assert.panic("recording a handler of kind '{s}'; it is \"handler\" or \"route\"", .{kind});
        try self.untraced.add(.{ .path = self.path, .language = self.language, .name = try self.text.copy(name), .kind = kind, .line = at[0], .column = at[1] });
    }

    /// Marks function `id`, recorded by function(), as starting a span.
    pub fn markTraced(self: *Facts, id: u32) void {
        if (id >= self.functions.len) assert.panic("marking function {d} of {d} traced; pass an id function() returned", .{ id, self.functions.len });
        const f = &self.functions.items()[id];
        if (f.name.len == 0) assert.panic("function {d} in {s} has no name; function() records only named functions", .{ id, self.path });
        f.traced = true;
    }

    /// Records the name of a function registered as a request handler, where it is registered.
    pub fn route(self: *Facts, name: []const u8, at: [2]u32) error{LimitExceeded}!void {
        if (self.path.len == 0 or self.language.len == 0) assert.panic("recording route '{s}' before the file is known; set facts.path and facts.language first", .{name});
        if (name.len == 0) assert.panic("a route in {s} at {d}:{d} names no handler; pass the handler's name", .{ self.path, at[0] + 1, at[1] + 1 });
        try self.routes.add(.{ .path = self.path, .language = self.language, .name = try self.text.copy(name), .kind = "route", .line = at[0], .column = at[1] });
    }

    /// Records that the file gets a tracer, kind "tracer", starts a span, kind "span", or registers
    /// instrumentation, kind "instrumentation", by the call that shows it.
    pub fn tracingCall(self: *Facts, kind: []const u8, name: []const u8, at: [2]u32) error{LimitExceeded}!void {
        if (self.path.len == 0 or self.language.len == 0) assert.panic("recording a {s} call before the file is known; set facts.path and facts.language first", .{kind});
        if (!std.mem.eql(u8, kind, "tracer") and !std.mem.eql(u8, kind, "span") and !std.mem.eql(u8, kind, "instrumentation")) assert.panic("recording a tracing call of kind '{s}'; it is \"tracer\", \"span\" or \"instrumentation\"", .{kind});
        try self.tracing.add(.{ .path = self.path, .language = self.language, .name = try self.text.copy(name), .kind = kind, .line = at[0], .column = at[1] });
    }

    pub fn function(self: *Facts, name: []const u8, at: [2]u32, method: bool) error{LimitExceeded}!u32 {
        if (self.path.len == 0) assert.panic("recording function '{s}' before the file is known; set facts.path first", .{name});
        if (name.len == 0) assert.panic("a function in {s} at {d}:{d} has an empty name; check the @function.name capture", .{ self.path, at[0] + 1, at[1] + 1 });
        const id: u32 = @intCast(self.functions.len);
        try self.functions.add(.{ .path = self.path, .name = try self.text.copy(name), .method = method, .line = at[0], .column = at[1] });
        return id;
    }

    /// Keeps a function that reports an error; `at` is its name's line and column, `end_line` its last line.
    /// What a unit is besides its name and source: its kind, whether it reports errors, and where
    /// it is, as its name's line and column and its last line.
    pub const UnitSort = struct { kind: UnitKind, reports_error: bool, at: [3]u32 };

    pub fn unit(self: *Facts, name: []const u8, source: []const u8, sort: UnitSort) error{LimitExceeded}!void {
        const at = sort.at;
        if (self.path.len == 0 or self.language.len == 0) assert.panic("keeping function '{s}' before the file is known (path '{s}', language '{s}'); set facts.path and facts.language first", .{ name, self.path, self.language });
        if (at[2] < at[0]) assert.panic("{s}: function '{s}' ends on line {d}, before its name on line {d}; pass the function's name position and its last line from the same node", .{ self.path, name, at[2] + 1, at[0] + 1 });
        try self.units.add(.{
            .path = self.path,
            .language = self.language,
            .name = try self.text.copy(name),
            .line = at[0],
            .column = at[1],
            .end_line = at[2],
            .source = try self.text.copy(source),
            .kind = sort.kind,
            .reports_error = sort.reports_error,
        });
    }

    /// Records how many parameters function `id` declares and their `types`, known once its
    /// signature is read.
    pub fn arity(self: *Facts, id: u32, parameters: u32, types: []const u8) error{LimitExceeded}!void {
        if (id >= self.functions.len) assert.panic("setting the arity of function {d}, but only {d} are recorded; record the function before closing it", .{ id, self.functions.len });
        if (parameters > 1 << 16) assert.panic("function {d} declares {d} parameters; count @function.parameter captures, not nodes inside them", .{ id, parameters });
        const recorded = &self.functions.items()[id];
        recorded.parameters = parameters;
        recorded.types = try self.text.copy(types);
    }

    pub fn shape(self: *Facts, id: u32, known: ParameterShape) void {
        if (id >= self.functions.len) assert.panic("setting the parameter shape of function {d}, but only {d} are recorded; record the function before closing it", .{ id, self.functions.len });
        const recorded = &self.functions.items()[id];
        if (known.required > recorded.parameters) assert.panic("function {d} requires {d} of its {d} parameters; count only parameters the function declares", .{ id, known.required, recorded.parameters });
        if (known.shadowed and recorded.name.len == 0) assert.panic("marking the unnamed function {d} as shadowed; only named functions have a name another function can share", .{id});
        recorded.shape = known;
    }

    /// Records `edge`, keeping its own copy of the callee's name.
    pub fn call(self: *Facts, edge: Edge) error{LimitExceeded}!void {
        const caller = edge.caller;
        const callee = edge.callee;
        if (caller >= self.functions.len) assert.panic("call to '{s}' names caller {d}, but only {d} functions are recorded; record the calling function before its calls", .{ callee, caller, self.functions.len });
        if (callee.len == 0) assert.panic("function {d} calls something with an empty name; check the @call.name capture", .{caller});
        var kept = edge;
        kept.callee = try self.text.copy(callee);
        kept.types = try self.text.copy(edge.types);
        try self.calls.add(kept);
    }
};
