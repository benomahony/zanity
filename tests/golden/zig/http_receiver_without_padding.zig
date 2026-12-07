const std = @import("std");

const ClientBox = struct {
    client: std.http.Client,

    fn send(self: *ClientBox, url: []const u8) !void {
        _ = try self.client.fetch(.{ .location = .{ .url = url } });
    }

    fn plain(self: *ClientBox) !void {
        _ = try self.client.fetch(.{ .location = .{ .url = "http://service.invalid" } });
    }
};

const Fake = struct {
    fn fetch(_: *Fake, _: struct { location: struct { url: []const u8 } }) void {}
};

const FakeBox = struct {
    client: Fake,

    fn send(self: *FakeBox, url: []const u8) void {
        self.client.fetch(.{ .location = .{ .url = url } });
    }
};
