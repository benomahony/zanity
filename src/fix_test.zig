//! End-to-end tests of `zanity check --fix`: each fixture rewritten into its .fixed file with
//! nothing left to fix, and the fixes particular rules make.
const std = @import("std");
const assert = @import("assert.zig");
const zanity_cli = @import("zanity_cli");
const Io = std.Io;
const golden_test = @import("golden_test.zig");
const expectOutput = golden_test.expectOutput;

/// One --fix fixture, fixed twice in its own copy on its own thread.
const FixRun = struct {
    name: []const u8,
    fixtures: Io.Dir,
    work: []const u8,
    io: Io,
    arena: std.heap.ArenaAllocator,
    matched: bool = false,
    err: ?anyerror = null,

    fn fixTwice(job: *FixRun) void {
        if (job.name.len == 0) assert.panic("a --fix fixture has no name; the directory listing never gives empty names", .{});
        job.matched = job.compare() catch |e| {
            job.err = e;
            return;
        };
        if (job.matched and job.err != null) assert.panic("tests/fixtures/fix/{s} both matched and errored; fixTwice() records one or the other", .{job.name});
    }

    fn compare(job: *FixRun) !bool {
        if (std.mem.endsWith(u8, job.name, ".fixed")) assert.panic("treating the expected output tests/fixtures/fix/{s} as a fixture; the test must skip .fixed files", .{job.name});
        const arena = job.arena.allocator();
        const input = try job.fixtures.readFileAlloc(job.io, job.name, arena, .unlimited);
        const expected = try job.fixtures.readFileAlloc(job.io, try std.fmt.allocPrint(arena, "{s}.fixed", .{job.name}), arena, .unlimited);
        var work = try Io.Dir.cwd().openDir(job.io, job.work, .{});
        defer work.close(job.io);
        if (std.fs.path.dirname(job.name)) |parent| try work.createDirPath(job.io, parent);
        try work.writeFile(job.io, .{ .sub_path = job.name, .data = input });
        for (0..2) |_| _ = try zanity_cli.runBuiltZanityFixture(arena, job.io, .{ .argv = &.{ "check", "--fix", job.name }, .cwd = .{ .path = job.work } });
        const actual = try work.readFileAlloc(job.io, job.name, arena, .unlimited);
        if (std.mem.eql(u8, expected, actual)) return true;
        std.debug.print("\n--fix of tests/fixtures/fix/{s} differs from its .fixed file\n--- expected\n{s}--- actual\n{s}", .{ job.name, expected, actual });
        return false;
    }
};

test "--fix rewrites each fixture into its .fixed file and leaves nothing more to fix" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var fixtures = try Io.Dir.cwd().openDir(io, "tests/fixtures/fix", .{ .iterate = true });
    defer fixtures.close(io);
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    var jobs: std.ArrayList(FixRun) = .empty;
    defer for (jobs.items) |*job| job.arena.deinit();
    // A fixture keeps its path under tests/fixtures/fix, so one under .github/workflows/ is read as a workflow.
    var walker = try fixtures.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or std.mem.endsWith(u8, entry.basename, ".fixed")) continue;
        try jobs.append(arena, .{ .name = try arena.dupe(u8, entry.path), .fixtures = fixtures, .work = work, .io = io, .arena = .init(std.heap.page_allocator) });
    }
    var group: Io.Group = .init;
    for (jobs.items) |*job| group.async(io, FixRun.fixTwice, .{job});
    try group.await(io);
    var differ: usize = 0;
    for (jobs.items) |job| {
        if (job.err) |e| return e;
        differ += @intFromBool(!job.matched);
    }
    try std.testing.expect(jobs.items.len > 0);
    try std.testing.expectEqual(@as(usize, 0), differ);
}

test "unbounded-loop's fix names where the loop stops, leaving out breaks of inner loops and continues" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "loops.py", .data = "def poll(q):\n    while True:\n        for x in q.get():\n            if x:\n                break\n        if q.empty():\n            return None\n        continue\n\n\ndef spin():\n    while True:\n        pass\n" });
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    const run = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "--rules", "unbounded-loop", "--plain", "loops.py" }, .cwd = .{ .path = work } });
    try expectOutput(run.stdout, &.{ "fix=\"It stops only at line 7 (`return None`); add a limit", "fix=\"Give it a condition, or a limit such as a maximum number of attempts: nothing in it stops it" }, &.{});
}

