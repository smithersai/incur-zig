//! The JSON and JSON Lines result formats of Incur 0.5.1.
const std = @import("std");
const toon = @import("toon");
const Value = std.json.Value;
const Allocator = std.mem.Allocator;
const Text = []const u8;

pub fn encode(a: Allocator, value: Value, pretty: bool) ![]u8 {
    if (value == .null) return &.{};
    var writer: Encoder = .{ .a = a, .pretty = pretty };
    defer writer.out.deinit(a);
    if (!pretty and value == .array) {
        for (value.array.items, 0..) |item, i| {
            if (i != 0) try writer.out.append(a, '\n');
            try writer.write(item, 0);
        }
    } else if (pretty and value == .string) {
        // Only a top-level string beginning with an object or array is
        // reparsed. Invalid JSON is printed as an ordinary quoted string.
        const trimmed = std.mem.trimStart(u8, value.string, " \r\n\t");
        if (trimmed.len != 0 and (trimmed[0] == '{' or trimmed[0] == '[')) {
            if (std.json.parseFromSlice(Value, a, value.string, .{ .duplicate_field_behavior = .use_last })) |parsed| {
                defer parsed.deinit();
                try writer.write(parsed.value, 0);
                return writer.out.toOwnedSlice(a);
            } else |err| {
                if (err == error.OutOfMemory) return error.OutOfMemory;
            }
        }
        try writer.quote(value.string);
    } else {
        try writer.write(value, 0);
    }
    return writer.out.toOwnedSlice(a);
}

const Encoder = struct {
    a: Allocator,
    pretty: bool,
    out: std.ArrayList(u8) = .empty,

    fn quote(self: *Encoder, s: Text) !void {
        if (!std.unicode.utf8ValidateSlice(s)) return error.InvalidUtf8;
        try self.out.append(self.a, '"');
        var start: usize = 0;
        for (s, 0..) |c, i| {
            if (c >= 32 and c != '"' and c != '\\') continue;
            try self.out.appendSlice(self.a, s[start..i]);
            const hex = "0123456789abcdef";
            const escaped: Text = switch (c) {
                '"' => "\\\"",
                '\\' => "\\\\",
                '\n' => "\\n",
                '\r' => "\\r",
                '\t' => "\\t",
                8 => "\\b",
                12 => "\\f",
                else => &.{ '\\', 'u', '0', '0', hex[c >> 4], hex[c & 15] },
            };
            try self.out.appendSlice(self.a, escaped);
            start = i + 1;
        }
        try self.out.appendSlice(self.a, s[start..]);
        try self.out.append(self.a, '"');
    }

    fn line(self: *Encoder, depth: usize) !void {
        if (!self.pretty) return;
        try self.out.append(self.a, '\n');
        try self.out.appendNTimes(self.a, ' ', 2 * depth);
    }

    fn number(self: *Encoder, v: Value) !void {
        // The pinned npm-compatible TOON encoder implements the same
        // binary64 decimal spelling as JSON.stringify, including -0.
        if (v == .integer and @abs(v.integer) <= 9007199254740991)
            return self.out.print(self.a, "{d}", .{v.integer});
        if (v == .float and !std.math.isFinite(v.float)) return error.InvalidNumber;
        const s = try toon.encodeValueAlloc(self.a, v, .{ .npm_v2 = true });
        defer self.a.free(s);
        try self.out.appendSlice(self.a, s);
    }

    fn write(self: *Encoder, v: Value, depth: usize) (error{ DepthLimit, InvalidUtf8, InvalidIndent, InvalidNumber } || Allocator.Error)!void {
        if (depth > 128) return error.DepthLimit;
        switch (v) {
            .null => try self.out.appendSlice(self.a, "null"),
            .bool => |b| try self.out.appendSlice(self.a, if (b) "true" else "false"),
            .string => |s| try self.quote(s),
            .integer, .number_string, .float => try self.number(v),
            .array => |array| {
                try self.out.append(self.a, '[');
                for (array.items, 0..) |item, i| {
                    if (i > 0) try self.out.append(self.a, ',');
                    try self.line(depth + 1);
                    try self.write(item, depth + 1);
                }
                if (array.items.len != 0) try self.line(depth);
                try self.out.append(self.a, ']');
            },
            .object => |obj| {
                try self.out.append(self.a, '{');
                const keys = obj.keys();
                const order = try orderedKeys(self.a, keys);
                defer if (order) |indices| self.a.free(indices);
                for (0..keys.len) |i| {
                    if (i > 0) try self.out.append(self.a, ',');
                    try self.line(depth + 1);
                    const index = if (order) |indices| indices[i] else i;
                    try self.quote(keys[index]);
                    try self.out.appendSlice(self.a, if (self.pretty) ": " else ":");
                    try self.write(obj.values()[index], depth + 1);
                }
                if (keys.len != 0) try self.line(depth);
                try self.out.append(self.a, '}');
            },
        }
    }
};

// JavaScript puts canonical array indices first. 2^32 - 1 is an ordinary key.
// Most objects already arrive in enumeration order, so avoid a temporary list.
fn keyRank(key: Text) u32 {
    const other = std.math.maxInt(u32);
    if (key.len == 0 or key.len > 10 or (key.len > 1 and key[0] == '0')) return other;
    for (key) |c| if (!std.ascii.isDigit(c)) return other;
    return std.fmt.parseInt(u32, key, 10) catch other;
}

fn less(keys: []const Text, i: usize, j: usize) bool {
    const x = keyRank(keys[i]);
    const y = keyRank(keys[j]);
    return if (x == y) i < j else x < y;
}

fn orderedKeys(a: Allocator, keys: []const Text) !?[]usize {
    if (keys.len < 2) return null;
    for (1..keys.len) |i| {
        if (!less(keys, i, i - 1)) continue;
        const order = try a.alloc(usize, keys.len);
        for (order, 0..) |*index, n| index.* = n;
        std.mem.sortUnstable(usize, order, keys, less);
        return order;
    }
    return null;
}
