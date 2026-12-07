const std = @import("std");

fn serve(request: *std.http.Server.Request) !void {
    const version = readVersion() catch {
        return request.respond("could not load", .{ .status = .ok });
    };
    return request.respond(version, .{ .status = .ok });
}

fn readVersion() ![]const u8 { return error.MissingVersion; }
