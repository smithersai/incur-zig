const std = @import("std");
const incur = @import("incur");

pub fn main(init: std.process.Init) !void {
    var result = try incur.renderAlloc(init.gpa, .{ .string = "hello 世界" }, .{ .limit = 1 });
    defer result.deinit(init.gpa);
    var buf: [4096]u8 = undefined;
    var out = std.Io.File.stdout().writer(init.io, &buf);
    try result.write(&out.interface);
    try out.interface.flush();
}
