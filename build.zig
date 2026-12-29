const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const lib = b.addModule("incur", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    lib.addImport("tokenx", b.dependency("tokenx", .{ .target = target, .optimize = optimize }).module("tokenx"));
    lib.addImport("toon", b.dependency("toon", .{ .target = target, .optimize = optimize }).module("toon"));
    const tests = b.addTest(.{ .root_module = lib });
    b.step("test", "Run unit tests").dependOn(&b.addRunArtifact(tests).step);

    const demo = b.addExecutable(.{
        .name = "incur-demo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("examples/demo.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "incur", .module = lib }},
        }),
    });
    b.installArtifact(demo);
    b.step("example", "Print a limited result").dependOn(&b.addRunArtifact(demo).step);

    const runner = b.addExecutable(.{
        .name = "incur-batch",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/parity.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "incur", .module = lib }},
        }),
    });
    const compare = b.addSystemCommand(&.{ "node", "tests/parity.mjs" });
    compare.addArtifactArg(runner);
    b.step("parity", "Compare with Incur 0.5.1").dependOn(&compare.step);
}
