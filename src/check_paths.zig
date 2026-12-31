//! Checking the paths a `zanity check` run names: reading its settings, choosing its rules,
//! checking each file and then the project, and applying fixes. A one-shot check and --watch
//! both run it.
const std = @import("std");
const collect = @import("collect.zig").collect;
const assert = @import("assert.zig");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const zclig = @import("zclig");
const strings = @import("strings.zig");
const batch = @import("batch.zig");
const rules = @import("rules.zig");
const report = @import("report.zig");
const report_totals = @import("report_totals.zig");
const naming = @import("naming.zig");
const graph = @import("graph.zig");
const parameters = @import("parameters.zig");
const structure = @import("structure.zig");
const vocabulary = @import("vocabulary.zig");
const project = @import("project.zig");
const memory = @import("memory.zig");
const infer = @import("infer.zig");
const infer_report = @import("infer_report.zig");
const embed = @import("embed.zig");
const semantic = @import("semantic.zig");
const semantic_judge = @import("semantic_judge.zig");
const store = @import("store.zig");
const store_failure = @import("store_failure.zig");
const language = @import("language.zig");
const Live = @import("live.zig").Live;
const config = @import("config.zig");
const config_file = @import("config_file.zig");
const fix_file = @import("fix_file.zig");
const CheckOptions = triage.CheckOptions;
const triage = @import("triage.zig");
const limit_settings = @import("limit_settings.zig");
const baseline = @import("baseline.zig");
const run_cache = @import("run_cache.zig");
const workspace = @import("workspace.zig");
const Workspace = workspace.Workspace;
const Finding = @import("facts.zig").Finding;
const console = workspace.console;

/// What the [limits] setting for a cached analysis says it covers.
const analysis_room = "bytes in one file's cached analysis";

/// Reads zanity.toml, opens the cache, and applies the file's excludes to the walk.
pub fn loadSettings(ctx: *zclig.Context, ws: *Workspace, gpa: Allocator) !config.Config {
    const settings = config_file.initConfig(gpa, ws.io) catch |e| switch (e) {
        error.InvalidConfig => return ctx.fail(.usage, config.lastConfigProblem(), "Fix the project configuration before running the check again."),
        else => return e,
    };
    if (ws.environ) |environ| {
        if (ws.source_cache == null) ws.source_cache = store.Store.initStore(std.heap.page_allocator, ws.io, environ, ws.limits.store_bytes) catch null;
    }
    const before = ws.ignore.mark();
    for (settings.excludes()) |glob| try ws.ignore.exclude(settings.dir, glob);
    const after = ws.ignore.mark();
    if (after.patterns < before.patterns + settings.excludes().len) assert.panic("{d} excludes in zanity.toml added {d} ignore patterns; exclude() adds one per pattern", .{ settings.excludes().len, after.patterns - before.patterns });
    if (settings.rules) |chosen| if (chosen.len == 0) assert.panic("zanity.toml selected no rules; the reader must reject an empty select", .{});
    if (settings.strict_line > 0) try deprecated(ctx, try ws.text.format("{s}:{d}: 'strict' is deprecated and runs every rule, as \"all\" does; write \"all\" instead.", .{ config.file_name, settings.strict_line }));
    return settings;
}

/// Refuses a --rule that names no rule a finding carries, which would otherwise filter every
/// finding out and report a clean page; an alias is refused with the name it stands for.
pub fn requireReportedRule(ctx: *zclig.Context, ws: *Workspace, rule: ?[]const u8, questions: []const rules.Rule) !void {
    const text = &ws.text;
    if (text.used > text.buffer.len) assert.panic("rule check text used {d} exceeds capacity; write to ws.text only through its copy() and format()", .{text.used});
    for (questions) |question| if (question.name.len == 0) assert.panic("a question from zanity.toml has no name; the reader names each from its table", .{});
    const name = rule orelse return;
    if (name.len == 0) return ctx.fail(.usage, "--rule needs a rule name.", "Pass the name a finding shows in brackets, such as --rule assertion-message.");
    for (questions) |question| if (std.mem.eql(u8, question.name, name)) return;
    const found = rules.find(name) orelse return ctx.fail(.usage, try text.format("Unknown rule '{s}' for --rule.", .{name}), "Pass the name a finding shows in brackets, such as --rule assertion-message.");
    if (std.mem.eql(u8, found.name, name)) return;
    return ctx.fail(.usage, try text.format("'{s}' is an alias of {s}; --rule matches the name a finding shows, so pass {s}.", .{ name, found.name, found.name }), "Aliases select rules in --rules; --rule filters findings by their exact name.");
}

