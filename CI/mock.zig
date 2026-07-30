// CI/mock.zig — Zig unit-tests step (Zig 0.16)
// Запускается через: zig build mock
const std = @import("std");

pub fn setUp(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimization: std.builtin.OptimizeMode,
    lib_mod: *std.Build.Module,
) void {
    const step = b.step("mock", "Run Zig unit tests");

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/main.zig"),
        .target = target,
        .optimize = optimization,
    });
    test_mod.addImport("block_request", lib_mod);
    test_mod.addIncludePath(b.path("include"));
    test_mod.link_libc = true;

    const unit_tests = b.addTest(.{
        .name = "mock-tests",
        .root_module = test_mod,
    });

    const run = b.addRunArtifact(unit_tests);
    run.has_side_effects = true;
    step.dependOn(&run.step);
}
