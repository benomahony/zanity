const std = @import("std");
const assert = @import("assert.zig");
const golden = @import("golden_test.zig");
const session_test = @import("session_test.zig");
const expectOutput = golden.expectOutput;
const exited = golden.exited;
const zanity_cli = @import("zanity_cli");
const limits_test = @import("limits_test.zig");

const Io = std.Io;

const orders =
    \\def fetch_order(order_id):
    \\    return order_id
    \\
    \\
    \\def order_lines(order):
    \\    return order.lines
    \\
    \\# ---------- order-line functions ----------
    \\def order_lines_fetch(order):
    \\    """Send a charge to a card."""
    \\    lines = order.lines
    \\    fetched = lines.fetch()
    \\    return fetched
    \\
    \\
    \\def charge_card(card):
    \\    return card
    \\
    \\
    \\def send_invoice(invoice):
    \\    """Charge the customer's card for the invoice and mark it paid."""
    \\    total = invoice.total
    \\    card = invoice.card
    \\    card.charge(total)
    \\    invoice.paid = True
    \\    return invoice
    \\
;

const purchases =
    \\def retrieve_purchase(purchase_id):
    \\    return purchase_id
    \\
    \\
    \\def bill_card(card):
    \\    return card
    \\
    \\
    \\def charge_invoice(invoice):
    \\    total = invoice.total
    \\    card = invoice.card
    \\    card.charge(total)
    \\    invoice.paid = True
    \\    return invoice
    \\
    \\
    \\
    \\def main():
    \\    """Send a charge to a card."""
    \\    lines = order.lines
    \\    fetched = lines.fetch()
    \\    return fetched
    \\
;

const EmbedRun = struct {
    tmp: std.testing.TmpDir,
    child: std.process.Child,
    env: std.process.Environ.Map,
    work: []const u8,

    fn initEmbedRun(arena: std.mem.Allocator, io: Io, reachable: bool) !EmbedRun {
        var tmp = std.testing.tmpDir(.{});
        const work = try std.fs.path.join(arena, &.{ ".zig-cache", "tmp", &tmp.sub_path });
        const dir = try Io.Dir.cwd().realPathFileAlloc(io, work, arena);
        var env = std.process.Environ.Map.init(arena);
        // The mock imports tests/loopback.py, the server every mock listens with.
        try env.put("PYTHONPATH", "tests");
        try env.put("MOCK_EMBED_LOG", try std.fs.path.join(arena, &.{ dir, "requests.log" }));
        try env.put("ZANITY_STORE", try std.fs.path.join(arena, &.{ dir, "store.db" }));
        var child = try std.process.spawn(io, .{ .argv = &.{ "python3", "tests/embed/mock_embeddings.py" }, .stdin = .pipe, .stdout = .pipe, .environ_map = &env });
        var buffer: [64]u8 = undefined;
        var reader = child.stdout.?.reader(io, &buffer);
        const port = try reader.interface.takeDelimiterExclusive('\n');
        if (port.len == 0 or port.len > 5) assert.panic("the mock embeddings server printed '{s}' instead of a port; check tests/embed/mock_embeddings.py prints its port first", .{port});
        const url = if (reachable) try std.fmt.allocPrint(arena, "http://127.0.0.1:{s}", .{port}) else "http://127.0.0.1:9";
        try tmp.dir.writeFile(io, .{ .sub_path = "zanity.toml", .data = try std.fmt.allocPrint(arena, "[semantic]\nurl = \"{s}\"\n\n[contexts.billing]\ninclude = [\"src/billing/**\"]\n\n[contexts.core]\ninclude = [\"src/core/**\"]\n", .{url}) });
        try tmp.dir.createDirPath(io, "src/core");
        try tmp.dir.createDirPath(io, "src/billing");
        try tmp.dir.writeFile(io, .{ .sub_path = "src/core/orders.py", .data = orders });
        try tmp.dir.writeFile(io, .{ .sub_path = "src/billing/purchases.py", .data = purchases });
        return .{ .tmp = tmp, .child = child, .env = env, .work = work };
    }

    fn run(self: *EmbedRun, arena: std.mem.Allocator, io: Io, argv: []const []const u8) !std.process.RunResult {
        if (argv.len == 0) assert.panic("running zanity with no command", .{});
        if (self.work.len == 0) assert.panic("running zanity in no directory; initEmbedRun() sets it", .{});
        return exited(try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = argv, .cwd = .{ .path = self.work }, .environ_map = &self.env }), argv[0]);
    }
};

