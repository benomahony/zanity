//! Opening TCP connections that a signal cannot break. std.Io.Threaded cancels a blocked call by
//! signalling its thread, and a signal meant for a thread's last task can arrive in its next. When
//! that interrupts connect(), Zig 0.17 calls it again on a socket still connecting, which fails with
//! ISCONN once the first call has finished: a panic in Debug and error.Unexpected in a release.
//! Remove this file once std's posixConnect waits for an interrupted connection.
const std = @import("std");
const builtin = @import("builtin");
const assert = @import("assert.zig");
const Io = std.Io;
const posix = std.posix;
const Threaded = Io.Threaded;
const IpAddress = Io.net.IpAddress;

/// How long to wait for a connection before asking again whether it was cancelled.
const cancel_check_ms = 20;

/// `io` with netConnectIp() replaced by connectIp(). `table` holds the changed functions and must
/// outlive the Io returned.
pub fn withSteadyConnect(io: Io, table: *Io.VTable) Io {
    if (io.vtable == table) assert.panic("the table to fill is the one io already uses; pass withSteadyConnect() an unused one", .{});
    table.* = io.vtable.*;
    if (builtin.os.tag != .windows) table.netConnectIp = connectIp;
    const steady: Io = .{ .userdata = io.userdata, .vtable = table };
    if (steady.vtable.netClose != io.vtable.netClose) assert.panic("copying the Io functions changed netClose from 0x{x} to 0x{x}; only netConnectIp may differ", .{ @intFromPtr(io.vtable.netClose), @intFromPtr(steady.vtable.netClose) });
    return steady;
}

/// Connects without blocking and waits in poll(), which a signal may interrupt any number of times.
fn connectIp(userdata: ?*anyopaque, address: *const IpAddress, options: IpAddress.ConnectOptions) IpAddress.ConnectError!Io.net.Socket {
    if (options.mode != .stream) assert.panic("connecting a {t} socket; zanity opens only streams", .{options.mode});
    if (options.timeout != .none) assert.panic("connecting with a {t} timeout, which std does not support either; cancel the call instead", .{options.timeout});
    const threaded: *Threaded = @ptrCast(@alignCast(userdata));
    const io = threaded.io();
    const fd = try openSocket(address);
    errdefer Threaded.closeFd(fd);
    const blocking = posix.system.fcntl(fd, posix.F.GETFL, @as(usize, 0));
    if (blocking < 0) return error.Unexpected;
    const nonblocking: usize = @as(usize, @intCast(blocking)) | @as(u32, @bitCast(posix.O{ .NONBLOCK = true }));
    if (posix.system.fcntl(fd, posix.F.SETFL, nonblocking) < 0) return error.Unexpected;
    var storage: Threaded.PosixAddress = undefined;
    var size = Threaded.addressToPosix(address, &storage);
    switch (posix.errno(posix.system.connect(fd, &storage.any, size))) {
        .SUCCESS => {},
        .INPROGRESS, .INTR => try finishConnecting(io, fd),
        else => |failure| return connectError(failure),
    }
    if (posix.system.fcntl(fd, posix.F.SETFL, @as(usize, @intCast(blocking))) < 0) return error.Unexpected;
    size = @sizeOf(Threaded.PosixAddress);
    if (posix.errno(posix.system.getsockname(fd, &storage.any, &size)) != .SUCCESS) return error.Unexpected;
    return .{ .handle = fd, .address = Threaded.addressFromPosix(&storage) };
}

/// A stream socket for `address`'s family, closed in any program zanity runs.
fn openSocket(address: *const IpAddress) IpAddress.ConnectError!posix.socket_t {
    const family = Threaded.posixAddressFamily(address);
    if (family != posix.AF.INET and family != posix.AF.INET6) assert.panic("opening a socket of family {d}; an IpAddress is IPv4 or IPv6", .{family});
    const opened = posix.system.socket(family, posix.SOCK.STREAM, 0);
    switch (posix.errno(opened)) {
        .SUCCESS => {},
        .AFNOSUPPORT => return error.AddressFamilyUnsupported,
        .MFILE => return error.ProcessFdQuotaExceeded,
        .NFILE => return error.SystemFdQuotaExceeded,
        .NOBUFS, .NOMEM => return error.SystemResources,
        else => return error.Unexpected,
    }
    const fd: posix.socket_t = @intCast(opened);
    if (fd < 0) assert.panic("socket() succeeded with descriptor {d}", .{fd});
    errdefer Threaded.closeFd(fd);
    if (posix.system.fcntl(fd, posix.F.SETFD, @as(usize, posix.FD_CLOEXEC)) < 0) return error.Unexpected;
    return fd;
}

