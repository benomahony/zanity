//! Why each rule matters and how to satisfy it, read from explanations.md: what goes wrong, how to
//! show the rule that correct code is correct, and files the rule reports beside the same files fixed.
const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");

const document = @embedFile("explanations.md");
const heading = "\n## ";
const fence = "```";

pub const Explanation = struct {
    /// What happens when the finding is left alone.
    consequence: []const u8,
    /// The change that shows the rule that correct code is correct.
    already_right: []const u8,
    /// Files the rule reports, each a fenced block named by its path; empty when no short example can show it.
    reported: []const u8 = "",
    /// The same files after the fix.
    fixed: []const u8 = "",
};

pub const Example = struct { path: []const u8, code: []const u8 };

/// Steps through the files of an example.
pub const Examples = struct {
    rest: []const u8,

    pub fn next(self: *Examples) ?Example {
        const open = std.mem.indexOf(u8, self.rest, fence) orelse return null;
        const line_end = std.mem.indexOfScalarPos(u8, self.rest, open, '\n') orelse assert.panic("an example's fence has no line after it: '{s}'; write the code under it in explanations.md", .{self.rest[open..]});
        const close = std.mem.indexOfPos(u8, self.rest, line_end, "\n" ++ fence) orelse assert.panic("the example opened by '{s}' is never closed; end it with a fence in explanations.md", .{self.rest[open..line_end]});
        const example: Example = .{ .path = self.rest[open + fence.len .. line_end], .code = self.rest[line_end + 1 .. close + 1] };
        if (example.path.len == 0) assert.panic("an example names no file; write its path after the opening fence in explanations.md, before '{s}'", .{example.code});
        const before = self.rest.len;
        self.rest = self.rest[close + 1 + fence.len ..];
        if (self.rest.len >= before) assert.panic("stepping past the example {s} left as much text as before it", .{example.path});
        return example;
    }
};

/// What explanations.md says about `rule`, or null for one it leaves out, as it does the questions
/// asked of a model.
pub fn explanationOf(rule: []const u8) ?Explanation {
    if (rule.len == 0) assert.panic("looked up the explanation of a rule with no name; pass a name from rules.all", .{});
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, document, from, heading)) |at| {
        const start = at + heading.len;
        const line_end = std.mem.indexOfScalarPos(u8, document, start, '\n') orelse document.len;
        if (line_end == start) assert.panic("a heading at byte {d} of explanations.md names no rule", .{at});
        from = line_end;
        if (!std.mem.eql(u8, document[start..line_end], rule)) continue;
        const end = std.mem.indexOfPos(u8, document, line_end, heading) orelse document.len;
        return parse(document[line_end..end]);
    }
    return null;
}

fn parse(section: []const u8) Explanation {
    const body, const files = cut(section, "\nReported:\n");
    const consequence, const already_right = cut(body, "\nRight: ");
    if (consequence.len == 0 or already_right.len == 0) assert.panic("a section of explanations.md needs what goes wrong and a 'Right: ' paragraph; it has '{s}'", .{body});
    const reported, const fixed = cut(files, "\nFixed:\n");
    if ((reported.len == 0) != (fixed.len == 0)) assert.panic("an example in explanations.md needs both 'Reported:' and 'Fixed:' files; it has '{s}'", .{files});
    return .{ .consequence = consequence, .already_right = already_right, .reported = reported, .fixed = fixed };
}

/// The trimmed text before and after `mark`; nothing after it when `mark` is absent.
fn cut(text: []const u8, mark: []const u8) struct { []const u8, []const u8 } {
    if (mark.len == 0) assert.panic("cutting '{s}' at an empty mark", .{text});
    const at = std.mem.indexOf(u8, text, mark) orelse return .{ std.mem.trim(u8, text, " \n"), "" };
    const after = std.mem.trim(u8, text[at + mark.len ..], " \n");
    if (after.len == 0) assert.panic("nothing follows '{s}' in explanations.md", .{std.mem.trim(u8, mark, "\n")});
    return .{ std.mem.trim(u8, text[0..at], " \n"), after };
}

/// Rules an example can't show: they need a long file, an embeddings server or measured times.
const without_example = [_][]const u8{ "long-test", "undocumented-test", "long-function", "extractable-block", "complex-function", "long-file", "oversized-file", "slow-test", "near-synonym", "context-outlier", "semantic-coupling", "intent-mismatch", "term-meaning" };

fn lacksExample(rule: []const u8) bool {
    if (rule.len == 0) assert.panic("asked whether a rule with no name lacks an example", .{});
    for (without_example) |name| if (std.mem.eql(u8, name, rule)) {
        if (rules.find(name) == null) assert.panic("without_example names '{s}', which is not a rule", .{name});
        return true;
    };
    return false;
}

test "every rule found in the code has an explanation, and an example unless none can show it" {
    var explained: usize = 0;
    for (rules.all) |rule| {
        const found = explanationOf(rule.name);
        if (rule.question.len > 0) {
            try std.testing.expectEqual(null, found);
            continue;
        }
        const explanation = found orelse {
            std.debug.print("\n{s} has no section in src/explanations.md; say what goes wrong and how correct code can show it is correct\n", .{rule.name});
            return error.MissingExplanation;
        };
        explained += 1;
        if ((explanation.reported.len == 0) != lacksExample(rule.name)) std.debug.print("\n{s} needs an example in src/explanations.md, or a place in without_example\n", .{rule.name});
        try std.testing.expectEqual(lacksExample(rule.name), explanation.reported.len == 0);
    }
    try std.testing.expectEqual(explained, std.mem.count(u8, document, heading));
}

test "an example gives each file's path and code" {
    var files: Examples = .{ .rest = "```a.py\nx = 1\n```\n```b/c.py\ny = 2\n```" };
    const first = files.next().?;
    try std.testing.expectEqualStrings("a.py", first.path);
    try std.testing.expectEqualStrings("x = 1\n", first.code);
    try std.testing.expectEqualStrings("b/c.py", files.next().?.path);
    try std.testing.expectEqual(null, files.next());
}
