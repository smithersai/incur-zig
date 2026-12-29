//! One JSON line per request. Compare the actual bytes written by Output.write.
const std = @import("std");
const incur = @import("incur");

const Case = struct { value: std.json.Value, format: incur.Format, offset: f64, limit: ?f64 };

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 2 or !std.Io.Dir.path.isAbsolute(args[1])) return error.ExpectedInput;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], a, .limited(32 << 20));
    const requests = try std.json.parseFromSliceLeaky([]const Case, a, bytes, .{});
    var buf: [8192]u8 = undefined;
    var output = std.Io.File.stdout().writer(init.io, &buf);
    const w = &output.interface;
    for (requests) |request| {
        var result = try incur.renderAlloc(init.gpa, request.value, .{ .format = request.format, .offset = request.offset, .limit = request.limit });
        defer result.deinit(init.gpa);
        var body: std.Io.Writer.Allocating = .init(init.gpa);
        defer body.deinit();
        try result.write(&body.writer);
        try std.json.Stringify.value(.{
            .output = body.written(),
            .total = result.total,
            .truncated = result.truncated,
            .next = result.next_offset,
        }, .{}, w);
        try w.writeByte('\n');
    }
    try w.flush();
}
