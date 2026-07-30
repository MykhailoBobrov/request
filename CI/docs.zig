// CI/docs.zig — Documentation generation step (Zig 0.16)
// Запускается через: zig build docs
const std = @import("std");

pub fn setUp(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
) void {
    const step = b.step("docs", "Generate documentation (Zig autodoc)");

    const docs_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = .Debug,
        .link_libc = true,
    });


    const docs_lib = b.addLibrary(.{
        .name = "block_request_docs",
        .root_module = docs_mod,
        .linkage = .static,
    });

    const install_docs = b.addInstallDirectory(.{
        .source_dir = docs_lib.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });

    step.dependOn(&install_docs.step);
}
