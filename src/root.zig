//! The TOON, JSON and JSON Lines output paths of Incur 0.5.1, including token windows.
//! Pass ordered JSON results. All returned bytes belong to the caller.
const std = @import("std");
const toon = @import("toon");
const tokenx = @import("tokenx");
const Allocator = std.mem.Allocator;
const Text = []const u8;

pub const Format = enum { toon, json, jsonl };

pub const Options = struct {
    /// Used by renderAlloc. A preformatted window already has its format.
    format: Format = .toon,
    offset: f64 = 0,
    limit: ?f64 = null,
};

pub const Output = struct {
    /// Output bytes before the CLI adds its optional trailing line feed.
    text: []u8,
    /// Estimated tokens in the original, untruncated output.
    total: u64,
    truncated: bool = false,
    next_offset: ?f64 = null,

    pub fn deinit(self: *Output, allocator: Allocator) void {
        allocator.free(self.text);
        self.* = undefined;
    }

    /// Empty results produce no line. Preserve any existing terminal line feed.
    pub fn write(self: Output, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.writeAll(self.text);
        if (self.text.len > 0 and self.text[self.text.len - 1] != '\n') try writer.writeByte('\n');
    }
};

/// Root strings are literal output. Only composite values use TOON quoting.
/// Pass a finite JSON tree with object keys in their intended output order.
pub fn formatAlloc(allocator: Allocator, value: std.json.Value) ![]u8 {
    switch (value) {
        .null => return &.{},
        .string => |s| {
            if (!std.unicode.utf8ValidateSlice(s)) return error.InvalidUtf8;
            return allocator.dupe(u8, s);
        },
        .float => |f| if (!std.math.isFinite(f)) return error.InvalidNumber,
        else => {},
    }
    return toon.encodeValueAlloc(allocator, value, .{ .npm_v2 = true });
}

/// Estimate and slice a preformatted string. Negative and fractional values
/// follow tokenx. Partial UTF-16 pairs become U+FFFD in the UTF-8 output.
pub fn windowAlloc(allocator: Allocator, text: Text, options: Options) !Output {
    if (!std.math.isFinite(options.offset)) return error.InvalidPosition;
    if (options.limit) |n| if (!std.math.isFinite(n)) return error.InvalidPosition;
    const total = try tokenx.estimateTokenCount(text, .{});
    const count: f64 = @floatFromInt(total);
    const start = options.offset;
    const end = if (options.limit) |limit| start + limit else count;
    if (!std.math.isFinite(end)) return error.InvalidPosition;
    if (text.len == 0 or (start == 0 and end >= count))
        return .{ .text = try allocator.dupe(u8, text), .total = total };

    const slice = try tokenx.sliceByTokens(allocator, text, start, end, .{});
    defer allocator.free(slice);
    const stop = @min(count, end);
    // Use the same decimal and exponent thresholds as the JS footer.
    const lo = try formatAlloc(allocator, .{ .float = start });
    defer allocator.free(lo);
    const hi = try formatAlloc(allocator, .{ .float = stop });
    defer allocator.free(hi);
    return .{
        .text = try std.fmt.allocPrint(allocator, "{s}\n[truncated: showing tokens {s}–{s} of {d}]", .{ slice, lo, hi, total }),
        .total = total,
        .truncated = true,
        .next_offset = if (stop < count) stop else null,
    };
}

/// Render a JSON result. The returned output is independent of the input.
pub fn renderAlloc(allocator: Allocator, value: std.json.Value, options: Options) !Output {
    const text = switch (options.format) {
        .toon => try formatAlloc(allocator, value),
        .json, .jsonl => try @import("json.zig").encode(allocator, value, options.format == .json),
    };
    defer allocator.free(text);
    return windowAlloc(allocator, text, options);
}

test {
    _ = @import("tests.zig");
}
