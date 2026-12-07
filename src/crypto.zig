//! Cryptography given fixed inputs or weak choices: a constant random seed, CBC IV, AEAD nonce or
//! password salt, RSA encryption without OAEP padding, and keys a quantum computer breaks.
const std = @import("std");
const assert = @import("assert.zig");
const ts = @import("ts.zig");
const check = @import("check.zig");
const captures = @import("captures.zig");
const File = check.File;
const Context = check.Context;
const header = check.header;
const contains = check.contains;
/// The longest `nonce=...` option text fixedNonceOption() reads; a longer one is not a literal nonce.
const max_option_bytes = 512;

/// Weak random generators matter in production, not in intentionally reproducible tests.
pub fn checkWeakRandom(self: *File, ctx: Context, name: []const u8, at: ts.Node) !void {
    if (ctx.family != .call) assert.panic("{s}: checking weak randomness at {f}, which is not a call", .{ self.work.facts.path, ctx.node.where() });
    if (name.len == 0) assert.panic("{s}: a random generator call at {f} has no callee name", .{ self.work.facts.path, ctx.node.where() });
    const matched = self.calleeIn(ctx, name, self.tables.weak_randoms) orelse return;
    if (self.inTest() or self.inTestFile()) return;
    _ = try self.report(at, "weak-random", try self.say("'{s}' is a predictable pseudo-random generator, so its output cannot safely choose secrets, tokens, nonces or security outcomes.", .{matched}));
}

