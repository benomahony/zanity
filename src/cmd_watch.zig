//! `zanity check --watch`: runs the check, then reruns it in a fresh process each time a file it
//! reads changes, and renders each run.
const baseline = @import("baseline.zig");
const std = @import("std");
const assert = @import("assert.zig");
const Io = std.Io;
const zclig = @import("zclig");
const rules = @import("rules.zig");
const config = @import("config.zig");
const report = @import("report.zig");
const report_totals = @import("report_totals.zig");
const report_json = @import("report_json.zig");
const report_agent = @import("report_agent.zig");
const Live = @import("live.zig").Live;
const watch = @import("watch.zig");
const workspace_init = @import("workspace_init.zig");
const CheckOptions = triage.CheckOptions;
const triage = @import("triage.zig");
const PublishedFinding = baseline.PublishedFinding;
const check_paths = @import("check_paths.zig");
const workspace = @import("workspace.zig");
const Workspace = workspace.Workspace;
const console = workspace.console;
const loadSettings = check_paths.loadSettings;
const parseRules = check_paths.parseRules;
const checkPaths = check_paths.checkPaths;
const collect = @import("collect.zig").collect;

/// Each change starts one check, so this many is far more than any session makes.
const max_watch_runs = 1 << 40;

/// The most arguments a watched command line may have, which the rerun copies.
const max_watch_args = 256;

/// The command line, and the environment, each rerun of a watched check is started with.
const Rerun = struct {
    exe: [std.fs.max_path_bytes]u8,
    exe_len: usize,
    argv_buffer: [max_watch_args][]const u8,
    argv: []const []const u8,
    environ: *std.process.Environ.Map,
};

/// Finds this zanity, and gives its reruns the command line without --watch and an environment
/// that says they are watched, so their --agent output says saving checks again.
fn initRerun(rerun: *Rerun, ctx: *zclig.Context, ws: *Workspace) !void {
    if (ws.args.len + 2 > max_watch_args) return ctx.fail(.usage, try ws.text.format("--watch takes at most {d} arguments; this command line has {d}.", .{ max_watch_args - 2, ws.args.len }), "Name a directory instead of each file in it.");
    rerun.exe_len = std.process.executablePath(ws.io, &rerun.exe) catch |e| {
        return ctx.fail(.io, try ws.text.format("Could not find where this zanity is installed, to rerun its checks: {t}.", .{e}), "Reinstall it with install.sh, as the README describes.");
    };
    if (rerun.exe_len == 0 or rerun.exe_len > rerun.exe.len) assert.panic("found this zanity at a path of {d} bytes in room for {d}; executablePath() returns a real path that fits", .{ rerun.exe_len, rerun.exe.len });
    rerun.argv = watch.rerunArgs(&rerun.argv_buffer, rerun.exe[0..rerun.exe_len], ws.args);
    if (rerun.argv.len > ws.args.len + 2) assert.panic("the rerun has {d} arguments from {d}; rerunArgs() drops --watch and adds at most --agent", .{ rerun.argv.len, ws.args.len });
    rerun.environ = ws.environ orelse assert.panic("zanity check --watch ran without the environment; main() passes it to the workspace", .{});
    try rerun.environ.put(watch.env_var, "1");
}

/// Runs `zanity check` without --watch, then again each time the operating system reports that a
/// file it checks under `paths`, or zanity.toml, changed. Stops only when Ctrl-C ends the process.
fn spawnedWatchCheck(ctx: *zclig.Context, ws: *Workspace, options: CheckOptions) ![]const PublishedFinding {
    const paths = options.paths;
    if (paths.len == 0) assert.panic("watching no paths; zclig supplies '.' when none are given", .{});
    if (paths.len > ws.args.len) assert.panic("watching {d} paths from a command line of {d} arguments; each path is an argument", .{ paths.len, ws.args.len });
    var rerun: Rerun = undefined;
    try initRerun(&rerun, ctx, ws);
    var watcher: watch.Watcher = undefined;
    var filter: watch.ChangeFilter = undefined;
    var roots: [max_watch_args][]const u8 = undefined;
    var trees: [max_watch_args][]const u8 = undefined;
    try startWatching(ctx, ws, paths, .{ .watcher = &watcher, .filter = &filter, .roots = roots[0..paths.len], .trees = trees[0..paths.len] });
    const terminal = Io.File.stdout().isTty(ws.io) catch false;
    const out = ctx.runtime.out;
    const err = ctx.runtime.err;
    for (0..max_watch_runs) |_| {
        if (terminal) try out.writer.writeAll(watch.clear_screen);
        try out.writer.flush();
        if (options.baseline != null) {
            try @import("watch_review.zig").isolatedCheck(ctx, ws, &rerun, options);
            try out.writer.flush();
        } else {
            var child = std.process.spawn(ws.io, .{ .argv = rerun.argv, .environ_map = rerun.environ }) catch |e| {
                return ctx.fail(.io, try ws.text.format("Could not rerun {s}: {t}.", .{ rerun.argv[0], e }), "Reinstall it with install.sh, as the README describes.");
            };
            _ = try child.wait(ws.io);
        }
        if (!ctx.quiet) try err.writer.writeAll("zanity: watching for changes; save a file to check again, Ctrl-C to stop.\n");
        try err.writer.flush();
        watcher.wait() catch |e| return ctx.fail(.io, try ws.text.format("Lost track of changes to the files: {t}.", .{e}), "Run zanity check --watch again.");
    }
    assert.panic("ran {d} checks without being stopped; no session saves that often", .{max_watch_runs});
}

