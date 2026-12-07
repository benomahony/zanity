//! `zanity init`: a zanity.toml with every setting written out and explained, so a project can
//! start from the whole picture and delete what it doesn't need. Like the schema, it is written
//! from the rules and limits in the code, so it never offers a setting or rule zanity lacks.
//! `zanity init --minimal` writes only the settings themselves, with no notes and no rule list.
const std = @import("std");
const assert = @import("assert.zig");
const rules = @import("rules.zig");
const config = @import("config.zig");
const infer = @import("infer.zig");
const infer_settings = @import("infer_settings.zig");
const schema = @import("schema.zig");

/// Directories that usually hold code a project doesn't own or keeps wrong on purpose.
pub const usual_excludes = [_][]const u8{ "vendor", "third_party", "external", "testdata", "tests/fixtures", "test/fixtures", "tests/data", "fixtures" };

/// What `zanity init` found in the project, for the notes and the excludes it turns on.
pub const Project = struct {
    /// Files per language, as `adapters.all` orders the languages.
    languages: []const Count,
    /// The entries of `usual_excludes` that exist in the project.
    present: []const []const u8,
    /// Write only the settings, without the notes and the list of every rule.
    minimal: bool = false,

    pub const Count = struct { name: []const u8, files: usize };
};

/// Writes the whole zanity.toml: what applies to the whole project first, then the tables, and
/// the long list of rules last, below everything else.
pub fn renderConfig(w: *std.Io.Writer, project: Project) !void {
    if (project.present.len > usual_excludes.len) assert.panic("init found {d} usual excludes of {d}; pass only entries of init.usual_excludes that exist", .{ project.present.len, usual_excludes.len });
    if (rules.all.len == 0) assert.panic("rules.all is empty, so zanity init would list no rules; add the rules back to src/rules.zig", .{});
    if (project.minimal) return renderMinimal(w, project.present);
    try w.print(
        \\#:schema {s}
        \\# zanity's settings for this project. Every line is optional: delete what you don't need.
        \\# The first line lets TOML language servers complete and check this file as you type.
        \\
    , .{schema.url});
    try renderFound(w, project);
    try w.writeAll(
        \\
        \\# Paths zanity never checks, in .gitignore syntax, relative to this file. It already skips what
        \\# .gitignore ignores, dot directories and build output.
        \\
    );
    try renderExcludes(w, project.present);
    try renderInferTemplate(w);
    try w.writeAll(
        \\
        \\# Compare what names, docstrings and bodies mean using embeddings. Start a local embeddings
        \\# server, then set enabled = true to run these checks without passing --semantic each time.
        \\[semantic]
        \\enabled = false
        \\
        \\[rules]
        \\# Which rules run. "all" is every rule, as `zanity check --production` runs; leave `select` out
        \\# to run only the defaults. `zanity check --rules a,b` overrides it for one run.
        \\select = ["all"]
        \\
        \\# Rules to switch off everywhere. Every rule is listed here, with its severity, when it runs,
        \\# and how to fix what it finds; uncomment the ones you don't want.
        \\disable = [
        \\
    );
    try renderRuleList(w);
    try w.writeAll("]\n");
}

/// Only the settings init chooses: the schema line, the excludes it found, and every rule.
fn renderMinimal(w: *std.Io.Writer, present: []const []const u8) !void {
    if (present.len > usual_excludes.len) assert.panic("{d} excludes found of {d} candidates; pass only entries of init.usual_excludes", .{ present.len, usual_excludes.len });
    const before = w.end;
    try w.print("#:schema {s}\n", .{schema.url});
    if (present.len > 0) try renderExcludeList(w, present);
    try w.writeAll("\n[rules]\nselect = [\"all\"]\ndisable = []\n");
    if (w.end <= before) assert.panic("zanity init --minimal left the writer at byte {d}, where it started at {d}", .{ w.end, before });
}

fn renderFound(w: *std.Io.Writer, project: Project) !void {
    if (project.languages.len == 0) assert.panic("zanity init passed no language counts; pass one per language in adapters.all, even when it has no files", .{});
    var total: usize = 0;
    for (project.languages) |language| total += language.files;
    if (total == 0) {
        try w.writeAll("#\n# zanity init found no files in a language zanity checks; it checks Python, Zig, Go,\n# TypeScript, Rust, Java, C#, Swift and Lua.\n");
        return;
    }
    try w.writeAll("#\n# zanity init found");
    var shown: usize = 0;
    for (project.languages) |language| {
        if (language.files == 0) continue;
        try w.print("{s} {d} {s} {s}", .{ if (shown == 0) "" else ",", language.files, language.name, if (language.files == 1) "file" else "files" });
        shown += 1;
    }
    try w.writeAll(".\n");
    if (shown > project.languages.len) assert.panic("init listed {d} languages of {d}; renderFound() must list each language once", .{ shown, project.languages.len });
}

/// One commented line per rule written in src/rules.zig, `#   "name",  # severity, when it runs.
/// advice`, then one for the catalogue questions together.
fn renderRuleList(w: *std.Io.Writer) !void {
    var widest: usize = 0;
    for (rules.core) |rule| widest = @max(widest, rule.name.len);
    for (rules.core) |rule| {
        if (rule.advice.len == 0) assert.panic("rule {s} has no advice for zanity init to show; give it an .advice in src/rules.zig", .{rule.name});
        try w.print("  # \"{s}\",", .{rule.name});
        try w.splatByteAll(' ', widest - rule.name.len + 1);
        try w.print("# {t}, {s}. {s}\n", .{ rule.severity, rules.tier_descriptions.get(rule.tier), rule.advice });
    }
    if (widest == 0) assert.panic("every rule in rules.all has an empty name; give each a .name in src/rules.zig", .{});
    try w.print("  # ...and {d} catalogue questions, named for their family such as \"cwe-89\" or \"ext-distributed-001\", that --infer asks about each function, file or the project's build files; select or disable them by name like any rule.\n", .{rules.catalogue.questions.len});
}

fn renderExcludes(w: *std.Io.Writer, present: []const []const u8) !void {
    if (present.len > usual_excludes.len) assert.panic("{d} excludes found of {d} candidates; pass only entries of init.usual_excludes", .{ present.len, usual_excludes.len });
    if (present.len == 0) {
        try w.writeAll("# exclude = [\"vendor/\", \"tests/fixtures/\"]\n");
        return;
    }
    const before = w.end;
    try w.writeAll("# zanity init turned on the ones below that exist in this project.\n");
    try renderExcludeList(w, present);
    if (w.end <= before) assert.panic("listing {d} excludes left the writer at byte {d}, where it started", .{ present.len, before });
}

fn renderExcludeList(w: *std.Io.Writer, present: []const []const u8) !void {
    if (present.len == 0) assert.panic("writing an exclude list with nothing in it; write the commented example instead", .{});
    try w.writeAll("exclude = [");
    for (present, 0..) |dir, i| try w.print("{s}\"{s}/\"", .{ if (i == 0) "" else ", ", dir });
    try w.writeAll("]\n");
    if (present[0].len == 0) assert.panic("an empty directory name reached the excludes; init must pass only entries of usual_excludes", .{});
}

/// One [infer] setting as zanity init writes it: its note and range as a comment, then the
/// setting, commented out unless its default is one a person usually changes. TOML has no
/// separators between settings, so which one is last doesn't matter.
fn writeTemplateSetting(w: *std.Io.Writer, setting: infer_settings.InferSetting, _: bool) anyerror!void {
    if (setting.example.len == 0) assert.panic("[infer] {s} has no example; zanity init shows one for every setting", .{setting.key});
    if (std.mem.indexOfScalar(u8, setting.note, '\n') != null) assert.panic("the note for [infer] {s} spans lines, but zanity init writes it as one comment", .{setting.key});
    try w.print("# {s}{s}{s}\n{s}{s} = {s}\n", .{ setting.note, if (setting.range.len > 0) " " else "", setting.range, if (setting.written) "" else "# ", setting.key, setting.example });
}

/// The [infer] table zanity init writes, then commented examples of [paths] and [vocabulary], as
/// TOML a person edits. schema.zig describes the same settings for editors as JSON.
fn renderInferTemplate(w: *std.Io.Writer) !void {
    if (!(infer.default_threshold > 0 and infer.default_threshold <= 1)) assert.panic("infer.default_threshold is {d}, outside (0, 1]; set it between 0 and 1 in src/infer.zig", .{infer.default_threshold});
    if (infer.default_concurrency > config.max_concurrency) assert.panic("the default concurrency {d} is above the most config allows, {d}; lower infer.default_concurrency or raise config.max_concurrency", .{ infer.default_concurrency, config.max_concurrency });
    try w.writeAll(
        \\
        \\# `zanity check --infer` also asks a decision model what code structure can't settle, such
        \\# as whether an error message misleads. It sends only the source of the functions it asks
        \\# about, and caches every answer. By default it asks TypeSafe's Jev, which needs
        \\# TYPESAFE_API_KEY; any other System One server works, such as Kev on your own machine.
        \\[infer]
        \\
    );
    try infer_settings.writeInferSettings(w, writeTemplateSetting);
    try w.writeAll(
        \\
        \\# Rules that don't report in some files, one table per pattern (.gitignore syntax, relative
        \\# to this file). For example, end-to-end tests are meant to start processes and read files:
        \\# [paths."tests/e2e/"]
        \\# disable = ["process-in-test", "filesystem-in-test", "network-in-test"]
        \\
        \\# The project's words for things. Names that use a banned word, or an alias of a word the
        \\# project settled on, are reported. Domains and contexts carry their own words; a context
        \\# applies after a domain, and a definition can share its name with one in another context.
        \\# [vocabulary]
        \\# forbidden = ["util", "manager"]
        \\#
        \\# [vocabulary.synonyms]
        \\# customer = ["client", "user"]
        \\#
        \\# [contexts.billing]
        \\# include = ["src/billing/**"]
        \\# forbidden = ["discount"]
        \\#
        \\# [contexts.billing.synonyms]
        \\# invoice = ["bill", "statement"]
        \\
    );
}
