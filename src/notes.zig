//! Captures that note something about the code for a check that runs later: member accesses for
//! message-chain, expressions and writes for duplicated-expression, and names for the cross-file
//! checks of dead symbols and abstractions.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const check = @import("check.zig");
const chains = @import("chains.zig");
const repeats = @import("repeats.zig");
const data_layout = @import("data_layout.zig");
const facts_module = @import("facts.zig");
const types = @import("types.zig");
const File = check.File;
const import_notes = @import("import_notes.zig");
const Part = import_notes.Part;

/// Handles `id` when it is one of the noting captures; returns whether it was.
pub fn note(self: *File, node: ts.Node, id: captures.Id) !bool {
    const v = self.v;
    const enabled = self.checker.enabled;
    const facts = self.work.facts;
    const text = node.text(self.source);
    if (text.len == 0) assert.panic("{s}: capture {d} matched the empty {f}; capture a node with text", .{ facts.path, id, node.where() });
    if (v.chain_link == id) {
        try chains.checkChain(self, node);
    } else if (v.expression_repeatable == id) {
        try repeats.noteRepeatable(self, node);
        try data_layout.checkInvariant(self, node);
    } else if (v.write_target == id) {
        try repeats.noteWrite(self, node, text);
    } else if (v.reference_name == id or self.checker.compiled.id("reference.text") == id or self.checker.compiled.id("reference.key") == id) {
        try noteName(self, node, text, id);
    } else if (try noteImport(self, node, id)) {
        // the import captures, noted by noteImport().
    } else if (v.abstraction_name == id) {
        const at = ts.ts_node_start_point(node);
        if (enabled.enabled("single-impl-abstraction")) try facts.abstraction(text, .{ at.row, at.column });
    } else if (v.implementation_base == id) {
        if (enabled.enabled("single-impl-abstraction")) try facts.implemented.add(facts_module.typeHash(facts.language, text));
    } else if (v.reference_passed == id) {
        if (enabled.enabled("dead-parameter")) try facts.passed.add(facts_module.nameHash(text));
    } else return false;
    const names = &self.s.names;
    if (names.distinct() > names.room()) assert.panic("{s}: {d} names in room for {d}; Bounded.add() must refuse to grow past its buffer", .{ facts.path, names.distinct(), names.room() });
    return true;
}

/// Handles `id` when it is one of the import captures cyclic-import and context-leak read; returns whether it was. An import
/// statement itself carries nothing: its parts are noted against it.
fn noteImport(self: *File, node: ts.Node, id: captures.Id) !bool {
    const v = self.v;
    const ours = v.import_statement == id or v.import_module == id or v.import_binding == id or v.import_name == id or v.import_submodule == id or v.import_via == id or v.import_used == id;
    if (!ours or !import_notes.wanted(self.checker.enabled)) return ours;
    if (node.id == null) assert.panic("{s}: an import capture matched a null node; captures always name a node", .{self.work.facts.path});
    const imports = &self.s.imports;
    if (v.import_via == id) {
        imports.noteVia(node);
    } else if (v.import_used == id) {
        imports.noteUsed(node, self.source);
    } else if (v.import_statement != id) {
        const part: Part = if (v.import_module == id) .module else if (v.import_binding == id) .binding else if (v.import_submodule == id) .submodule else .name;
        try imports.noteImport(.{ .part = part, .statement = importStatement(self, node), .node = node }, self.source);
    }
    if (imports.uses.len > imports.uses.capacity()) assert.panic("{s}: {d} member reads noted in room for {d}", .{ self.work.facts.path, imports.uses.len, imports.uses.capacity() });
    return true;
}

/// The outermost construct around `node` that a query marks as an import statement, so each part
/// of one import is noted against the same statement wherever the import is written.
fn importStatement(self: *File, node: ts.Node) ts.Node {
    const id = self.v.import_statement orelse return node;
    var outermost = node;
    var at = node;
    var depth: usize = 0;
    while (at.parent()) |up| : (depth += 1) {
        if (depth > 1 << 12) assert.panic("{s}: climbed {d} parents from {f} without reaching the file; the tree has a cycle", .{ self.work.facts.path, depth, node.where() });
        at = up;
        if (self.index.marks(at, id)) outermost = at;
    }
    if (ts.ts_node_start_byte(outermost) > ts.ts_node_start_byte(node)) assert.panic("{s}: the import statement around {f} starts after it", .{ self.work.facts.path, node.where() });
    return outermost;
}

