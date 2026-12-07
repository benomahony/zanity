//! Which captures the checks read, and turning off the query patterns that capture none of them.
//! A language's queries include textobject patterns written for editors, such as `@block.inner`;
//! left on, the query engine tracks every one through every file for captures nothing looks at.

const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");

/// Capture families read whole, besides each `Family`: a capture in one of these, with any part, is read.
pub const read_families = [_][]const u8{ "finding", "unless", "name", "local.definition", "type", "import", "layout" };

/// Captures outside those families read by their full name, through `Compiled.id`;
/// architecture_test.zig checks every name the code looks up is read.
pub const looked_up = [_][]const u8{
    // walk.recordSignaturePart() reads only these parts: the textobject queries' @parameter.inner and
    // @parameter.outer select each table field or argument for editors and cost Lua's
    // vim/filetype.lua seconds to match.
    "parameter.name",
    "parameter.type",
    "parameter.field",
    "abstraction.name",
    "unit.prefix",
    "arith.difference",
    "array-exposure.view",
    "array-exposure.readonly",
    "array-exposure.reference",
    "array-exposure.storage",
    "async.name",
    "binding.handed_off",
    "binding.name",
    "binding.value",
    "catch.swallowed",
    "call.discarded",
    "call.context_discarded",
    "call.handed_off",
    "call.handler",
    "route.handler",
    "literal.fixed_bytes",
    "span.start",
    "call.paired",
    "chain.link",
    "comment.outer",
    "compare.equal",
    "opaque.key",
    "opaque.left",
    "opaque.negated",
    "opaque.right",
    "compare.non_negative",
    "compare.not_null",
    "compare.subject",
    "compare.value",
    "decision.point",
    "declaration.barrier",
    "declaration.block",
    "declaration.effect",
    "declaration.exit",
    "declaration.name",
    "declaration.outer",
    "double.behaviour",
    "double.branch",
    "double.construct",
    "double.named",
    "double.reference",
    "browser.opener",
    "http.endpoint",
    "http.destination",
    "http.header_item",
    "http.header_name",
    "http.header_value",
    "http.redirect_options",
    "http.html_response",
    "http.options",
    "integer.zero",
    "log.arguments",
    "log.message",
    "error.message",
    "expression.conditional",
    "expression.path",
    "expression.repeatable",
    "expression.returned",
    "flow.exit",
    "guard.condition",
    "guard.outer",
    "proof.assert",
    "proof.panic",
    "proof.unstable",
    "proof.operand",
    "logic.and",
    "logic.failure",
    "logic.group",
    "logic.not",
    "logic.or",
    "logic.relation",
    "typecheck.outer",
    "typecheck.subject",
    "typecheck.type",
    "typecheck.typeof",
    "typecheck.probe",
    "conversion.string",
    "conversion.callee",
    "conversion.unresolved",
    "length.read",
    "length.receiver",
    "length.source",
    "value.binding",
    "implementation.base",
    "builtin.terminator",
    "literal.collection",
    "literal.constant",
    "literal.falsy",
    "literal.none",
    "literal.string",
    "literal.true",
    "member.field",
    "module.syntax",
    "reference.field",
    "reference.held",
    "reference.key",
    "reference.name",
    "reference.self",
    "reference.text",
    "reference.passed",
    "storage.read",
    "function.not_test",
    "local.reference",
    "local.scope",
    "method.override",
    "string.built",
    "sql.binding",
    "sql.format",
    "sql.initializer",
    "string.format",
    "visibility.public",
    "write.target",
};

/// Whether any check reads captures named `name`. Captures starting with `_` only feed predicates.
pub fn reads(name: captures.Name) bool {
    if (name.full.len == 0) assert.panic("asked whether checks read a capture with no name; every capture in the .scm files is named", .{});
    if (name.full[0] == '_') return false;
    if (std.meta.stringToEnum(captures.Family, name.family) != null) return true;
    for (read_families) |family| if (std.mem.eql(u8, name.family, family)) return true;
    for (looked_up) |full| if (std.mem.eql(u8, name.full, full)) return true;
    if (name.family.len > name.full.len) assert.panic("capture '{s}' has the family '{s}', longer than its name; Compiled splits the family off the name", .{ name.full, name.family });
    return false;
}

/// Keep the layout captures their consumers still need when padding is off.
fn readsWithPadding(name: captures.Name, padding: bool, receiver_fields: bool) bool {
    if (name.full.len == 0) assert.panic("a query gave its capture no name; use the compiled capture table", .{});
    if (name.family.len > name.full.len) assert.panic("capture family {s} exceeds the full name {s}", .{ name.family, name.full });
    if (!padding and std.mem.eql(u8, name.family, "layout")) {
        const padding_parts = [_][]const u8{ "struct", "unknown", "skip" };
        for (padding_parts) |part| if (std.mem.eql(u8, name.part, part)) return false;
        const field_part = std.mem.eql(u8, name.part, "member") or std.mem.eql(u8, name.part, "field");
        if (field_part) return receiver_fields;
    }
    return reads(name);
}

/// Turns off the patterns that capture nothing a check reads, such as the textobject queries'
/// `@block.inner`, which editors use and zanity doesn't: the query engine then never tracks them.
pub fn disableUnread(query: *ts.Query, compiled: captures.Compiled, padding: bool) u32 {
    // Typed receiver lookup needs member/type captures when the language names aggregates
    // (Zig); its HTTP and allocation checks do not depend on padded-struct being enabled.
    const receiver_fields = compiled.has("layout.named_aggregate");
    const patterns = ts.ts_query_pattern_count(query);
    var disabled: u32 = 0;
    for (0..patterns) |pattern| {
        const read = for (compiled.names, 0..) |name, capture| {
            if (ts.ts_query_capture_quantifier_for_id(query, @intCast(pattern), @intCast(capture)) != .zero and readsWithPadding(name, padding, receiver_fields)) break true;
        } else false;
        if (read) continue;
        ts.ts_query_disable_pattern(query, @intCast(pattern));
        disabled += 1;
    }
    if (disabled > patterns) assert.panic("disabled {d} of {d} patterns; disableUnread() turns each off at most once", .{ disabled, patterns });
    if (disabled == patterns) assert.panic("every one of the {d} patterns captures only what no check reads; add the families the checks read to read_families or looked_up", .{patterns});
    return disabled;
}
