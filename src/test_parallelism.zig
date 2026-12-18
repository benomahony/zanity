//! Test runner settings and shell command chains that serialize test execution.
const std = @import("std");
const assert = @import("assert.zig");
const strings = @import("strings.zig");
const release_checks = @import("release_checks.zig");
const release_text = @import("release_text.zig");
const ProjectRun = @import("project_run.zig").ProjectRun;
const ArtifactLine = @import("artifacts.zig").ArtifactLine;

const Runner = struct { command: []const u8, flags: []const []const u8, switches: []const []const u8 = &.{}, advice: []const u8 };
const runners = [_]Runner{
    .{ .command = "pytest", .flags = &.{ "-n", "--numprocesses" }, .switches = &.{ "-n0", "-n1", "--dist=no" }, .advice = "Install pytest-xdist and use pytest -n auto, or a bounded worker count above one; isolate each worker's files, ports and database state." },
    .{ .command = "jest", .flags = &.{ "-w", "--maxworkers", "--max-workers" }, .switches = &.{ "--runinband", "--run-in-band", "-i" }, .advice = "Remove --runInBand and the single worker limit; use Jest's default worker pool or a bounded --maxWorkers value above one, with isolated test state." },
    .{ .command = "vitest", .flags = &.{ "--maxworkers", "--max-workers" }, .switches = &.{ "--no-file-parallelism", "--fileparallelism=false", "--file-parallelism=false" }, .advice = "Enable fileParallelism and remove the single worker limit; use a bounded worker pool and isolate each test file's resources." },
    .{ .command = "playwright test", .flags = &.{ "--workers", "-j" }, .advice = "Remove the single worker limit or set Playwright workers above one; give each test its own browser context and backend data." },
    .{ .command = "cargo test", .flags = &.{"--test-threads"}, .advice = "Remove --test-threads=1 to restore Rust's parallel test harness; isolate shared resources before running tests concurrently." },
    .{ .command = "go test", .flags = &.{ "-parallel", "-p" }, .advice = "Raise the explicit -parallel or -p limit above one; use t.Parallel for independent tests and isolate shared resources." },
    .{ .command = "ctest", .flags = &.{ "-j", "--parallel" }, .advice = "Run ctest --parallel with a bounded worker count above one; declare resource locks only for tests that share an exclusive resource." },
};

/// Checks one project line after the project's normal suppression and comment handling.
pub fn checkLine(run: ProjectRun, line: ArtifactLine, section: []const u8) !void {
    if (line.path.len == 0) assert.panic("a test runner setting needs its project file path", .{});
    if (line.lower.len == 0) assert.panic("test runner checks require a nonempty project line", .{});
    const content = strings.withoutComment(line.lower);
    var advice = settingAdvice(line.path, section, content);
    const text = run.facts.text;
    var buffer: [release_text.command_window_bytes]u8 = undefined;
    const command = release_text.unquote(&buffer, commandValue(content));
    var commands = std.mem.tokenizeAny(u8, command, ";&|");
    var tests: usize = 0;
    while (commands.next()) |part| {
        const one = release_checks.withoutRunners(std.mem.trim(u8, part, " \t"));
        const runner = runnerFor(one) orelse {
            if (testScript(one)) tests += 1;
            continue;
        };
        tests += 1;
        if (serialFlags(runner, one[runner.command.len..])) advice = runner.advice;
    }
    if (advice) |fix| if (run.enabled.enabled("serial-test-runner")) {
        try run.findings.add(.{ .path = line.path, .line = line.row, .column = line.column, .rule = "serial-test-runner", .message = try text.format("'{s}' explicitly limits test execution to one worker or disables parallel execution.", .{strings.header(line.text)}), .fix = fix });
    };
    if (tests > 1 and sequentialChain(command) and run.enabled.enabled("serial-test-command-chain")) {
        try run.findings.add(.{ .path = line.path, .line = line.row, .column = line.column, .rule = "serial-test-command-chain", .message = try text.format("'{s}' waits for one test command to finish before starting another.", .{strings.header(line.text)}) });
    }
}