/// Notes a name the code refers to for dead-symbol: a @reference.name that isn't a field, each
/// name in a @reference.text, such as the Lua a keymap's string runs, or a @reference.key that is
/// one whole name, such as the `"git_branch"` a plugin's table looks a function up by.
fn noteReference(self: *File, node: ts.Node, text: []const u8, id: captures.Id) !void {
    if (text.len == 0) assert.panic("{s}: noting the empty {f} as a reference; note() skips empty captures", .{ self.work.facts.path, node.where() });
    const compiled = self.checker.compiled;
    if (self.v.reference_name == id) {
        if (self.index.marks(node, compiled.id("reference.field"))) return;
        return tallyName(self, node, text);
    }
    if (compiled.id("reference.key") == id) {
        if (!isName(text)) return;
        return tallyName(self, node, text);
    }
    if (compiled.id("reference.text") != id) assert.panic("{s}: {f} was noted as a reference but carries capture {d}, none of @reference.name, @reference.text or @reference.key", .{ self.work.facts.path, node.where(), id });
    var words = std.mem.tokenizeAny(u8, text, " \t\r\n.:()[]{}'\",;=<>+-*/%#^~");
    while (words.next()) |word| try tallyName(self, node, word);
}

/// Whether `text` is one whole name, a letter or `_` then letters, digits or `_`, as a key a
/// definition can be looked up by; a string with spaces or punctuation names nothing.
fn isName(text: []const u8) bool {
    if (text.len == 0) assert.panic("asked whether an empty string is a name; noteReference() skips empty captures", .{});
    if (!(std.ascii.isAlphabetic(text[0]) or text[0] == '_')) return false;
    for (text[1..]) |c| if (!(std.ascii.isAlphanumeric(c) or c == '_')) return false;
    if (std.mem.indexOfAny(u8, text, " \t\r\n.:\"'") != null) assert.panic("accepted '{s}' as a name with a space or separator in it; only letters, digits and '_' make a name", .{text});
    return true;
}

/// Notes a name the code refers to: for dead-symbol, and, for term-without-type, as a use by the
/// innermost named function around it, or else as held by the innermost type around it.
fn noteName(self: *File, node: ts.Node, text: []const u8, id: captures.Id) !void {
    if (text.len == 0) assert.panic("{s}: noting the empty {f} as a name; note() skips empty captures", .{ self.work.facts.path, node.where() });
    const enabled = self.checker.enabled;
    if (enabled.enabled("dead-symbol")) try noteReference(self, node, text, id);
    if (self.v.reference_name != id or !enabled.enabled("term-without-type")) return;
    const facts = self.work.facts;
    if (self.enclosingFunction()) |function| {
        if (function.family != .function) assert.panic("{s}: enclosingFunction() gave a {t} around {f}; it returns only functions", .{ facts.path, function.family, node.where() });
        return facts.use(function.fact orelse return, text);
    }
    const holder = enclosingType(self) orelse return;
    try facts.hold(holder.text(self.source), text);
}

/// The name of the innermost class, or definition of a type, open around the walk, unless a
/// function is open inside it.
fn enclosingType(self: *File) ?ts.Node {
    const items = self.s.contexts.items();
    if (items.len > self.s.contexts.capacity()) assert.panic("{s}: {d} open constructs in room for {d}; leave() must pop what enter() opened", .{ self.work.facts.path, items.len, self.s.contexts.capacity() });
    var i = items.len;
    while (i > 0) {
        i -= 1;
        const ctx = items[i];
        if (ctx.family == .function) return null;
        const typed = ctx.family == .class or (ctx.family == .definition and facts_module.declaresType(ctx.kind));
        if (typed) return ctx.name;
    }
    if (i != 0) assert.panic("{s}: stopped looking for a type at construct {d}; the loop runs to the outermost", .{ self.work.facts.path, i });
    return null;
}

fn tallyName(self: *File, node: ts.Node, name: []const u8) !void {
    if (name.len == 0) assert.panic("{s}: tallying an empty name from {f}; split references into non-empty names", .{ self.work.facts.path, node.where() });
    const hash = facts_module.nameHash(name);
    try self.s.names.tally(hash, 1);
    try self.s.names.hold(hash, holderOf(self, node));
    if (name.len > node.text(self.source).len) assert.panic("{s}: the name '{s}' is longer than {f}, the reference it came from", .{ self.work.facts.path, name, node.where() });
}

/// The hash of what holds a reference at `node`: the name itself where it names the construct it
/// belongs to (@reference.self), the construct's own name where only it keeps the name alive
/// (@reference.held), or else the outermost named function, class or definition open around it;
/// 0 at module level.
fn holderOf(self: *File, node: ts.Node) u64 {
    const compiled = self.checker.compiled;
    if (self.index.marks(node, compiled.id("reference.self"))) return facts_module.nameHash(node.text(self.source));
    if (self.index.marks(node, compiled.id("reference.held"))) if (heldBy(self, node)) |owner| return facts_module.nameHash(owner.text(self.source));
    const items = self.s.contexts.items();
    if (items.len > self.s.contexts.capacity()) assert.panic("{s}: {d} open constructs in room for {d}", .{ self.work.facts.path, items.len, self.s.contexts.capacity() });
    if (self.source.len == 0 and items.len > 0) assert.panic("{s}: {d} constructs open in an empty file", .{ self.work.facts.path, items.len });
    for (items) |ctx| {
        if (ctx.family != .function and ctx.family != .class and ctx.family != .definition) continue;
        const name = ctx.name orelse continue;
        const text = name.text(self.source);
        if (text.len > 0) return facts_module.nameHash(text);
    }
    return 0;
}

