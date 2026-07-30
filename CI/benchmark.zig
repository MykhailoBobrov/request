// CI/benchmark.zig — Benchmark step (ReleaseFast, Zig 0.16)
// Запускается через: zig build bench
const std = @import("std");

pub fn setUp(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    lib_release: *std.Build.Step.Compile, // static lib в ReleaseFast
) void {
    const step = b.step("bench", "Run benchmarks in ReleaseFast mode");

    const bench_mod = b.createModule(.{
        .target = target,
        .optimize = .ReleaseFast, // всегда ReleaseFast
        .link_libc = true,
    });
    bench_mod.addCSourceFile(.{
        .file = b.path("benchmark/main.c"),
        .flags = &.{ "-std=c11", "-D_POSIX_C_SOURCE=200809L", "-O3", "-march=native" },
    });
    bench_mod.addIncludePath(b.path("include"));
    bench_mod.linkLibrary(lib_release);

    const bench_exe = b.addExecutable(.{
        .name = "bench",
        .root_module = bench_mod,
    });

    const run = b.addRunArtifact(bench_exe);
    run.has_side_effects = true;
    step.dependOn(&run.step);
}
