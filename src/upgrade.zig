//! `zanity upgrade`: replaces the running zanity with a GitHub release, checked against the SHA-256
//! GitHub records for it, as install.sh does. It also looks up the latest release, at most once
//! a day, for the notice `zanity check` shows when a newer one is out. With --infer, it is the
//! only part of zanity that uses the network.
const std = @import("std");
const builtin = @import("builtin");
const assert = @import("assert.zig");
/// The longest text read as a version.
const max_version_text = 32;
const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const repo = "benomahony/zanity";
pub const releases_url = "https://github.com/" ++ repo ++ "/releases";
/// The release file built for this machine, named as `zig build release` names it.
pub const asset_name = "zanity-" ++ @tagName(builtin.os.tag) ++ "-" ++ @tagName(builtin.cpu.arch) ++ builtin.os.tag.exeFileExt(builtin.cpu.arch);
/// Larger than any release binary, so a runaway download stops instead of filling memory.
const max_binary_bytes = 256 * 1024 * 1024;
const max_release_bytes = 1024 * 1024;
/// Bounds the whole HTTP exchange, including connection, response headers and body.
const request_timeout: Io.Duration = .fromSeconds(60);

/// What GitHub's API says about a release, keeping only the fields an upgrade reads.
pub const Release = struct {
    tag_name: []const u8,
    assets: []const Asset = &.{},

    pub const Asset = struct {
        name: []const u8,
        browser_download_url: []const u8,
        size: u64 = 0,
        /// `sha256:<hex>`, which GitHub computes for each file it hosts.
        digest: ?[]const u8 = null,
    };

    /// The file built for this machine, if the release has one.
    pub fn assetFor(release: Release, name: []const u8) ?Asset {
        if (name.len == 0) assert.panic("looked for an unnamed asset in release {s}; pass upgrade.asset_name", .{release.tag_name});
        const found = for (release.assets) |asset| {
            if (std.mem.eql(u8, asset.name, name)) break asset;
        } else null;
        if (found != null and release.assets.len == 0) assert.panic("found {s} in release {s}, which has no assets", .{ name, release.tag_name });
        return found;
    }
};

/// Reads GitHub's description of a release; a tag without a version is not one zanity made.
pub fn parseRelease(arena: Allocator, json: []const u8) !Release {
    if (json.len == 0) return error.EmptyRelease;
    if (json.len > max_release_bytes) return error.StreamTooLong;
    var release = try std.json.parseFromSliceLeaky(Release, arena, json, .{ .ignore_unknown_fields = true });
    release.tag_name = trimV(release.tag_name);
    if (parseVersion(release.tag_name) == null) return error.NotAVersion;
    if (release.tag_name.len == 0) assert.panic("release with an empty version passed parseVersion(); it must refuse an empty string", .{});
    if (release.tag_name[0] == 'v') assert.panic("release version '{s}' still starts with v; trimV() must remove it", .{release.tag_name});
    return release;
}

/// A version without the `v` its tag starts with.
pub fn trimV(version: []const u8) []const u8 {
    const trimmed = if (std.mem.startsWith(u8, version, "v")) version[1..] else version;
    if (trimmed.len + 1 < version.len) assert.panic("trimmed '{s}' to '{s}'; fix trimV() to remove at most one character", .{ version, trimmed });
    if (!std.mem.endsWith(u8, version, trimmed)) assert.panic("trimmed '{s}' to '{s}', which it does not end with; fix trimV() to return a suffix", .{ version, trimmed });
    return trimmed;
}

