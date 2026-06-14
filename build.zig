const std = @import("std");

const ReleaseVariant = struct {
    query: std.Target.Query,
    name: []const u8,
};

const release_variants = [_]ReleaseVariant{
    .{ .query = .{ .cpu_arch = .x86_64, .os_tag = .linux }, .name = "stacklang-linux-x86_64" },
    .{ .query = .{ .cpu_arch = .aarch64, .os_tag = .linux }, .name = "stacklang-linux-arm64" },
    .{ .query = .{ .cpu_arch = .x86_64, .os_tag = .macos }, .name = "stacklang-macos-x86_64" },
    .{ .query = .{ .cpu_arch = .aarch64, .os_tag = .macos }, .name = "stacklang-macos-arm64" },
    .{ .query = .{ .cpu_arch = .x86_64, .os_tag = .windows }, .name = "stacklang-win-x86_64" },
    .{ .query = .{ .cpu_arch = .aarch64, .os_tag = .windows }, .name = "stacklang-win-arm64" },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // --- Library module (for consumers and tests) ---
    const mod = b.addModule("stacklang", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
    });

    // --- Native executable ---
    const exe = b.addExecutable(.{
        .name = "stacklang",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "stacklang", .module = mod },
            },
        }),
    });
    b.installArtifact(exe);

    // --- Run step ---
    const run_step = b.step("run", "Run the stacklang interpreter");
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    // --- Tests ---
    const mod_tests = b.addTest(.{ .root_module = mod });
    const run_mod_tests = b.addRunArtifact(mod_tests);

    const exe_tests = b.addTest(.{ .root_module = exe.root_module });
    const run_exe_tests = b.addRunArtifact(exe_tests);

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_mod_tests.step);
    test_step.dependOn(&run_exe_tests.step);

    // --- Cross-compiled release builds ---
    // `zig build release-all` produces stripped, single-threaded,
    // ReleaseFast binaries for every supported platform.
    // The build graph lets Zig compile them in parallel and cache results.
    const release_step = b.step("release-all", "Build optimized release binaries for all platforms");
    inline for (release_variants) |rv| {
        const resolved = b.resolveTargetQuery(rv.query);
        const rel_exe = b.addExecutable(.{
            .name = rv.name,
            .root_module = b.createModule(.{
                .root_source_file = b.path("src/main.zig"),
                .target = resolved,
                .optimize = .ReleaseFast,
                .strip = true,
                .single_threaded = true,
            }),
        });
        const install = b.addInstallArtifact(rel_exe, .{});
        release_step.dependOn(&install.step);
    }
}
