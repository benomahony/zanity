const std = @import("std");
const Handler = *const fn (u32) u32;

const MockLedger = struct {
    next: Handler,

    fn init(next: Handler) MockLedger {
        return .{ .next = next };
    }
};

fn choose(id: u32) u32 {
    return if (id == 1) 10 else 20;
}

fn chooseWithSwitch(id: u32) u32 {
    return switch (id) {
        1 => 10,
        else => 20,
    };
}

fn fixed(_: u32) u32 {
    return 10;
}

fn unrelated(next: Handler) Handler {
    return next;
}

test "detects a mock routing responses by argument" {
    const ledger = MockLedger.init(choose);
    try std.testing.expectEqual(@as(u32, 10), ledger.next(1));
}

test "detects a mock routing through switch" {
    const ledger = MockLedger.init(chooseWithSwitch);
    try std.testing.expectEqual(@as(u32, 10), ledger.next(1));
}

test "accepts a constant fake and non-mock callbacks" {
    const ledger = MockLedger.init(fixed);
    try std.testing.expectEqual(@as(u32, 10), ledger.next(1));
    try std.testing.expectEqual(@as(u32, 20), unrelated(choose)(2));
}