/// Orders two `major.minor.patch` versions; null when either is not one, such as a `dev` build.
pub fn versionOrder(a: []const u8, b: []const u8) ?std.math.Order {
    const x = parseVersion(trimV(a)) orelse return null;
    const y = parseVersion(trimV(b)) orelse return null;
    const order = for (x, y) |p, q| {
        if (p != q) break std.math.order(p, q);
    } else .eq;
    if (order != .eq and std.mem.eql(u8, trimV(a), trimV(b))) assert.panic("compared {s} with itself as {t}; order equal versions as .eq in versionOrder()", .{ a, order });
    if ((order == .eq) != std.mem.eql(u32, &x, &y)) assert.panic("compared {s} and {s} as {t}; versions are equal exactly when every part is", .{ a, b, order });
    return order;
}

fn parseVersion(text: []const u8) ?[3]u32 {
    if (std.mem.count(u8, text, ".") != 2) return null;
    var parts: [3]u32 = undefined;
    var it = std.mem.splitScalar(u8, text, '.');
    for (&parts) |*part| {
        const piece = it.next();
        if (piece == null) assert.panic("'{s}' has two dots but fewer than three parts; fix parseVersion() to reject it before parsing", .{text});
        part.* = std.fmt.parseInt(u32, piece.?, 10) catch return null;
    }
    const rest = it.next();
    if (rest != null) assert.panic("'{s}' has two dots but more than three parts; fix parseVersion() to reject it before parsing", .{text});
    return parts;
}

/// The API address for `version`'s release, or for the latest when it is null.
pub fn releaseUrl(text: *std.Io.Writer, version: ?[]const u8) ![]const u8 {
    const api = "https://api.github.com/repos/" ++ repo ++ "/releases/";
    if (text.end != 0) assert.panic("writing a release URL after {d} bytes; pass an empty writer", .{text.end});
    if (version) |v| try text.print(api ++ "tags/v{s}", .{trimV(v)}) else try text.writeAll(api ++ "latest");
    if (!std.mem.startsWith(u8, text.buffered(), api)) assert.panic("built release URL '{s}' outside {s}; write into an empty writer", .{ text.buffered(), api });
    return text.buffered();
}

/// Whether `bytes` hash to `digest`, GitHub's `sha256:<hex>`.
pub fn matches(bytes: []const u8, digest: []const u8) bool {
    const prefix = "sha256:";
    if (!std.mem.startsWith(u8, digest, prefix)) return false;
    if (bytes.len > max_binary_bytes) assert.panic("hashing a {d}-byte download, past the {d} downloadInto() allows; reject it before calling matches()", .{ bytes.len, max_binary_bytes });
    var hash: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &hash, .{});
    const hex = std.fmt.bytesToHex(hash, .lower);
    if (hex.len != 2 * hash.len) assert.panic("a SHA-256 is {d} hex digits, not {d}; fix matches()'s hex encoding", .{ 2 * hash.len, hex.len });
    return std.ascii.eqlIgnoreCase(digest[prefix.len..], &hex);
}

/// The package manager that owns `path`, which an upgrade must leave to it, or null.
pub fn manager(path: []const u8) ?Manager {
    if (path.len == 0) assert.panic("asked who manages an empty path; pass the running executable's path", .{});
    const found = for (managers) |m| {
        if (std.mem.indexOf(u8, path, m.marker) != null) break m;
    } else null;
    if (found) |m| if (m.command.len == 0) assert.panic("{s} has no upgrade command to suggest; add it to upgrade.managers", .{m.name});
    return found;
}

pub const Manager = struct { marker: []const u8, name: []const u8, command: []const u8 };

const managers = [_]Manager{
    .{ .marker = "/mise/installs/", .name = "mise", .command = "mise upgrade github:" ++ repo },
    .{ .marker = "/Cellar/", .name = "Homebrew", .command = "brew upgrade zanity" },
    .{ .marker = "/.cache/pre-commit/", .name = "pre-commit", .command = "pre-commit autoupdate" },
};

