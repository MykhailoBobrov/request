// CI/integration.zig — Integration tests step (Zig 0.16)
// Запускается через: zig build integration
const std = @import("std");

pub fn setUp(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimization: std.builtin.OptimizeMode,
    lib: *std.Build.Step.Compile,
) void {
    const step = b.step("integration", "Run integration tests (Zig + C)");

    // 1. Zig integration test (using @cImport)
    const zig_mod = b.createModule(.{
        .root_source_file = b.path("tests/main.zig"),
        .target = target,
        .optimize = optimization,
        .link_libc = true,
    });
    zig_mod.addIncludePath(b.path("include"));
    zig_mod.addImport("block_request", lib.root_module);
    zig_mod.linkLibrary(lib);

    const zig_test = b.addTest(.{
        .name = "zig-integration",
        .root_module = zig_mod,
    });

    const run_zig = b.addRunArtifact(zig_test);
    run_zig.has_side_effects = true;
    step.dependOn(&run_zig.step);

    // 2. C integration test (tests/main.c)
    const c_mod = b.createModule(.{
        .target = target,
        .optimize = optimization,
        .link_libc = true,
    });
    c_mod.addCSourceFile(.{
        .file = b.path("tests/main.c"),
        .flags = &.{ "-std=c11", "-Wall", "-Wextra", "-Werror" },
    });
    c_mod.addIncludePath(b.path("include"));
    c_mod.linkLibrary(lib);

    const c_test = b.addExecutable(.{
        .name = "c-integration",
        .root_module = c_mod,
    });

    const run_c = b.addRunArtifact(c_test);
    run_c.has_side_effects = true;
    step.dependOn(&run_c.step);
}