pub fn checkConstantSeed(self: *File, ctx: Context, name: []const u8, first: ts.Node) !void {
    if (ctx.family != .call) assert.panic("{s}: checking a fixed seed in {f}, which is a {t}; call only from checkRiskyArgument", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking a fixed seed for an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    if (self.inTest() or self.inTestFile()) return;
    const matched = self.calleeIn(ctx, name, self.tables.seed_calls) orelse return;
    const fixed_bytes = self.checker.compiled.id("literal.fixed_bytes");
    if (!self.index.marks(first, self.v.literal_constant) and !self.index.marks(first, fixed_bytes)) return;
    _ = try self.report(first, "constant-random-seed", try self.say("'{s}' uses the fixed seed '{s}', so it produces the same predictable sequence whenever it starts.", .{ matched, header(first.text(self.source)) }));
}

pub fn checkConstantCbcIv(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: checking an IV in {f}, which is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking an IV for an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    const position: usize = if (self.calleeIn(ctx, name, self.tables.iv_first_calls) != null)
        0
    else if (self.calleeIn(ctx, name, self.tables.iv_second_calls) != null)
        1
    else if (self.calleeIn(ctx, name, self.tables.iv_third_calls) != null)
        2
    else
        return;
    if (position == 2 and !callAlgorithmContains(self, ctx, "cbc")) return;
    const iv = ctx.arguments[position] orelse return;
    if (!fixedByteValue(self, iv)) return;
    _ = try self.report(iv, "constant-cbc-iv", try self.say("This CBC initialization vector is fixed in source, so encrypting with the same key repeats it and reveals relationships between messages: '{s}'.", .{header(iv.text(self.source))}));
}

pub fn checkConstantAeadNonce(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: checking an AEAD nonce in {f}, which is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking an AEAD nonce for an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    const fixed = fixedAeadNonce(self, ctx, name) orelse return;
    _ = try self.report(fixed, "constant-aead-nonce", try self.say("This authenticated-encryption nonce is fixed in source, so reuse under the same key breaks confidentiality or authenticity: '{s}'.", .{header(fixed.text(self.source))}));
}

/// Finds a literal in the nonce position of a known encryption call, or its named nonce option.
fn fixedAeadNonce(self: *File, ctx: Context, name: []const u8) ?ts.Node {
    if (ctx.family != .call) assert.panic("{s}: nonce lookup received {f}, which is a {t}, not a call", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: nonce call {f} has no name; capture its callee", .{ self.work.facts.path, ctx.node.where() });
    const tables = self.tables;
    if (self.calleeIn(ctx, name, tables.aead_nonce_calls) != null) {
        for (ctx.arguments) |argument| if (argument) |node| {
            if (fixedNonceOption(node.text(self.source))) return node;
        };
        return null;
    }
    const positional = if (self.calleeIn(ctx, name, tables.aead_nonce_first_calls) != null)
        ctx.arguments[0]
    else if (self.calleeIn(ctx, name, tables.aead_nonce_fifth_calls) != null)
        nextCapturedArgument(self, ctx)
    else if (self.calleeIn(ctx, name, tables.iv_third_calls) != null and
        (callAlgorithmContains(self, ctx, "gcm") or callAlgorithmContains(self, ctx, "chacha")))
        ctx.arguments[2]
    else
        null;
    const argument = positional orelse return null;
    return if (fixedByteValue(self, argument)) argument else null;
}

/// Reads the next direct argument beyond the four cached by the call walk. A later argument
/// from a nested call is not an argument of the outer call.
fn nextCapturedArgument(self: *File, ctx: Context) ?ts.Node {
    if (ctx.argument_count <= ctx.arguments.len) return null;
    const first = ctx.arguments[0] orelse assert.panic("{s}: {f} counted {d} arguments but cached no first argument", .{ self.work.facts.path, ctx.node.where(), ctx.argument_count });
    const fourth = ctx.arguments[ctx.arguments.len - 1] orelse assert.panic("{s}: {f} counted {d} arguments but cached no fourth argument", .{ self.work.facts.path, ctx.node.where(), ctx.argument_count });
    const list = first.parent() orelse return null;
    const capture = self.checker.compiled.id("call.argument") orelse return null;
    const after = ts.ts_node_end_byte(fourth);
    if (ts.ts_node_start_byte(list) > ts.ts_node_start_byte(first)) assert.panic("{s}: the list starts after its first argument {f}; use that call's argument list", .{ self.work.facts.path, first.where() });
    if (after > ts.ts_node_end_byte(list)) assert.panic("{s}: argument {f} ends outside list {f}; use the fourth argument from this call", .{ self.work.facts.path, fourth.where(), list.where() });
    for (self.index.capturesWithin(list)) |candidate| {
        if (candidate.id != capture or candidate.key.start < after) continue;
        const parent = candidate.node.parent() orelse continue;
        if (list.eql(parent)) return candidate.node;
    }
    return null;
}

pub fn checkConstantPasswordSalt(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: checking a password salt in {f}, which is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking a password salt for an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    const position: usize = if (self.calleeIn(ctx, name, self.tables.password_salt_second_calls) != null)
        1
    else if (self.calleeIn(ctx, name, self.tables.password_salt_third_calls) != null)
        2
    else if (self.calleeIn(ctx, name, self.tables.password_salt_fourth_calls) != null)
        3
    else
        return;
    const salt = ctx.arguments[position] orelse return;
    if (!fixedByteValue(self, salt)) return;
    _ = try self.report(salt, "constant-password-salt", try self.say("This password salt is fixed in source, so equal passwords reuse it and produce equal derived hashes: '{s}'.", .{header(salt.text(self.source))}));
}

pub fn checkRsaWithoutOaep(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: checking RSA padding in {f}, which is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking RSA padding for an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    const unsafe = if (self.calleeIn(ctx, name, self.tables.rsa_pkcs1_calls) != null)
        ctx.callee orelse ctx.name.?
    else if (self.calleeIn(ctx, name, self.tables.rsa_transformation_calls) != null) transformation: {
        const argument = ctx.arguments[0] orelse return;
        if (!pkcs1Padding(self, argument)) return;
        break :transformation argument;
    } else if (ctx.receiver != null and contains(self.tables.rsa_padding_methods, name)) padding: {
        for (ctx.arguments) |maybe| if (maybe) |argument| if (pkcs1Padding(self, argument)) break :padding argument;
        return;
    } else return;
    _ = try self.report(unsafe, "rsa-without-oaep", try self.say("This RSA operation selects PKCS#1 v1.5 padding, which is vulnerable to padding-oracle attacks when decryption failures are observable.", .{}));
}

/// Fixes name the standard algorithm and how the code changes shape, but not a library's API or
/// version: those change faster than zanity releases, and the agent can read the project's own
/// dependencies. Each ends by saying what to do when no implementation exists, so an agent stops
/// and reports instead of inventing a fallback to the broken algorithm.
const key_exchange_fix = "Replace '{s}' with ML-KEM-768 (FIPS 203) from the platform's standard crypto library or the crypto package the project already uses. ML-KEM encapsulates a secret instead of agreeing one: the receiver publishes its public key, the sender encapsulates to it and sends the ciphertext, and the receiver decapsulates it to the same secret. Make room for 1,184-byte public keys and 1,088-byte ciphertexts. If this key only sets up TLS or SSH, enable a hybrid ML-KEM group in that library's configuration instead of changing the code. If no ML-KEM implementation runs on every target, leave the code as it is and report that as the blocker; never add a fallback to the old algorithm.";
const signature_fix = "Replace '{s}' with ML-DSA-65 (FIPS 204) from the platform's standard crypto library or the crypto package the project already uses, or SLH-DSA (FIPS 205) where lattice assumptions aren't acceptable. Make room for 3,309-byte signatures and 1,952-byte public keys, and keep issuing the old signatures until every verifier accepts the new ones. If no ML-DSA implementation runs on every target, leave the code as it is and report that as the blocker.";
const dual_use_fix = "Work out what '{s}' is used for before changing it. If the key encrypts data or wraps other keys, move it to ML-KEM-768 (FIPS 203) first, since recorded traffic is already at risk. If it signs, move it to ML-DSA-65 (FIPS 204). If it does both, split it into two keys. If no implementation runs on every target, leave the code as it is and report that as the blocker; never add a fallback to the old algorithm.";

/// What a quantum-vulnerable key is for, which decides the algorithm it migrates to.
const KeyUse = enum { key_exchange, signature, dual_use };

/// Algorithm identifiers distinctive enough to report wherever a string or a constant names them,
/// in any library: JOSE (`RS256`), JCA (`SHA256withECDSA`), WebCrypto (`RSA-OAEP`), SSH
/// (`ssh-rsa`), named curves (`secp256r1`) and cloud KMS key specs (`ECC_NIST_P256`). Matching the
/// standard name rather than each framework's API covers frameworks zanity has never seen, and
/// these names change only when the standards do. Compared ignoring case.
const identified_key_exchanges = [_][]const u8{ "ecdh", "x25519", "x448", "diffiehellman", "ecdh-es", "ecdh-es+a128kw", "ecdh-es+a192kw", "ecdh-es+a256kw", "rsa-oaep", "rsa-oaep-256", "rsa-oaep-384", "rsa-oaep-512", "rsa1_5", "curve25519-sha256", "curve25519-sha256@libssh.org", "ecdh-sha2-nistp256", "ecdh-sha2-nistp384", "ecdh-sha2-nistp521", "diffie-hellman-group1-sha1", "diffie-hellman-group14-sha1", "diffie-hellman-group14-sha256", "diffie-hellman-group16-sha512", "diffie-hellman-group18-sha512", "diffie-hellman-group-exchange-sha256", "curvep256", "curvep384", "curvep521" };
const identified_signatures = [_][]const u8{ "ecdsa", "ed25519", "ed448", "eddsa", "rs256", "rs384", "rs512", "ps256", "ps384", "ps512", "es256", "es256k", "es384", "es512", "rsassa-pss", "rsassa-pkcs1-v1_5", "rsa-pss", "sha1withrsa", "sha224withrsa", "sha256withrsa", "sha384withrsa", "sha512withrsa", "sha256withecdsa", "sha384withecdsa", "sha512withecdsa", "sha256withdsa", "ssh-rsa", "ssh-dss", "ssh-ed25519", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384", "ecdsa-sha2-nistp521", "rsa-sha2-256", "rsa-sha2-512", "rsasha256", "rsasha384", "rsasha512", "ecdsasha256", "ecdsasha384", "ecdsasha512", "ecdsa_p256", "ecdsa_p384", "ecdsa_p521", "keyalgorsa", "keyalgodsa" };
const identified_dual_use = [_][]const u8{ "secp256r1", "secp384r1", "secp521r1", "secp256k1", "prime256v1", "p-256", "p-384", "p-521", "brainpoolp256r1", "brainpoolp384r1", "brainpoolp512r1", "rsa_2048", "rsa_3072", "rsa_4096", "ecc_nist_p256", "ecc_nist_p384", "ecc_nist_p521", "ecc_secg_p256k1" };
/// The longest first argument read for an algorithm name; one longer than this is not a quoted
/// name or a keyword holding one.
const max_algorithm_argument_bytes = 4096;
/// The longest string literal or dotted name compared against the identifiers; every identifier
/// is far shorter, so longer text is skipped without searching it.
const max_identifier_bytes = 64;

/// A call that makes or uses a key Shor's algorithm breaks. Each use migrates to a different
/// algorithm, so the tables say which use the call is for and the fix names the standard it
/// moves to. A call that takes its algorithm as a string reports at the argument naming it.
pub fn checkQuantumVulnerable(self: *File, ctx: Context, name: []const u8) !void {
    if (ctx.family != .call) assert.panic("{s}: checking for a quantum-vulnerable key in {f}, which is a {t}; call only from checkRiskyCall", .{ self.work.facts.path, ctx.node.where(), ctx.family });
    if (name.len == 0) assert.panic("{s}: checking for a quantum-vulnerable key in an unnamed call; capture @call.name in the language query", .{self.work.facts.path});
    const t = self.tables;
    const at = ctx.callee orelse ctx.name.?;
    if (self.calleeIn(ctx, name, t.quantum_key_exchanges)) |m| return reportQuantumVulnerable(self, at, m, .key_exchange);
    if (self.calleeIn(ctx, name, t.quantum_signatures)) |m| return reportQuantumVulnerable(self, at, m, .signature);
    if (self.calleeIn(ctx, name, t.quantum_dual_use)) |m| return reportQuantumVulnerable(self, at, m, .dual_use);
    if (self.calleeIn(ctx, name, t.quantum_algorithm_calls) == null) return;
    const argument = ctx.arguments[0] orelse return;
    const text = argument.text(self.source);
    if (text.len > max_algorithm_argument_bytes) return;
    if (selectedAlgorithm(text)) |found| try reportQuantumVulnerable(self, argument, found.name, found.use);
}

fn reportQuantumVulnerable(self: *File, at: ts.Node, shown: []const u8, use: KeyUse) !void {
    if (shown.len == 0) assert.panic("{s}: reporting a quantum-vulnerable key at {f} with no name to show; pass the matched call or algorithm name", .{ self.work.facts.path, at.where() });
    if (ts.ts_node_end_byte(at) > self.source.len) assert.panic("{s}: reporting a quantum-vulnerable key at {f}, which ends past the {d}-byte file; pass a node from the tree parsed from this file", .{ self.work.facts.path, at.where(), self.source.len });
    const message = switch (use) {
        .key_exchange => try self.say("'{s}' agrees or wraps keys with Diffie-Hellman or RSA encryption, which a large enough quantum computer breaks. Key exchange is the most urgent to migrate, because traffic recorded today can be decrypted later.", .{shown}),
        .signature => try self.say("'{s}' signs with an algorithm whose signatures a large enough quantum computer can forge, so anything that trusts them, such as tokens, releases or certificates, can be impersonated.", .{shown}),
        .dual_use => try self.say("'{s}' uses a key a large enough quantum computer breaks: data encrypted to it can be recorded now and decrypted later, and its signatures forged.", .{shown}),
    };
    if (!try self.report(at, "quantum-vulnerable-crypto", message)) return;
    self.s.diagnostics.last().?.fix = switch (use) {
        .key_exchange => try self.say(key_exchange_fix, .{shown}),
        .signature => try self.say(signature_fix, .{shown}),
        .dual_use => try self.say(dual_use_fix, .{shown}),
    };
}

const NamedAlgorithm = struct { name: []const u8, use: KeyUse };

/// The algorithm a call's first argument selects: a quoted generic name on its own, as `"EC"` in
/// `KeyPairGenerator.getInstance("EC")`, or a keyword whose whole value is one, as `kty="RSA"` in
/// jwcrypto's `JWK.generate(kty="RSA")`. Other strings in the call, such as a key ID or a
/// passphrase, choose nothing, so reading them would report `kid="rsa"` on a symmetric key.
fn selectedAlgorithm(text: []const u8) ?NamedAlgorithm {
    if (text.len > max_algorithm_argument_bytes) assert.panic("reading the algorithm from a {d}-byte argument; checkQuantumVulnerable() skips arguments over {d} bytes", .{ text.len, max_algorithm_argument_bytes });
    const keyword = std.mem.indexOfScalar(u8, text, '=');
    const value = std.mem.trim(u8, if (keyword) |at| text[at + 1 ..] else text, " \t");
    if (value.len < 3) return null;
    const quote = value[0];
    if ((quote != '"' and quote != '\'' and quote != '`') or value[value.len - 1] != quote) return null;
    const name = value[1 .. value.len - 1];
    if (name.len + 2 != value.len) assert.panic("the name inside '{s}' is {d} bytes; it is the value without its two quotes", .{ value, name.len });
    if (std.mem.indexOfScalar(u8, name, quote) != null) return null;
    const use = algorithmUse(name, .generic) orelse return null;
    return .{ .name = name, .use = use };
}

/// Which list of names to look `name` up in: the distinctive identifiers that report anywhere, or
/// the generic names that report only as an argument to a call taking an algorithm string.
const Vocabulary = enum { identified, generic };

fn algorithmUse(name: []const u8, vocabulary: Vocabulary) ?KeyUse {
    if (name.len == 0) assert.panic("looking up the use of an empty algorithm name; skip empty strings before asking", .{});
    if (name.len > max_algorithm_argument_bytes) assert.panic("looking up a {d}-byte algorithm name; every algorithm name is far shorter, so the caller passed the wrong text", .{name.len});
    return switch (vocabulary) {
        .identified => identified_algorithms.get(name),
        .generic => generic_algorithms.get(name),
    };
}

const AlgorithmGroup = struct { names: []const []const u8, use: KeyUse };
const AlgorithmUses = std.StaticStringMapWithEql(KeyUse, std.static_string_map.eqlAsciiIgnoreCase);

/// Every distinctive name with its use, ignoring case. A lookup compares only names of the same
/// length, which matters because every string literal and dotted name in a file is looked up.
const identified_algorithms = blk: {
    @setEvalBranchQuota(100_000);
    const groups = [_]AlgorithmGroup{ .{ .names = &identified_key_exchanges, .use = .key_exchange }, .{ .names = &identified_signatures, .use = .signature }, .{ .names = &identified_dual_use, .use = .dual_use } };
    var count: usize = 0;
    for (groups) |group| count += group.names.len;
    var pairs: [count]struct { []const u8, KeyUse } = undefined;
    var at: usize = 0;
    for (groups) |group| for (group.names) |name| {
        pairs[at] = .{ name, group.use };
        at += 1;
    };
    break :blk AlgorithmUses.initComptime(pairs);
};
/// Names too common to report on their own, as in a log message saying "rsa": they count only
/// as an argument to a call in quantum_algorithm_calls, which takes its algorithm as a string.
const generic_algorithms = AlgorithmUses.initComptime(.{ .{ "dh", KeyUse.key_exchange }, .{ "dsa", KeyUse.signature }, .{ "rsa", KeyUse.dual_use }, .{ "ec", KeyUse.dual_use } });

/// Runs the checks that look at a single captured node rather than a construct: string literals
/// and dotted names that may name a quantum-vulnerable algorithm.
pub fn checkQuantumCapture(self: *File, node: ts.Node, id: captures.Id) !void {
    if (self.v.literal_string != id and self.v.expression_path != id) return;
    if (ts.ts_node_start_byte(node) > ts.ts_node_end_byte(node)) assert.panic("{s}: the captured node {f} runs backwards; pass a node from the live tree", .{ self.work.facts.path, node.where() });
    if (ts.ts_node_end_byte(node) > self.source.len) assert.panic("{s}: the captured node {f} ends past the {d}-byte file; pass a node from the tree parsed from this file", .{ self.work.facts.path, node.where(), self.source.len });
    if (self.v.literal_string == id) return checkQuantumLiteral(self, node);
    return checkAlgorithmConstant(self, node);
}

/// A string literal that is exactly a known algorithm's identifier, such as `"RS256"` passed to a
/// JWT library or `"ssh-rsa"` in an SSH client's settings, whichever call it is passed to.
fn checkQuantumLiteral(self: *File, node: ts.Node) !void {
    const text = node.text(self.source);
    if (text.len > max_identifier_bytes) return;
    const open = std.mem.indexOfAny(u8, text, "\"'`") orelse return;
    const close = std.mem.lastIndexOfScalar(u8, text, text[open]) orelse return;
    if (close <= open + 1) return;
    const inner = text[open + 1 .. close];
    if (inner.len > text.len) assert.panic("{s}: the text inside {f} is longer than the literal; take it from between the quotes", .{ self.work.facts.path, node.where() });
    const use = algorithmUse(inner, .identified) orelse return;
    if (!self.index.marks(node, self.v.literal_string)) assert.panic("{s}: checking {f} as a string literal, but the query doesn't capture it as one; call only for @literal.string", .{ self.work.facts.path, node.where() });
    if (self.index.marks(node, self.v.string_format)) return;
    try reportQuantumVulnerable(self, node, inner, use);
}

/// Reports a constant whose last name is a known algorithm's identifier, such as Nimbus's
/// `JWSAlgorithm.RS256`, .NET's `SecurityAlgorithms.RsaSha256`, or Go's `tls.X25519` in a TLS
/// configuration. It may also end in one after a word boundary, as golang-jwt's
/// `jwt.SigningMethodES256` does. The last name must start with a capital, which keeps out module
/// paths such as Python's `asymmetric.ed25519`. A callee is skipped: the call tables judge calls,
/// so `ecdh.X25519()` reports once.
fn checkAlgorithmConstant(self: *File, node: ts.Node) !void {
    const text = node.text(self.source);
    if (text.len > max_identifier_bytes) return;
    const dot = std.mem.lastIndexOfAny(u8, text, ".:") orelse return;
    const last = text[dot + 1 ..];
    if (last.len < 3 or !std.ascii.isUpper(last[0])) return;
    if (last.len >= text.len) assert.panic("{s}: the last name of {f} is as long as the whole path; take it from after the last separator", .{ self.work.facts.path, node.where() });
    const after = std.mem.trimStart(u8, self.source[ts.ts_node_end_byte(node)..], " \t");
    if (after.len > 0 and after[0] == '(') return;
    const use = algorithmUse(last, .identified) orelse suffixUse(last) orelse return;
    if (!self.index.marks(node, self.v.expression_path)) assert.panic("{s}: checking {f} as a dotted name, but the query doesn't capture it as one; call only for @expression.path", .{ self.work.facts.path, node.where() });
    try reportQuantumVulnerable(self, node, text, use);
}

/// The use of the identifier `name` ends with after a word boundary, as `ES256` ends
/// `SigningMethodES256`: a capital after a lower-case letter, or after an underscore. Only the
/// few suffixes that start at a boundary are looked up, not every known name.
fn suffixUse(name: []const u8) ?KeyUse {
    if (name.len < 3) assert.panic("looking for an algorithm at the end of '{s}', shorter than any; checkAlgorithmConstant() skips names under 3 bytes", .{name});
    if (!std.ascii.isUpper(name[0])) assert.panic("looking for an algorithm at the end of '{s}', which starts in lower case; checkAlgorithmConstant() passes only names that start with a capital", .{name});
    for (1..name.len) |at| {
        const boundary = name[at - 1] == '_' or (std.ascii.isLower(name[at - 1]) and std.ascii.isUpper(name[at]));
        if (boundary) if (identified_algorithms.get(name[at..])) |use| return use;
    }
    return null;
}

/// Whether `argument` names RSA's PKCS#1 v1.5 padding, as `"RSA/ECB/PKCS1Padding"`,
/// `RSA_PKCS1_PADDING`, `RSAEncryptionPadding.Pkcs1` and `Pkcs1v15Encrypt` do, rather than OAEP.
fn pkcs1Padding(self: *File, argument: ts.Node) bool {
    if (ts.ts_node_end_byte(argument) > self.source.len) assert.panic("{s}: the argument {f} ends past the {d} bytes of source; pass a node from this file's tree", .{ self.work.facts.path, argument.where(), self.source.len });
    const text = argument.text(self.source);
    var lowered: [128]u8 = undefined;
    if (text.len > lowered.len) return false;
    const normalized = std.ascii.lowerString(lowered[0..text.len], text);
    if (normalized.len != text.len) assert.panic("{s}: lowering '{s}' changed its length", .{ self.work.facts.path, text });
    return std.mem.indexOf(u8, normalized, "pkcs1") != null and std.mem.indexOf(u8, normalized, "oaep") == null;
}

fn callAlgorithmContains(self: *File, ctx: Context, needle: []const u8) bool {
    if (needle.len == 0) assert.panic("{s}: checking a cipher algorithm for an empty name", .{self.work.facts.path});
    const algorithm = ctx.arguments[0] orelse return false;
    if (ts.ts_node_end_byte(algorithm) > self.source.len) assert.panic("{s}: cipher algorithm {f} ends past the {d}-byte source", .{ self.work.facts.path, algorithm.where(), self.source.len });
    const algorithm_text = algorithm.text(self.source);
    var lowered: [128]u8 = undefined;
    if (algorithm_text.len > lowered.len) return false;
    return std.mem.indexOf(u8, std.ascii.lowerString(lowered[0..algorithm_text.len], algorithm_text), needle) != null;
}

fn fixedNonceOption(text: []const u8) bool {
    if (text.len == 0 or text.len > max_option_bytes) return false;
    if (std.mem.indexOfAny(u8, text, "\r\n") != null) return false;
    const equals = std.mem.indexOfScalar(u8, text, '=') orelse return false;
    if (equals >= text.len) assert.panic("nonce assignment separator at {d} lies past its {d} bytes", .{ equals, text.len });
    const name = std.mem.trim(u8, text[0..equals], " \t");
    if (!std.ascii.eqlIgnoreCase(name, "nonce")) return false;
    const value = std.mem.trim(u8, text[equals + 1 ..], " \t");
    if (value.len > text.len) assert.panic("trimmed a {d}-byte nonce from a {d}-byte option", .{ value.len, text.len });
    if (value.len < 2) return false;
    const quote_at: usize = if (value[0] == 'b' or value[0] == 'r') 1 else 0;
    if (quote_at >= value.len) assert.panic("nonce prefix at {d} lies past its {d}-byte value", .{ quote_at, value.len });
    const quote = value[quote_at];
    return (quote == '"' or quote == '\'') and value[value.len - 1] == quote;
}

fn fixedByteValue(self: *File, node: ts.Node) bool {
    if (ts.ts_node_start_byte(node) > ts.ts_node_end_byte(node)) assert.panic("{s}: fixed-byte candidate {f} runs backwards; pass a node from the live tree", .{ self.work.facts.path, node.where() });
    if (ts.ts_node_end_byte(node) > self.source.len) assert.panic("{s}: fixed-byte candidate {f} ends past the {d}-byte source", .{ self.work.facts.path, node.where(), self.source.len });
    if (self.index.marks(node, self.v.literal_string) and !self.index.marks(node, self.v.string_format)) return true;
    if (self.index.marks(node, self.checker.compiled.id("literal.fixed_bytes"))) return true;
    const value = std.mem.trim(u8, node.text(self.source), " \t\r\n");
    if (quotedByteConversion(value) or literalDerived(self, node)) return true;
    return fixedNumericByteArray(value);
}

/// Whether `node` is a call that computes its value from one string literal and nothing else: a
/// call taking only the literal, as `Encoding.UTF8.GetBytes("salt")` is, or a method of the
/// literal taking nothing, as `"salt".getBytes()` is, where only the member separator lies
/// between the literal and the method's name. The call closed before the one `node` is
/// passed to, so closeCall() has recorded it.
fn literalDerived(self: *File, node: ts.Node) bool {
    const key = node.key();
    const calls = self.s.calls.items();
    var i = calls.len;
    const call = while (i > 0) {
        i -= 1;
        if (std.meta.eql(calls[i].key, key)) break calls[i];
    } else return false;
    if (call.key.start != ts.ts_node_start_byte(node)) assert.panic("{s}: matched the call {f} to one recorded at byte {d}; keys hold the node's start", .{ self.work.facts.path, node.where(), call.key.start });
    if (call.count == 1) return plainLiteral(self, call.arguments[0] orelse return false);
    if (call.count != 0 or !call.receiver) return false;
    const name = call.name orelse return false;
    const literal = self.index.within(node, self.v.literal_string) orelse return false;
    if (ts.ts_node_start_byte(literal) < ts.ts_node_start_byte(node)) assert.panic("{s}: within() found {f} before the call {f} it searched", .{ self.work.facts.path, literal.where(), node.where() });
    const end = ts.ts_node_end_byte(literal);
    if (ts.ts_node_start_byte(literal) != ts.ts_node_start_byte(node) or end > ts.ts_node_start_byte(name)) return false;
    const between = std.mem.trim(u8, self.source[end..ts.ts_node_start_byte(name)], " \t\r\n");
    const separator = std.mem.eql(u8, between, ".") or std.mem.eql(u8, between, "?.") or std.mem.eql(u8, between, ":");
    return separator and plainLiteral(self, literal);
}

/// Whether the query marks `node` as a string literal with nothing formatted into it.
fn plainLiteral(self: *File, node: ts.Node) bool {
    if (ts.ts_node_start_byte(node) > ts.ts_node_end_byte(node)) assert.panic("{s}: literal candidate {f} runs backwards; pass a node from the live tree", .{ self.work.facts.path, node.where() });
    if (ts.ts_node_end_byte(node) > self.source.len) assert.panic("{s}: {f} ends past the {d}-byte source; pass a node from this file's tree", .{ self.work.facts.path, node.where(), self.source.len });
    return self.index.marks(node, self.v.literal_string) and !self.index.marks(node, self.v.string_format);
}

fn quotedByteConversion(value: []const u8) bool {
    if (!std.mem.startsWith(u8, value, "[]byte(") or !std.mem.endsWith(u8, value, ")")) return false;
    if (value.len < "[]byte()".len) assert.panic("a byte conversion matched both delimiters in only {d} bytes", .{value.len});
    const inner = std.mem.trim(u8, value["[]byte(".len .. value.len - 1], " \t");
    if (inner.len > value.len) assert.panic("trimmed a {d}-byte byte-conversion value from {d} bytes", .{ inner.len, value.len });
    if (inner.len < 2) return false;
    const quote = inner[0];
    return (quote == '"' or quote == '\'') and inner[inner.len - 1] == quote;
}

/// A byte array written out in the source: Go's `[]byte{0, 1}`, a bracketed list such as
/// `[0x00, 0x01]`, or Rust's `[0u8; 12]` and `&[0u8; 12]`, whose reference, `u8` suffix and
/// `; length` repetition still describe a constant.
fn fixedNumericByteArray(value: []const u8) bool {
    const array = std.mem.trimStart(u8, value, "&");
    const braces = std.mem.startsWith(u8, array, "[]byte{") and std.mem.endsWith(u8, array, "}");
    const brackets = std.mem.startsWith(u8, array, "[") and std.mem.endsWith(u8, array, "]");
    if (!braces and !brackets) return false;
    const start: usize = if (braces) "[]byte{".len else 1;
    if (start >= array.len) assert.panic("fixed byte elements start at {d} in a {d}-byte value", .{ start, array.len });
    if (array[array.len - 1] != '}' and array[array.len - 1] != ']') assert.panic("fixed byte array ends with '{c}' after a closing delimiter was matched in its {d} bytes", .{ array[array.len - 1], array.len });
    for (array[start .. array.len - 1]) |c| if (!std.ascii.isHex(c) and std.mem.indexOfScalar(u8, " \t\r\n,xXu;_", c) == null) return false;
    return array.len > start + 1;
}