pub fn parseRules(ctx: *zclig.Context, ws: *Workspace, list: []const u8) !rules.RuleSet {
    var set: rules.RuleSet = .{};
    var it = std.mem.tokenizeScalar(u8, list, ',');
    while (it.next()) |raw| {
        const code = std.mem.trim(u8, raw, " ");
        if (code.len == 0) continue;
        const strict = std.mem.eql(u8, code, "strict");
        if (strict) try deprecated(ctx, "zanity: --rules strict is deprecated and runs every rule; write --production or --rules all instead.");
        if (!set.includeNamed(if (strict) "all" else code)) {
            const start = ws.text.used;
            _ = try ws.text.copy("The rules are: all (every rule, as --production runs)");
            for (rules.all) |r| _ = try ws.text.format(" {s}", .{r.name});
            const hint = ws.text.buffer[start..ws.text.used];
            return ctx.fail(.usage, try ws.text.format("Unknown rule '{s}'.", .{code}), hint);
        }
    }
    if (set.len == 0) return ctx.fail(.usage, "--rules needs at least one rule.", "Pass a comma-separated list, such as --rules unbounded-loop,long-function, or --rules all.");
    if (set.len > std.mem.count(u8, list, ",") + 1 and std.mem.indexOf(u8, list, "all") == null) assert.panic("--rules '{s}' enabled {d} rules from {d} names; each name other than 'all' enables one rule, so check includeNamed()", .{ list, set.len, std.mem.count(u8, list, ",") + 1 });
    if (rules.find(set.names()[0]) == null) assert.panic("--rules '{s}' enabled '{s}', which is not a rule; parseRules() must add only rules that includeNamed() found", .{ list, set.names()[0] });
    return set;
}

fn checkTimings(ctx: *zclig.Context, ws: *Workspace, options: CheckOptions, selected: rules.RuleSet) !void {
    if (ws.source.len == 0) assert.panic("timing reports require the workspace source buffer", .{});
    if (selected.len == 0) assert.panic("timing checks require a rule selection", .{});
    const path = options.junit orelse return;
    const bytes = std.Io.Dir.cwd().readFile(ws.io, path, ws.source) catch |e|
        return ctx.fail(.io, try ws.text.format("Could not read JUnit report {s}: {t}.", .{ path, e }), "Generate a JUnit XML report with your test runner, then pass its path with --junit.");
    if (selected.enabled("slow-test")) @import("test_timings.zig").check(bytes, .{ .path = path, .threshold_ms = options.@"slow-test-ms" }, &ws.text, &ws.findings) catch |e|
        return ctx.fail(.usage, try ws.text.format("Could not parse JUnit report {s}: {t}.", .{ path, e }), "Use a JUnit XML report with finite, nonnegative testcase time attributes in seconds; DTDs are unsupported.");
}

/// Fails the command with what stopped checkPaths(), naming the limit or the error, so no error
/// reaches zclig unnamed.
pub fn failCheck(ctx: *zclig.Context, ws: *Workspace, err: anyerror) error{UserFailure} {
    if (err == error.UserFailure) return error.UserFailure;
    const limit = err == error.LimitExceeded;
    const exceeded = if (limit) memory.exceededLimit() else "";
    if (limit and exceeded.len == 0) assert.panic("checkPaths() stopped with error.{t} and limit name '{s}'; record which limit ran out before reporting it", .{ err, exceeded });
    const message = if (limit)
        std.fmt.bufPrint(&ws.failure, "This run has more {s} than zanity has room for.", .{exceeded})
    else
        std.fmt.bufPrint(&ws.failure, "zanity check stopped with error.{t}.", .{err});
    const text = message catch assert.panic("the message for error.{t} doesn't fit Workspace.failure's {d} bytes; make it shorter or the buffer larger", .{ err, ws.failure.len });
    const failed = if (limit)
        ctx.fail(.usage, text, limit_settings.adviceFor(exceeded) orelse "Check fewer files at once, or report it if the input is ordinary.")
    else
        ctx.fail(.internal, text, "Report it with the command and the repository it ran on.");
    if (ctx.failure == null) assert.panic("failing on error.{t} left no failure for zclig to report, so it would print its unnamed internal error; zclig.Context.fail() records one", .{err});
    return failed;
}