/// Keeps the expensive checker, workers and cache resident. Whole-workspace facts are rebuilt so
/// cross-file rules remain correct; unchanged source analysis comes from the cache.
pub fn watchCheck(ctx: *zclig.Context, ws: *Workspace, options: CheckOptions, asked_for_agent: bool) ![]const PublishedFinding {
    const paths = options.paths;
    if (options.infer or options.semantic or options.fix) return spawnedWatchCheck(ctx, ws, options);
    if (paths.len == 0) assert.panic("watching no paths; zclig supplies '.' when none are given", .{});
    if (paths.len > ws.args.len) assert.panic("watching {d} paths from a command line of {d} arguments; each path is an argument", .{ paths.len, ws.args.len });
    var watcher: watch.Watcher = undefined;
    var filter: watch.ChangeFilter = undefined;
    var roots: [max_watch_args][]const u8 = undefined;
    var trees: [max_watch_args][]const u8 = undefined;
    try startWatching(ctx, ws, paths, .{ .watcher = &watcher, .filter = &filter, .roots = roots[0..paths.len], .trees = trees[0..paths.len] });
    const checks = try workspace_init.initWorkspace(Workspace, std.heap.page_allocator, ws.io, ws.limits);
    checks.environ = ws.environ;
    checks.args = ws.args;
    checks.chose_format = ws.chose_format;
    if (checks.environ == null) assert.panic("zanity check --watch ran without the environment; main() passes it to the workspace", .{});
    var resident: Resident = .{ .checks = checks };
    defer resident.settings_arena.deinit();
    const terminal = Io.File.stdout().isTty(ws.io) catch false;
    const out = ctx.runtime.out;
    const err = ctx.runtime.err;
    const agent = watch.agentOutput(ws.args, ws.chose_format, asked_for_agent);
    for (0..max_watch_runs) |_| {
        if (terminal) try out.writer.writeAll(watch.clear_screen);
        const counts = checkAgain(ctx, &resident, options) catch |e| switch (e) {
            error.InferenceEnabled => return ctx.fail(.usage, try checks.text.format("{s} turned on [infer] while zanity check --watch was running without it.", .{resident.settings.dir}), "Restart zanity check --watch, so each check asks the model."),
            error.EmbeddingEnabled => return ctx.fail(.usage, try checks.text.format("{s} turned on [semantic] while zanity check --watch was running without it.", .{resident.settings.dir}), "Restart zanity check --watch, so each check compares meanings."),
            else => return e,
        };
        if (triage.failsReview(options, counts, checks.review)) ctx.status = .failure;
        try renderWatched(ctx, checks, .{ .options = options, .counts = counts, .agent = agent });
        try out.writer.flush();
        if (!ctx.quiet) try err.writer.writeAll("zanity: watching for changes; save a file to check again, Ctrl-C to stop.\n");
        try err.writer.flush();
        watcher.wait() catch |e| return ctx.fail(.io, try checks.text.format("Lost track of changes to the files: {t}.", .{e}), "Run zanity check --watch again.");
    }
    assert.panic("ran {d} checks without being stopped; no session saves that often", .{max_watch_runs});
}

/// A workspace kept between checks, with the settings and progress each check points it at,
/// which must outlive the check until its findings are read.
pub const Resident = struct {
    checks: *Workspace,
    settings_arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator),
    settings: config.Config = undefined,
    live: Live = undefined,

    /// The findings the last check reported, each with its path, rule, message and fix, as --json
    /// and --plain publish them; valid until the next check.
    pub fn publishedFindings(self: *const Resident) []const PublishedFinding {
        const kept = &self.checks.rows;
        if (self.checks.settings == null) assert.panic("reading {d} rows before any check; call checkAgain() first", .{kept.len});
        if (kept.len > kept.capacity()) assert.panic("the workspace holds {d} rows in room for {d}", .{ kept.len, kept.capacity() });
        return kept.items();
    }
};

