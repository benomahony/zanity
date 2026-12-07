const std = @import("std");
const Gcm = std.crypto.aead.aes_gcm.Aes256Gcm;
const Mac = std.crypto.auth.hmac.sha2.HmacSha256;

pub fn fixedNonce(output: []u8, tag: *[Gcm.tag_length]u8, input: []const u8, key: [Gcm.key_length]u8) void {
    std.crypto.aead.aes_gcm.Aes256Gcm.encrypt(output, tag, input, "", @splat(0), key);
}

pub fn suppliedNonce(output: []u8, tag: *[Gcm.tag_length]u8, input: []const u8, nonce: [Gcm.nonce_length]u8, key: [Gcm.key_length]u8) void {
    std.crypto.aead.aes_gcm.Aes256Gcm.encrypt(output, tag, input, "", nonce, key);
}

pub fn fixedSalt(output: []u8, password: []const u8, rounds: u32) !void {
    try std.crypto.pwhash.pbkdf2(output, password, "fixed-demo-salt", rounds, Mac);
}

pub fn suppliedSalt(output: []u8, password: []const u8, salt: []const u8, rounds: u32) !void {
    try std.crypto.pwhash.pbkdf2(output, password, salt, rounds, Mac);
}

pub fn fixedArgonSalt(allocator: std.mem.Allocator, io: std.Io, output: []u8, password: []const u8, params: std.crypto.pwhash.argon2.Params) !void {
    try std.crypto.pwhash.argon2.kdf(allocator, output, password, "fixed-demo-salt", params, .argon2id, io);
}

pub fn unrelated(nonce: [12]u8) u8 {
    return nonce[0];
}
pub fn lookalike() u8 {
    return unrelated(@splat(0));
}

test "instantiate contract examples without processing secrets" {
    _ = &fixedNonce;
    _ = &suppliedNonce;
    _ = &fixedSalt;
    _ = &suppliedSalt;
    _ = &fixedArgonSalt;
    _ = &lookalike;
}
