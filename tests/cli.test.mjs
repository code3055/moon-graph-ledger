import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { resolve, join } from 'node:path';
import { fileURLToPath } from 'node:url';
const root = fileURLToPath(new URL('../', import.meta.url));
const cli = resolve(root, '_build/js/debug/build/cmd/moon-graph/moon-graph.js');
const sandbox = mkdtempSync(join(tmpdir(), 'graphledger-test-'));
function run(args, code = 0) {
  const r = spawnSync(process.execPath, [cli, ...args], { cwd: root, encoding: 'utf8' });
  assert.equal(r.status, code, `${args.join(' ')}\n${r.stdout}\n${r.stderr}`);
  return r.stdout.trim();
}
function json(args, code = 0) { return JSON.parse(run(args, code)); }
test('roundtrip, canonical import, stats and node provenance', () => {
  const output = join(sandbox, 'snapshot.json');
  run(['import', 'examples/docs-graph.json', '--out', output]);
  const stats = json(['stats', output]);
  assert.equal(stats.node_count, 4);
  assert.equal(stats.strong_component_count, 4);
  const explanation = json(['explain', output, 'docs/index.md']);
  assert.equal(explanation.outgoing[0].source, 'docs/index.md:12');
  assert.deepEqual(json(['import', output]), JSON.parse(readFileSync(output, 'utf8')));
});
test('rule failures, Markdown export and real error exit codes', () => {
  const output = join(sandbox, 'docs.json');
  run(['docs', 'examples/docs', '--out', output]);
  const report = json(['audit', output, '--rules', 'examples/docs-rules.json'], 1);
  assert.deepEqual(report.findings[0].witness, ['api.md']);
  const md = run(['audit', output, '--rules', 'examples/docs-rules.json', '--format', 'markdown'], 1);
  assert.ok(md.includes('# MoonGraph Ledger audit'));
  assert.ok(md.includes('no_missing_targets'));
});
test('links in legal fenced code examples do not block the gate', () => {
  const docs = join(sandbox, 'fenced-docs');
  mkdirSync(docs, { recursive: true });
  writeFileSync(join(docs, 'index.md'), '# Index\n\n[Guide](guide.md)\n');
  // Both blocks are legal fenced code: a longer fence wrapping a shorter one,
  // and a fence-like line with an info string inside an open block.
  writeFileSync(join(docs, 'guide.md'), [
    '# Guide',
    '',
    '````md',
    '```',
    '[example](missing-example.md)',
    '```',
    '````',
    '',
    '```text',
    '```js',
    '[example](missing-example.md)',
    '```',
    '',
    '[Broken](gone.md)',
    '',
  ].join('\n'));
  const rules = join(sandbox, 'missing-rules.json');
  writeFileSync(rules, '{"no_missing_targets": true}');
  const output = join(sandbox, 'fenced.json');
  run(['docs', docs, '--out', output]);
  assert.equal(json(['stats', output]).node_count, 3);
  // Only the real broken link is reported; the gate still fails on it.
  const report = json(['audit', output, '--rules', rules], 1);
  assert.deepEqual(report.findings[0].witness, ['gone.md']);
});
test('invalid options and rules fail closed, input cannot be overwritten', () => {
  run(['stats', 'examples/docs-graph.json', '--typo', 'value'], 2);
  run(['import', 'examples/docs-graph.json', '--out'], 2);
  run(['import', 'examples/docs-graph.json', '--format', 'bad'], 2);
  run(['audit', 'examples/docs-graph.json', '--rules', 'missing.json'], 2);
  run(['import', 'examples/docs-graph.json', '--out', 'examples/docs-graph.json'], 2);
  const invalid = join(sandbox, 'invalid-rules.json');
  writeFileSync(invalid, '{"acyclic":"false"}');
  run(['audit', 'examples/docs-graph.json', '--rules', invalid], 2);
});
test('JSONL forward references, impact direction and semantic diff', () => {
  const input = join(sandbox, 'input.jsonl');
  writeFileSync(input, '{"type":"edge","from":"a","to":"b"}\n{"type":"node","id":"a"}\n{"type":"node","id":"b"}');
  const output = join(sandbox, 'jsonl.json');
  run(['import', input, '--format', 'jsonl', '--out', output]);
  assert.deepEqual(json(['impact', output, 'b', '--direction', 'upstream']).paths[0].path, ['b', 'a']);
  const delta = json(['diff', 'examples/docs-graph.json', 'examples/docs-graph-v2.json']);
  assert.deepEqual(delta.added_nodes, ['docs/changelog.md']);
  assert.deepEqual(delta.changed_nodes, ['docs/index.md']);
  const radius = json(['impact-diff', 'examples/docs-graph.json', 'examples/docs-graph-v2.json', 'docs/index.md']);
  assert.deepEqual(radius.added, ['docs/changelog.md']);
  assert.deepEqual(radius.added_paths[0].path, ['docs/index.md', 'docs/changelog.md']);
});
test('immutable storage deduplicates content and detects changed stored bytes', () => {
  const store = join(sandbox, 'store');
  const args = ['commit', 'examples/docs-graph.json', '--store', store];
  const destination = run(args);
  assert.equal(run(args), destination);
  assert.equal(readdirSync(join(store, 'snapshots')).length, 1);
  assert.equal(json(['stats', destination]).node_count, 4);
  writeFileSync(destination, 'corrupted');
  run(args, 2);
  assert.equal(readFileSync(destination, 'utf8'), 'corrupted');
});
test('three-way merge keeps independent node additions and rejects conflicting edits', () => {
  const base = join(sandbox, 'base.json'), left = join(sandbox, 'left.json'), right = join(sandbox, 'right.json');
  writeFileSync(base, JSON.stringify({ nodes:[{id:'root'}], edges:[] }));
  writeFileSync(left, JSON.stringify({ nodes:[{id:'root'},{id:'left'}], edges:[] }));
  writeFileSync(right, JSON.stringify({ nodes:[{id:'root'},{id:'right'}], edges:[] }));
  const merged = join(sandbox, 'merged.json');
  run(['merge', base, left, right, '--out', merged]);
  assert.deepEqual(JSON.parse(readFileSync(merged, 'utf8')).nodes.map(n => n.id), ['left', 'right', 'root'].sort());
  writeFileSync(left, JSON.stringify({ nodes:[{id:'root',label:'L'}], edges:[] }));
  writeFileSync(right, JSON.stringify({ nodes:[{id:'root',label:'R'}], edges:[] }));
  assert.deepEqual(json(['merge', base, left, right], 1).conflicts, ['node:root']);
});
test('PageRank reports stable destination prominence', () => {
  const ranks = json(['rank', 'examples/docs-graph.json']);
  assert.equal(ranks[0].node, 'docs/install.md');
  assert.ok(Math.abs(ranks.reduce((sum, item) => sum + item.score, 0) - 1) < 1e-5);
});
test('k-core reports the dense core', () => {
  const result = json(['kcore', 'examples/docs-graph.json']);
  assert.equal(result.degeneracy, 1);
  assert.equal(result.nodes.find(n => n.node === 'docs/orphan.md').core, 0);
});
test('DOT export includes stable quoted identifiers', () => {
  const dot = run(['dot', 'examples/docs-graph.json']);
  assert.ok(dot.includes('\"docs/index.md\" -> \"docs/install.md\"'));
  assert.ok(dot.startsWith('digraph G {'));
});
test('bridge report identifies links whose removal disconnects the graph', () => {
  assert.deepEqual(json(['bridges', 'examples/docs-graph.json']), ['depends-core', 'ref-index-install']);
});
