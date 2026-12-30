//! `zanity check`: which rules and paths a run checks, the files it collects and checks in
//! parallel, the --infer and --fix steps, and its report for a person or an agent.
const std = @import("std");
const profile = @import("rule_profile.zig");
const check_paths = @import("check_paths.zig");
const loadSettings = check_paths.loadSettings;
const parseRules = check_paths.parseRules;
const checkPaths = check_paths.checkPaths;
const storeProblem = check_paths.storeProblem;
const assert = @import("assert.zig");
const zclig = @import("zclig");
const tai = @import("tai");
const rules = @import("rules.zig");
const report = @import("report.zig");
const report_totals = @import("report_totals.zig");
const report_agent = @import("report_agent.zig");
const report_statistics = @import("report_statistics.zig");
const report_json = @import("report_json.zig");
const infer = @import("infer.zig");
const infer_server = @import("infer_server.zig");
const embed = @import("embed.zig");
const Live = @import("live.zig").Live;
const config = @import("config.zig");
const watch = @import("watch.zig");
pub const collect = @import("collect.zig").collect;
const CheckOptions = triage.CheckOptions;
const triage = @import("triage.zig");
const baseline = @import("baseline.zig");
const PublishedFinding = baseline.PublishedFinding;
const cmd_watch = @import("cmd_watch.zig");
const workspace = @import("workspace.zig");
const Workspace = workspace.Workspace;
const workspaceOf = workspace.workspaceOf;
const console = workspace.console;
const watchCheck = cmd_watch.watchCheck;
/// This build's version, as `zanity --version` prints it.
const build_version = @import("build_info").version;

/// The check's options with what zanity.toml turns on: `[infer] enabled` runs it as `--infer`.
fn withSettings(requested: CheckOptions, settings: *const config.Config) CheckOptions {
    var options = requested;
    options.infer = requested.infer or settings.infer;
    options.semantic = requested.semantic or settings.semantic.enabled;
    if (settings.infer and !options.infer) assert.panic("{s} sets [infer] enabled, but the check runs without --infer; withSettings() must honour the setting", .{settings.dir});
    if (requested.infer and !options.infer) assert.panic("the check was asked for --infer but runs without it; withSettings() must only add to what was asked", .{});
    return options;
}

/// The check's options with a classification's former name replaced by the one zanity uses now.
fn withCurrentClassification(ctx: *zclig.Context, given: CheckOptions) !CheckOptions {
    if (given.paths.len == 0) assert.panic("check ran with no paths; zclig supplies '.' when none are given", .{});
    const former = given.classification orelse return given;
    const current = triage.currentClassification(former) orelse return given;
    if (std.mem.eql(u8, former, current)) assert.panic("classification {s} was renamed to itself; currentClassification() names the new word", .{former});
    try check_paths.deprecated(ctx, try workspaceOf(ctx).text.format("--classification {s} is deprecated and runs as {s}; write {s} instead.", .{ former, current, current }));
    var options = given;
    options.classification = current;
    return options;
}

pub fn runCheck(ctx: *zclig.Context, given: CheckOptions) ![]const PublishedFinding {
    if (given.paths.len == 0) assert.panic("check ran with no paths; zclig supplies '.' when none are given", .{});
    const ws = workspaceOf(ctx);
    const requested = try withCurrentClassification(ctx, given);
    try baseline.validateOptions(ctx, ws, requested);
    try refuseStatisticsWith(ctx, requested);
    const agent = if (requested.statistics) false else try speaksToAgent(ctx, ws, requested.agent or requested.all);
    const settings = try loadSettings(ctx, ws, std.heap.page_allocator);
    try check_paths.requireReportedRule(ctx, ws, requested.rule, settings.questionRules());
    const options = withSettings(requested, &settings);
    try beginBenchProfile(ctx, ws, options);
    if (options.watch) return watchCheck(ctx, ws, options, agent);
    startNotice(ctx, ws, options, agent);
    errdefer ws.notice.cancel(ws.io);
    ws.settings = &settings;
    defer ws.settings = null;
    rules.useProjectQuestions(settings.questionRules());
    defer rules.useProjectQuestions(&.{});
    var selected = if (options.rules) |list| try parseRules(ctx, ws, list) else settings.selection(options.production);
    if (options.rules != null and options.production) selected.includeTier(.production);
    if (options.infer) try connectInference(ctx, ws, &selected, options.rules == null);
    if (options.semantic) try connectEmbedding(ctx, ws, &selected, options.rules == null);
    var live = Live.initLive(console(ctx, ctx.runtime.err), ws.io, !ctx.quiet);
    ws.live = &live;
    defer ws.live = null;
    ws.keep_runs = !watching(ws);
    const counts = checkPaths(ctx, ws, options, selected) catch |e| return check_paths.failCheck(ctx, ws, e);
    if (triage.failsReview(options, counts, ws.review)) ctx.status = .failure;
    if (!triage.special(options) and ws.rows.len != counts.errors + counts.warnings) assert.panic("{d} output rows for {d} errors and {d} warnings; runCheck() must add one row per error or warning", .{ ws.rows.len, counts.errors, counts.warnings });
    if (triage.special(options)) {
        try triage.renderOutput(ctx, ws, options, .{ .agent = agent, .totals = report_json.jsonTotals(counts) });
        ctx.format = .plain;
        return &.{};
    }
    if (options.statistics) return reportStatistics(ctx, ws, counts);
    if (agent) return reportToAgent(ctx, ws, options, counts);
    return reportRows(ctx, ws, counts);
}