test "--semantic reports names that mean the same, names in the wrong context and bodies doing one job, then reuses what it found or every vector" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var project = try EmbedRun.initEmbedRun(arena, io, true);
    defer project.tmp.cleanup();
    defer project.child.kill(io);
    const first = try project.run(arena, io, &.{ "check", ".", "--semantic", "--plain" });
    try expectOutput(first.stdout, &.{ "'retrieve_purchase' and 'fetch_order' name the same idea in unrelated words", "'retrieve_purchase' reads like core vocabulary but lives in billing", "'charge_card' reads like billing vocabulary but lives in core", "'charge_invoice' does what 'send_invoice' in src/core/orders.py:20 does", "'order_lines_fetch': its docstring disagrees with its body and name", "fix=\"Rewrite the docstring \\\"Send a charge to a card.\\\" to say what 'order_lines_fetch' does, which its body does too.\"" }, &.{"'main': its"});
    try expectOutput(first.stderr, &.{"0 from the store, 20 embedded by google/embeddinggemma-2"}, &.{});
    const second = try project.run(arena, io, &.{ "check", ".", "--semantic", "--plain" });
    try std.testing.expectEqualStrings(first.stdout, second.stdout);
    try expectOutput(second.stderr, &.{"zanity: --semantic reported what it found last run, as no file, setting or zanity has changed."}, &.{"from the store"});
    const settings = try project.tmp.dir.readFileAlloc(io, "zanity.toml", arena, .unlimited);
    try project.tmp.dir.writeFile(io, .{ .sub_path = "zanity.toml", .data = try std.mem.concat(arena, u8, &.{ settings, "# changed\n" }) });
    const third = try project.run(arena, io, &.{ "check", ".", "--semantic", "--plain" });
    try std.testing.expectEqualStrings(first.stdout, third.stdout);
    try expectOutput(third.stderr, &.{"20 from the store, 0 embedded"}, &.{"reported what it found last run"});
}

test "every command that embeds reuses the store, so running each again sends the server nothing" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var project = try EmbedRun.initEmbedRun(arena, io, true);
    defer project.tmp.cleanup();
    defer project.child.kill(io);
    const commands = [_][]const []const u8{
        &.{ "check", ".", "--semantic", "--plain" },
        &.{ "search", "charge", "the", "card" },
        &.{ "search", "retrieve", "order", "--names" },
        &.{ "search", "charge", "a", "card", "--docs" },
    };
    const settings = try project.tmp.dir.readFileAlloc(io, "zanity.toml", arena, .unlimited);
    if (!std.mem.startsWith(u8, settings, "[semantic]\n")) assert.panic("the embedding project's zanity.toml starts '{s}', not [semantic]; initEmbedRun() writes it", .{settings[0..@min(settings.len, 20)]});
    try project.tmp.dir.writeFile(io, .{ .sub_path = "zanity.toml", .data = try std.mem.concat(arena, u8, &.{ "[semantic]\nenabled = true\n", settings["[semantic]\n".len..] }) });
    const root = try project.tmp.dir.realPathFileAlloc(io, ".", arena);
    const messages = try session_test.openAndClose(arena, root);
    const session: session_test.Session = .{ .argv = &.{"lsp"}, .messages = &messages, .environ = &project.env, .cwd = root };
    for (commands) |argv| _ = try project.run(arena, io, argv);
    _ = try session_test.serve(arena, io, session);
    try std.testing.expect((try project.tmp.dir.readFileAlloc(io, "requests.log", arena, .unlimited)).len > 0);
    try project.tmp.dir.deleteFile(io, "requests.log");
    for (commands) |argv| {
        _ = try project.run(arena, io, argv);
        try expectNothingSent(arena, io, project.tmp.dir, argv[0]);
    }
    _ = try session_test.serve(arena, io, session);
    try expectNothingSent(arena, io, project.tmp.dir, "lsp");
}