/// Fails the command when the machine can't reserve the room [limits] asks for.
pub fn failReserve(ctx: *zclig.Context) error{UserFailure} {
    if (ctx.failure != null) assert.panic("failing to reserve room after another failure; report the first", .{});
    const failed = ctx.fail(.usage, "Could not reserve room for the limits in use.", "Lower the ones raised under [limits] in zanity.toml.");
    if (ctx.failure == null) assert.panic("failing to reserve room left no failure for zclig to report", .{});
    return failed;
}

pub fn checkPaths(ctx: *zclig.Context, ws: *Workspace, options: CheckOptions, selected: rules.RuleSet) !report_totals.Counts {
    const paths = options.paths;
    if (paths.len == 0) assert.panic("check ran with no paths; zclig supplies '.' when none are given", .{});
    if (selected.len == 0) assert.panic("check ran with no rules selected; runCheck always selects at least one", .{});
    ws.started = .now(ws.io, .awake);
    for (paths) |path| try collect(ctx, ws, path);
    std.mem.sort([]const u8, ws.files.items(), {}, strings.lessThan);
    try ws.initCheckers(std.heap.page_allocator, selected);
    const run = try checkOrReplay(ctx, ws, options, selected);
    std.mem.sort([]const u8, ws.project_files.items(), {}, strings.lessThan);
    try project.checkProjectFiles(.{ .io = ws.io, .buffer = ws.source, .facts = &ws.facts, .enabled = selected, .findings = &ws.findings }, ws.project_files.items(), ws.files.items());
    try checkTimings(ctx, ws, options, selected);
    if (ws.inference) |*inference| if (ws.live) |live| {
        inference.reporter = .{ .state = live, .report = reportInference };
    };
    const units = ws.facts.units;
    if (ws.inference) |*inference| inference.judge(units.items(), &ws.findings, selected) catch |e| switch (e) {
        error.AskFailed => {
            const diagnostic = infer.failureMessage();
            return ctx.fail(.io, diagnostic.detail, diagnostic.recovery);
        },
        error.StoreUnavailable => return ctx.fail(.io, try storeProblem(ws, infer_store), "Check that the cache directory is writable and not full, then run again."),
        else => return e,
    };
    if (ws.inference) |*inference| try infer_report.summarise(inference, ctx);
    if (ws.embedding) |*embedding| try judgeEmbeddings(ctx, ws, embedding, .{ .selected = selected, .run = run });
    try dropDisabled(ws);
    report.sortFindings(ws.findings.items(), ws.finding_order);
    if (options.fix) try applyEdits(ctx, ws);
    try publishRows(ws);
    try baseline.prepare(ctx, ws, options);
    return totals(ws);
}

/// Writes each finding as a row: its place, rule, message, fix and edit, ready to print.
fn publishRows(ws: *Workspace) !void {
    const findings = ws.findings.items();
    if (findings.len > ws.rows.capacity()) assert.panic("{d} findings in room for {d} rows; reserve both from memory.Limits.findings", .{ findings.len, ws.rows.capacity() });
    ws.rows.clear();
    for (findings) |f| {
        const rule = rules.find(f.rule) orelse unreachable;
        // An edit is applied as it is written, so one UTF-8 cannot hold is left to --fix.
        const edit = if (f.edit) |e| if (std.unicode.utf8ValidateSlice(e.replacement)) e else null else null;
        try ws.rows.add(.{
            .path = f.path,
            .line = f.line + 1,
            .column = f.column + 1,
            .severity = @tagName(rule.severity),
            .rule = rule.name,
            .message = try ws.text.readable(f.message),
            .fix = try ws.text.readable(f.advice()),
            .edit_start = if (edit) |e| e.start else null,
            .edit_end = if (edit) |e| e.end else null,
            .edit_text = if (edit) |e| e.replacement else null,
        });
    }
    if (ws.rows.len != findings.len) assert.panic("published {d} rows for {d} findings; each finding is one row", .{ ws.rows.len, findings.len });
}

