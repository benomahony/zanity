const std = @import("std");
extern "browser" fn windowOpen(url: [*:0]const u8, target: [*:0]const u8, features: [*:0]const u8) void;

fn requestOrders(client: *std.http.Client) !void {
    _ = try client.fetch(.{ .location = .{ .url = "http://orders.example.invalid/api?token=fixture" } });
    _ = try client.fetch(.{ .location = .{ .url = "https://orders.example.invalid/api?token=fixture" } });
    _ = try client.fetch(.{ .location = .{ .url = "https://orders.example.invalid/api?page=2" } });
    _ = try client.fetch(.{ .location = .{ .url = "http://localhost:8080/api" } });
}

fn respondHtml(request: *std.http.Server.Request, html: []const u8) !void {
    try request.respond(html, .{ .extra_headers = &.{.{ .name = "content-type", .value = "text/html" }} });
}

fn respondText(request: *std.http.Server.Request, text: []const u8) !void {
    try request.respond(text, .{ .extra_headers = &.{.{ .name = "content-type", .value = "text/plain" }} });
}

fn preview(url: [*:0]const u8) void {
    windowOpen(url, "_blank", "");
    windowOpen(url, "_blank", "noopener");
    windowOpen(url, "_self", "");
}

fn unrelatedMethods(client: anytype, request: anytype, text: []const u8) !void {
    _ = try client.fetch(.{ .location = .{ .url = "http://orders.example.invalid/api?token=fixture" } });
    try request.respond(text, .{ .extra_headers = &.{.{ .name = "content-type", .value = "text/html" }} });
}