/// Fails, naming `command` and what it sent, when the embeddings server logged any request.
fn expectNothingSent(arena: std.mem.Allocator, io: Io, dir: Io.Dir, command: []const u8) !void {
    if (command.len == 0) assert.panic("checking what no command sent; name the zanity command that ran", .{});
    const sent = dir.readFileAlloc(io, "requests.log", arena, .unlimited) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    if (sent.len == 0) assert.panic("the mock wrote an empty requests.log; it writes one line per request", .{});
    std.debug.print("zanity {s} sent the embeddings server {s}\n", .{ command, sent });
    return error.TestUnexpectedResult;
}

test "zanity search lists the function closest to the query as path:line:col: text" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var project = try EmbedRun.initEmbedRun(arena, io, true);
    defer project.tmp.cleanup();
    defer project.child.kill(io);
    const found = try project.run(arena, io, &.{ "search", "charge", "the", "card", "--limit", "1" });
    try std.testing.expectEqualStrings("src/core/orders.py:20:5: def send_invoice(invoice):\n", found.stdout);
    const names = try project.run(arena, io, &.{ "search", "retrieve", "order", "--names", "--json" });
    try expectOutput(names.stdout, &.{"\"text\":\"function retrieve_purchase\""}, &.{});
}

test "--semantic sends a function that is not UTF-8 as text" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var project = try EmbedRun.initEmbedRun(arena, io, true);
    defer project.tmp.cleanup();
    defer project.child.kill(io);
    try project.tmp.dir.writeFile(io, .{ .sub_path = "src/core/latin.py", .data = "def charge_cafe(order):\n    label = 'caf\xe9'\n    return send(order, label)\n" });
    const run = try project.run(arena, io, &.{ "check", ".", "--semantic", "--plain" });
    try expectOutput(run.stderr, &.{"embedded by google/embeddinggemma-2"}, &.{"ConnectionFailed"});
}

test "--semantic with no server listening says how to start one" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var project = try EmbedRun.initEmbedRun(arena, io, false);
    defer project.tmp.cleanup();
    defer project.child.kill(io);
    const failed = try project.run(arena, io, &.{ "check", ".", "--semantic", "--plain" });
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 74 }, failed.term);
    try expectOutput(failed.stderr, &.{ "ConnectionFailed", "Start an OpenAI-compatible embeddings server" }, &.{});
}

test "check and search reject a remote HTTP embeddings URL before connecting" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const work = try tmp.dir.realPathFileAlloc(io, ".", arena);
    try tmp.dir.writeFile(io, .{ .sub_path = "zanity.toml", .data = "[semantic]\nurl = \"http://embeddings.example.invalid\"\n" });
    const check = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "check", ".", "--semantic", "--plain" }, .cwd = .{ .path = work } });
    const search = try zanity_cli.runBuiltZanityFixture(arena, io, .{ .argv = &.{ "search", "orders" }, .cwd = .{ .path = work } });
    for ([_]std.process.RunResult{ check, search }) |result| {
        try std.testing.expectEqual(std.process.Child.Term{ .exited = 2 }, result.term);
        try expectOutput(result.stderr, &.{ "Remote embeddings require HTTPS", "HTTP is only allowed on loopback" }, &.{"ConnectionFailed"});
    }
}

test "--semantic past a limit names the setting to raise, and runs with every limit at its most" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var project = try EmbedRun.initEmbedRun(arena, io, true);
    defer project.tmp.cleanup();
    defer project.child.kill(io);
    const settings = try project.tmp.dir.readFileAlloc(io, "zanity.toml", arena, .unlimited);
    for ([_][]const u8{ "embeddings", "embedding_values", "embedding_text_bytes" }) |key| {
        try project.tmp.dir.writeFile(io, .{ .sub_path = "zanity.toml", .data = try std.fmt.allocPrint(arena, "{s}\n[limits]\n{s} = 4\n", .{ settings, key }) });
        const short = try project.run(arena, io, &.{ "check", ".", "--semantic", "--plain" });
        try expectOutput(short.stderr, &.{ "than zanity has room for", try std.fmt.allocPrint(arena, "Raise {s} under [limits]", .{key}) }, &.{});
    }
    try project.tmp.dir.writeFile(io, .{ .sub_path = "zanity.toml", .data = try std.mem.concat(arena, u8, &.{ settings, "\n", try limits_test.everyLimitAtMost(arena) }) });
    const most = try project.run(arena, io, &.{ "check", ".", "--semantic", "--plain" });
    try expectOutput(most.stderr, &.{"embedded by google/embeddinggemma-2"}, &.{});
}
