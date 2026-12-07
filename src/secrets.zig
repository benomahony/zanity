//! Secrets and the routes they leak by: a literal assigned to a name that says it is secret, a
//! secret written to a log, and credentials or cleartext http:// in a network address.
const std = @import("std");
const parameter_sinks = @import("parameter_sinks.zig");
const directFunctionParameter = parameter_sinks.directFunctionParameter;
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const captures = @import("captures.zig");
const rules = @import("rules.zig");
const check = @import("check.zig");
const File = check.File;
const Context = check.Context;
const startsBefore = captures.startsBefore;

/// A string literal assigned to a name that ends in a secret's name, such as `db_password` or `apiKey`.
/// Test code and values shaped like an environment variable's name are left alone.
pub fn checkSecret(self: *File, node: ts.Node, lhs: ts.Node, assigned: ts.Node) !void {
    if (ts.ts_node_end_byte(lhs) > ts.ts_node_start_byte(assigned)) assert.panic("{s}: the assigned name {f} overlaps its value {f}; the query captured the wrong nodes", .{ self.work.facts.path, lhs.where(), assigned.where() });
    const rhs = soleChild(assigned);
    if (!self.index.marks(rhs, self.v.literal_string) or self.index.marks(rhs, self.v.string_format)) return;
    if (self.inTest() or self.inTestFile()) return;
    const target = lhs.text(self.source);
    if (!namesSecret(target)) return;
    const value = std.mem.trim(u8, std.mem.trimStart(u8, rhs.text(self.source), "rbufRBUF@"), "\"'`");
    if (value.len == 0) return;
    const env_name = for (value) |c| {
        if (!(std.ascii.isUpper(c) or std.ascii.isDigit(c) or c == '_')) break false;
    } else true;
    if (env_name or placeholder(value)) return;
    _ = try self.report(node, "hardcoded-secret", try self.say("'{s}' is set to a secret written into the source, so the secret is in version control and in every copy of the code.", .{target}));
    if (value.len == 0) assert.panic("{s}: reported the empty value of '{s}' as a secret; checkSecret() must return before reporting an empty value", .{ self.work.facts.path, target });
}

fn placeholder(value: []const u8) bool {
    if (value.len == 0) assert.panic("asked whether an empty value is a placeholder; checkSecret() returns before an empty value", .{});
    if (value[0] == '"' or value[0] == '\'' or value[0] == '`') assert.panic("'{s}' still starts with its quote; checkSecret() must strip the quotes before asking", .{value});
    const masked = std.mem.indexOfScalar(u8, rules.secret_masks, value[0]) != null and std.mem.indexOfNone(u8, value, value[0..1]) == null;
    if (masked) return true;
    for (rules.secret_placeholders) |p| {
        if (p.len > value.len) continue;
        const rest = value.len - p.len;
        const head = std.ascii.startsWithIgnoreCase(value, p) and (rest == 0 or std.mem.indexOfScalar(u8, "-_. ", value[p.len]) != null);
        const tail = std.ascii.endsWithIgnoreCase(value, p) and (rest == 0 or std.mem.indexOfScalar(u8, "-_. ", value[rest - 1]) != null);
        if (head or tail) return true;
    }
    return false;
}

/// Check a configured HTTP client's literal options with the same URL rules as positional APIs.
pub fn checkHttpOptions(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: HTTP options need a call", .{self.work.facts.path});
    if (name.len == 0) assert.panic("{s}: HTTP options need a callee", .{self.work.facts.path});
    const options = ctx.arguments[0] orelse return;
    if (!self.index.marks(options, self.v.http_options)) return;
    const url = self.index.within(options, self.v.http_endpoint) orelse return;
    if (parameter_sinks.typedReceiverCall(self, ctx, name, self.tables.http_options_calls)) try checkLiteralNetworkEndpoint(self, url);
}

pub fn checkLiteralNetworkEndpoint(self: *File, first: ts.Node) !void {
    if (ts.ts_node_start_byte(first) > ts.ts_node_end_byte(first)) assert.panic("{s}: literal network endpoint {f} runs backwards; pass a node from the live tree", .{ self.work.facts.path, first.where() });
    if (ts.ts_node_end_byte(first) > self.source.len) assert.panic("{s}: literal network endpoint {f} ends past the {d}-byte source", .{ self.work.facts.path, first.where(), self.source.len });
    const endpoint = first.text(self.source);
    if (sensitiveQueryKey(endpoint)) |key| {
        if (try self.report(first, "sensitive-query-string", try self.say("The URL puts secret parameter '{s}' in its query string, where logs, browser history and intermediaries can retain it.", .{key}))) {
            self.s.diagnostics.last().?.fix = try self.say("Remove the query parameter '{s}' and send it through the endpoint's authentication mechanism; rotate the value if it was exposed.", .{key});
        }
    }
    if (!cleartextHttp(endpoint)) return;
    if (try self.report(first, "cleartext-http", try self.say("This request uses plain HTTP to a non-local endpoint, so anyone on the network path can read or alter it.", .{}))) {
        self.s.diagnostics.last().?.fix = try tlsAdvice(self, endpoint, ts.ts_node_start_point(first).row + 1);
    }
    if (cleartextCredentialUrl(endpoint)) {
        if (try self.report(first, "cleartext-credential-url", try self.say("This plain-HTTP URL contains a credential, so anyone on the network path can read it.", .{}))) {
            self.s.diagnostics.last().?.fix = try self.say("Remove the credential from the URL on line {d}, use HTTPS and authenticate separately. Rotate the credential if the URL has already been used.", .{ts.ts_node_start_point(first).row + 1});
        }
    }
}