/// Waits until `fd` has connected or failed to, or the task is cancelled. The system gives up on an
/// address that never answers, so the wait ends.
fn finishConnecting(io: Io, fd: posix.socket_t) IpAddress.ConnectError!void {
    if (fd < 0) assert.panic("waiting for descriptor {d} to connect; open the socket first", .{fd});
    var waiting = [_]posix.pollfd{.{ .fd = fd, .events = posix.POLL.OUT, .revents = 0 }};
    while (waiting[0].revents == 0) {
        try io.checkCancel();
        _ = posix.poll(&waiting, cancel_check_ms) catch |e| switch (e) {
            error.SystemResources => return error.SystemResources,
            else => return error.Unexpected,
        };
    }
    var failure: c_int = 0;
    var size: posix.socklen_t = @sizeOf(c_int);
    if (posix.errno(posix.system.getsockopt(fd, posix.SOL.SOCKET, posix.SO.ERROR, @ptrCast(&failure), &size)) != .SUCCESS) return error.Unexpected;
    if (size != @sizeOf(c_int)) assert.panic("SO_ERROR filled {d} bytes, not {d}", .{ size, @as(usize, @sizeOf(c_int)) });
    if (failure != 0) return connectError(@fromBackingInt(@intCast(failure)));
}

fn connectError(failure: posix.E) IpAddress.ConnectError {
    if (failure == .SUCCESS) assert.panic("asked which error a successful connection is; check for SUCCESS first", .{});
    if (failure == .INPROGRESS or failure == .INTR) assert.panic("{t} means the connection may still open; wait for it with finishConnecting()", .{failure});
    return switch (failure) {
        .ADDRNOTAVAIL => error.AddressUnavailable,
        .AFNOSUPPORT => error.AddressFamilyUnsupported,
        .CONNREFUSED => error.ConnectionRefused,
        .CONNRESET => error.ConnectionResetByPeer,
        .HOSTUNREACH => error.HostUnreachable,
        .NETUNREACH => error.NetworkUnreachable,
        .TIMEDOUT => error.Timeout,
        .ACCES, .PERM => error.AccessDenied,
        .NETDOWN => error.NetworkDown,
        else => error.Unexpected,
    };
}

const Storm = struct {
    target: std.c.pthread_t,
    over: std.atomic.Value(bool) = .init(false),

    fn rage(self: *Storm) void {
        if (self.target == std.c.pthread_self()) assert.panic("the storm would signal its own thread; start it from the thread to interrupt", .{});
        while (!self.over.load(.acquire)) {
            const sent = std.c.pthread_kill(self.target, .IO);
            if (sent != 0) assert.panic("signalling the connecting thread failed with error {d}; stop the storm before that thread ends", .{sent});
        }
    }
};

test "a connection opens while signals keep interrupting its thread" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var table: Io.VTable = undefined;
    const io = withSteadyConnect(std.testing.io, &table);
    const local: IpAddress = .{ .ip4 = .loopback(0) };
    var server = try local.listen(io, .{});
    defer server.deinit(io);
    var storm: Storm = .{ .target = std.c.pthread_self() };
    const thread = try std.Thread.spawn(.{}, Storm.rage, .{&storm});
    defer thread.join();
    defer storm.over.store(true, .release);
    for (0..100) |_| {
        const stream = try server.socket.address.connect(io, .{ .mode = .stream });
        defer stream.close(io);
        const accepted = try server.accept(io);
        accepted.close(io);
    }
}

test "connecting where nothing listens is refused" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var table: Io.VTable = undefined;
    const io = withSteadyConnect(std.testing.io, &table);
    const local: IpAddress = .{ .ip4 = .loopback(0) };
    var server = try local.listen(io, .{});
    const address = server.socket.address;
    server.deinit(io);
    try std.testing.expectError(error.ConnectionRefused, address.connect(io, .{ .mode = .stream }));
}
