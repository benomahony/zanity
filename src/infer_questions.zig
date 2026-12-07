//! Which of --infer's questions a unit is asked: those that apply to its kind, less those a
//! deterministic check already settled inside it.
const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");
const facts = @import("facts.zig");
const strings = @import("strings.zig");
const Unit = facts.Unit;
const Finding = facts.Finding;

/// Whether a question about `asks` applies to the unit: the error-message questions to functions
/// that report errors, the function questions to production functions and test support, the
/// fixture questions to non-test functions in test files, and the test questions to tests.
pub fn asked(asks: rules.Asks, unit: *const Unit) bool {
    if (unit.name.len == 0) assert.panic("{s}: a unit has no name; facts.unit() records the function's or test's name", .{unit.path});
    const fixture = unit.kind == .fixture;
    const function = unit.kind == .function or fixture;
    const applies = switch (asks) {
        .errors => function and unit.reports_error,
        .function => function,
        .fixture => fixture,
        .@"test" => unit.kind == .@"test",
        .setting => unit.kind == .setting,
        .project => unit.kind == .project,
        .cluster => unit.kind == .cluster,
        .file => unit.kind == .file,
    };
    if (applies and asks == .errors and !unit.reports_error) assert.panic("{s}: asking the error questions about '{s}', which reports no error; queue those questions only for units with reports_error set", .{ unit.path, unit.name });
    return applies;
}

/// Whether a deterministic check already reported `rule`, or a rule that settles its question,
/// inside the unit, so asking is wasted.
pub fn decided(settled: []const Finding, unit: *const Unit, rule: *const rules.Rule) bool {
    if (unit.end_line < unit.line) assert.panic("{s}: '{s}' ends on line {d}, before it starts on {d}; facts.unit() must record the function's first line before its last", .{ unit.path, unit.name, unit.end_line + 1, unit.line + 1 });
    const found = for (settled) |f| {
        if (!std.mem.eql(u8, f.path, unit.path) or f.line < unit.line or f.line > unit.end_line) continue;
        if ((!rule.repeat_on_partial and std.mem.eql(u8, f.rule, rule.name)) or strings.contains(rule.settled_by, f.rule)) break true;
    } else false;
    if (found and settled.len == 0) assert.panic("found a {s} finding among no findings; decided() must search only the findings added for this unit", .{rule.name});
    return found;
}
