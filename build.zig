// build.zig — Block Request Library build system (Zig 0.16)
// ─────────────────────────────────────────────────────────
// Локальная сборка:
//   zig build            → static lib + headers в zig-out/
//   zig build mock       → Zig unit-тесты
//   zig build integration → Zig + C интеграционные тесты
//   zig build bench      → бенчмарк в ReleaseFast
//   zig build release    → static lib (ReleaseFast) + headers
//   zig build docs       → Zig autodoc → zig-out/docs/
//   zig build all        → mock + integration

const std = @import("std");

// CI modules
const ci_mock        = @import("CI/mock.zig");
const ci_integration = @import("CI/integration.zig");
const ci_benchmark   = @import("CI/benchmark.zig");
const ci_release     = @import("CI/release.zig");
const ci_docs        = @import("CI/docs.zig");

pub fn build(b: *std.Build) void {
    const target       = b.standardTargetOptions(.{});
    const optimization = b.standardOptimizeOption(.{});

    // ──────────────────────────────────────────────────────────
    // Публичный Zig-модуль (доступен через dep.module("block_request"))
    // ──────────────────────────────────────────────────────────
    const lib_mod = b.addModule("block_request", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimization,
        .link_libc = true,
    });
    lib_mod.addIncludePath(b.path("include"));

    // ──────────────────────────────────────────────────────────
    // Static library (доступна через dep.artifact("block_request"))
    // ──────────────────────────────────────────────────────────
    const lib = b.addLibrary(.{
        .name = "block_request",
        .root_module = lib_mod,
        .linkage = .static,
    });

    // Устанавливаем lib + headers по умолчанию (zig build)
    b.installArtifact(lib);
    b.installDirectory(.{
        .source_dir  = b.path("include"),
        .install_dir = .header,
        .install_subdir = "",
    });

    // ──────────────────────────────────────────────────────────
    // ReleaseFast копия — только для bench / release шагов
    // ──────────────────────────────────────────────────────────
    const lib_mod_fast = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .link_libc = true,
    });
    lib_mod_fast.addIncludePath(b.path("include"));

    const lib_fast = b.addLibrary(.{
        .name = "block_request_fast",
        .root_module = lib_mod_fast,
        .linkage = .static,
    });

    // ──────────────────────────────────────────────────────────
    // CI Steps
    // ──────────────────────────────────────────────────────────
    ci_mock.setUp(b, target, optimization, lib_mod);
    ci_integration.setUp(b, target, optimization, lib);
    ci_benchmark.setUp(b, target, lib_fast);
    ci_release.setUp(b, lib_fast);
    ci_docs.setUp(b, target);

    // ──────────────────────────────────────────────────────────
    // "all" — mock + integration последовательно
    // ──────────────────────────────────────────────────────────
    const all_step = b.step("all", "Run all tests (mock + integration)");
    all_step.dependOn(b.getInstallStep());
    all_step.dependOn(&b.top_level_steps.get("mock").?.step);
    all_step.dependOn(&b.top_level_steps.get("integration").?.step);
}
