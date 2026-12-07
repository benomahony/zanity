const std = @import("std");

pub fn fixedSeed() u64 {
    var prng = std.Random.DefaultPrng.init(42);
    return prng.random().int(u64);
}

pub fn callerSeed(seed: u64) u32 {
    var prng = std.Random.Pcg.init(seed);
    return prng.random().int(u32);
}

pub fn freshSeed(io: std.Io) ![8]u8 {
    var seed: [std.Random.DefaultCsprng.secret_seed_length]u8 = undefined;
    try io.randomSecure(&seed);
    var prng = std.Random.DefaultCsprng.init(seed);
    var output: [8]u8 = undefined;
    prng.random().bytes(&output);
    return output;
}

pub fn insecureSecureEngine() [8]u8 {
    var prng = std.Random.DefaultCsprng.init(@splat(0));
    var output: [8]u8 = undefined;
    prng.random().bytes(&output);
    return output;
}

const ApplicationGenerator = struct {
    pub fn init(value: u64) u64 {
        return value;
    }
};
pub fn unrelatedInit() u64 {
    return ApplicationGenerator.init(42);
}

test "a reproducible unit test may use a fixed seed" {
    var deterministic = std.Random.DefaultPrng.init(42);
    _ = deterministic.random().int(u32);
    var prng = std.Random.DefaultCsprng.init(@splat(0));
    _ = prng.random().int(u32);
    _ = &fixedSeed;
    _ = &callerSeed;
    _ = &freshSeed;
    _ = &insecureSecureEngine;
    _ = &unrelatedInit;
}
