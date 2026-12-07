const std = @import("std");
const Tls = std.crypto.tls.Client;
const Io = std.Io;

pub fn noHost(input: *Io.Reader, output: *Io.Writer, buffers: Tls.Options) !Tls {
    return std.crypto.tls.Client.init(input, output, .{
        .host = .no_verification,
        .ca = buffers.ca,
        .write_buffer = buffers.write_buffer,
        .read_buffer = buffers.read_buffer,
        .entropy = buffers.entropy,
        .realtime_now = buffers.realtime_now,
    });
}

pub fn acceptAnyCertificate(input: *Io.Reader, output: *Io.Writer, buffers: Tls.Options) !Tls {
    return std.crypto.tls.Client.init(input, output, .{
        .host = .{ .explicit = "local.example" },
        .ca = .self_signed,
        .write_buffer = buffers.write_buffer,
        .read_buffer = buffers.read_buffer,
        .entropy = buffers.entropy,
        .realtime_now = buffers.realtime_now,
    });
}

pub fn verified(input: *Io.Reader, output: *Io.Writer, buffers: Tls.Options) !Tls {
    return std.crypto.tls.Client.init(input, output, .{
        .host = .{ .explicit = "local.example" },
        .ca = buffers.ca,
        .write_buffer = buffers.write_buffer,
        .read_buffer = buffers.read_buffer,
        .entropy = buffers.entropy,
        .realtime_now = buffers.realtime_now,
    });
}

pub fn callerUrl(client: *std.http.Client, url: []const u8) !void {
    _ = try client.fetch(.{ .location = .{ .url = url } });
}

pub fn callerUri(client: *std.http.Client, uri: std.Uri) !std.http.Client.Request {
    return client.request(.GET, uri, .{});
}

pub fn callerFetchUri(client: *std.http.Client, uri: std.Uri) !void {
    _ = try client.fetch(.{ .location = .{ .uri = uri } });
}

pub fn fixedDestination(client: *std.http.Client) !void {
    _ = try client.fetch(.{ .location = .{ .url = "https://service.invalid" } });
}

const Other = struct {
    pub fn fetch(_: Other, _: struct { location: struct { url: []const u8 } }) void {}
};
pub fn unrelated(client: Other, url: []const u8) void {
    client.fetch(.{ .location = .{ .url = url } });
}

test "instantiate each contract without making requests" {
    _ = &noHost;
    _ = &acceptAnyCertificate;
    _ = &verified;
    _ = &callerUrl;
    _ = &callerUri;
    _ = &callerFetchUri;
    _ = &fixedDestination;
    _ = &unrelated;
}

pub const TypedClient = struct {
    client: std.http.Client,

    pub fn send(self: *TypedClient, url: []const u8) !void {
        _ = try self.client.fetch(.{ .location = .{ .url = url } });
    }

    pub fn sendToPlainHttp(self: *TypedClient) !void {
        _ = try self.client.fetch(.{ .location = .{ .url = "http://service.invalid" } });
    }
};

pub const OtherClient = struct {
    client: Other,

    pub fn send(self: *OtherClient, url: []const u8) void {
        self.client.fetch(.{ .location = .{ .url = url } });
    }
};

pub fn delegated(box: *TypedClient, url: []const u8) !void {
    _ = try box.client.fetch(.{ .location = .{ .url = url } });
}
