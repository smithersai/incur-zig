const std = @import("std");
const t = std.testing;
const incur = @import("root.zig");

fn check(value: std.json.Value, opts: incur.Options, expected: []const u8) !void {
    var result = try incur.renderAlloc(t.allocator, value, opts);
    defer result.deinit(t.allocator);
    var out: std.Io.Writer.Allocating = .init(t.allocator);
    defer out.deinit();
    try result.write(&out.writer);
    try t.expectEqualStrings(expected, out.written());
}

test "literal output, empty output and trailing newlines" {
    try check(.null, .{}, "");
    try check(.{ .string = "" }, .{ .offset = 5 }, "");
    try check(.{ .string = "one: #two\n" }, .{}, "one: #two\n");
    try check(.{ .string = "one\n\n" }, .{}, "one\n\n");
    try check(.{ .bool = false }, .{}, "false\n");
    try check(.{ .float = -0.0 }, .{}, "0\n");
    try check(.{ .integer = 9007199254740993 }, .{}, "9007199254740992\n");
    try check(.{ .float = 1e-7 }, .{}, "1e-7\n");
}

test "ordered arrays use npm TOON syntax and quote cells" {
    const parsed = try std.json.parseFromSlice(std.json.Value, t.allocator,
        \\[{"task":"read","ok":true},{"task":"plan, build","ok":false}]
    , .{});
    defer parsed.deinit();
    try check(parsed.value, .{}, "[2]{task,ok}:\n  read,true\n  \"plan, build\",false\n");
}

test "a window owns independent data and advances by the requested limit" {
    var input = [_]u8{ 'a', ' ', 'b', ' ', 'c' };
    var result = try incur.windowAlloc(t.allocator, &input, .{ .limit = 1 });
    defer result.deinit(t.allocator);
    input[0] = 'x';
    try t.expect(result.truncated);
    try t.expectEqual(3, result.total);
    try t.expectEqual(@as(?f64, 1), result.next_offset);
    try t.expectEqualStrings("a\n[truncated: showing tokens 0–1 of 3]", result.text);
}

test "tail window, past end and explicit zero limit" {
    const v: std.json.Value = .{ .string = "a b c" };
    try check(v, .{ .offset = 1 }, " b c\n[truncated: showing tokens 1–3 of 3]\n");
    try check(v, .{ .offset = 9 }, "\n[truncated: showing tokens 9–3 of 3]\n");
    try check(v, .{ .limit = 0 }, "\n[truncated: showing tokens 0–0 of 3]\n");
    try check(v, .{ .limit = 3 }, "a b c\n");
    try check(v, .{ .offset = -1 }, " c\n[truncated: showing tokens -1–3 of 3]\n");
}

test "invalid input and overflow fail before writing" {
    try t.expectError(error.InvalidUtf8, incur.formatAlloc(t.allocator, .{ .string = "\xff" }));
    try t.expectError(error.InvalidNumber, incur.formatAlloc(t.allocator, .{ .float = std.math.nan(f64) }));
    try t.expectError(error.InvalidPosition, incur.windowAlloc(t.allocator, "a", .{ .offset = std.math.inf(f64) }));
    try t.expectError(error.InvalidPosition, incur.windowAlloc(t.allocator, "a", .{ .limit = std.math.nan(f64) }));
    const huge = std.math.floatMax(f64);
    try t.expectError(error.InvalidPosition, incur.windowAlloc(t.allocator, "a", .{ .offset = huge, .limit = huge }));
}

fn exercise(a: std.mem.Allocator, value: std.json.Value) !void {
    var result = try incur.renderAlloc(a, value, .{ .limit = 1 });
    defer result.deinit(a);
    try t.expect(result.truncated);
    try t.expect(std.mem.endsWith(u8, result.text, "]"));
}

test "unwind all partial allocations while encoding and truncating" {
    const parsed = try std.json.parseFromSlice(std.json.Value, t.allocator,
        \\{"words":["one two","three","four"],"label":"failed: offline"}
    , .{});
    defer parsed.deinit();
    try t.checkAllAllocationFailures(t.allocator, exercise, .{parsed.value});
}

test "JSON expands serialized containers, preserves ordinary strings and orders index keys" {
    const json: incur.Options = .{ .format = .json };
    try check(.null, json, "");
    try check(.{ .string = "null" }, json, "\"null\"\n");
    try check(.{ .string = "{test}" }, json, "\"{test}\"\n");
    try check(.{ .string = " [1,2] " }, json, "[\n  1,\n  2\n]\n");
    try check(.{ .string = "{\"z\":1,\"10\":0,\"2\":2,\"z\":4,\"01\":3}" }, json,
        \\{
        \\  "2": 2,
        \\  "10": 0,
        \\  "z": 4,
        \\  "01": 3
        \\}
        \\
    );
    try check(.{ .string = "\x0b\x1f\t\n\r\x08\x0c\\\"/東" }, json, "\"\\u000b\\u001f\\t\\n\\r\\b\\f\\\\\\\"/東\"\n");
}

test "JSON Lines splits the outer array only and keeps serialized strings quoted" {
    const jsonl: incur.Options = .{ .format = .jsonl };
    const parsed = try std.json.parseFromSlice(std.json.Value, t.allocator,
        \\[{"v":true,"key":"a\nb"},[null,2],null,"{}"]
    , .{});
    defer parsed.deinit();
    try check(parsed.value, jsonl, "{\"v\":true,\"key\":\"a\\nb\"}\n[null,2]\nnull\n\"{}\"\n");
    try check(.{ .string = "[1,2]" }, jsonl, "\"[1,2]\"\n");
    try check(.{ .integer = 9007199254740993 }, jsonl, "9007199254740992\n");
    try check(.{ .float = 1e21 }, jsonl, "1e+21\n");
    try check(.{ .float = -0.0 }, jsonl, "0\n");
}

test "JSON truncation counts the formatted text and emits the same footer" {
    var result = try incur.renderAlloc(t.allocator, .{ .string = "{\"a\":1}" }, .{ .format = .json, .limit = 1 });
    defer result.deinit(t.allocator);
    try t.expectEqualStrings("{\n[truncated: showing tokens 0–1 of 7]", result.text);
    try t.expectEqual(7, result.total);
    try t.expectEqual(@as(?f64, 1), result.next_offset);
}

test "JSON rejects invalid inputs and bounds indentation" {
    const opts: incur.Options = .{ .format = .json };
    try t.expectError(error.InvalidUtf8, incur.renderAlloc(t.allocator, .{ .string = "\xff" }, opts));
    try t.expectError(error.InvalidNumber, incur.renderAlloc(t.allocator, .{ .float = std.math.inf(f64) }, opts));
    var nested: [259]u8 = undefined;
    @memset(nested[0..129], '[');
    nested[129] = '0';
    @memset(nested[130..], ']');
    try t.expectError(error.DepthLimit, incur.renderAlloc(t.allocator, .{ .string = &nested }, opts));
}

fn exerciseJson(a: std.mem.Allocator) !void {
    const input: std.json.Value = .{ .string = "{\"x\":1e-8,\"2\":[true,null],\"0\":3}" };
    var result = try incur.renderAlloc(a, input, .{ .format = .json });
    defer result.deinit(a);
    try t.expect(std.mem.startsWith(u8, result.text, "{\n  \"0\": 3,"));
}

test "recover from allocation failures parsing, sorting and printing a JSON string" {
    try t.checkAllAllocationFailures(t.allocator, exerciseJson, .{});
}