test "--fix deletes a null check that the type check after it makes redundant" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "checks.py", .data = "def f(x):\n    assert x is not None\n    assert isinstance(x, int)\n    return x\n" });
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    _ = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "--fix", "--rules", "redundant-null-check", "checks.py" }, .cwd = .{ .path = work } });
    try std.testing.expectEqualStrings("def f(x):\n    assert isinstance(x, int)\n    return x\n", try tmp.dir.readFileAlloc(io, "checks.py", arena, .unlimited));
}

test "precedence-trap's fix shows how the code runs and the grouping it reads as" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "traps.ts", .data = "export function f(a: number, b: number, c: number, y: boolean): void {\n  if (!y == true) {}\n  if (a & b == c) {}\n  if (a == b & c) {}\n}\n" });
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    const run = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "--rules", "precedence-trap", "--plain", "traps.ts" }, .cwd = .{ .path = work } });
    try expectOutput(run.stdout, &.{ "It runs as `(!y) == true`; if you meant `!(y == true)`", "It runs as `a & (b == c)`; if you meant `(a & b) == c`", "It runs as `(a == b) & c`; if you meant `a == (b & c)`" }, &.{});
}

test "precedence-trap reads an operator set off by a form feed or vertical tab, which JavaScript counts as whitespace" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "traps.ts", .data = "export function f(a: number, b: number, c: number, y: boolean): void {\n  if (a &\x0cb == c) {}\n  if (!\x0b\x0c\x0by == true) {}\n}\n" });
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    const run = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "--rules", "precedence-trap", "--plain", "traps.ts" }, .cwd = .{ .path = work } });
    try expectOutput(run.stdout, &.{ "It runs as `a & (b == c)`; if you meant `(a & b) == c`", "if you meant `!(" }, &.{});
}

test "--fix renames a non-canonical name in every file that writes it, unless the new name is taken or the name is one word" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const files = [_][3][]const u8{
        .{ "zanity.toml", "[vocabulary.synonyms]\ninvoice = [\"bill\"]\ncustomer = [\"client\"]\n", "" },
        .{ "billing.py", "def send_bill(total):\n    return total\n\n\ndef bill():\n    return 1\n", "def send_invoice(total):\n    return total\n\n\ndef bill():\n    return 1\n" },
        .{ "main.py", "from billing import send_bill\n\n# send_bill posts it\nprint(send_bill(3), resend_bill)\n", "from billing import send_invoice\n\n# send_invoice posts it\nprint(send_invoice(3), resend_bill)\n" },
        .{ "app.ts", "export function loadClient(id: number): number {\n  return id;\n}\nexport const x = loadClient(1);\n", "export function loadCustomer(id: number): number {\n  return id;\n}\nexport const x = loadCustomer(1);\n" },
        .{ "main.go", "package main\n\nfunc FetchBill() int { return 1 }\n\nfunc main() { _ = FetchBill(); FetchInvoice() }\n\nfunc FetchInvoice() {}\n", "" },
    };
    for (files) |f| try tmp.dir.writeFile(io, .{ .sub_path = f[0], .data = f[1] });
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    const run = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "--fix", "--plain", "--rules", "non-canonical-term", "." }, .cwd = .{ .path = work } });
    try expectOutput(run.stdout, &.{ "fix=\"Rename it to 'invoice'.\"", "fix=\"Rename it to 'FetchInvoice' by hand: 'FetchInvoice' is already written at main.go:5, so --fix leaves it.\"" }, &.{"send_bill"});
    try expectOutput(run.stderr, &.{"fixed 2 findings in 3 files"}, &.{});
    for (files) |f| {
        const expected = if (f[2].len > 0) f[2] else f[1];
        try std.testing.expectEqualStrings(expected, try tmp.dir.readFileAlloc(io, f[0], arena, .unlimited));
    }
}

test "dead-parameter counts only the calls that pass the parameter, and says so when none does" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const run = try zanity_cli.runBuiltZanityFixture(arena_state.allocator(), std.testing.io, .{ .argv = &.{ "check", "--plain", "--rules", "dead-parameter", "omitted.py", "omitted_js.js" }, .cwd = .{ .path = "tests/golden/parameters" } });
    try expectOutput(run.stdout, &.{
        "'seed' is a parameter of 'omitted' that its body never uses, so a value passed for it has no effect.",
        "Remove 'seed' from 'omitted'; no call in this file passes it, but calls in other files might. If the body was meant to use 'seed', that is the bug to fix instead.",
        "Remove 'seed' from 'sometimes' and its argument from the 2 calls to 'sometimes' in this file",
        "'seed' is a parameter of 'always' that its body never uses, so every caller passes a value for nothing.",
        "Remove 'seed' from 'always' and its argument from the 2 calls to 'always' in this file",
        "Remove 'seed' from 'spread' and its argument from the 1 call to 'spread' in this file",
        "Remove 'seed' from 'by_name_only' and its argument from the 1 call to 'by_name_only' in this file",
        "Remove 'seed' from 'solve' and its argument from the 2 calls to 'solve' in this file",
        "Remove 'seed' from 'sized'; no call in this file passes it",
    }, &.{"from the 3 calls"});
}

