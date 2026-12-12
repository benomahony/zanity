const std = @import("std");
const Run = std.Build.Step.Run;

pub fn build(b: *std.Build) void {
    const tests = b.addSystemCommand(&.{ "pytest", "tests" });
    tests.stdio = .inherit;
    b.step("test", "Run tests").dependOn(&tests.step);

    const checked = b.addSystemCommand(&.{ "pytest", "tests" });
    checked.expectExitCode(0);
    checked.has_side_effects = true;
    b.step("check", "Check tests").dependOn(&checked.step);

    const custom = Run.create(b, "custom tests");
    custom.has_side_effects = true;
    custom.stdio = .inherit;
    custom.addArgs(&.{ "pytest", "tests" });

    const unrelated = Renderer.create(b);
    unrelated.stdio = .inherit;
}