/// Hands the rows to zclig, which prints them for a person or as --plain records, with the totals
/// on stderr for --plain and --json; --json writes its own object, findings and totals together.
fn reportRows(ctx: *zclig.Context, ws: *Workspace, counts: report_totals.Counts) ![]const PublishedFinding {
    if (ws.rows.len != counts.errors + counts.warnings) assert.panic("{d} output rows for {d} errors and {d} warnings; runCheck() adds one row per finding before reporting them", .{ ws.rows.len, counts.errors, counts.warnings });
    if (counts.flagged > counts.files) assert.panic("{d} files flagged out of {d} checked; count() flags each file at most once", .{ counts.flagged, counts.files });
    if (ctx.format != .human) try report_totals.summarise(console(ctx, ctx.runtime.err), counts);
    if (ctx.format != .json) return ws.rows.items();
    const out = ctx.runtime.out;
    try report_json.renderJson(out.writer, ws.rows.items(), counts);
    ctx.format = .plain;
    return &.{};
}

/// The private profile build cannot start any remote work or run a persistent watch.
inline fn beginBenchProfile(ctx: *zclig.Context, ws: *Workspace, options: CheckOptions) !void {
    if (comptime !profile.instrumented) return;
    if (options.infer or options.semantic or options.watch)
        return ctx.fail(.usage, "Bench rule profiling does not run inference, semantic checks or watch.", "Choose a corpus with infer and semantic disabled in zanity.toml.");
    const env = ws.environ orelse return;
    const mode = env.get(profile.mode_env) orelse return;
    if (options.paths.len == 0) assert.panic("profiling a check with no paths; zclig supplies '.'", .{});
    if (options.paths[0].len == 0) assert.panic("profiling a check with an empty first path; pass a directory or source file", .{});
    profile.enable(mode);
}

/// Whether to write for a coding agent: when --agent asks, or when one is running zanity and the
/// command line chose no other format.
fn speaksToAgent(ctx: *zclig.Context, ws: *const Workspace, asked: bool) !bool {
    if (asked and ws.chose_format) return ctx.fail(.usage, "--agent and --all cannot be combined with --json or --plain.", "Choose one: --agent or --all to read, --json or --plain for a program to parse; --json and --plain always list every finding.");
    const agent = asked or (!ws.chose_format and agentRunning(ws));
    if (agent and ws.chose_format) assert.panic("writing for an agent although the command line chose --json or --plain; speaksToAgent() must refuse that", .{});
    if (asked and !agent) assert.panic("--agent was given but agent output is off; speaksToAgent() must honour --agent", .{});
    return agent;
}

/// Stops a check that asks for --statistics with an option that chooses which findings to show,
/// since --statistics counts every finding of the run.
fn refuseStatisticsWith(ctx: *zclig.Context, requested: CheckOptions) !void {
    if (requested.paths.len == 0) assert.panic("check ran with no paths; zclig supplies '.' when none are given", .{});
    if (requested.paths[0].len == 0) assert.panic("check's first path is empty; zclig supplies '.' when none are given", .{});
    if (!requested.statistics) return;
    if (requested.agent or requested.all or requested.watch or triage.special(requested)) return ctx.fail(.usage, "--statistics cannot be combined with --agent, --all, --watch, --triage, --baseline or a report filter.", "--statistics counts every finding of the run; choose its format with --plain or --json.");
}

