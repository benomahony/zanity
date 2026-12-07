const std = @import("std");

pub fn redirect(req: *std.http.Server.Request, url: []const u8) !void {
    try req.respond("", .{
        .status = .temporary_redirect,
        .extra_headers = &.{.{ .value = url, .name = "LoCaTiOn" }},
    });
}

pub fn header(req: *std.http.Server.Request, value: []const u8) !void {
    try req.respond("", .{
        .extra_headers = &.{.{ .name = "x-label", .value = value }},
    });
}

pub fn clientHeader(client: *std.http.Client, value: []const u8) !void {
    _ = try client.fetch(.{
        .location = .{ .url = "https://service.invalid" },
        .privileged_headers = &.{.{ .name = "x-label", .value = value }},
    });
}

pub fn notRedirect(req: *std.http.Server.Request, url: []const u8) !void {
    try req.respond("", .{
        .status = .ok,
        .extra_headers = &.{.{ .name = "location", .value = url }},
    });
}

pub fn fixedRedirect(req: *std.http.Server.Request) !void {
    try req.respond("", .{
        .status = .see_other,
        .extra_headers = &.{.{ .name = "location", .value = "/home" }},
    });
}

const Other = struct {
    pub fn respond(_: Other, _: []const u8, _: std.http.Server.Request.RespondOptions) void {}
};
pub fn unrelated(req: Other, value: []const u8) void {
    req.respond("", .{ .extra_headers = &.{.{ .name = "x-label", .value = value }} });
}

test "instantiate header contracts without opening a socket" {
    _ = &redirect;
    _ = &header;
    _ = &clientHeader;
    _ = &notRedirect;
    _ = &fixedRedirect;
    _ = &unrelated;
}