/// The latest check's totals, with the time it has taken so far.
pub fn totals(ws: *const Workspace) report_totals.Counts {
    const started = ws.started orelse assert.panic("totalling a check that never started; checkPaths() sets ws.started first", .{});
    if (ws.checked > ws.files.len) assert.panic("checked {d} files out of {d} collected; count a file as checked only once, in checkFiles()", .{ ws.checked, ws.files.len });
    var counts = report_totals.count(ws.findings.items(), ws.checked + ws.project_files.len, ws.skipped);
    counts.elapsed = started.untilNow(ws.io, .awake);
    if (counts.errors + counts.warnings != ws.findings.len) assert.panic("totalled {d} errors and {d} warnings for {d} findings; count() must count every finding", .{ counts.errors, counts.warnings, ws.findings.len });
    return counts;
}

/// Reports the findings an earlier run kept when nothing it read has changed, and otherwise
/// checks the files and keeps their findings for the next run, unless the workspace keeps none.
/// --fix needs every file's facts
/// and the renames, so it always checks; --infer and --semantic get back the units and
/// definitions they read.
fn checkOrReplay(ctx: *zclig.Context, ws: *Workspace, options: CheckOptions, selected: rules.RuleSet) !?run_cache.Key {
    if (selected.len == 0) assert.panic("checking files with no rules selected; runCheck always selects at least one", .{});
    if (ws.findings.len != 0) assert.panic("{d} findings are left from an earlier run; checkOrReplay expects a fresh workspace", .{ws.findings.len});
    const run = if (options.fix) null else try run_cache.runKey(ws, options.paths, selected);
    if (run) |k| if (try run_cache.replayRun(ws, k)) return run;
    try checkFiles(ctx, ws, selected);
    // A replayed run would skip the same names without saying so.
    if (run) |k| if (ws.keep_runs and ws.naming.wordy == 0) run_cache.keep(ws, k);
    return run;
}

/// Fails the run with what stopped `failure`'s file: a file zanity couldn't read, an analysis cache
/// it couldn't use, or a limit the run ran past.
fn failBatch(ctx: *zclig.Context, ws: *Workspace, cache: ?*const store.Store, failure: batch.Failure) anyerror!noreturn {
    if (failure.index >= ws.files.len) assert.panic("file {d} stopped a run of {d}; Batch only fails on files it handed out", .{ failure.index, ws.files.len });
    const path = ws.files.items()[failure.index];
    if (path.len == 0) assert.panic("file {d} stopped the run but has no path; collect() only adds named files", .{failure.index});
    if (failure.unreadable) return ctx.fail(.io, try ws.text.format("Could not read {s}: {t}.", .{ path, failure.err }), "Check the file exists and is readable.");
    if (failure.err == error.StoreUnavailable) {
        const used = cache orelse assert.panic("{s} failed on the analysis cache, but the run had none; only a store call returns error.StoreUnavailable", .{path});
        return ctx.fail(.io, try ws.text.format("Could not use the analysis cache for {s} in {s}: {s}.", .{ path, used.path, failure.reason }), "Check the disk is not full and the store is writable, or set ZANITY_STORE to a file zanity can write.");
    }
    if (failure.err == error.LimitExceeded) memory.setExceededLimit(failure.exceeded);
    return failure.err;
}

