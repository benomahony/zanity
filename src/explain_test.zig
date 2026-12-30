//! End-to-end tests of `zanity explain`: every example it prints is checked by the built zanity,
//! which must report the first version and not the fixed one.
const std = @import("std");
const assert = @import("assert.zig");
const explanations = @import("explanations.zig");
const rules = @import("rules.zig");
const zanity_cli = @import("zanity_cli");
const Io = std.Io;

const Record = struct { rule: []const u8, edit_text: ?[]const u8 = null };
const Findings = struct { findings: []const Record };

/// One version of a rule's example, checked in a directory of its own.
const ExampleRun = struct {
    io: Io,
    rule: rules.Rule,
    files: []const u8,
    reports: bool,
    dir: Io.Dir,
    path: []const u8,
    environ: *const std.process.Environ.Map,
    slots: *Io.Semaphore,
    arena: std.heap.ArenaAllocator,
    failure: ?[]const u8 = null,

    fn checkExample(run: *ExampleRun) void {
        if (run.files.len == 0) assert.panic("checking an example of {s} with no files", .{run.rule.name});
        run.slots.waitUncancelable(run.io);
        defer run.slots.post(run.io);
        run.failure = run.outcome() catch |err| @errorName(err);
        if (run.failure) |failure| if (failure.len == 0) assert.panic("the example of {s} failed without saying how", .{run.rule.name});
    }

    fn outcome(run: *ExampleRun) !?[]const u8 {
        const arena = run.arena.allocator();
        var files: explanations.Examples = .{ .rest = run.files };
        while (files.next()) |file| {
            if (std.fs.path.isAbsolute(file.path)) assert.panic("the example file {s} of {s} must have a relative path", .{ file.path, run.rule.name });
            if (std.fs.path.dirname(file.path)) |parent| try run.dir.createDirPath(run.io, parent);
            try run.dir.writeFile(run.io, .{ .sub_path = file.path, .data = file.code });
        }
        const result = try zanity_cli.runBuiltZanityFixture(arena, run.io, .{ .argv = &.{ "check", ".", "--json", "--rules", run.rule.name }, .cwd = .{ .path = run.path }, .environ_map = run.environ });
        const found = (std.json.parseFromSliceLeaky(Findings, arena, result.stdout, .{ .ignore_unknown_fields = true }) catch return result.stderr).findings;
        for (found) |finding| if (finding.edit_text != null and !run.rule.fixable) return "--fix can edit this; mark its Rule definition .fixable";
        if (run.reports and found.len == 0) return "the version shown as reported is not reported";
        if (!run.reports and found.len > 0) return "the version shown as fixed is still reported";
        return null;
    }
};

test "zanity reports every example explain shows as reported, and none it shows as fixed" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const work = try tmp.dir.realPathFileAlloc(io, ".", arena);
    var environ = std.process.Environ.Map.init(arena);
    try environ.put("ZANITY_STORE", try std.fs.path.join(arena, &.{ work, "examples.sqlite" }));
    var slots: Io.Semaphore = .{ .permits = std.Thread.getCpuCount() catch 4 };
    var runs: std.ArrayList(ExampleRun) = .empty;
    for (rules.all) |rule| {
        const explanation = explanations.explanationOf(rule.name) orelse continue;
        if (explanation.reported.len == 0) continue;
        for ([_][]const u8{ explanation.reported, explanation.fixed }, [_]bool{ true, false }) |files, reports| {
            const name = try std.fmt.allocPrint(arena, "{s}-{s}", .{ rule.name, if (reports) "reported" else "fixed" });
            try runs.append(arena, .{ .io = io, .rule = rule, .files = files, .reports = reports, .dir = try tmp.dir.createDirPathOpen(io, name, .{}), .path = try std.fs.path.join(arena, &.{ work, name }), .environ = &environ, .slots = &slots, .arena = .init(std.heap.page_allocator) });
        }
    }
    defer for (runs.items) |*run| {
        run.dir.close(io);
        run.arena.deinit();
    };
    var group: Io.Group = .init;
    for (runs.items) |*run| group.async(io, ExampleRun.checkExample, .{run});
    try group.await(io);
    var failures: usize = 0;
    for (runs.items) |run| if (run.failure) |failure| {
        failures += 1;
        std.debug.print("\n{s}: {s}; correct its example in src/explanations.md\n", .{ run.rule.name, failure });
    };
    try std.testing.expect(runs.items.len > 0);
    try std.testing.expectEqual(@as(usize, 0), failures);
}

fn explained(arena: std.mem.Allocator, argv: []const []const u8, cwd: std.process.Child.Cwd) !std.process.RunResult {
    if (argv.len == 0) assert.panic("explaining needs the explain subcommand", .{});
    if (!std.mem.eql(u8, argv[0], "explain")) assert.panic("explained() runs zanity explain, not {s}", .{argv[0]});
    return zanity_cli.runBuiltZanityFixture(arena, std.testing.io, .{ .argv = argv, .cwd = cwd });
}

test "explain gives the edit that settles a finding on correct code, and the command that checks it" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const run = try explained(arena_state.allocator(), &.{ "explain", "NASA02" }, .inherit);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, run.term);
    try std.testing.expect(std.mem.startsWith(u8, run.stdout, "unbounded-loop [warning], on with --production\n"));
    for ([_][]const u8{
        "If it looks like a false positive, still make an edit.",
        "If you know why it ends, that reason is the bound.",
        "\nReported, connect.py:\n    def connect(client):\n        while True:\n",
        "\nThen check it: zanity check . --rules unbounded-loop --fail-on warning\n",
    }) |part| try std.testing.expect(std.mem.indexOf(u8, run.stdout, part) != null);
}

test "explain lists every rule, and refuses a name that is not one" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const list = try explained(arena, &.{"explain"}, .inherit);
    try std.testing.expectEqual(rules.all.len, std.mem.count(u8, list.stdout, "\n"));
    const unknown = try explained(arena, &.{ "explain", "swallowed" }, .inherit);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 2 }, unknown.term);
    try std.testing.expect(std.mem.indexOf(u8, unknown.stderr, "Unknown rule 'swallowed'.") != null);
}

test "explain knows a question zanity.toml defines" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "zanity.toml", .data =
        \\[questions."guessed-rate"]
        \\question = "Does the function make up an exchange rate?"
        \\finding = "It makes up an exchange rate"
        \\fix = "Read the rate from the rates table."
        \\
    });
    const run = try explained(arena, &.{ "explain", "guessed-rate" }, .{ .path = try tmp.dir.realPathFileAlloc(std.testing.io, ".", arena) });
    if (run.stderr.len > 0) std.debug.print("{s}", .{run.stderr});
    try std.testing.expect(std.mem.indexOf(u8, run.stdout, "Read the rate from the rates table.") != null);
    try std.testing.expect(std.mem.indexOf(u8, run.stdout, "--rules guessed-rate --infer") != null);
}