/// Checks `options.paths` again on the resident workspace: its checkers, workers and cache stay,
/// so only files that changed are analysed again.
pub fn checkAgain(ctx: *zclig.Context, resident: *Resident, options: CheckOptions) !report_totals.Counts {
    if (options.paths.len == 0) assert.panic("checking again with no paths; zclig supplies '.' when none are given", .{});
    const checks = resident.checks;
    _ = resident.settings_arena.reset(.retain_capacity);
    checks.resetCheck();
    ctx.status = .success;
    ctx.failure = null;
    resident.settings = try loadSettings(ctx, checks, resident.settings_arena.allocator());
    // A resident check never asks the model or embeds, so it must not stand in for one zanity.toml asks for.
    const settings = &resident.settings;
    if (settings.infer and !options.infer) return error.InferenceEnabled;
    if (settings.semantic.enabled and !options.semantic) return error.EmbeddingEnabled;
    checks.settings = settings;
    rules.useProjectQuestions(settings.questionRules());
    var selected = if (options.rules) |list| try parseRules(ctx, checks, list) else settings.selection(options.production);
    if (options.rules != null and options.production) selected.includeTier(.production);
    resident.live = Live.initLive(console(ctx, ctx.runtime.err), checks.io, !ctx.quiet);
    checks.live = &resident.live;
    checks.keep_runs = false;
    const counts = checkPaths(ctx, checks, options, selected) catch |e| return check_paths.failCheck(ctx, checks, e);
    if (!triage.special(options) and checks.rows.len != counts.errors + counts.warnings) assert.panic("checked again into {d} rows for {d} errors and {d} warnings; checkPaths makes one row per finding", .{ checks.rows.len, counts.errors, counts.warnings });
    return counts;
}

const WatchOutput = struct { options: CheckOptions, counts: report_totals.Counts, agent: bool };

fn renderWatched(ctx: *zclig.Context, ws: *Workspace, output: WatchOutput) !void {
    const options = output.options;
    const counts = output.counts;
    if (options.paths.len == 0) assert.panic("rendering a watched check with no paths; zclig supplies '.' when none are given", .{});
    if (!triage.special(options) and ws.rows.len != counts.errors + counts.warnings) assert.panic("rendering {d} watched rows for {d} errors and {d} warnings; checkPaths makes one row per finding", .{ ws.rows.len, counts.errors, counts.warnings });
    if (triage.special(options)) {
        try triage.renderOutput(ctx, ws, options, .{ .agent = output.agent, .totals = report_json.jsonTotals(counts) });
        return;
    }
    const out = ctx.runtime.out;
    const err = ctx.runtime.err;
    if (output.agent) {
        try report_agent.renderAgent(out.writer, .{ .findings = ws.findings.items(), .counts = counts, .paths = options.paths, .limit = options.limit, .watching = true, .all = options.all });
        try triage.continuation(out.writer, ws.args, 0, 10000);
        if (ws.cache_hits > 0) try err.writer.print("zanity: reused cached deterministic analysis for {d} of {d} source files; query {s}'s source_analyses table for the cached facts and findings.\n", .{ ws.cache_hits, ws.checked, ws.source_cache.?.path });
        return;
    }
    if (ctx.format == .human) {
        try report.render(.{ .console = console(ctx, out), .scratch = &ws.table, .text = &ws.text }, ws.findings.items());
        try report_totals.summarise(console(ctx, err), counts);
        return;
    }
    if (ctx.format == .json) try report_json.renderJson(out.writer, ws.rows.items(), counts) else try watch.renderRows(PublishedFinding, out.writer, ws.rows.items());
    try out.writer.flush();
    try report_totals.summarise(console(ctx, err), counts);
}

/// Where startWatching() puts the watcher and the absolute paths it watches.
const WatchSlots = struct { watcher: *watch.Watcher, filter: *watch.ChangeFilter, roots: [][]const u8, trees: [][]const u8 };

/// Walks `paths` once, to load the ignore files and find every directory, then starts the
/// operating system's watch on them.
fn startWatching(ctx: *zclig.Context, ws: *Workspace, paths: []const []const u8, slots: WatchSlots) !void {
    if (slots.roots.len != paths.len or slots.trees.len != paths.len) assert.panic("room for {d} roots and {d} trees for {d} paths; give each path one of each", .{ slots.roots.len, slots.trees.len, paths.len });
    for (paths) |path| try collect(ctx, ws, path);
    for (paths, slots.roots, slots.trees) |path, *root, *tree| {
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        root.* = try ws.text.copy(buffer[0..try Io.Dir.cwd().realPathFile(ws.io, path, &buffer)]);
        const stat = try Io.Dir.cwd().statFile(ws.io, path, .{});
        tree.* = if (stat.kind == .directory) root.* else std.fs.path.dirname(root.*) orelse root.*;
        if (stat.kind != .directory) try ws.dirs.add(tree.*);
    }
    if (ws.dirs.len < paths.len) assert.panic("the walk found {d} directories for {d} paths; collect() records each directory it starts from", .{ ws.dirs.len, paths.len });
    slots.filter.* = .{ .roots = slots.roots, .ignore = &ws.ignore };
    slots.watcher.initWatcher(std.heap.page_allocator, ws.io, .{ .scope = slots.filter, .trees = slots.trees, .directories = ws.dirs.items() }) catch |e| switch (e) {
        error.TooManyWatches => return ctx.fail(.io, try ws.text.format("The system ran out of watches for the {d} directories here.", .{ws.dirs.len}), "Raise fs.inotify.max_user_watches, or watch fewer paths."),
        else => return ctx.fail(.io, try ws.text.format("This system can't report file changes to zanity: {t}.", .{e}), "Run zanity check without --watch, or report it with your operating system's name."),
    };
}
