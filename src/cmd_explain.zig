//! `zanity explain`: what a rule detects, what goes wrong if it is ignored, and the edit that
//! satisfies it, including when the code it reports is already correct.
const std = @import("std");
const assert = @import("assert.zig");
const zclig = @import("zclig");
const check_paths = @import("check_paths.zig");
const explanations = @import("explanations.zig");
const report = @import("report.zig");
const rules = @import("rules.zig");
const workspace = @import("workspace.zig");
const console = workspace.console;

/// Rules explained in one run, or listed: every built-in one and as many again of a project's own.
const max_rows = 2 * rules.all.len;
const max_pasted_lines = 200;

pub const ExplainOptions = struct { rules: []const []const u8 = &.{} };

pub const ExplainRow = struct {
    rule: []const u8,
    severity: []const u8,
    selection: []const u8,
    detects: []const u8,
    limit: []const u8,
    question: []const u8,
    consequence: []const u8,
    fix: []const u8,
    fixable: bool,
    already_right: []const u8,
    reported: []const u8,
    fixed: []const u8,
    check: []const u8,
};

var rows: [max_rows]ExplainRow = undefined;

pub fn runExplain(ctx: *zclig.Context, options: ExplainOptions) ![]const ExplainRow {
    const ws = workspace.workspaceOf(ctx);
    // A project's own questions are rules too, so a finding from one can be explained.
    const settings = try check_paths.loadSettings(ctx, ws, std.heap.page_allocator);
    rules.useProjectQuestions(settings.questionRules());
    defer rules.useProjectQuestions(&.{});
    if (!ctx.chose_format) ctx.format = .human;
    if (options.rules.len > max_rows) return ctx.fail(.usage, "zanity explain was given too many rules.", "Run it without a rule to list them all.");
    if (options.rules.len == 0) {
        for (rules.all, rows[0..rules.all.len]) |rule, *row| row.* = try explain(&ws.text, rule);
        return rows[0..rules.all.len];
    }
    for (options.rules, rows[0..options.rules.len]) |name, *row| {
        const rule = if (name.len == 0) null else rules.find(name);
        row.* = try explain(&ws.text, rule orelse return ctx.fail(.usage, try ws.text.format("Unknown rule '{s}'.", .{name}), "Pass the name a finding shows in brackets, such as zanity explain swallowed-error, or no name to list every rule."));
    }
    const found = rows[0..options.rules.len];
    if (found[0].rule.len == 0) assert.panic("explained '{s}' as a rule with no name; every rule has one", .{options.rules[0]});
    if (found[0].fix.len == 0) assert.panic("{s} has no advice to explain; give its Rule definition an .advice", .{found[0].rule});
    return found;
}

fn explain(text: anytype, rule: rules.Rule) !ExplainRow {
    if (rule.name.len == 0) assert.panic("explaining a rule with no name (advice: '{s}')", .{rule.advice});
    const asked = rule.question.len > 0;
    const semantic = std.mem.startsWith(u8, rule.description, "With --semantic");
    const explanation = explanations.explanationOf(rule.name) orelse explanations.Explanation{ .consequence = "", .already_right = if (asked) judgedAlone(rule) else "" };
    if (explanation.already_right.len == 0) assert.panic("{s} has no explanation; add its section to src/explanations.md", .{rule.name});
    return .{
        .rule = rule.name,
        .severity = report.severityLabel(rule.severity),
        .selection = rules.tier_descriptions.get(rule.tier),
        .detects = if (rule.description.len > 0) rule.description else rule.judgement,
        .limit = limitOf(rule.name),
        .question = rule.question,
        .consequence = explanation.consequence,
        .fix = rule.advice,
        .fixable = rule.fixable,
        .already_right = explanation.already_right,
        .reported = explanation.reported,
        .fixed = explanation.fixed,
        .check = try text.format("zanity check . --rules {s}{s} --fail-on warning", .{ rule.name, if (asked) " --infer" else if (semantic) " --semantic" else "" }),
    };
}

/// How to answer a model that judged correct code wrong: it read only the unit it was shown.
fn judgedAlone(rule: rules.Rule) []const u8 {
    if (rule.question.len == 0) assert.panic("{s} asks a model nothing, so its explanation belongs in src/explanations.md", .{rule.name});
    const answer = switch (rule.asks) {
        .errors, .function => "A model answered this from the function's own source, so a guarantee kept elsewhere is one it could not see. Move that guarantee into the function: check the value, use a type that rules the problem out, or handle the case.",
        .fixture, .@"test" => "A model answered this from the test code it was shown, so what makes the code right has to be visible there. Put it in the name, the set-up or the assertion.",
        .setting, .project => "A model answered this from the project's configuration files, so a safeguard kept elsewhere is one it could not see. Put the safeguard in the file, next to the setting.",
        .cluster => "A model compared code of the same shape. If the copies must differ, name each for its difference; if not, keep one and call it from the others.",
        .file => "A model answered this from the file it was shown. Make what the file is for clear from its names and what it exports, and move out what doesn't belong.",
    };
    if (answer.len == 0) assert.panic("no answer for a model asked about a {t}", .{rule.asks});
    return answer;
}

