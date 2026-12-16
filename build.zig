const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const lib_path = b.option([]const u8, "yuai-lib-dir", "Directory containing libyuai") orelse
        "../yuai/target/release";

    const mod = b.addModule("yuai_source", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const unit_tests = b.addTest(.{
        .root_module = mod,
    });
    unit_tests.addLibraryPath(b.path(lib_path));
    unit_tests.addRPath(b.path(lib_path));
    unit_tests.linkSystemLibrary("yuai");
    unit_tests.linkLibC();

    const run_tests = b.addRunArtifact(unit_tests);
    const test_step = b.step("test", "Run Yuai Zig source SDK tests");
    test_step.dependOn(&run_tests.step);
}