test "context-leak tells Java, which cannot re-export, to call through the exported class" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "src/com/acme/billing");
    try tmp.dir.createDirPath(io, "src/com/acme/shipping");
    const files = [_][2][]const u8{
        .{ "zanity.toml", "[contexts.billing]\ninclude = [\"src/com/acme/billing/**\"]\nexports = [\"src/com/acme/billing/Billing.java\"]\n\n[contexts.shipping]\ninclude = [\"src/com/acme/shipping/**\"]\n" },
        .{ "src/com/acme/billing/Billing.java", "package com.acme.billing;\n\npublic class Billing {\n    public static int post(int amount) {\n        return Ledger.postEntry(amount);\n    }\n}\n" },
        .{ "src/com/acme/billing/Ledger.java", "package com.acme.billing;\n\npublic class Ledger {\n    public static int postEntry(int amount) {\n        return amount;\n    }\n}\n" },
        .{ "src/com/acme/shipping/Dispatch.java", "package com.acme.shipping;\n\nimport com.acme.billing.Ledger;\n\npublic class Dispatch {\n    public static int dispatch(int cost) {\n        return Ledger.postEntry(cost);\n    }\n}\n" },
    };
    for (files) |f| try tmp.dir.writeFile(io, .{ .sub_path = f[0], .data = f[1] });
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    const run = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "--plain", "--rules", "context-leak", "." }, .cwd = .{ .path = work } });
    try expectOutput(run.stdout, &.{"fix=\"Call through 'src/com/acme/billing/Billing.java', which billing exports, instead of importing Ledger from 'src/com/acme/billing/Ledger.java'; if 'src/com/acme/billing/Billing.java' does not offer what you need yet, add a method there that calls it.\""}, &.{"re-export"});
}

test "--fix takes a leaked name from the context's exported module only when that module re-exports the same name" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "billing");
    try tmp.dir.createDirPath(io, "tax");
    try tmp.dir.createDirPath(io, "shipping");
    const files = [_][3][]const u8{
        .{ "zanity.toml", "[contexts.billing]\ninclude = [\"billing/**\"]\nexports = [\"billing/__init__.py\"]\n\n[contexts.tax]\ninclude = [\"tax/**\"]\nexports = [\"tax/__init__.py\"]\n\n[contexts.shipping]\ninclude = [\"shipping/**\"]\n", "" },
        .{ "billing/__init__.py", "from billing.ledger import post_entry\n", "" },
        .{ "billing/ledger.py", "def post_entry(amount):\n    return amount\n", "" },
        .{ "tax/__init__.py", "def rate(amount):\n    return amount\n", "" },
        .{ "tax/rates.py", "def rate(amount):\n    return amount * 2\n", "" },
        .{ "shipping/dispatch.py", "from billing.ledger import post_entry\nfrom tax.rates import rate\nimport billing.ledger\n\n\ndef dispatch(cost):\n    return post_entry(rate(cost)) + billing.ledger.post_entry(cost)\n", "from billing import post_entry\nfrom tax.rates import rate\nimport billing.ledger\n\n\ndef dispatch(cost):\n    return post_entry(rate(cost)) + billing.ledger.post_entry(cost)\n" },
    };
    for (files) |f| try tmp.dir.writeFile(io, .{ .sub_path = f[0], .data = f[1] });
    const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    const run = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", "--fix", "--plain", "--rules", "context-leak", "." }, .cwd = .{ .path = work } });
    try expectOutput(run.stdout, &.{ "fix=\"Import rate from 'tax/__init__.py', which tax exports, not from 'tax/rates.py'", "line=3" }, &.{"line=1\t"});
    try expectOutput(run.stderr, &.{"fixed 1 finding in 1 file"}, &.{});
    for (files) |f| {
        const expected = if (f[2].len > 0) f[2] else f[1];
        try std.testing.expectEqualStrings(expected, try tmp.dir.readFileAlloc(io, f[0], arena, .unlimited));
    }
}