fn checkFiles(ctx: *zclig.Context, ws: *Workspace, selected: rules.RuleSet) !void {
    if (selected.len == 0) assert.panic("checking files with no rules selected; runCheck always selects at least one", .{});
    if (ws.findings.len != 0) assert.panic("{d} findings are left from an earlier run; checkFiles expects a fresh workspace", .{ws.findings.len});
    ws.facts.collect_fields = vocabulary.readsFields(ws.settings, selected);
    if (ws.files.len > 0) {
        var run: batch.Batch = .{
            .io = ws.io,
            .files = ws.files.items(),
            .order = ws.order,
            .checkers = &ws.checkers,
            .file_bytes = ws.limits.file_bytes,
            .text = &ws.text,
            .facts = &ws.facts,
            .findings = &ws.findings,
            .cache = if (ws.source_cache) |*source_cache| source_cache else null,
            .live = ws.live,
        };
        if (try run.run(try ws.checkWorkers(std.heap.page_allocator, ws.files.len))) |failure| try failBatch(ctx, ws, run.cache, failure);
        ws.checked = run.checked;
        ws.cache_hits = run.cached;
        try warnUncached(ctx, ws, &run);
        var contexts: [language.count]store.Digest = undefined;
        if (run.cache) |source_cache| source_cache.useContexts(run.contexts(&contexts), ws.limits.cached_contexts) catch {
            const line = try ws.text.format("zanity: could not trim the analysis cache in {s} to its {d} most recently used contexts: {s}. Check the disk is not full and the store is writable.", .{ source_cache.path, ws.limits.cached_contexts, store_failure.failureReason() });
            try warn(ctx, line);
        };
    }
    if (ws.live) |live| live.restart();
    const anchor = try anchorOf(ws);
    if (anchor) |a| {
        vocabulary.assignScopes(a, &ws.facts);
        if (a.config.directional_len > 0) ws.naming.directional = a.config.directional[0..a.config.directional_len];
    }
    try naming.crossCheck(&ws.naming, &ws.facts, selected, &ws.findings);
    try warnWordy(ctx, ws);
    if (anchor) |a| try vocabulary.checkVocabulary(.{ .anchor = a, .text = ws.facts.text, .enabled = selected, .findings = &ws.findings, .reading = .{ .io = ws.io, .buffer = ws.source }, .renames = &ws.renames }, &ws.facts, ws.files.items());
    if (selected.enabled("recursion")) try graph.recursion(&ws.graph, &ws.facts, &ws.findings);
    if (selected.enabled("dead-parameter")) parameters.dropPassed(&ws.facts, &ws.findings);
    try project.noteInstrumentation(.{ .io = ws.io, .buffer = ws.source, .facts = &ws.facts, .enabled = selected, .findings = &ws.findings }, ws.project_files.items());
    const sources: structure.Sources = .{ .io = ws.io, .mine = ws.source, .theirs = ws.fixed };
    try structure.checkStructure(&ws.facts, selected, &ws.findings, .{ .sources = sources, .live = &ws.liveness, .cycles = &ws.cycles, .files = ws.files.items(), .anchor = anchor });
    if (ws.facts.collect_units and selected.enabled("repeated-mechanics")) try structure.clusterUnits(&ws.facts, sources);
    if (ws.checked > ws.files.len) assert.panic("checked {d} files out of {d} collected; count a file as checked only once per file collected", .{ ws.checked, ws.files.len });
}

/// Says which files had no room in the analysis cache, as checking them again slows every run.
fn warnUncached(ctx: *zclig.Context, ws: *Workspace, run: *const batch.Batch) !void {
    if (run.uncached == 0) return;
    if (run.cache == null) assert.panic("{d} files had no room in a cache the run doesn't have; Batch notes them only while caching", .{run.uncached});
    if (run.first_uncached >= run.files.len) assert.panic("file {d} of {d} had no room in the cache; Batch notes only files it handed out", .{ run.first_uncached, run.files.len });
    const advice = limit_settings.adviceFor(analysis_room) orelse assert.panic("no [limits] setting covers '{s}'; list it in limit_settings.zig", .{analysis_room});
    const path = run.files[run.first_uncached];
    const line = if (run.uncached == 1)
        try ws.text.format("zanity: the analysis of {s} is too large to cache, so every run checks it again. {s}", .{ path, advice })
    else
        try ws.text.format("zanity: the analyses of {d} files, such as {s}, are too large to cache, so every run checks them again. {s}", .{ run.uncached, path, advice });
    try warn(ctx, line);
}

/// Says which names name-drift had no room to compare, as nothing else shows they were left out.
fn warnWordy(ctx: *zclig.Context, ws: *Workspace) !void {
    const names = &ws.naming;
    if (names.wordy == 0) return;
    const definitions = ws.facts.definitions;
    if (names.first_wordy >= definitions.len) assert.panic("name {d} of {d} had too many words; keyedBy() notes only names it was given", .{ names.first_wordy, definitions.len });
    if (names.wordy > definitions.len) assert.panic("{d} of {d} names had too many words; keyedBy() counts each once", .{ names.wordy, definitions.len });
    const tokens = names.tokens;
    const advice = limit_settings.adviceFor(tokens.what) orelse assert.panic("no [limits] setting covers '{s}'; list it in limit_settings.zig", .{tokens.what});
    const first = definitions.items()[names.first_wordy];
    try warn(ctx, try ws.text.format("zanity: name-drift skipped {d} {s} with more than {d} words, the first at {s}:{d}. {s}", .{ names.wordy, if (names.wordy == 1) "name" else "names", tokens.capacity(), first.path, first.line + 1, advice }));
}

