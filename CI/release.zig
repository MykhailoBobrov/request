// CI/release.zig — Release / install step (Zig 0.16)
// Запускается через: zig build release
const std = @import("std");

pub fn setUp(
    b: *std.Build,
    lib_release: *std.Build.Step.Compile,
) void {
    const step = b.step("release", "Build & install ReleaseFast static library + headers");

    const install_lib = b.addInstallArtifact(lib_release, .{});

    const install_header = b.addInstallHeaderFile(
        b.path("include/block/request/api.h"),
        "block/request/api.h",
    );

    step.dependOn(&install_lib.step);
    step.dependOn(&install_header.step);
}
