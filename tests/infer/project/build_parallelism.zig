const std = @import("std");

pub fn inheritedTests(b: *std.Build) void {
    const run = b.addSystemCommand(&.{ "pytest", "tests" });
    run.has_side_effects = true;
    b.step("test", "Run tests").dependOn(&run.step);
}

pub fn checkedTests(b: *std.Build) void {
    const run = b.addSystemCommand(&.{ "pytest", "tests" });
    run.expectExitCode(0);
    run.has_side_effects = true;
    b.step("test", "Run tests").dependOn(&run.step);
}