fn settingAdvice(path: []const u8, section: []const u8, content: []const u8) ?[]const u8 {
    if (path.len == 0) assert.panic("a test setting needs its configuration path", .{});
    if (std.mem.indexOfScalar(u8, content, '\n') != null) assert.panic("setting '{s}' spans lines; pass one setting", .{content});
    const runner = configuredRunner(path, section) orelse return null;
    if (settingValue(content, "addopts")) |value| if (serialFlags(runner, value)) return runner.advice;
    const settings = [_][2][]const u8{ .{ "maxworkers", "1" }, .{ "workers", "1" }, .{ "fileparallelism", "false" } };
    for (settings) |setting| {
        const value = settingValue(content, setting[0]) orelse continue;
        if (std.mem.eql(u8, value, setting[1])) return runner.advice;
    }
    return null;
}

fn configuredRunner(path: []const u8, section: []const u8) ?Runner {
    if (path.len == 0) assert.panic("test configuration needs a file name", .{});
    if (std.mem.indexOfScalar(u8, section, '\n') != null) assert.panic("a configuration section must fit on one line", .{});
    const name = std.fs.path.basename(path);
    if (std.mem.eql(u8, name, "pytest.ini") or std.mem.eql(u8, section, "[tool.pytest.ini_options]") or std.mem.eql(u8, section, "[pytest]")) return runners[0];
    for ([_][]const u8{ "jest.config.", "vitest.config.", "playwright.config." }, 1..) |prefix, i| {
        if (std.mem.startsWith(u8, name, prefix)) return runners[i];
    }
    return null;
}

fn settingValue(line: []const u8, key: []const u8) ?[]const u8 {
    if (key.len == 0) assert.panic("a test setting must have a key", .{});
    if (std.mem.indexOfAny(u8, key, " :=\n") != null) assert.panic("test setting key '{s}' contains a separator", .{key});
    const trimmed = std.mem.trimStart(u8, line, " \t\"'");
    if (!std.mem.startsWith(u8, trimmed, key)) return null;
    const rest = std.mem.trimStart(u8, trimmed[key.len..], " \t\"'");
    if (rest.len == 0 or (rest[0] != '=' and rest[0] != ':')) return null;
    return std.mem.trim(u8, rest[1..], " \t\"',");
}

fn commandValue(line: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, line, '\n') != null) assert.panic("a command setting must be one line", .{});
    const trimmed = std.mem.trimStart(u8, line, " \t-");
    const quoted = std.mem.startsWith(u8, trimmed, "\"");
    const tail = if (!quoted) trimmed else trimmed[(std.mem.indexOfScalarPos(u8, trimmed, 1, '"') orelse 0) + 1 ..];
    // A wholly quoted line, as a shell array element or a bare path argument is, leaves afterKey() no
    // tail, and afterKey() asserts on an empty setting, so the line's own text is its command.
    const value = if (std.mem.startsWith(u8, trimmed, "run:")) trimmed[4..] else if (quoted and tail.len > 0) release_text.afterKey(tail) orelse trimmed else trimmed;
    const command = std.mem.trim(u8, value, " \t\"',");
    if (command.len > line.len) assert.panic("extracted {d} command bytes from a {d} byte line; only remove delimiters", .{ command.len, line.len });
    return command;
}

fn runnerFor(command: []const u8) ?Runner {
    if (std.mem.indexOfAny(u8, command, ";&|") != null) assert.panic("split chained commands before identifying a runner", .{});
    if (std.mem.trimStart(u8, command, " \t").len != command.len) assert.panic("command '{s}' starts with whitespace; trim it before identifying its runner", .{command});
    for (runners) |runner| {
        if (!std.mem.startsWith(u8, command, runner.command)) continue;
        if (command.len == runner.command.len or std.ascii.isWhitespace(command[runner.command.len])) return runner;
    }
    return null;
}

