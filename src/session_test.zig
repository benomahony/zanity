//! Driving `zanity lsp` from a test: framing the protocol's messages, opening and closing a
//! project, and reading what the server answers.
const std = @import("std");
const assert = @import("assert.zig");
const zanity_cli = @import("zanity_cli");

const Io = std.Io;

/// A zanity lsp session: its command, the messages it is sent, the environment it runs in and,
/// when given, the directory it starts in.
pub const Session = struct { argv: []const []const u8, messages: []const []const u8, environ: *const std.process.Environ.Map, cwd: ?[]const u8 = null };

/// The initialize, initialized, shutdown and exit a client sends to open `root` and close it again.
pub fn openAndClose(arena: std.mem.Allocator, root: []const u8) ![4][]const u8 {
    if (!std.fs.path.isAbsolute(root)) assert.panic("opening '{s}', a relative root; LSP roots are file:// URIs of absolute paths", .{root});
    const initialize = try std.fmt.allocPrint(arena, "{{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{{\"rootUri\":\"file://{s}\",\"capabilities\":{{}}}}}}", .{root});
    if (std.mem.indexOf(u8, initialize, root) == null) assert.panic("the initialize request does not name '{s}'", .{root});
    return .{ initialize, "{\"jsonrpc\":\"2.0\",\"method\":\"initialized\",\"params\":{}}", "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"shutdown\"}", "{\"jsonrpc\":\"2.0\",\"method\":\"exit\"}" };
}

/// What the session's zanity lsp writes to stdout, after it exits cleanly.
pub fn serve(arena: std.mem.Allocator, io: Io, session: Session) ![]const u8 {
    if (session.argv.len == 0) assert.panic("serving no command; pass lsp and its options", .{});
    if (session.messages.len == 0) assert.panic("serving {s} with no messages; send at least initialize and exit", .{session.argv[0]});
    var input: std.ArrayList(u8) = .empty;
    for (session.messages) |m| try input.appendSlice(arena, try frame(arena, m));
    var child = try zanity_cli.spawn(arena, io, .{ .argv = session.argv, .stdin = .pipe, .stdout = .pipe, .stderr = .ignore, .environ_map = session.environ, .cwd = if (session.cwd) |c| .{ .path = c } else .inherit });
    try child.stdin.?.writeStreamingAll(io, input.items);
    child.stdin.?.close(io);
    child.stdin = null;
    var buffer: [4096]u8 = undefined;
    var reader = child.stdout.?.readerStreaming(io, &buffer);
    const output = try reader.interface.allocRemaining(arena, .unlimited);
    try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, try child.wait(io));
    return output;
}

/// One LSP message, framed as the protocol sends it.
fn frame(arena: std.mem.Allocator, body: []const u8) ![]const u8 {
    if (body.len == 0 or body[0] != '{') assert.panic("framing '{s}', which is not a JSON object; pass an LSP request object", .{body});
    const framed = try std.fmt.allocPrint(arena, "Content-Length: {d}\r\n\r\n{s}", .{ body.len, body });
    if (!std.mem.endsWith(u8, framed, body)) assert.panic("the frame of '{s}' does not end with it; fix frame() to append the body after its header", .{body});
    return framed;
}
