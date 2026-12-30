//! What a finished check writes, in each format --format and --output take. zclig calls these
//! once for stdout and once for each file, so none may change what the check found.
const std = @import("std");
const assert = @import("assert.zig");
const zclig = @import("zclig");
const check_paths = @import("check_paths.zig");
const report = @import("report.zig");
const report_agent = @import("report_agent.zig");
const report_json = @import("report_json.zig");
const report_totals = @import("report_totals.zig");
const sarif = @import("sarif.zig");
const Places = @import("sarif_places.zig").Places;
const triage = @import("triage.zig");
const watch = @import("watch.zig");
const workspace = @import("workspace.zig");
const Workspace = workspace.Workspace;
const console = workspace.console;
const PublishedFinding = @import("rows.zig").PublishedFinding;
/// This build's version, as `zanity --version` prints it.
const build_version = @import("build_info").version;

pub const formats: []const zclig.RowFormat(PublishedFinding) = &.{
    .{ .info = .{ .name = "agent", .help = "Findings laid out for a coding agent, as --agent prints them." }, .render = renderForAgent },
    .{ .info = .{ .name = "sarif", .help = "One SARIF 2.1.0 log, for code scanning and security dashboards." }, .render = renderSarif },
};

/// Whether the command line chose a format other than the coding agent's.
pub fn choseOther(ctx: *const zclig.Context) bool {
    if (ctx.format_name.len == 0) assert.panic("the output format has no name; zclig names each", .{});
    if ((ctx.format == .application) != isApplicationFormat(ctx.format_name)) assert.panic("format {s} is taken for {t}; zclig sets both together", .{ ctx.format_name, ctx.format });
    return ctx.chose_format and !std.mem.eql(u8, ctx.format_name, "agent");
}

fn isApplicationFormat(name: []const u8) bool {
    if (name.len == 0) assert.panic("asked whether a format with no name is zanity's own", .{});
    if (formats.len == 0) assert.panic("zanity declares no formats of its own; agent and sarif are", .{});
    for (formats) |format| if (std.mem.eql(u8, format.info.name, name)) return true;
    return false;
}

/// The options of the check being reported, once it has finished.
fn reported(ws: *const Workspace) triage.CheckOptions {
    const options = ws.reporting orelse assert.panic("rendering a check that has not finished; runCheck() sets what it reports", .{});
    if (options.paths.len == 0) assert.panic("reporting a check of no paths; zclig supplies '.' when none are given", .{});
    if (options.statistics) assert.panic("reporting findings for --statistics of {s}; reportStatistics() writes those", .{options.paths[0]});
    return options;
}

/// Writes what goes to stderr beside a report a program reads: the run's totals, or how to get
/// the next page of a selection.
pub fn noteBeside(ctx: *zclig.Context, ws: *Workspace) !void {
    const options = reported(ws);
    if (ctx.rendering_file) |path| assert.panic("noting totals while writing {s}; note them once, for stdout", .{path});
    if (options.watch) assert.panic("noting the totals of a watched check of {s}; cmd_watch writes those", .{options.paths[0]});
    if (ctx.format == .human or std.mem.eql(u8, ctx.format_name, "agent")) return;
    const err = ctx.runtime.err;
    if (!triage.special(options)) return report_totals.summarise(console(ctx, err), check_paths.totals(ws));
    if (ctx.format == .plain) try triage.notePage(err.writer, ws, options);
}

/// The file-oriented terminal layout; `--plain` stays zclig's record format.
pub fn renderHuman(ctx: *zclig.Context, rows: []const PublishedFinding) !void {
    const ws = workspace.workspaceOf(ctx);
    const options = reported(ws);
    const out = ctx.runtime.out;
    if (triage.special(options)) return triage.renderReview(out.writer, ws, options, false);
    const findings = ws.findings.items();
    if (rows.len != findings.len) assert.panic("rendering {d} rows for {d} findings; rows are built one per finding", .{ rows.len, findings.len });
    try report.render(.{ .console = console(ctx, out), .scratch = &ws.table, .text = &ws.text }, findings);
    if (ctx.rendering_file != null) return;
    const err = ctx.runtime.err;
    try report_totals.summarise(console(ctx, err), check_paths.totals(ws));
    if (findings.len > 0) try err.writer.writeAll("Run 'zanity explain <rule>' for why a rule matters and how to satisfy it, even when the code is already right.\n");
    if (ws.checked > ws.files.len) assert.panic("checked {d} files out of {d} collected; count a file as checked only once, in checkFiles()", .{ ws.checked, ws.files.len });
    try ws.notice.finish(ws.io, err.writer, build_version);
}

fn renderForAgent(ctx: *zclig.Context, rows: []const PublishedFinding, out: *std.Io.Writer) !void {
    const ws = workspace.workspaceOf(ctx);
    const options = reported(ws);
    if (triage.special(options)) return triage.renderReview(out, ws, options, true);
    const counts = check_paths.totals(ws);
    if (rows.len != counts.errors + counts.warnings) assert.panic("{d} rows for {d} errors and {d} warnings; count the findings being reported", .{ rows.len, counts.errors, counts.warnings });
    try report_agent.renderAgent(out, .{ .findings = ws.findings.items(), .counts = counts, .paths = options.paths, .limit = options.limit, .watching = watch.isRerun(ws.environ), .all = options.all });
    try triage.continuation(out, ws.args, 0, 10000);
    if (ws.cache_hits > ws.checked) assert.panic("reused the analysis of {d} files of the {d} checked", .{ ws.cache_hits, ws.checked });
    if (ws.cache_hits == 0 or ctx.rendering_file != null) return;
    const err = ctx.runtime.err;
    try err.writer.print("zanity: reused cached deterministic analysis for {d} of {d} source files; query {s}'s source_analyses table for the cached facts and findings.\n", .{ ws.cache_hits, ws.checked, ws.source_cache.?.path });
}

/// The run's findings and totals or, for a selection of them, the page and what it leaves out.
pub fn renderRun(ctx: *zclig.Context, rows: []const PublishedFinding, out: *std.Io.Writer) !void {
    const ws = workspace.workspaceOf(ctx);
    const options = reported(ws);
    const counts = check_paths.totals(ws);
    if (rows.len != ws.rows.len) assert.panic("writing {d} of the {d} rows the check made", .{ rows.len, ws.rows.len });
    if (triage.special(options)) return triage.renderEnvelope(out, ws, options, report_json.jsonTotals(counts));
    if (rows.len != counts.errors + counts.warnings) assert.panic("{d} rows for {d} errors and {d} warnings; runCheck() adds one row per finding before reporting them", .{ rows.len, counts.errors, counts.warnings });
    try report_json.renderJson(out, rows, counts);
}

fn renderSarif(ctx: *zclig.Context, rows: []const PublishedFinding, out: *std.Io.Writer) !void {
    const ws = workspace.workspaceOf(ctx);
    const options = reported(ws);
    if (options.watch) assert.panic("writing SARIF for a watched check of {s}; runCheck() refuses that", .{options.paths[0]});
    if (rows.len != ws.rows.len) assert.panic("writing {d} results for the {d} rows the check made", .{ rows.len, ws.rows.len });
    var places: Places = try .initPlaces(ctx.allocator, ws.io, ws.source);
    try sarif.renderSarif(ctx.allocator, out, rows, .{ .places = &places, .version = build_version });
}
