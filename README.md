# incur-zig

Write TOON, JSON or JSON Lines output for an Incur command in Zig. The library
formats a result, estimates the original token count and prints the requested
window. It uses the pinned [TOON](https://github.com/smithersai/toon-zig)
and [tokenx](https://github.com/smithersai/tokenx-zig) libraries.

This package covers the output stage of Incur 0.5.1. Keep your
existing command registration, parsing, validation, middleware, error
handling and other formatters.

## Print your first window

Use Git and Zig 0.17.1 on Linux x86-64. The first build needs a writable
Zig cache and HTTPS access to GitHub for two pinned dependencies. A cold
build can take a few minutes. No accounts or service keys are needed.

```sh
git clone https://github.com/smithersai/incur-zig.git
cd incur-zig
zig build example
zig build test --summary all
```

The [example](examples/demo.zig) limits `hello 世界` to one estimated token.
It prints two lines to standard output.

```text
hello
[truncated: showing tokens 0–1 of 3]
```

If fetching a dependency fails, verify `zig version` and the archive URLs in
[build.zig.zon](build.zig.zon). Keep the hashes intact.

## Use a JSON result

Create a new directory beside `incur-zig`, enter that directory and run
`zig init`. Add the following entry inside `.dependencies` in your
`build.zig.zon`.

```zig
.incur = .{ .path = "../incur-zig" },
```

After creating `exe` in `build.zig`, add these lines.

```zig
const incur = b.dependency("incur", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("incur", incur.module("incur"));
```

Replace `src/main.zig` with this program.

```zig
const std = @import("std");
const incur = @import("incur");

pub fn main(init: std.process.Init) !void {
    const json =
        \\[{"task":"build","done":true},{"task":"test","done":false}]
    ;
    const parsed = try std.json.parseFromSlice(std.json.Value, init.gpa, json, .{});
    defer parsed.deinit();
    var result = try incur.renderAlloc(init.gpa, parsed.value, .{});
    defer result.deinit(init.gpa);
    std.debug.print("{s}\n", .{result.text});
}
```

Run `zig build run`. The consumer prints these three lines to standard error.

```text
[2]{task,done}:
  build,true
  test,false
```

## Choose a format

The consumer above uses the default TOON format. To print one compact JSON
object per line, replace the line that creates `result` with the following.

```zig
var result = try incur.renderAlloc(init.gpa, parsed.value, .{ .format = .jsonl });
```

The same `zig build run` command now prints two rows.

```text
{"task":"build","done":true}
{"task":"test","done":false}
```

| Format | Behavior |
| --- | --- |
| `.toon` | Root strings print literally. Arrays and objects use npm-compatible TOON. |
| `.json` | Indent by two spaces. A string holding a complete JSON object or array is parsed first. Malformed text remains a quoted string. |
| `.jsonl` | Print one compact line per outer array element. Nested arrays stay intact. A string containing JSON remains a string. |

A null command result produces no output in any format. An array containing
one null prints `null` in JSON Lines. Both JSON modes emit array-index keys
first in numeric order and then other keys in insertion order. Supply valid
UTF-8 and finite JSON numbers. Numbers follow JavaScript binary64 rounding.
Pass exact large identifiers as strings. JSON rendering stops with
`error.DepthLimit` beyond 128 nested levels per record.

Token windows are applied **after** formatting. A truncated result may cut
through a quoted value and ends with a human-readable footer. For input to
another JSON parser, leave the limit and offset unset.

## Output contract

- `formatAlloc` returns an owned byte slice. Free it with the same allocator.
  It always uses TOON. Supply finite JSON values with keys in
  the order JavaScript would enumerate them. Normalize numeric property
  names before calling the library if the insertion order differs.
- `windowAlloc` takes formatted UTF-8. `renderAlloc` starts with a JSON
  value and accepts a format. The format setting has no effect on
  preformatted windows. Both return an independent `Output`. Call `deinit` exactly once.
- `total` counts estimated tokens in the original string, excluding the
  footer. Use `next_offset` for pagination with a positive limit.
  Zero or negative limits need not advance. Fractional and negative
  positions follow tokenx. Non-finite positions and sums are errors.
- `Output.write` appends a line feed only to nonempty results missing one.
  A cut through a UTF-16 surrogate pair yields the replacement character
  in UTF-8, as when Node writes the result to stdout.
- Token estimates depend on the text. Use your model's own tokenizer for a
  hard context limit. This library does not implement JSON envelopes,
  streaming command output, schema generation or MCP serving.

## Compare against Incur

The optional test suite adds Node 24.22.2 and npm with registry access.
It compares the bytes, counts and continuation metadata for a fixed set
of results and windows. No live commands or external APIs are invoked.

```sh
zig fmt --check build.zig build.zig.zon src examples tests
zig build test -Doptimize=ReleaseSafe --summary all
npm ci --prefix tests --ignore-scripts --no-audit --no-fund
zig build parity
```

Pin the reviewed revision in consumers. Before changing revisions, replay
the same command results and flags through both versions. Restore the
previous pin to roll back. There is no persisted state to migrate. Remove
the disposable consumer and checkout to clean up. No global install is needed.
