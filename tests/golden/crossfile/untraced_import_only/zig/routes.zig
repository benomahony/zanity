const httpz = @import("httpz");

fn order(_: *httpz.Request, res: *httpz.Response) !void {
    res.status = 200;
}

pub fn main() !void {
    var server = try httpz.Server(void).init(.{}, {});
    var router = try server.router(.{});
    router.get("/orders", order, .{});
}
