//! Which System One server --infer asks and with which key: [infer] in zanity.toml first, then
//! TypeSafe's environment variables, then TypeSafe's own API. embed.zig reads its key the same way.
const std = @import("std");
const assert = @import("assert.zig");
const tai = @import("tai");

/// Which System One server to ask, from [infer] in zanity.toml. Each unset field falls back to
/// TypeSafe's variable in `environ`, then to TypeSafe's API and model.
pub const Server = struct {
    environ: *const std.process.Environ.Map,
    url: ?[]const u8 = null,
    model: ?[]const u8 = null,
    /// The variable holding the key; only this one is read, so another server never gets TypeSafe's key.
    api_key_env: ?[]const u8 = null,

    pub fn keyVariable(server: Server) []const u8 {
        const name = server.api_key_env orelse tai.Client.env.api_key;
        if (name.len == 0) assert.panic("[infer] api_key_env is empty; config refuses an empty name", .{});
        if (server.api_key_env != null and !std.mem.eql(u8, name, server.api_key_env.?)) assert.panic("reading the key from {s} instead of api_key_env", .{name});
        return name;
    }
};

/// The variable's value, or null when it is unset or blank, as tai treats the environment, or
/// holds a line break, which no key or address does and which would split a request header.
pub fn present(environ: *const std.process.Environ.Map, name: []const u8) ?[]const u8 {
    if (name.len == 0) assert.panic("reading an unnamed environment variable; pass a name such as TYPESAFE_API_KEY", .{});
    const value = std.mem.trim(u8, environ.get(name) orelse return null, " \t\r\n");
    if (value.len == 0 or std.mem.indexOfAny(u8, value, "\r\n") != null) return null;
    if (std.mem.indexOfScalar(u8, name, '=') != null) assert.panic("reading the variable '{s}', whose name holds an equals sign; pass only the name", .{name});
    return value;
}