fn serialFlags(runner: Runner, arguments: []const u8) bool {
    if (runner.command.len == 0) assert.panic("serial flags require a known test runner", .{});
    if (runner.flags.len == 0) assert.panic("test runner '{s}' defines no worker flags", .{runner.command});
    const pytest = std.mem.eql(u8, runner.command, "pytest");
    var words = std.mem.tokenizeAny(u8, arguments, " \t\"'");
    while (words.next()) |word| {
        if (strings.contains(runner.switches, word)) return true;
        const equal = std.mem.indexOfScalar(u8, word, '=');
        const key = if (equal) |at| word[0..at] else word;
        if (key.len == 0 or !strings.contains(runner.flags, key)) continue;
        const value = if (equal) |at| word[at + 1 ..] else words.next() orelse return false;
        if (std.mem.eql(u8, value, "1") or (pytest and std.mem.eql(u8, value, "0"))) return true;
    }
    return false;
}

fn sequentialChain(command: []const u8) bool {
    if (std.mem.indexOfScalar(u8, command, '\n') != null) assert.panic("a shell chain must fit on one project line", .{});
    var at: usize = 0;
    var chained = false;
    while (at < command.len) : (at += 1) {
        const byte = command[at];
        if (byte == '|') return false;
        if (byte == ';') chained = true;
        if (byte != '&') continue;
        if (at + 1 == command.len or command[at + 1] != '&') return false;
        chained = true;
        at += 1;
    }
    if (at > command.len) assert.panic("command scan reached {d} past {d} bytes; advance only over existing characters", .{ at, command.len });
    return chained;
}

/// The source span of the root package scripts object, excluding descriptive metadata.
fn packageScripts(source: []const u8) ![]const u8 {
    if (source.len == 0) return error.UnexpectedEndOfInput;
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    var scanner = std.json.Scanner.initCompleteInput(arena.allocator(), source);
    defer scanner.deinit();
    if (std.meta.activeTag(try scanner.next()) != .object_begin) return error.UnexpectedToken;
    while (scanner.cursor < source.len) {
        const token = try scanner.nextAlloc(arena.allocator(), .alloc_if_needed);
        switch (token) {
            .object_end => return source[0..0],
            .string, .allocated_string => |key| {
                const start = scanner.cursor;
                try scanner.skipValue();
                if (start >= scanner.cursor) assert.panic("JSON value at {d} ended at {d}; each value must consume input", .{ start, scanner.cursor });
                if (scanner.cursor > source.len) assert.panic("package script ends at {d}, beyond its {d} source bytes", .{ scanner.cursor, source.len });
                if (std.mem.eql(u8, key, "scripts")) return source[start..scanner.cursor];
            },
            else => return error.UnexpectedToken,
        }
    }
    return error.UnexpectedEndOfInput;
}

fn testScript(command: []const u8) bool {
    if (std.mem.indexOfAny(u8, command, ";&|") != null) assert.panic("split shell chains before identifying test scripts", .{});
    if (std.mem.trimStart(u8, command, " \t").len != command.len) assert.panic("command '{s}' has leading whitespace; trim it before identifying test scripts", .{command});
    const scripts = [_][]const u8{ "npm test", "npm run test", "pnpm test", "pnpm run test", "yarn test", "yarn run test", "bun test", "bun run test" };
    for (scripts) |script| {
        if (!std.mem.startsWith(u8, command, script)) continue;
        if (command.len == script.len or std.ascii.isWhitespace(command[script.len]) or command[script.len] == ':') return true;
    }
    return false;
}

/// The command-bearing source, restricted to root scripts in package manifests.
pub fn commandsIn(path: []const u8, source: []const u8) ![]const u8 {
    if (path.len == 0) assert.panic("command source needs its project file path", .{});
    const commands = if (std.mem.eql(u8, std.fs.path.basename(path), "package.json")) try packageScripts(source) else source;
    if (commands.len > source.len) assert.panic("{s}: found {d} command bytes in {d} source bytes", .{ path, commands.len, source.len });
    return commands;
}

/// Whether a complete project line belongs to the file's executable command region.
pub fn isCommandLine(commands: []const u8, line: []const u8) bool {
    if (line.len == 0) assert.panic("project command checks require a nonempty line", .{});
    if (std.mem.indexOfScalar(u8, line, '\n') != null) assert.panic("command line '{s}' spans lines; split project files before checking them", .{line});
    return @intFromPtr(line.ptr) >= @intFromPtr(commands.ptr) and @intFromPtr(line.ptr) + line.len <= @intFromPtr(commands.ptr) + commands.len;
}
