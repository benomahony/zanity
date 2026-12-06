const std = @import("std");

const ClassicalExchange = std.crypto.dh.X25519;
const ClassicalSignature = std.crypto.sign.Ed25519;
const PostQuantumExchange = std.crypto.kem.ml_kem.MLKem768;