/// Writes how many findings each rule made in place of zclig's rows, in the format the command line
/// chose; zanity check's exit status is already set by then, so it is the same as for the findings.
fn reportStatistics(ctx: *zclig.Context, ws: *Workspace, counts: report_totals.Counts) ![]const PublishedFinding {
    if (ws.findings.len != counts.errors + counts.warnings) assert.panic("{d} findings for {d} errors and {d} warnings; count the findings being reported", .{ ws.findings.len, counts.errors, counts.warnings });
    if (ws.rows.len != ws.findings.len) assert.panic("{d} output rows for {d} findings; runCheck() adds one row per finding before reporting them", .{ ws.rows.len, ws.findings.len });
    const out = ctx.runtime.out;
    const findings = ws.findings.items();
    switch (ctx.format) {
        .human => try report_statistics.renderTable(console(ctx, out), &ws.text, findings),
        .json => try report_statistics.renderStatistics(out.writer, findings, .json),
        .plain => try report_statistics.renderStatistics(out.writer, findings, .plain),
    }
    ctx.format = .plain;
    return &.{};
}

/// Writes the findings for the agent in place of zclig's rows, which it then has none of to print.
fn reportToAgent(ctx: *zclig.Context, ws: *Workspace, options: CheckOptions, counts: report_totals.Counts) ![]const PublishedFinding {
    const paths = options.paths;
    if (paths.len == 0) assert.panic("reporting to an agent with no checked paths to name; zclig supplies '.' when none are given", .{});
    if (ws.findings.len != counts.errors + counts.warnings) assert.panic("{d} findings for {d} errors and {d} warnings; count the findings being reported", .{ ws.findings.len, counts.errors, counts.warnings });
    const out = ctx.runtime.out;
    try report_agent.renderAgent(out.writer, .{ .findings = ws.findings.items(), .counts = counts, .paths = paths, .limit = options.limit, .watching = watching(ws), .all = options.all });
    try triage.continuation(out.writer, ws.args, 0, 10000);
    if (ws.cache_hits > 0) {
        const err = ctx.runtime.err;
        try err.writer.print("zanity: reused cached deterministic analysis for {d} of {d} source files; query {s}'s source_analyses table for the cached facts and findings.\n", .{ ws.cache_hits, ws.checked, ws.source_cache.?.path });
    }
    ctx.format = .plain;
    return &.{};
}

/// Whether this check is a rerun of `zanity check --watch`, which saving a file starts again.
fn watching(ws: *const Workspace) bool {
    const environ = ws.environ orelse return false;
    const value = environ.get(watch.env_var) orelse return false;
    if (ws.args.len == 0) assert.panic("a rerun of zanity check --watch with no arguments; the watcher passes check and its options", .{});
    const text = &ws.text;
    if (text.used > text.buffer.len) assert.panic("{d} of {d} text bytes used; write to ws.text only through its copy() and format()", .{ text.used, text.buffer.len });
    return std.mem.eql(u8, value, "1");
}

/// Whether a coding agent is running zanity, by AI_AGENT in its commands' environment: the name
/// of the agent, as the agents that follow that convention set it, or anything but an empty
/// value or one that says no.
fn agentRunning(ws: *const Workspace) bool {
    if (ws.chose_format) assert.panic("asked whether an agent runs zanity after the command line chose a format; speaksToAgent() checks chose_format first", .{});
    const environ = ws.environ orelse return false;
    const value = std.mem.trim(u8, environ.get("AI_AGENT") orelse return false, " \t");
    var running = value.len > 0;
    for (agent_off_values) |off| running = running and !std.ascii.eqlIgnoreCase(value, off);
    if (running and value.len == 0) assert.panic("took an empty AI_AGENT for a running agent; only a value that does not say no means one", .{});
    return running;
}

/// The AI_AGENT values that say no agent is running.
const agent_off_values = [_][]const u8{ "0", "false", "no", "off" };

/// The file-oriented terminal layout; `--plain` and `--json` stay zclig's record formats.
pub fn renderHuman(ctx: *zclig.Context, rows: []const PublishedFinding) !void {
    const ws = workspaceOf(ctx);
    const findings = ws.findings.items();
    if (rows.len != findings.len) assert.panic("rendering {d} rows for {d} findings; rows are built one per finding", .{ rows.len, findings.len });
    try report.render(.{ .console = console(ctx, ctx.runtime.out), .scratch = &ws.table, .text = &ws.text }, findings);
    try report_totals.summarise(console(ctx, ctx.runtime.err), check_paths.totals(ws));
    if (ws.checked > ws.files.len) assert.panic("checked {d} files out of {d} collected; count a file as checked only once, in checkFiles()", .{ ws.checked, ws.files.len });
    const err = ctx.runtime.err;
    try ws.notice.finish(ws.io, err.writer, build_version);
}

