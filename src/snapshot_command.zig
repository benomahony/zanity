//! Recognises snapshot-writing options on direct test-runner commands, not shell programs.
const std = @import("std");
const assert = @import("assert.zig");
const strings = @import("strings.zig");

const Runner = enum { jest, vitest, playwright };
const Mode = enum { keeps, writes };

/// The runner whose options explicitly accept new snapshot output, if the command is literal.
pub fn updates(command: []const u8) ?[]const u8 {
    if (std.mem.indexOfScalar(u8, command, '\n') != null) assert.panic("snapshot checks take one command line, got {d} bytes spanning lines", .{command.len});
    const text = std.mem.trim(u8, strings.withoutComment(command), " \t\r");
    if (text.len > command.len) assert.panic("trimming a command made it longer: {s}", .{command});
    // Reject shell syntax, expansion, quoted arguments and wrappers whose arguments we cannot see.
    for (text) |byte| if (!std.ascii.isAlphanumeric(byte) and std.mem.indexOfScalar(u8, " \t-_./=:@", byte) == null) return null;
    var tokens = std.mem.tokenizeAny(u8, text, " \t");
    const first = tokens.next() orelse return null;
    const executable = runnerWord(&tokens, first) orelse return null;
    const name = for ([_][]const u8{ "./node_modules/.bin/", "node_modules/.bin/" }) |prefix| {
        if (std.mem.startsWith(u8, executable, prefix)) break executable[prefix.len..];
    } else executable;
    const runner = std.meta.stringToEnum(Runner, name) orelse return null;
    if (runner == .playwright and !std.mem.eql(u8, "test", tokens.next() orelse "")) return null;
    return if (writesSnapshots(&tokens, runner)) @tagName(runner) else null;
}

fn runnerWord(tokens: *std.mem.TokenIterator(u8, .any), first: []const u8) ?[]const u8 {
    if (first.len == 0) assert.panic("a command needs a literal executable word", .{});
    if (std.mem.indexOfAny(u8, first, " \t") != null) assert.panic("the executable token '{s}' contains whitespace; split the command first", .{first});
    if (std.mem.eql(u8, first, "npx")) {
        const next = tokens.next() orelse return null;
        return if (strings.contains(&.{ "--yes", "--no-install" }, next)) tokens.next() else next;
    }
    if (strings.contains(&.{ "npm", "pnpm" }, first)) {
        if (!std.mem.eql(u8, tokens.next() orelse "", "exec")) return null;
        const next = tokens.next() orelse return null;
        if (std.mem.eql(u8, first, "pnpm")) return next;
        // npm itself parses options unless a double dash hands parsing to the runner.
        if (std.mem.eql(u8, next, "--")) return tokens.next();
        return if (std.mem.eql(u8, tokens.next() orelse "", "--")) next else null;
    }
    return first;
}

fn writesSnapshots(tokens: *std.mem.TokenIterator(u8, .any), runner: Runner) bool {
    var mode: ?Mode = null;
    while (tokens.next()) |word| {
        if (word.len == 0) assert.panic("command tokenisation must not return empty words", .{});
        if (std.mem.indexOfAny(u8, word, " \t") != null) assert.panic("command token '{s}' still contains whitespace", .{word});
        if (std.mem.eql(u8, word, "--")) break;
        if (strings.contains(&.{ "--showConfig", "--show-config", "--help", "-h", "--version", "-v", "--listTests", "--list-tests", "--clearCache", "--clear-cache" }, word)) return false;
        if (runner == .vitest and strings.contains(&.{ "list", "bench", "init" }, word)) return false;
        const setting = option(runner, word, tokens.peek()) orelse continue;
        if (mode != null and mode.? != setting) return false;
        mode = setting;
    }
    return mode == .writes;
}

fn option(runner: Runner, word: []const u8, next: ?[]const u8) ?Mode {
    if (word.len == 0) assert.panic("a runner option must be a non-empty command token", .{});
    const equals = std.mem.indexOfScalar(u8, word, '=');
    const key = word[0 .. equals orelse word.len];
    if (key.len == 0) return null;
    const switches: []const []const u8 = switch (runner) {
        .jest => &.{ "-u", "--updateSnapshot", "--update-snapshot" },
        .vitest => &.{ "-u", "--update" },
        .playwright => &.{ "-u", "--update-snapshots" },
    };
    if (!strings.contains(switches, key)) return if (strings.contains(&.{ "--no-update", "--no-updateSnapshot", "--no-update-snapshot" }, key)) .keeps else null;
    if (equals) |at| {
        if (at >= word.len) assert.panic("the '=' of '{s}' is outside that option at byte {d}", .{ word, at });
        return valueMode(runner, word[at + 1 ..], true);
    }
    return valueMode(runner, next orelse "", false);
}

fn valueMode(runner: Runner, value: []const u8, attached: bool) Mode {
    if (std.mem.indexOfAny(u8, value, " \t") != null) assert.panic("snapshot option value '{s}' spans more than one word", .{value});
    if (value.len == 0) return if (attached) .keeps else .writes;
    if (strings.contains(&.{ "false", "none" }, value)) return .keeps;
    const mode_values: []const []const u8 = switch (runner) {
        .jest => &.{"true"},
        .vitest => &.{ "true", "all", "new" },
        .playwright => &.{ "all", "changed", "missing", "default" },
    };
    if (mode_values.len == 0) assert.panic("no explicit option values listed for {t}", .{runner});
    if (attached) return if (strings.contains(mode_values, value)) .writes else .keeps;
    if (runner == .playwright and value[0] != '-' and !strings.contains(mode_values, value)) return .keeps;
    return .writes;
}

test "snapshot options are interpreted only as arguments to known runners" {
    for ([_][]const u8{ "npx jest --ci --updateSnapshot", "npm exec -- jest -u", "npm exec jest -- -u", "pnpm exec vitest run --update", "./node_modules/.bin/playwright test -u changed" }) |line| {
        try std.testing.expect(updates(line) != null);
    }
    for ([_][]const u8{ "echo jest -u", "jest --ci # --updateSnapshot", "npm exec jest -u", "vitest run --update=false", "jest -u --no-updateSnapshot", "jest -- --updateSnapshot", "playwright test --update-snapshots none", "playwright install -u", "jest --listTests -u", "vitest list --update", "cat <<EOF" }) |line| {
        try std.testing.expectEqual(null, updates(line));
    }
}