/// Downloads a response into the caller-owned output buffer. The optional token is the
/// operator's GitHub API credential; this client sends it and never verifies caller identities.
/// Token-bearing requests cannot redirect. Response bytes are bounded while streaming.
pub fn downloadInto(client: *std.http.Client, url: []const u8, out: *Io.Writer.Allocating, token: ?[]const u8) !std.http.Status {
    const api_host = try validateDownloadDestination(url, token != null);
    var authorization: [512]u8 = undefined;
    const bearer: std.http.Client.Request.Headers.Value = if (token) |t| .{ .override = try std.fmt.bufPrint(&authorization, "Bearer {s}", .{t}) } else .default;
    if (out.written().len > max_binary_bytes) return error.StreamTooLong;
    var download: DownloadWriter = .{ .out = &out.writer, .remaining = max_binary_bytes - out.written().len };
    // std.http drops privileged_headers without sending them, so the token goes in the
    // authorization header, which a redirect would carry to any host; a request with a token
    // therefore follows no redirect, as GitHub's API needs none.
    const result = fetchBeforeDeadline(client, .{
        .location = .{ .url = url },
        .response_writer = &download.writer,
        .headers = .{ .user_agent = .{ .override = "zanity-upgrade" }, .authorization = bearer },
        .extra_headers = &.{.{ .name = "accept", .value = "application/vnd.github+json, application/octet-stream" }},
        .redirect_behavior = if (token == null) null else .not_allowed,
    }, request_timeout) catch |e| {
        if (download.exceeded) return error.StreamTooLong;
        return e;
    };
    if ((bearer == .override) != (token != null)) assert.panic("sending {t} authorization with {s} token for {s}", .{ bearer, if (token == null) "no" else "a", url });
    if (bearer == .override and !api_host) assert.panic("sent a GitHub credential to {s}; downloadInto must restrict authenticated requests to api.github.com", .{url});
    return result.status;
}

/// Allows GitHub's HTTPS API and release links, with credentials confined to the API host.
/// std.http.Client verifies the host's certificate, and replaceExecutable() checks each binary's
/// SHA-256, so this function only has to choose the destination.
fn validateDownloadDestination(url: []const u8, authenticated: bool) !bool {
    const destination = std.Uri.parse(url) catch return error.InvalidDownloadUrl;
    if (!std.ascii.eqlIgnoreCase(destination.scheme, "https") or destination.user != null or destination.password != null or destination.port != null) return error.InvalidDownloadUrl;
    const host = if (destination.host) |value| switch (value) {
        .raw, .percent_encoded => |name| name,
    } else return error.InvalidDownloadUrl;
    const api_host = std.ascii.eqlIgnoreCase(host, "api.github.com");
    if (!api_host and !std.ascii.eqlIgnoreCase(host, "github.com")) return error.InvalidDownloadUrl;
    if (authenticated and !api_host) return error.InvalidDownloadUrl;
    if (host.len == 0) assert.panic("accepted an empty download host; validateDownloadDestination() must allow only GitHub hosts", .{});
    if (authenticated and !api_host) assert.panic("accepted credential-bearing download to {s}; validateDownloadDestination() must confine credentials to the API host", .{host});
    return api_host;
}

/// Races the request against a deadline, joining cancellation before its buffers can be reused.
fn fetchBeforeDeadline(client: *std.http.Client, options: std.http.Client.FetchOptions, timeout: Io.Duration) !std.http.Client.FetchResult {
    var timeout_buffer: [64]u8 = undefined;
    if (timeout.nanoseconds <= 0) assert.panic("download timeout is {s} ns; pass a positive request_timeout constant", .{std.fmt.bufPrint(&timeout_buffer, "{d}", .{timeout.nanoseconds}) catch unreachable});
    if (options.response_writer == null) assert.panic("download has no response writer; fetchBeforeDeadline() must receive its caller-owned output buffer", .{});
    const Race = Io.Select(union(enum) { fetched: std.http.Client.FetchError!std.http.Client.FetchResult, deadline: Io.Cancelable!void });
    var results: [2]Race.Union = undefined;
    var race: Race = .init(client.io, &results);
    defer race.cancelDiscard();
    // Unlike async(), concurrent() cannot run a blocking request inline before the timer starts.
    try race.concurrent(.fetched, std.http.Client.fetch, .{ client, options });
    try race.concurrent(.deadline, Io.sleep, .{ client.io, timeout, .awake });
    return switch (try race.await()) {
        .fetched => |result| result,
        .deadline => |result| {
            try result;
            return error.RequestTimedOut;
        },
    };
}