/// Names only the host, never userinfo, a path or a query that could contain a secret.
fn tlsAdvice(self: *File, literal: []const u8, line: u32) ![]const u8 {
    if (literal.len == 0) assert.panic("suggesting TLS for an empty URL; pass its captured literal", .{});
    if (line == 0) assert.panic("suggesting TLS for line zero; diagnostics count lines from one", .{});
    const fallback = "Use HTTPS for the URL on line {d} once the endpoint supports TLS; keep certificate verification enabled.";
    const uri = std.Uri.parse(std.mem.trim(u8, literal, "\"'`")) catch return self.say(fallback, .{line});
    const component = uri.host orelse return self.say(fallback, .{line});
    const name = switch (component) {
        .raw, .percent_encoded => |bytes| bytes,
    };
    if (name.len == 0 or name.len > 253) return self.say(fallback, .{line});
    if (std.mem.indexOfNone(u8, name, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:[]") != null) return self.say(fallback, .{line});
    return self.say("Use HTTPS for '{s}' once its server supports TLS; keep certificate verification enabled.", .{name});
}

fn sensitiveQueryKey(literal: []const u8) ?[]const u8 {
    if (literal.len == 0) assert.panic("checking an empty string literal for a query parameter; literal nodes include their quotes", .{});
    const url = std.mem.trim(u8, literal, "\"'`");
    const query = std.mem.indexOfScalar(u8, url, '?') orelse return null;
    if (query >= url.len) assert.panic("query marker at {d} lies past a {d}-byte URL", .{ query, url.len });
    var parameters = std.mem.splitScalar(u8, url[query + 1 ..], '&');
    while (parameters.next()) |parameter| {
        const equals = std.mem.indexOfScalar(u8, parameter, '=') orelse continue;
        const key = parameter[0..equals];
        if (key.len > 0 and secretWordAtEnd(key) != null) return key;
    }
    return null;
}

fn cleartextHttp(literal: []const u8) bool {
    if (literal.len == 0) assert.panic("checking an empty string literal as a URL; literal nodes include their quotes", .{});
    const url = std.mem.trim(u8, literal, "\"'`");
    if (!std.ascii.startsWithIgnoreCase(url, "http://")) return false;
    const rest = url["http://".len..];
    if (std.mem.startsWith(u8, rest, "[::1]") and (rest.len == "[::1]".len or std.mem.indexOfScalar(u8, ":/?#", rest["[::1]".len]) != null)) return false;
    const end = std.mem.indexOfAny(u8, rest, "/?#:") orelse rest.len;
    const host = rest[0..end];
    if (host.len > rest.len) assert.panic("read a {d}-byte HTTP host from {d} bytes after the scheme", .{ host.len, rest.len });
    return !(std.ascii.eqlIgnoreCase(host, "localhost") or std.mem.startsWith(u8, host, "127.") or std.mem.eql(u8, host, "[::1]"));
}

fn cleartextCredentialUrl(literal: []const u8) bool {
    if (literal.len == 0) assert.panic("checking an empty URL literal for a credential; literal nodes include their quotes", .{});
    if (!cleartextHttp(literal)) return false;
    if (sensitiveQueryKey(literal) != null) return true;
    const url = std.mem.trim(u8, literal, "\"'`");
    const authority = url["http://".len .. std.mem.indexOfAnyPos(u8, url, "http://".len, "/?#") orelse url.len];
    const at = std.mem.lastIndexOfScalar(u8, authority, '@') orelse return false;
    if (at >= authority.len) assert.panic("userinfo separator at {d} lies past a {d}-byte URL authority", .{ at, authority.len });
    return std.mem.indexOfScalar(u8, authority[0..at], ':') != null;
}

/// Prefer a captured runtime value for a language whose logger takes a compile-time template.
fn logMessage(self: *File, ctx: Context) ?ts.Node {
    if (ctx.family != .call) assert.panic("{s}: log message checking needs a call", .{self.work.facts.path});
    if (ts.ts_node_is_null(ctx.node)) assert.panic("{s}: log message checking needs a source node", .{self.work.facts.path});
    if (self.v.log_message == null) return ctx.arguments[0];
    const arguments = ctx.arguments[1] orelse return null;
    if (!self.index.marks(arguments, self.v.log_arguments)) return null;
    return self.index.within(arguments, self.v.log_message);
}

/// Reports a logged value whose name says it is a secret, such as `token` or `db_password`.
pub fn checkLoggedSecret(self: *File, ctx: Context, callee: ts.Node) !void {
    const start = ts.ts_node_end_byte(callee);
    const end = ts.ts_node_end_byte(ctx.node);
    if (start > end) assert.panic("{s}: the callee {f} ends after its call {f}; capture @call.name inside @call.outer in the language's zanity.scm", .{ self.work.facts.path, callee.where(), ctx.node.where() });
    if (logMessage(self, ctx)) |message| if (directFunctionParameter(self, message)) {
        _ = try self.report(message, "parameter-log-message", try self.say("Function parameter '{s}' is used as the whole log message, so line breaks or control characters can forge additional log entries.", .{message.text(self.source)}));
    };
    const first = std.sort.lowerBound(captures.Triple, self.index.triples, start, startsBefore);
    for (self.index.triples[first..]) |t| {
        if (t.key.start >= end) break;
        if (t.id != self.v.expression_path) continue;
        const text = t.node.text(self.source);
        if (!namesSecret(text)) continue;
        _ = try self.report(t.node, "secret-in-log", try self.say("'{s}' is written to a log or the console, where anyone who can read the output can read the secret.", .{text}));
        return;
    }
    if (first > self.index.triples.len) assert.panic("{s}: the arguments of {f} start at capture {d} of {d}; take the start from lowerBound over the recorded captures", .{ self.work.facts.path, ctx.node.where(), first, self.index.triples.len });
}

/// `text` in lower case with everything but letters and digits dropped, so `DB_PASSWORD`,
/// `apiKey` and `api-key` compare alike; null when it doesn't fit in `out`. Every check that
/// judges a name by its words squeezes it this one way, so they agree.
pub fn squeezeName(text: []const u8, out: []u8) ?[]const u8 {
    if (out.len == 0) assert.panic("squeezing '{s}' into no room; pass a buffer", .{text});
    var len: usize = 0;
    for (text) |c| {
        if (!std.ascii.isAlphanumeric(c)) continue;
        if (len == out.len) return null;
        out[len] = std.ascii.toLower(c);
        len += 1;
    }
    if (len > text.len) assert.panic("squeezed '{s}' into {d} bytes, more than it has; squeezing only drops bytes", .{ text, len });
    return out[0..len];
}

/// The secret's name a text ends in once squeezed, such as `password` in `DB_PASSWORD`, and
/// whether that name is all of it.
pub fn secretWordAtEnd(text: []const u8) ?SecretWord {
    var buffer: [96]u8 = undefined;
    const squeezed = squeezeName(text, &buffer) orelse return null;
    if (squeezed.len > text.len) assert.panic("squeezed '{s}' into {d} bytes, more than it has; squeezeName() only drops bytes", .{ text, squeezed.len });
    for (rules.secret_names) |word| {
        if (word.len == 0) assert.panic("rules.secret_names lists an empty word, which every name ends in; remove it", .{});
        if (std.mem.endsWith(u8, squeezed, word)) return .{ .word = word, .whole = squeezed.len == word.len };
    }
    return null;
}

/// A secret's name found at the end of a text by secretWordAtEnd().
pub const SecretWord = struct {
    word: []const u8,
    /// Whether the text is nothing but that name, as in a bare `token`, which is as often a
    /// parser's token as a credential.
    whole: bool,
};

/// Whether a name ends in a secret's name, such as `db_password`, `apiKey` or `self.token`.
pub fn namesSecret(name: []const u8) bool {
    if (name.len == 0) assert.panic("asked whether an empty name is a secret's; skip empty names before calling namesSecret()", .{});
    const last = name[if (std.mem.lastIndexOfAny(u8, name, ".:>")) |at| at + 1 else 0..];
    if (last.len > name.len) assert.panic("the last part of '{s}' is longer than the name; take it from after the last separator", .{name});
    const found = secretWordAtEnd(last) orelse return false;
    return !(found.whole and std.mem.eql(u8, found.word, "token"));
}

/// The node inside `node` that spans all of it, such as the one value in a one-item list.
fn soleChild(node: ts.Node) ts.Node {
    if (node.id == null) assert.panic("looked inside a null node; pass the value node an assignment captured", .{});
    var current = node;
    for (0..8) |_| {
        if (ts.ts_node_named_child_count(current) != 1) break;
        const child = ts.ts_node_named_child(current, 0);
        if (ts.ts_node_start_byte(child) != ts.ts_node_start_byte(current) or ts.ts_node_end_byte(child) != ts.ts_node_end_byte(current)) break;
        current = child;
    }
    if (ts.ts_node_start_byte(current) != ts.ts_node_start_byte(node)) assert.panic("expected the sole child to start where its parent does, got {d} and {d}; soleChild() must descend only into a child spanning the whole node", .{ ts.ts_node_start_byte(current), ts.ts_node_start_byte(node) });
    return current;
}