/// Writes a line about the run itself, not a finding, to stderr.
fn warn(ctx: *zclig.Context, line: []const u8) !void {
    if (line.len == 0) assert.panic("warning about nothing; say what the run could not do", .{});
    if (std.mem.indexOfScalar(u8, line, '\n') != null) assert.panic("the warning '{s}' spans lines; write it on one", .{line});
    const err = console(ctx, ctx.runtime.err);
    try err.styled(line, .{ .fg = .{ .named = .yellow } });
    try err.writer.writeByte('\n');
}

/// The rules a run judges embeddings for, and the key its insights are kept under, when it has one.
const Judged = struct { selected: rules.RuleSet, run: ?run_cache.Key };

fn judgeEmbeddings(ctx: *zclig.Context, ws: *Workspace, embedding: *embed.Embedding, judged: Judged) !void {
    const selected = judged.selected;
    if (selected.len == 0) assert.panic("embedding with no rules selected; a check selects at least one", .{});
    if (!ws.facts.collect_units) assert.panic("--semantic ran without the functions kept; connectEmbedding() sets collect_units", .{});
    const definitions = ws.facts.definitions;
    const units = ws.facts.units;
    semantic_judge.judge(embedding, .{ .units = units.items(), .definitions = definitions.items(), .findings = &ws.findings, .enabled = selected, .thresholds = thresholds(ws.settings), .descriptions = if (ws.settings) |s| s.termDescriptions() else &.{}, .run = judged.run, .keep = ws.keep_runs }) catch |e| switch (e) {
        error.EmbedFailed => {
            const diagnostic = embed.failureMessage();
            return ctx.fail(.io, diagnostic.detail, diagnostic.recovery);
        },
        error.StoreUnavailable => return ctx.fail(.io, try storeProblem(ws, embedding_store), "Check that the cache directory is writable and not full, then run again."),
        else => return e,
    };
    if (embedding.judging) try embedding.summarise(ctx);
}

fn thresholds(settings: ?*const config.Config) semantic.Thresholds {
    const given = (settings orelse return semantic.default_thresholds).semantic;
    var out = semantic.default_thresholds;
    inline for (@typeInfo(semantic.Thresholds).@"struct".field_names) |name| if (@field(given, name)) |value| {
        @field(out, name) = value;
    };
    if (!(out.@"near-synonym" > 0 and out.@"near-synonym" <= 1)) assert.panic("near-synonym's threshold is {d}; config keeps it above 0 and at most 1", .{out.@"near-synonym"});
    if (!(out.@"intent-mismatch" > 0 and out.@"intent-mismatch" <= 1)) assert.panic("intent-mismatch's margin is {d}; config keeps it above 0 and at most 1", .{out.@"intent-mismatch"});
    return out;
}

fn reportInference(state: *anyopaque, done: usize, total: usize) void {
    const live: *Live = @ptrCast(@alignCast(state));
    if (done > total) assert.panic("--infer reported {d} of {d} functions done; Inference.watch() must report no more answered functions than it queued", .{ done, total });
    if (total == 0) assert.panic("--infer reported progress over no functions; askAll() must start the watcher only when functions are queued", .{});
    live.update("Asking the model", done, total);
}

pub const infer_store = "--infer could not use its answer store";
pub const embedding_store = "--semantic could not use its vector store";

/// Says why the store could not be used by `user`, such as "--infer could not use its answer
/// store", in SQLite's words when it gave some.
pub fn storeProblem(ws: *Workspace, user: []const u8) ![]const u8 {
    if (user.len == 0) assert.panic("describing a store failure without saying what could not use it", .{});
    const reason = store_failure.failureReason();
    const text = try ws.text.format("{s}{s}{s}.", .{ user, if (reason.len > 0) ": " else "", reason });
    if (text.len == 0) assert.panic("describing a store failure produced no text; storeProblem() must write the store's message, so check its format call", .{});
    return text;
}