test "download destinations reject alternate hosts, schemes and credential targets" {
    try std.testing.expect(try validateDownloadDestination("https://api.github.com/repos/benomahony/zanity/releases/latest", true));
    try std.testing.expect(!try validateDownloadDestination("https://github.com/benomahony/zanity/releases/download/v1/zanity", false));
    for ([_][]const u8{ "http://api.github.com/releases", "https://api.github.com.evil.example/releases", "https://user@api.github.com/releases", "https://api.github.com:443/releases", "not a URL" }) |url| {
        try std.testing.expectError(error.InvalidDownloadUrl, validateDownloadDestination(url, false));
    }
    try std.testing.expectError(error.InvalidDownloadUrl, validateDownloadDestination("https://github.com/releases", true));
}

/// Forwards response bytes without allowing even a chunked or decompressed body past its limit.
const DownloadWriter = struct {
    out: *Io.Writer,
    remaining: usize,
    exceeded: bool = false,
    writer: Io.Writer = .{ .buffer = &.{}, .vtable = &.{ .drain = drain } },

    fn drain(writer: *Io.Writer, data: []const []const u8, splat: usize) Io.Writer.Error!usize {
        const self: *DownloadWriter = @alignCast(@fieldParentPtr("writer", writer));
        if (writer.end != 0) assert.panic("bounded download buffered {d} bytes; it must forward every byte directly to its output", .{writer.end});
        if (self.remaining == 0) {
            self.exceeded = true;
            return error.WriteFailed;
        }
        const written = try self.out.writeSplatHeaderLimit(&.{}, data, splat, .limited(self.remaining));
        if (written > self.remaining) assert.panic("download wrote {d} bytes with only {d} remaining; writeSplatHeaderLimit must respect its limit", .{ written, self.remaining });
        self.remaining -= written;
        return written;
    }
};

test "a bounded download accepts exactly its limit and rejects the next byte" {
    var output: Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();
    var download: DownloadWriter = .{ .out = &output.writer, .remaining = 4 };
    try download.writer.writeAll("abcd");
    try std.testing.expectEqualStrings("abcd", output.written());
    try std.testing.expect(!download.exceeded);
    try std.testing.expectError(error.WriteFailed, download.writer.writeAll("e"));
    try std.testing.expect(download.exceeded);
    try std.testing.expectEqualStrings("abcd", output.written());
}

test "a download chunk cannot grow the output beyond its remaining limit" {
    var output: Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();
    var download: DownloadWriter = .{ .out = &output.writer, .remaining = 4 };
    try download.writer.writeAll("ab");
    try std.testing.expectError(error.WriteFailed, download.writer.writeAll("cdefgh"));
    try std.testing.expect(download.exceeded);
    try std.testing.expectEqualStrings("abcd", output.written());
}

/// Puts `bytes` in place of the executable at `path`, keeping it executable. Windows cannot
/// overwrite a running program but can rename it, so there the old one moves aside only after
/// the replacement is staged, and moves back if installing the staged file fails.
pub fn replace(io: Io, path: []const u8, bytes: []const u8) !void {
    if (bytes.len == 0) assert.panic("replacing {s} with an empty file; the download must be checked first", .{path});
    const cwd = Io.Dir.cwd();
    const permissions = (try cwd.statFile(io, path, .{})).permissions;
    var atomic = try cwd.createFileAtomic(io, path, .{ .permissions = permissions, .replace = true });
    defer atomic.deinit(io);
    try atomic.file.writeStreamingAll(io, bytes);
    if (builtin.os.tag == .windows) {
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        const old = try std.fmt.bufPrint(&buffer, "{s}.old", .{path});
        cwd.deleteFile(io, old) catch |e| switch (e) {
            error.FileNotFound => {},
            else => return e,
        };
        try cwd.rename(path, cwd, old, io);
        atomic.replace(io) catch |e| {
            cwd.rename(old, cwd, path, io) catch return error.RestoreFailed;
            return e;
        };
    } else try atomic.replace(io);
    const written = try cwd.statFile(io, path, .{});
    if (written.size != bytes.len) assert.panic("wrote {d} bytes to {s} but it holds {d}", .{ bytes.len, path, written.size });
}