/// The @reference.self name of the construct `node` sits in, such as the type of an impl block:
/// a child of an enclosing node, or a child of that child, as in `impl Trait for Type<T>`.
fn heldBy(self: *File, node: ts.Node) ?ts.Node {
    const self_id = self.checker.compiled.id("reference.self") orelse return null;
    if (!self.index.marks(node, self.checker.compiled.id("reference.held"))) assert.panic("{s}: looking for what holds {f}, which isn't a @reference.held name; call heldBy() only for @reference.held captures", .{ self.work.facts.path, node.where() });
    var current = node.parent();
    for (0..max_holder_steps) |_| {
        const construct = current orelse return null;
        for (0..@min(ts.ts_node_named_child_count(construct), max_holder_children)) |i| {
            const child = ts.ts_node_named_child(construct, @intCast(i));
            if (self.index.marks(child, self_id)) return child;
            for (0..@min(ts.ts_node_named_child_count(child), max_holder_children)) |k| {
                const grandchild = ts.ts_node_named_child(child, @intCast(k));
                if (self.index.marks(grandchild, self_id)) return grandchild;
            }
        }
        current = construct.parent();
    }
    if (current == null) assert.panic("{s}: the walk up from {f} ran off the root without returning; return from the walk when it reaches the root", .{ self.work.facts.path, node.where() });
    return null;
}

/// Enclosing nodes heldBy() climbs, and children it looks through at each level.
const max_holder_steps = 8;
const max_holder_children = 16;

fn parameterShape(self: *File, ctx: check.Context) facts_module.ParameterShape {
    const marked = self.checker.compiled.id("parameter.default") != null or self.checker.compiled.id("parameter.variadic") != null;
    if (!marked or ctx.parameter_count != ctx.formal_parameters) return .{};
    const signature = self.s.signature.items();
    if (ctx.parameter_start + ctx.parameter_count > signature.len) assert.panic("{s}: {f} has parameters {d} to {d}, but only {d} are recorded; open() must set parameter_start and parameter_count from the signature's length", .{ self.work.facts.path, ctx.node.where(), ctx.parameter_start, ctx.parameter_start + ctx.parameter_count, signature.len });
    var shape: facts_module.ParameterShape = .{ .exact = true };
    for (signature[ctx.parameter_start..][0..ctx.parameter_count]) |parameter| {
        if (parameter.variadic) shape.variadic = true;
        if (!parameter.optional and !parameter.variadic) shape.required += 1;
    }
    if (shape.required > ctx.parameter_count) assert.panic("{s}: {f} requires {d} of {d} parameters; count a parameter as required only once", .{ self.work.facts.path, ctx.node.where(), shape.required, ctx.parameter_count });
    return shape;
}

/// Records the calls `ctx` makes by bare name, other than to its own locals, and how many
/// parameters it declares, for the cross-file call graph.
pub fn resolveBareCalls(self: *File, ctx: check.Context) !void {
    const caller = ctx.fact orelse return;
    try self.work.facts.arity(caller, ctx.formal_parameters, try types.ofParameters(self, ctx));
    var shape = parameterShape(self, ctx);
    const written = if (ctx.name) |name| name.text(self.source) else "";
    const named_like_type = self.tables.factory_functions_share_type_name and written.len > 0 and std.ascii.isUpper(written[0]);
    shape.shadowed = named_like_type or self.index.marks(ctx.node, self.checker.compiled.id("function.receiver"));
    self.work.facts.shape(caller, shape);
    if (ctx.family != .function) assert.panic("{s}: resolving the calls of {f}, which is a {t}, not a function; call resolveBareCalls() only from closeFunction()", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    const reach: facts_module.Reach = if (self.tables.methods_need_receiver) .functions else .any;
    const locals = self.s.locals.items();
    const calls = self.s.bare_calls.items();
    if (ctx.owned_start > calls.len or ctx.owned_start > locals.len) assert.panic("{s}: {f} owns calls and locals from {d}, but only {d} calls and {d} locals are recorded; open() must set owned_start from those lists' lengths when the function opens", .{ self.work.facts.path, ctx.node.where(), ctx.owned_start, calls.len, locals.len });
    outer: for (calls[ctx.owned_start..]) |call| {
        if (call.owner != ctx.serial) continue;
        for (locals[ctx.owned_start..]) |local| {
            if (local.owner == ctx.serial and check.sameText(local.text, call.text)) continue :outer;
        }
        try self.work.facts.call(.{ .caller = caller, .callee = call.text, .reach = reach, .arguments = call.arguments, .types = call.types });
    }
}