/// Starts the newer-release notice when a person reads the check at a terminal; agents, --json,
/// --plain, --quiet and pipes get none.
fn startNotice(ctx: *zclig.Context, ws: *Workspace, options: CheckOptions, agent: bool) void {
    if (agent and ws.chose_format) assert.panic("writing for an agent although the command line chose --json or --plain; speaksToAgent() must refuse that", .{});
    if (ws.chose_format and ctx.format == .human) assert.panic("the command line chose --json or --plain, but zclig formats for a person; zclig sets the format before running the command", .{});
    const environ = ws.environ orelse assert.panic("zanity check ran without the environment; main() passes it to the workspace", .{});
    const err = ctx.runtime.err;
    const person = !agent and !ws.chose_format and !triage.special(options) and ctx.format == .human and !ctx.quiet and err.capabilities.interactive;
    if (person) ws.notice.start(ws.io, environ, build_version);
}

pub const embedding_rules = [_][]const u8{ "near-synonym", "context-outlier", "semantic-coupling", "intent-mismatch", "term-meaning" };

pub fn connectEmbedding(ctx: *zclig.Context, ws: *Workspace, selected: *rules.RuleSet, add_embedded: bool) !void {
    if (ws.embedding != null) assert.panic("connecting to the embeddings server a second time; a run connects once", .{});
    const environ = ws.environ orelse assert.panic("--semantic needs the process environment; main() stores it in the workspace", .{});
    const settings = ws.settings orelse assert.panic("connecting --semantic before zanity.toml was read; read it first", .{});
    const server: embed.Endpoint = .{ .environ = environ, .url = settings.semantic.url, .model = settings.semantic.model, .api_key_env = settings.semantic.api_key_env };
    ws.embedding = embed.Embedding.initEmbedding(std.heap.page_allocator, ws.io, ws.limits, server) catch |e| switch (e) {
        error.InsecureEmbeddingUrl => return ctx.fail(.usage, "Remote embeddings require HTTPS. HTTP is only allowed on loopback.", "Use an https:// [semantic] url for a remote server, or a loopback address for a local server."),
        error.InvalidEmbeddingUrl => return ctx.fail(.usage, "[semantic] url must be an http:// or https:// URL with a host.", "Set [semantic] url to your embeddings server, or omit it to use the local default."),
        error.StoreUnavailable => return ctx.fail(.io, try storeProblem(ws, check_paths.embedding_store), "Check that the cache directory is writable, or set ZANITY_STORE to a file zanity can create."),
        else => return e,
    };
    ws.embedding.?.batch = settings.semantic.batch orelse embed.default_batch;
    ws.embedding.?.concurrency = settings.semantic.concurrency orelse embed.default_concurrency;
    ws.facts.collect_units = true;
    if (add_embedded) for (embedding_rules) |name| selected.include(name);
    if (ws.embedding.?.batch == 0) assert.panic("[semantic] batch is 0; config refuses it, and the default is {d}", .{embed.default_batch});
}

/// Connects to the decision model for `--infer`, collecting the functions it will ask about and, unless
/// `--rules` chose otherwise, turning on the rules only inference can decide.
fn connectInference(ctx: *zclig.Context, ws: *Workspace, selected: *rules.RuleSet, add_inferred: bool) !void {
    if (ws.inference != null) assert.panic("connecting to the decision model a second time; runCheck connects once per run", .{});
    const environ = ws.environ orelse assert.panic("--infer needs the process environment, but main did not store it in the workspace; main() must store the environment in the workspace before running a command", .{});
    const settings = ws.settings orelse assert.panic("connecting --infer before zanity.toml was read; runCheck() reads it first", .{});
    const server: infer_server.Server = .{ .environ = environ, .url = settings.url, .model = settings.model, .api_key_env = settings.api_key_env };
    ws.inference = infer.Inference.initInference(std.heap.page_allocator, ws.io, ws.limits, server) catch |e| switch (e) {
        error.MissingApiKey => return ctx.fail(.usage, try ws.text.format("--infer asks {s}, which needs an API key in {s}.", .{ tai.Client.default_base_url, server.keyVariable() }), try ws.text.format("Set {s}; or point [infer] url in zanity.toml at another System One server, such as one on your own machine; or run without --infer.", .{server.keyVariable()})),
        error.StoreUnavailable => return ctx.fail(.io, try storeProblem(ws, check_paths.infer_store), "Check that the cache directory is writable, or set ZANITY_STORE to a file zanity can create."),
        else => return e,
    };
    ws.inference.?.concurrency = settings.concurrency orelse infer.default_concurrency;
    ws.inference.?.threshold = settings.threshold orelse infer.default_threshold;
    ws.inference.?.max_request_bytes = settings.max_request_bytes;
    ws.facts.collect_units = true;
    if (add_inferred) for (rules.all) |r| if (r.question.len > 0) selected.include(r.name);
    if (selected.len == 0) assert.panic("--infer left no rules selected; connectInference() must keep the requested rules selected", .{});
}