test "the asset name matches a release platform" {
    try std.testing.expect(std.mem.startsWith(u8, asset_name, "zanity-"));
    try std.testing.expect(std.mem.indexOfScalar(u8, asset_name, '-') != std.mem.lastIndexOfScalar(u8, asset_name, '-'));
}

/// How long GitHub's answer about the latest release is trusted before `zanity check` asks again.
/// Every commit that passes CI on main is released, so an answer goes stale within hours.
pub const notice_seconds = 60 * 60;
/// The file in zanity's cache directory that keeps GitHub's last answer between runs.
const notice_name = "latest-release";

/// A release version kept without allocating, as the task that looks it up hands it back.
pub const Version = struct {
    bytes: [32]u8 = undefined,
    len: u8 = 0,

    /// The version, or null when `text` is not a `major.minor.patch` that fits.
    pub fn of(text: []const u8) ?Version {
        if (text.len > max_version_text or parseVersion(text) == null) return null;
        var version: Version = .{ .len = @intCast(text.len) };
        @memcpy(version.bytes[0..text.len], text);
        if (!std.mem.eql(u8, version.slice(), text)) assert.panic("kept version '{s}' as '{s}'; Version.of() must copy every byte", .{ text, version.slice() });
        if (parseVersion(version.slice()) == null) assert.panic("kept '{s}', which is not a version; Version.of() must refuse it", .{version.slice()});
        return version;
    }

    pub fn slice(version: *const Version) []const u8 {
        if (version.len == 0) assert.panic("reading an empty version; build it with Version.of()", .{});
        if (version.len > version.bytes.len) assert.panic("a version of {d} bytes in room for {d}; build it with Version.of()", .{ version.len, version.bytes.len });
        return version.bytes[0..version.len];
    }
};

/// GitHub's last answer about the latest release and when it gave it, kept as `<unix seconds> <version>`.
pub const Seen = struct {
    at: i64,
    version: Version,

    /// The answer kept in `text`, or null when it is missing or not one zanity wrote.
    pub fn parse(text: []const u8) ?Seen {
        var words = std.mem.tokenizeAny(u8, text, " \n");
        const at = std.fmt.parseInt(i64, words.next() orelse return null, 10) catch return null;
        const version = Version.of(words.next() orelse return null) orelse return null;
        if (words.next() != null) return null;
        if (version.len == 0) assert.panic("parsed an empty version from '{s}'; Version.of() must refuse it", .{text});
        if (std.mem.indexOf(u8, text, version.slice()) == null) assert.panic("parsed version {s} from '{s}', which does not hold it; copy the version out of the text in Version.of()", .{ version.slice(), text });
        return .{ .at = at, .version = version };
    }

    /// Whether the answer is under an hour old at `now` and names a release no older than
    /// `running`; one from the future, or one that a newer zanity already proves stale, is not.
    pub fn fresh(seen: Seen, now: i64, running: []const u8) bool {
        const order = versionOrder(seen.version.slice(), running) orelse assert.panic("checking the kept release {s} against '{s}', which is not a version; Notice.start() skips builds from source", .{ seen.version.slice(), running });
        if (order == .lt) return false;
        const age = std.math.sub(i64, now, seen.at) catch return false;
        const trusted = age >= 0 and age < notice_seconds;
        if (trusted and seen.at > now) assert.panic("trusted an answer kept at {d}, after now, {d}; refuse an age below 0 in fresh()", .{ seen.at, now });
        if (trusted and age >= notice_seconds) assert.panic("trusted an answer {d} seconds old, past the {d} it is trusted for; refuse an age of notice_seconds or more in fresh()", .{ age, notice_seconds });
        return trusted;
    }
};