/// Applies each file's edits, then drops the findings they fixed and moves the rest to their new lines.
fn applyEdits(ctx: *zclig.Context, ws: *Workspace) !void {
    try fix_file.mergeRenames(ws);
    const findings: []Finding = ws.findings.items();
    var edited: usize = 0;
    var files: usize = 0;
    var start: usize = 0;
    while (start < findings.len) {
        var end = start + 1;
        while (end < findings.len and std.mem.eql(u8, findings[end].path, findings[start].path)) end += 1;
        const applied = try fix_file.fixFile(ctx, ws, findings[start..end]);
        edited += applied;
        files += @intFromBool(applied > 0);
        start = end;
    }
    if (files > edited) assert.panic("expected every fixed file to have an applied edit, got {d} files and {d} edits; fixFile() must mark a finding fixed for each edit it applies", .{ files, edited });
    fix_file.settleRenames(findings);
    var kept: usize = 0;
    var fixed: usize = 0;
    var uses: usize = 0;
    for (findings) |f| {
        uses += @intFromBool(f.companion);
        fixed += @intFromBool(f.fixed and !f.companion);
        if (f.fixed or f.companion) continue;
        findings[kept] = f;
        kept += 1;
    }
    ws.findings.len = kept;
    if (kept + fixed + uses != findings.len) assert.panic("--fix lost track of findings: {d} fixed, {d} kept and {d} rename edits out of {d}; a finding was marked fixed without its edit being applied, so fixFile() must set fixed only after it writes the edit", .{ fixed, kept, uses, findings.len });
    if (fixed > 0) {
        const line = try ws.text.format("zanity: fixed {d} {s} in {d} {s}", .{ fixed, if (fixed == 1) "finding" else "findings", files, if (files == 1) "file" else "files" });
        const err = console(ctx, ctx.runtime.err);
        try err.styled(line, .{ .fg = .{ .named = .green } });
        try err.writer.writeByte('\n');
    }
}

/// Where the working directory sits under the zanity.toml in use; null when there is none.
fn anchorOf(ws: *Workspace) !?config.Anchor {
    const settings = ws.settings orelse return null;
    if (settings.dir.len == 0) return null;
    if (!std.fs.path.isAbsolute(settings.dir)) assert.panic("zanity.toml's folder '{s}' is relative; initConfig() records the real path", .{settings.dir});
    const cwd = try Io.Dir.cwd().realPathFileAlloc(ws.io, ".", std.heap.page_allocator);
    defer std.heap.page_allocator.free(cwd);
    if (!std.mem.startsWith(u8, cwd, settings.dir)) assert.panic("zanity.toml was found in {s}, which is not at or above the working directory {s}; initConfig() must search only the working directory and the folders above it", .{ settings.dir, cwd });
    return .{ .config = settings, .below = try ws.text.copy(std.mem.trimStart(u8, cwd[settings.dir.len..], "/")) };
}

/// Drops the findings of rules that a [paths] section of zanity.toml turns off for their file,
/// before they are reported or fixed.
fn dropDisabled(ws: *Workspace) !void {
    const settings = ws.settings orelse return;
    if (settings.pathRules().len == 0) return;
    const anchor = (try anchorOf(ws)) orelse return;
    if (anchor.config != settings) assert.panic("the anchor holds the config from {s}, not the one in use from {s}; anchorOf() must anchor ws.settings", .{ anchor.config.dir, settings.dir });
    const findings = ws.findings.items();
    var kept: usize = 0;
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    for (findings) |f| {
        const relative = anchor.relative(f.path, &buffer);
        if (relative.len > 0 and settings.disabledAt(relative, f.rule)) continue;
        findings[kept] = f;
        kept += 1;
    }
    if (kept > findings.len) assert.panic("kept {d} of {d} findings; dropping findings in place can only shrink the list, so the loop wrote past what it read", .{ kept, findings.len });
    ws.findings.len = kept;
}

/// Warns that a deprecated spelling was used, saying what to write instead; the run goes on.
pub fn deprecated(ctx: *zclig.Context, warning: []const u8) !void {
    if (warning.len == 0) assert.panic("warning of a deprecation without saying what replaces it", .{});
    try warn(ctx, warning);
    if (!std.mem.endsWith(u8, warning, ".")) assert.panic("the deprecation '{s}' should end in a full stop", .{warning});
}
