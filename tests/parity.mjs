// Compare JSON results against the stdout callback of the pinned Incur CLI.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { Cli } from 'incur';

assert.equal(process.argv.length, 3, 'Usage: node tests/parity.mjs <comparison executable>');
let invocations = 0;
async function run(value, flags) {
  const cli = Cli.create('probe', { run: () => value });
  let output = '';
  let status = 0;
  await cli.serve(flags, {
    stdout: s => { output += s; },
    exit: code => { status = code; },
  });
  assert.equal(status, 0, JSON.stringify({ flags, output }));
  invocations++;
  return output;
}

const cases = [];
for (const format of ['toon', 'json', 'jsonl']) {
  for (const value of [
    null, [null], -0, 0.000001, 1e21, Number.MIN_VALUE, Number.MAX_VALUE,
    ' [1,2] ', 'null', '123', '{test}', '{"b":0,"2":1,"1":2,"a":true}',
    '{"a":1,"a":2}', '["A",{"b":false}]', '[0]tail',
    { s: Array.from({ length: 32 }, (_, i) => String.fromCharCode(i)).join(''), txt: '¿😀/"/' },
    true, false, 0, 251, 0.003, 4e-7, {}, [], [null, true, false],
    { name: "status", committed: true, runs: [], count: 7 },
    { status: { active: 2, skipped: null }, time: "15:20", trace: "x\n  y" },
    { lines: ["#a", "   ", "1", "1e3", "✉️", true], nextOffset: 128 },
    [{ label: "unit", stats: { ok: 7, skipped: 0 } }, { label: "jit", stats: { ok: 1, skipped: 2 } }],
    ...Array.from({length: 31}, (_, n) => Array.from({length: n % 6 + 1}, (_, j) => ({
      id: j + 1, label: ["東京", "fail: 1", "👨‍👩‍👧‍👦", "4.0", "x, y", "#ok"][j % 6],
      result: n % 2 === 0, value: j % 2 ? null : n + j,
    }))),
    'a b c', 'a  b   c', 'final\n', '', ' ', '  \n', 'one two   ', '😀 alpha beta', '👨‍👩‍👧‍👦 Έβρος 日記',
    'Greek ς Живет café Straße', 'Αλφάβητο/1234567\n\tあいうえお  ', '𝄞𠀀𝄞🙂🙂',
    '123'.repeat(100), { items: ['abc😀', '文', 'xyz'], count: 3, valid: true },
    [{id: 1, text: 'π'}, {id: 2, text: '中'}],
  ]) {
    const flags = ['--format', format];
    const raw = await run(value, [...flags, '--token-count']);
    assert.match(raw, /^\d+\n$/);
    const count = Number(raw);
    for (const [offset, limit] of [
      [null, null], [null, 0], [null, 1], [null, 2], [null, -1], [1, null],
      [-1, null], [-2, 1], [1, 3], [count, 1], [count + 3, 1], [null, count],
      [null, 0.5], [0.25, 0.75], [-0.5, null], [1.25, 2.75],
      [29, 28], [0, Number.MAX_SAFE_INTEGER], [Number.MIN_SAFE_INTEGER, 1],
    ]) {
      const args = [...flags];
      if (offset !== null) args.push('--token-offset', String(offset));
      if (limit !== null) args.push('--token-limit', String(limit));
      const input = { format, value, offset: offset ?? 0, limit };
      const output = await run(value, args);
      // A separator preceding the first retained word belongs to its window.
      if (format === 'toon' && value === 'a b c' && offset === 1 && limit === null) {
        assert.equal(output, ' b c\n[truncated: showing tokens 1–3 of 3]\n');
      }
      if (format === 'toon' && value === 'a b c' && offset === -1 && limit === null) {
        assert.equal(output, ' c\n[truncated: showing tokens -1–3 of 3]\n');
      }
      cases.push({ input, output, count, args });
    }
  }
}

const dir = mkdtempSync(join(resolve(tmpdir()), 'incur-'));
try {
  const file = join(dir, 'inputs.json');
  writeFileSync(file, JSON.stringify(cases.map(x => x.input)));
  const result = execFileSync(resolve(process.argv[2]), [file], { maxBuffer: 32 << 20 });
  const records = result.toString('utf8').trimEnd().split('\n');
  assert.equal(records.length, cases.length);
  let splitSurrogates = 0;
  const totals = { toon: 0, json: 0, jsonl: 0 };
  for (const [i, row] of cases.entries()) {
    const { input, output, count, args } = row;
    const candidate = JSON.parse(records[i]);
    totals[input.format]++;
    const context = JSON.stringify({ i, value: input.value, args });
    assert.equal(candidate.total, count, context);
    assert.equal(candidate.output, output.toWellFormed(), context);
    const end = input.limit === null ? count : input.offset + input.limit;
    const cut = output !== '' && (input.offset !== 0 || end < count);
    assert.equal(candidate.truncated, cut, context);
    assert.equal(candidate.next, cut && end < count ? end : null, context);
    if (!output.isWellFormed()) splitSurrogates++;
  }
  assert(splitSurrogates > 0);
  assert(totals.toon > 1000);
  assert.equal(totals.json, totals.toon);
  assert.equal(totals.jsonl, totals.toon);
  console.log('Cases by format', totals);
  console.log(`Matched ${cases.length} cases in ${invocations} Incur CLI calls, including ${splitSurrogates} split surrogate outputs.`);
} finally {
  rmSync(dir, { recursive: true, force: true });
}