/// The latest release: GitHub's answer kept in `dir` when `fresh()` trusts it for `running` at `now`,
/// otherwise GitHub's answer now, which is kept for the next run. Null when neither can say,
/// because a notice about a newer release must never stop a check.
pub fn latestRelease(io: Io, dir: []const u8, now: i64, running: []const u8) ?Version {
    if (dir.len == 0) assert.panic("looking for the kept release in an unnamed directory; pass store.cacheDir()", .{});
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = std.fmt.bufPrint(&path_buffer, "{s}" ++ std.fs.path.sep_str ++ notice_name, .{dir}) catch return null;
    var kept_buffer: [64]u8 = undefined;
    const kept = Io.Dir.cwd().readFile(io, path, &kept_buffer) catch "";
    if (Seen.parse(kept)) |seen| if (seen.fresh(now, running)) return seen.version;
    const version = askGitHub(io) orelse return null;
    var line_buffer: [64]u8 = undefined;
    const line = std.fmt.bufPrint(&line_buffer, "{d} {s}\n", .{ now, version.slice() }) catch return version;
    if (Seen.parse(line) == null) assert.panic("wrote '{s}', which Seen.parse() cannot read back", .{line});
    // Without the kept answer the next run asks GitHub again, which costs only time.
    keepLine(io, path, line) catch return version;
    return version;
}

/// Replaces the file at `path` with `line` in one step, so a run reading it at the same time sees
/// the old answer or the new one, never part of one.
fn keepLine(io: Io, path: []const u8, line: []const u8) !void {
    if (path.len == 0 or line.len == 0) assert.panic("keeping '{s}' at '{s}'; pass the kept answer and where it lives", .{ line, path });
    var atomic = try Io.Dir.cwd().createFileAtomic(io, path, .{ .replace = true });
    defer atomic.deinit(io);
    try atomic.file.writeStreamingAll(io, line);
    try atomic.replace(io);
    if (atomic.file_open) assert.panic("kept the answer at {s} with its file still open; replace() must close it", .{path});
}

/// GitHub's latest release, or null when it cannot be reached or its answer cannot be read.
fn askGitHub(io: Io) ?Version {
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var client: std.http.Client = .{ .allocator = allocator, .io = io };
    defer client.deinit();
    var url_buffer: [256]u8 = undefined;
    var url: Io.Writer = .fixed(&url_buffer);
    const address = releaseUrl(&url, null) catch return null;
    if (!std.mem.endsWith(u8, address, "/releases/latest")) assert.panic("asked {s} for the latest release; releaseUrl() with no version names the latest", .{address});
    var body: Io.Writer.Allocating = .init(allocator);
    const status = downloadInto(&client, address, &body, null) catch return null;
    if (status != .ok) return null;
    const release = parseRelease(allocator, body.written()) catch return null;
    if (release.tag_name.len == 0) assert.panic("GitHub's latest release has an empty tag; parseRelease() must refuse it", .{});
    return Version.of(release.tag_name);
}

