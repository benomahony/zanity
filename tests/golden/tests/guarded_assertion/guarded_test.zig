const std = @import("std");

test "ChecksReadyOnlyWhenTrue" {
    const result = ready();
    if (result) {
        try std.testing.expectEqual(true, result);
    }
}

test "ChecksReadyUnconditionally" {
    const result = ready();
    try std.testing.expectEqual(true, result);
}

test "ChecksBothPaths" {
    const result = ready();
    if (result) {
        try std.testing.expectEqual(true, result);
    } else {
        try std.testing.expectEqual(false, result);
    }
}

test "ChecksAfterBranch" {
    const result = ready();
    if (result) {
        try std.testing.expectEqual(true, result);
    }
    try std.testing.expectEqual(true, result);
}

test "ChecksDifferentGuard" {
    const result = ready();
    if (enabled) {
        try std.testing.expectEqual(true, result);
    }
}

test "ChecksDifferentValue" {
    const result = ready();
    if (result) {
        try std.testing.expectEqual(true, other);
    }
}