fn limitOf(name: []const u8) []const u8 {
    const limits = [_]struct { []const u8, []const u8 }{
        .{ "long-function", std.fmt.comptimePrint("{d} lines of code", .{rules.max_function_lines}) },
        .{ "long-test", std.fmt.comptimePrint("fewer than {d} lines of code", .{rules.max_test_lines}) },
        .{ "long-file", std.fmt.comptimePrint("{d} lines of code", .{rules.max_file_lines}) },
        .{ "assertion-density", std.fmt.comptimePrint("at least {d} assertions in each function that can fail", .{rules.min_asserts_per_function}) },
        .{ "long-parameter-list", std.fmt.comptimePrint("{d} parameters", .{rules.max_parameters}) },
        .{ "deep-nesting", std.fmt.comptimePrint("{d} levels", .{rules.max_nesting}) },
        .{ "complex-function", std.fmt.comptimePrint("a cyclomatic complexity of {d}", .{rules.max_complexity}) },
        .{ "eager-test", std.fmt.comptimePrint("{d} checks", .{rules.max_test_checks}) },
    };
    if (name.len == 0) assert.panic("looked up the limit of a rule with no name", .{});
    for (limits) |limit| if (std.mem.eql(u8, limit[0], name)) {
        if (rules.find(name) == null) assert.panic("limitOf() has a limit for '{s}', which is not a rule", .{name});
        return limit[1];
    };
    return "";
}

pub fn renderExplain(ctx: *zclig.Context, found: []const ExplainRow) !void {
    const out = console(ctx, ctx.runtime.out);
    if (found.len == 0) assert.panic("explaining no rules; runExplain() returns the ones named, or all of them", .{});
    if (found.len > max_rows) assert.panic("explaining {d} rules in room for {d}", .{ found.len, max_rows });
    if (found.len == rules.all.len) {
        for (found) |row| try out.writer.print("{s} [{s}]: {s}\n", .{ row.rule, row.severity, row.detects });
        return;
    }
    for (found, 0..) |row, i| {
        if (i > 0) try out.writer.writeByte('\n');
        try renderOne(out, row);
    }
}

fn renderOne(out: anytype, row: ExplainRow) !void {
    if (row.rule.len == 0) assert.panic("rendering an explanation of no rule", .{});
    if (row.check.len == 0) assert.panic("{s} has no command to check it with; explain() writes one", .{row.rule});
    const w = out.writer;
    try out.styled(row.rule, .{ .bold = true });
    try w.print(" [{s}], {s}\n\n{s}\n", .{ row.severity, row.selection, row.detects });
    if (row.limit.len > 0) try w.print("Limit: {s}.\n", .{row.limit});
    if (row.question.len > 0) try w.print("The model is asked: {s}\n", .{row.question});
    if (row.consequence.len > 0) try w.print("\nWhat goes wrong: {s}\n", .{row.consequence});
    try w.print("\nFix it: {s}{s}\n", .{ row.fix, if (row.fixable) " zanity check --fix can make some of these edits." else "" });
    try w.print(
        \\
        \\If it looks like a false positive, still make an edit. zanity sees only the code, so the code has to show that it is right, and changing it is quicker than arguing. The next reader will have the same doubt.
        \\{s}
        \\Don't suppress the finding, disable the rule or exclude the file: that hides the next real one too.
        \\
    , .{row.already_right});
    try renderFiles(w, "Reported", row.reported);
    try renderFiles(w, "Fixed", row.fixed);
    try w.print("\nThen check it: {s}\n", .{row.check});
}

fn renderFiles(w: *std.Io.Writer, title: []const u8, text: []const u8) !void {
    if (title.len == 0) assert.panic("rendering example files with no title above them", .{});
    var files: explanations.Examples = .{ .rest = text };
    while (files.next()) |file| {
        try w.print("\n{s}, {s}:\n", .{ title, file.path });
        if (std.mem.count(u8, file.code, "\n") > max_pasted_lines) assert.panic("the example {s} is over {d} lines; shorten it in src/explanations.md", .{ file.path, max_pasted_lines });
        var lines = std.mem.splitScalar(u8, std.mem.trimEnd(u8, file.code, "\n"), '\n');
        while (lines.next()) |line| try w.print("{s}{s}\n", .{ if (line.len > 0) "    " else "", line });
    }
}