test "a kept answer is read back, and is trusted for an hour" {
    const seen = Seen.parse("1000 0.1.34\n").?;
    try std.testing.expectEqualStrings("0.1.34", seen.version.slice());
    try std.testing.expectEqual(60 * 60, notice_seconds);
    try std.testing.expect(seen.fresh(1000 + notice_seconds - 1, "0.1.34"));
    try std.testing.expect(!seen.fresh(1000 + notice_seconds, "0.1.34"));
    try std.testing.expect(!seen.fresh(999, "0.1.34"));
    const ancient: Seen = .{ .at = std.math.minInt(i64), .version = seen.version };
    try std.testing.expect(!ancient.fresh(std.math.maxInt(i64), "0.1.34"));
    try std.testing.expect(!ancient.fresh(0, "0.1.34"));
    try std.testing.expectEqual(null, Seen.parse(""));
    try std.testing.expectEqual(null, Seen.parse("1000 dev\n"));
    try std.testing.expectEqual(null, Seen.parse("1000 0.1.34 extra\n"));
}

test "a kept answer older than the running zanity is stale, however recent" {
    const seen = Seen.parse("1000 0.6.7\n").?;
    try std.testing.expect(!seen.fresh(1001, "0.7.2"));
    try std.testing.expect(!seen.fresh(1001, "0.6.8"));
    try std.testing.expect(seen.fresh(1001, "0.6.7"));
    try std.testing.expect(seen.fresh(1001, "0.6.6"));
}

test "versions compare numerically, with or without v, and dev builds don't compare" {
    try std.testing.expectEqual(std.math.Order.lt, versionOrder("0.1.9", "v0.1.10").?);
    try std.testing.expectEqual(std.math.Order.gt, versionOrder("v1.0.0", "0.9.9").?);
    try std.testing.expectEqual(std.math.Order.eq, versionOrder("v0.1.4", "0.1.4").?);
    try std.testing.expectEqual(null, versionOrder("dev", "0.1.4"));
    try std.testing.expectEqual(null, versionOrder("0.1", "0.1.4"));
    try std.testing.expectEqual(null, versionOrder("0.1.4.1", "0.1.4"));
}

test "a release's asset and version come from GitHub's JSON" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const release = try parseRelease(arena.allocator(),
        \\{"tag_name":"v0.1.4","draft":false,"assets":[
        \\{"name":"zanity-linux-x86_64","size":3,"digest":"sha256:ab","browser_download_url":"https://x/a"},
        \\{"name":"zanity-windows-x86_64.exe","size":4,"browser_download_url":"https://x/b"}]}
    );
    try std.testing.expectEqualStrings("0.1.4", release.tag_name);
    try std.testing.expectEqualStrings("https://x/a", release.assetFor("zanity-linux-x86_64").?.browser_download_url);
    try std.testing.expectEqual(null, release.assetFor("zanity-windows-x86_64.exe").?.digest);
    try std.testing.expectEqual(null, release.assetFor("zanity-plan9-x86_64"));
}

test "a tag that is not a version is refused" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectError(error.NotAVersion, parseRelease(arena.allocator(), "{\"tag_name\":\"nightly\"}"));
}

test "the download must hash to the release's digest" {
    const digest = "sha256:2CF24DBA5FB0A30E26E83B2AC5B9E29E1B161E5C1FA7425E73043362938B9824";
    try std.testing.expect(matches("hello", digest));
    try std.testing.expect(!matches("hello!", digest));
    try std.testing.expect(!matches("hello", digest[7..]));
}

test "a package manager's install is left to it" {
    try std.testing.expectEqualStrings("mise", manager("/Users/me/.local/share/mise/installs/github-benomahony-zanity/0.1.4/zanity").?.name);
    try std.testing.expectEqualStrings("Homebrew", manager("/opt/homebrew/Cellar/zanity/0.1.4/bin/zanity").?.name);
    try std.testing.expectEqual(null, manager("/Users/me/.local/bin/zanity"));
}

test "release URLs name the tag or the latest" {
    var buffer: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try std.testing.expectEqualStrings("https://api.github.com/repos/benomahony/zanity/releases/tags/v0.1.4", try releaseUrl(&w, "v0.1.4"));
    w = .fixed(&buffer);
    try std.testing.expectEqualStrings("https://api.github.com/repos/benomahony/zanity/releases/latest", try releaseUrl(&w, null));
}
