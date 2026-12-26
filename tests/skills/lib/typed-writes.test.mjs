// typed-writes.test.mjs — TEST-001..TEST-011 of spec-typed-scope-and-waiver-writes.
//
// Every test builds a throwaway git repository holding a copy of the scripts
// under test, writes through the real CLIs and reads through the real readers.
// Test names start with their spec TEST id (the suite selects by that prefix).

import test, { after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const RIDE = 'ride-one';
const AT = '2026-12-24T10:00:00Z';
const roots = [];
after(() => { for (const r of roots) fs.rmSync(r, { recursive: true, force: true }); });

function run(cmd, args, cwd, { env = {}, input } = {}) {
  const e = { ...process.env };
  delete e.AAI_ROLE;
  Object.assign(e, {
    GIT_AUTHOR_NAME: 'AAI Fixture', GIT_AUTHOR_EMAIL: 'fixture@example.invalid',
    GIT_COMMITTER_NAME: 'AAI Fixture', GIT_COMMITTER_EMAIL: 'fixture@example.invalid',
    GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1',
  }, env);
  const r = spawnSync(cmd, args, { cwd, encoding: 'utf8', env: e, input, maxBuffer: 64 * 1024 * 1024 });
  return { rc: r.status, out: r.stdout ?? '', err: r.stderr ?? '', all: `${r.stdout ?? ''}${r.stderr ?? ''}` };
}
function ok(r, what) { assert.equal(r.rc, 0, `${what} must exit 0, got ${r.rc}: ${r.all}`); return r; }
const write = (file, text) => { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, text); };

function mkRepo() {
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'aai typed writes ')));
  roots.push(root);
  fs.cpSync(path.join(REPO, '.aai', 'scripts'), path.join(root, '.aai', 'scripts'), { recursive: true });
  fs.cpSync(path.join(REPO, '.aai', 'templates'), path.join(root, '.aai', 'templates'), { recursive: true });
  write(path.join(root, '.gitignore'), '.aai/\ndocs/ai/STATE.yaml\n');
  write(path.join(root, 'README.md'), 'fixture\n');
  write(path.join(root, 'docs/ai/STATE.yaml'), fs.readFileSync(path.join(REPO, '.aai/templates/STATE_TEMPLATE.yaml'), 'utf8'));
  git(root, 'init', '-q', '-b', 'main');
  commitAll(root, 'init');
  ok(state(root, 'set-focus', '--type', 'intake_change', '--ref', RIDE, '--path', 'docs/issues/ride-one.md'), 'set-focus');
  return root;
}
function git(root, ...args) { return ok(run('git', args, root), `git ${args.join(' ')}`).out; }
function commitAll(root, msg) { git(root, 'add', '-A'); git(root, 'commit', '-q', '-m', msg); }
const script = (root, name) => path.join(root, '.aai/scripts', name);
const statePath = (root) => path.join(root, 'docs/ai/STATE.yaml');
const readState = (root) => fs.readFileSync(statePath(root), 'utf8');
const state = (root, ...args) => run('node', [script(root, 'state.mjs'), ...args], root);
const scopePathArgs = (paths) => paths.flatMap((p) => ['--scope-path', p]);

// The stored `scope` field, whole, as text.
function scopeField(root) {
  const lines = readState(root).split('\n');
  const block = lines.indexOf('code_review:');
  const at = lines.findIndex((l, i) => i > block && /^ {2}scope:/.test(l));
  let end = at + 1;
  while (end < lines.length && /^ {3,}/.test(lines[end])) end += 1;
  return lines.slice(at, end).join('\n');
}
function setRawScope(root, raw) {
  const lines = readState(root).split('\n');
  const block = lines.indexOf('code_review:');
  const at = lines.findIndex((l, i) => i > block && /^ {2}scope:/.test(l));
  let end = at + 1;
  while (end < lines.length && (/^ {3,}/.test(lines[end]) || /^ {2}- /.test(lines[end]))) end += 1;
  lines.splice(at, end - at, ...raw.split('\n'));
  fs.writeFileSync(statePath(root), lines.join('\n'));
}

function committedScope(root, ...extra) {
  const r = run('node', [script(root, 'check-committed-scope.mjs'), '--from-state', '--json', ...extra], root);
  return { ...r, json: JSON.parse(r.out) };
}
// What check-committed-scope reads, taken from its "not on disk" lines: the
// fixture never creates these paths.
const NOT_ON_DISK = ': not on disk (deleted in the worktree?)';
function committedNames(root) {
  return committedScope(root).json.degraded.filter((d) => d.endsWith(NOT_ON_DISK)).map((d) => d.slice(0, -NOT_ON_DISK.length)).sort();
}
function productScope(root) {
  const code = `import { scopeFiles } from ${JSON.stringify(new URL(`file://${script(root, 'lib/product-doc-decision.mjs')}`).href)};
    process.stdout.write(JSON.stringify(scopeFiles({ root: process.cwd(), ref: ${JSON.stringify(RIDE)}, commits: [] })));`;
  return JSON.parse(ok(run('node', ['--input-type=module', '-e', code], root), 'scopeFiles').out);
}

const HARD = [
  'docs/my file, v2; final.md',
  'docs/příliš žluťoučký kůň.md',
  'app/[...slug]/page.tsx',
  'docs/a..b.md',
  "docs/it's #1 'quoted'.md",
  'docs/日本 語.md',
  'src dir/',
];

test('TEST-001 a path list comes back byte-identical in both readers', () => {
  const root = mkRepo();
  for (const p of HARD) write(path.join(root, p.endsWith('/') ? `${p}inner file.md` : p), 'one\n');
  commitAll(root, 'hard names');
  ok(state(root, 'set-code-review', ...scopePathArgs(HARD)), 'set-code-review --scope-path');
  assert.equal(scopeField(root), ['  scope:', ...HARD.map((p) => `    - ${JSON.stringify(p)}`)].join('\n'));
  assert.match(readState(root), /^ {2}scope_ref_id: ride-one$/m);
  ok(run('node', [script(root, 'check-state.mjs')], root), 'check-state');

  const clean = committedScope(root, '--strict');
  assert.equal(clean.rc, 0, clean.all);
  assert.equal(clean.json.checked, HARD.length);
  assert.deepEqual(clean.json.degraded, []);
  assert.deepEqual(productScope(root).files, [...HARD].sort());

  for (const p of HARD) fs.appendFileSync(path.join(root, p.endsWith('/') ? `${p}inner file.md` : p), 'two\n');
  assert.deepEqual(committedScope(root, '--strict').json.mismatches.sort(), [...HARD].sort());
});

test('TEST-001 a double quote in a path is stored and read back', () => {
  const root = mkRepo();
  ok(state(root, 'set-code-review', '--scope-path', 'docs/say "hi".md'), 'set-code-review');
  assert.equal(scopeField(root), '  scope:\n    - "docs/say \\"hi\\".md"');
  assert.deepEqual(committedNames(root), ['docs/say "hi".md']);
  assert.deepEqual(productScope(root).files, ['docs/say "hi".md']);
});

test('TEST-002 the list survives a block reset and a partial flush, and --scope replaces it', () => {
  const root = mkRepo();
  const list = [HARD[0], HARD[1]];
  ok(state(root, 'set-code-review', '--required', 'true', '--status', 'pass', ...scopePathArgs(list)), 'set-code-review');
  const stored = ['  scope:', ...list.map((p) => `    - ${JSON.stringify(p)}`)].join('\n');
  assert.equal(scopeField(root), stored);
  ok(state(root, 'reset-block', 'code_review', '--force'), 'reset-block');
  assert.equal(scopeField(root), stored, 'reset-block must keep the list');

  // A partial flush: ride-one is done, ride-two is still open.
  write(path.join(root, 'docs/ai/METRICS.jsonl'), '# ledger\n');
  write(path.join(root, 'PRICING.yaml'), 'schema_version: 2\nmodels: {}\n');
  ok(state(root, 'set-phase', '--ref', RIDE, '--phase', 'validation', '--status', 'done'), 'set-phase');
  ok(state(root, 'set-phase', '--ref', 'ride-two', '--phase', 'implementation', '--status', 'in_progress'), 'set-phase two');
  ok(state(root, 'append-run', '--ref', RIDE, '--role', 'Validation', '--model', 'claude-sonnet-5-5', '--started', AT, '--verdict', 'pass'), 'append-run');
  ok(state(root, 'set-validation', '--status', 'pass', '--ref', RIDE), 'set-validation');
  ok(state(root, 'set-code-review', '--status', 'pass'), 'review pass');
  const flush = run('node', [script(root, 'metrics-flush.mjs'), '--state', statePath(root), '--metrics', 'docs/ai/METRICS.jsonl', '--pricing', 'PRICING.yaml', '--ticks', 'docs/ai/LOOP_TICKS.jsonl'], root);
  ok(flush, 'metrics-flush');
  assert.match(readState(root), /reset after flush of ride-one/, `the flush must have reset the block: ${flush.all}`);
  assert.equal(scopeField(root), stored, 'a partial flush must keep the list');

  ok(state(root, 'set-code-review', '--scope', 'docs/ src/'), 'text scope');
  assert.equal(scopeField(root), '  scope: >-\n    docs/ src/');
  ok(state(root, 'set-code-review', ...scopePathArgs(list)), 'list again');
  assert.equal(scopeField(root), stored);
  ok(state(root, 'set-code-review', '--clear', 'scope'), 'clear');
  assert.equal(scopeField(root), '  scope: null');
});

test('TEST-002 a ride handoff copies the list, and a returned --scope-path command is admitted', () => {
  const root = mkRepo();
  const list = [HARD[0], HARD[2]];
  write(path.join(root, 'docs/issues/ride-one.md'), '---\nid: ride-one\ntype: change\nstatus: draft\n---\n# Ride one\n');
  commitAll(root, 'intake');
  ok(state(root, 'set-phase', '--ref', RIDE, '--phase', 'planning', '--status', 'in_progress', '--path', 'docs/issues/ride-one.md'), 'set-phase');
  ok(state(root, 'set-code-review', '--required', 'true', ...scopePathArgs(list)), 'set-code-review');
  const before = scopeField(root);
  assert.match(before, /^ {2}scope:\n/);
  const wt = `${root} wt`;
  roots.push(wt);
  git(root, 'worktree', 'add', '-q', '-b', 'ride', wt, 'main');
  fs.cpSync(path.join(root, '.aai'), path.join(wt, '.aai'), { recursive: true });
  ok(run('node', [script(wt, 'check-state.mjs'), '--repair'], wt), 'check-state --repair');
  ok(run('node', [script(root, 'ride-handoff.mjs'), 'out', '--ref', RIDE, '--worktree', wt, '--base-ref', 'main'], root), 'handoff');
  assert.equal(scopeField(wt), before);

  const msg = path.join(root, 'result.md');
  write(msg, ['```yaml', 'subagent_result:', '  scope: ride-one', '  role: Planning', '  status: PASS',
    '  started_utc: 2026-01-05T00:00:00Z', '  ended_utc: 2026-01-05T00:01:00Z', '  duration_seconds: 60',
    '  model_id: claude-opus-5-5', '  evidence:', '    - command: echo ok', '      exit_code: 0', '      output_snippet: "ok"',
    '  files_changed: []', '  blockers: []', '  state_update_commands:',
    "    - node .aai/scripts/state.mjs set-code-review --status not_run --required true --scope-path 'docs/my file, v2; final.md' --scope-path docs/b.md",
    '```', ''].join('\n'));
  const chk = run('node', [script(root, 'check-role-output.mjs'), '--file', msg, '--now', '2026-06-01T00:00:00Z'], root);
  assert.ok(!chk.all.includes('E-STATE-UPDATE-COMMAND'), chk.all);
});

const TEXTS = [
  ['folded, spaces', '  scope: >-\n    docs/a.md docs/b.md\n    docs/c.md', ['docs/a.md', 'docs/b.md', 'docs/c.md']],
  ['commas without spaces', '  scope: >-\n    docs/a.md,docs/b.md', ['docs/a.md', 'docs/b.md']],
  ['commas with spaces', '  scope: docs/a.md, docs/b.md', ['docs/a.md', 'docs/b.md']],
  ['quoted inline', '  scope: "docs/a.md docs/b.md"', ['docs/a.md', 'docs/b.md']],
  ['literal block', '  scope: |\n    docs/a.md\n    docs/b.md', ['docs/a.md', 'docs/b.md']],
  ['leading dot slash', '  scope: ./docs/a.md', ['docs/a.md']],
  ['non-ASCII', '  scope: docs/kůň.md docs/b.md', ['docs/b.md', 'docs/kůň.md']],
  ['bracketed dots are a path', '  scope: >-\n    app/[...slug]/page.tsx', ['app/[...slug]/page.tsx']],
  ['prose', '  scope: src and tests', ['and', 'src', 'tests']],
  ['one directory', '  scope: src/lib/', ['src/lib/']],
  ['null', '  scope: null', []],
];

test('TEST-003 a stored text scope has one reading in both readers', () => {
  const root = mkRepo();
  for (const [name, raw, want] of TEXTS) {
    setRawScope(root, raw);
    assert.deepEqual(committedNames(root), want, `check-committed-scope: ${name}`);
    assert.deepEqual(productScope(root).files ?? [], want, `product-doc reader: ${name}`);
  }
});

test('TEST-003 ranges expand in both readers, alone and beside a path', () => {
  const root = mkRepo();
  write(path.join(root, 'docs/changed name.md'), 'x\n');
  commitAll(root, 'second');
  for (const range of ['HEAD~1..HEAD', 'HEAD~1...HEAD', 'main~1..main', 'HEAD~1...']) {
    ok(state(root, 'set-code-review', '--scope', range), range);
    const c = committedScope(root, '--strict');
    assert.equal(c.rc, 0, c.all);
    assert.equal(c.json.checked, 1, range);
    assert.deepEqual(productScope(root).files, ['docs/changed name.md'], range);
  }
  ok(state(root, 'set-code-review', '--scope', '...HEAD~1'), 'a range from HEAD');
  assert.match(committedScope(root).json.degraded[0], /range \.\.\.HEAD~1 names no changed path/);
  ok(state(root, 'set-code-review', '--scope', 'HEAD~1..HEAD README.md'), 'range and path');
  assert.equal(committedScope(root, '--strict').json.checked, 2);
  assert.deepEqual(productScope(root).files, ['README.md', 'docs/changed name.md']);
});

test('TEST-004 a list outside the stored shape is named, never read in part', () => {
  const root = mkRepo();
  const bad = {
    'unquoted item': '  scope:\n    - "docs/a.md"\n    - docs/b.md',
    'wrong indent': '  scope:\n      - "docs/a.md"',
    'item at the key column': '  scope:\n  - "docs/a.md"',
    'stray line': '  scope:\n    - "docs/a.md"\n      docs/b.md',
    'broken string': '  scope:\n    - "docs/\\x.md"',
    'path outside the repository': '  scope:\n    - "../a.md"',
    'inline list': '  scope: [docs/a.md, docs/b.md]',
    'comment above the list': '  scope: # reviewed\n    - "docs/a.md"',
    'tag above the list': '  scope: !!seq\n    - "docs/a.md"',
    'text continued on the next line': '  scope: docs/a.md\n    docs/b.md',
    'item below a comment at the margin': '  scope:\n    - "docs/a.md"\n# reviewed\n    - "docs/b.md"',
    'item below a comment at the key': '  scope:\n    - "docs/a.md"\n  # reviewed\n    - "docs/b.md"',
    'text below a comment': '  scope: >-\n    docs/a.md\n# reviewed\n    docs/b.md',
  };
  const fresh = readState(root);
  for (const [name, raw] of Object.entries(bad)) {
    fs.writeFileSync(statePath(root), fresh);
    setRawScope(root, raw);
    const c = committedScope(root, '--strict');
    assert.equal(c.rc, 1, `${name}: ${c.all}`);
    assert.equal(c.json.checked, 0, name);
    assert.equal(c.json.degraded.length, 1, `${name}: ${c.out}`);
    assert.match(c.json.degraded[0], /code_review\.scope is not readable.*--scope-path/, name);
    const p = productScope(root);
    assert.equal(p.files, null, name);
    assert.ok(p.notes.some((n) => /code_review\.scope is not readable/.test(n)), `${name}: ${JSON.stringify(p.notes)}`);
  }
  fs.writeFileSync(statePath(root), fresh);
  setRawScope(root, '  scope:\n    - "docs/a.md"\n  # reviewed');
  assert.deepEqual(committedNames(root), ['docs/a.md'], 'a comment below the whole list hides nothing');
  const others = '  # note\n  "pr link": null\n  my.key: v';
  setRawScope(root, `  scope:\n    - "docs/a.md"\n${others}`);
  assert.deepEqual(committedNames(root), ['docs/a.md'], 'another field ends the scope however its key is spelled');
  ok(state(root, 'set-code-review', '--scope-path', 'docs/new.md'), 'rewrite');
  assert.ok(readState(root).includes(others), 'and a rewrite keeps it');
});

// --- a write changes only its own entry ---------------------------------------
// Blocks are built from segments; the expected file is built from the same
// segments, never from the scripts. Every run either gives exactly that file or
// is refused with the file byte-identical.

function rng(seed) { let x = seed; return (n) => { x = (x * 1103515245 + 12345) % 2147483648; return Math.floor((x / 2147483648) * n); }; }
const FOREIGN = ['  required: true', '  -k: v', "  'a''b': w", '  "c\\"d": z', '  my.key: v', '  "pr link": null', '  two words: x', '  # a note', '# a note at the margin',
  '', '  flow: [a,\n    b]', '  map: { a: 1 }', '  report_paths:\n    - docs/r.md', '  other: >-\n    folded text\n\n    after a blank', '  ? key\n  : value',
  '  -5: number', '  scopes: y', '  scope-x: y', '  odd: "a: b" # c'];
// Lines after an entry that YAML, or a person, may still count to it.
const CUT = ['# cut\n    more', '  # cut\n    - "docs/z.md"', '\n# cut\n\n    more', '  no key here', ' ] '];
const SWALLOW = '  open: "starts here';   // the entry below is text of this value
const EOLS = ['\n', '\n', '\r\n', '\r\n', 'mixed', 'nofinal', 'nofinal-crlf'];

function layout(text, eol) {
  if (eol === 'mixed') return text.split('\n').map((l, i, a) => (i === a.length - 1 ? l : l + (i % 3 ? '\n' : '\r\n'))).join('');
  if (eol === 'nofinal') return text.replace(/\n$/, '');
  if (eol === 'nofinal-crlf') return text.replace(/\n$/, '').replace(/\n/g, '\r\n');
  return text.replace(/\n/g, eol);
}
const pickSome = (r, list, max) => Array.from({ length: r(max + 1) }, () => list[r(list.length)]);
// One key can stand only once in a block.
const distinct = (segments) => segments.filter((s, i) => /^\s*(?:#.*)?$/.test(s) || segments.indexOf(s) === i);

test('TEST-004 a scope write changes no byte outside the scope, or nothing at all', () => {
  const root = mkRepo();
  const r = rng(20261225);
  const clean = ['  scope: null', '  scope:', '  scope: docs/a.md', '  scope: "docs/a.md"', "  scope: 'it''s.md'", '  scope: >-\n    docs/a.md docs/b.md', '  scope: |\n    docs/a.md\n\n    docs/b.md',
    '  scope:\n    - "docs/a.md"\n    - "docs/b c.md"', '  scope:\n  - "docs/d.md"', '  scope: []', '  scope: ["a.md", "b.md"]', '  scope: ["a.md",\n    "b.md"]', '  scope: "docs/a.md\n    docs/b.md"'];
  const dirty = ['  scope: ["a.md",\n  "b.md"\n  ]', '  scope: [\n    "a.md"\n]', '  scope: "docs/a.md\n  docs/b.md"', '  scope: &x docs/a.md', '  scope: !!str docs/a.md', '  "scope": docs/a.md',
    '  scope : docs/a.md', '  scope:\n    - "docs/a.md"\n    # inside\n    - "docs/b.md"', '  scope: docs/a.md\n    # below'];
  const writes = [
    [['--scope-path', 'docs/new, file.md', '--scope-path', 'src/'], '  scope:\n    - "docs/new, file.md"\n    - "src/"'],
    [['--scope', 'docs/a.md docs/new.md'], '  scope: >-\n    docs/a.md docs/new.md'],
    [['--clear', 'scope'], '  scope: null'],
  ];
  const counts = { written: 0, refused: 0 };
  for (let n = 0; n < 260; n += 1) {
    const isClean = r(3) > 0;
    const own = isClean ? clean[r(clean.length)] : dirty[r(dirty.length)];
    const cut = r(5) === 0 ? CUT[r(CUT.length)] : null;
    const all = distinct([...pickSome(r, FOREIGN, 3), own, ...pickSome(r, FOREIGN, 3)]);
    const at = all.indexOf(own);
    const swallowed = r(12) === 0;
    if (cut) all.splice(at + 1, 0, cut);
    if (swallowed) all.push('    and ends here"');
    const last = r(2) === 0;
    const build = (entry, stamp) => {
      const block = `code_review:\n${swallowed ? `${SWALLOW}\n` : ''}${all.map((s, i) => (i === at ? entry : s)).join('\n')}\n`;
      const focus = `current_focus:\n  type: intake_change\n  ref_id: ${RIDE}\n`;
      return last ? `updated_at_utc: ${stamp}\n${focus}${block}` : `${focus}${block}updated_at_utc: ${stamp}\n`;
    };
    const eol = EOLS[r(EOLS.length)];
    const before = layout(build(own, AT), eol);
    fs.writeFileSync(statePath(root), before);
    const [args, entry] = writes[r(writes.length)];
    const what = `case ${n} ${JSON.stringify(args)} over ${JSON.stringify(before)}`;
    const w = state(root, 'set-code-review', ...args);
    const after = readState(root);
    if (swallowed) assert.equal(w.rc, 1, `text of another value: ${what}`);
    if (w.rc !== 0) {
      assert.equal(after, before, `refused but written: ${what}`);
      assert.match(w.err, /nothing written/, what);
      assert.ok(!isClean || cut || swallowed || eol === 'mixed', `a plain entry must be writable: ${w.err}${what}`);
      counts.refused += 1;
      continue;
    }
    // The scope write also stamps the ride and the time of the write.
    const plain = after.replace(/(\r?\n) {2}scope_ref_id: ride-one(?=\r?\n|$)/, '').replace(/^updated_at_utc: \S+/m, `updated_at_utc: ${AT}`);
    assert.equal(plain, layout(build(entry, AT), eol), what);
    counts.written += 1;
  }
  assert.ok(counts.written > 80 && counts.refused > 50, JSON.stringify(counts));
});

test('TEST-004 a refused scope write names the lines', () => {
  const root = mkRepo();
  setRawScope(root, '  scope:\n    - "docs/a.md"\n# reviewed\n    - "docs/b.md"');
  for (const args of [['--scope-path', 'docs/new.md'], ['--scope', 'docs/new.md'], ['--clear', 'scope']]) {
    const before = readState(root);
    const w = state(root, 'set-code-review', ...args);
    assert.equal(w.rc, 1, w.all);
    assert.match(w.err, /scope.*- \\"docs\/b\.md\\"/);
    assert.equal(readState(root), before);
  }
});

test('TEST-005 an ambiguous scope is refused before the write', () => {
  const root = mkRepo();
  write(path.join(root, 'docs/my file.md'), 'x\n');
  write(path.join(root, 'docs/a,b.md'), 'x\n');
  write(path.join(root, 'my dir/x.md'), 'x\n');
  write(path.join(root, 'docs/a..b.md'), 'x\n');
  const refused = [
    [['--scope', 'a.md;b.md'], /;/],
    [['--scope', 'docs\\a.md'], /backslash/],
    [['--scope', 'src/*.md'], /pattern/],
    [['--scope', 'src/?.md'], /pattern/],
    [['--scope', '"docs/x y.md"'], /quote/],
    [['--scope', "a.md 'b c.md'"], /quote/],
    [['--scope', 'a\u0001b'], /control/],
    [['--scope', 'docs/my file.md'], /docs\/my file\.md/],
    [['--scope', 'README.md docs/my file.md'], /docs\/my file\.md/],
    [['--scope', './docs/my file.md'], /docs\/my file\.md/],
    [['--scope', 'docs/a,b.md'], /docs\/a,b\.md/],
    [['--scope', 'my dir/x.md'], /my dir/],
    [['--scope', 'docs/a..b.md'], /range/],
    [['--scope-path', ''], /empty/],
    [['--scope-path'], /needs a path/],
    [['--scope-path', ' docs/a.md'], /whitespace/],
    [['--scope-path', 'docs/a.md '], /whitespace/],
    [['--scope-path', 'docs\\a.md'], /backslash/],
    [['--scope-path', '/etc/x'], /repository-relative/],
    [['--scope-path', 'C:/x.md'], /repository-relative/],
    [['--scope-path', '../x.md'], /segment/],
    [['--scope-path', './x.md'], /segment/],
    [['--scope-path', 'a//b.md'], /segment/],
    [['--scope-path', 'a\nb.md'], /control/],
    [['--scope-path', 'a\u2028b.md'], /control/],
    [['--scope-path', 'docs/a.md', '--scope-path', '../x.md'], /segment/],
    [['--scope-path', 'docs/a.md', '--scope', 'docs/b.md'], /--scope/],
    [['--scope-path', 'docs/a.md', '--clear', 'scope'], /contradicts/],
  ];
  const before = readState(root);
  for (const [args, cause] of refused) {
    const r = state(root, 'set-code-review', ...args);
    assert.equal(r.rc, 2, `${JSON.stringify(args)} must exit 2, got ${r.rc}: ${r.all}`);
    assert.match(r.err, cause, JSON.stringify(args));
    if (args[0] === '--scope') assert.match(r.err, /--scope-path/, JSON.stringify(args));
    assert.equal(readState(root), before, `${JSON.stringify(args)} must not write`);
  }
});

test('TEST-005 neighbouring valid scopes are stored', () => {
  const root = mkRepo();
  write(path.join(root, 'docs/my file.md'), 'x\n');
  for (const text of ['src/ and tests/', 'implementation-diff', 'HEAD~1..HEAD', 'origin/main...HEAD', 'docs/a.md, docs/b.md',
    'docs/a.md,docs/b.md', "docs/it's.md", 'docs/ my notes', 'docs/my other.md', 'a.md\nb.md', 'v1.0..v1.1']) {
    const r = state(root, 'set-code-review', '--scope', text);
    assert.equal(r.rc, 0, `${JSON.stringify(text)}: ${r.all}`);
    assert.equal(scopeField(root), `  scope: >-\n${text.split('\n').map((l) => `    ${l}`).join('\n')}`);
  }
});

// --- waiver -------------------------------------------------------------------

const REASON = 'ověřeno ručně: 3 z 3 kroků; round two isn\'t worth it #1';
const AUTHORITY = 'chat, 2026-12-24, answer "2" to the validation question';
const waiver = (root, args, opts) => run('node', [script(root, 'validation-waiver.mjs'), ...args], root, opts);
const gate = (root) => {
  const r = waiver(root, ['--state', statePath(root), '--json']);
  return { rc: r.rc, json: JSON.parse(r.out) };
};
const bom16 = (t) => Buffer.concat([Buffer.from([0xff, 0xfe]), Buffer.from(t, 'utf16le')]);
const operatorArgs = (root, over = {}) => {
  const v = { by: 'operator', ref: RIDE, at: AT, 'reason-file': path.join(root, 'reason.txt'), 'authority-file': path.join(root, 'authority.txt'), ...over };
  return ['write', ...Object.entries(v).filter(([, x]) => x !== null).flatMap(([k, x]) => [`--${k}`, x])];
};

test('TEST-006 a written waiver opens the gate with the same values', () => {
  const root = mkRepo();
  const encodings = {
    'utf-8': Buffer.from(`${REASON}\n`),
    'utf-8 with mark': Buffer.from(`\ufeff${REASON}\r\n`),
    'utf-16 with mark': bom16(`${REASON}\r\n`),
  };
  write(path.join(root, 'authority.txt'), `${AUTHORITY}\n`);
  for (const [name, bytes] of Object.entries(encodings)) {
    for (const via of ['file', 'stdin']) {
      ok(state(root, 'set-validation', '--status', 'not_run', '--ref', RIDE, '--clear', 'notes'), 'reset');
      assert.equal(gate(root).rc, 1, 'the gate must start closed');
      fs.writeFileSync(path.join(root, 'reason.txt'), bytes);
      const r = via === 'file' ? waiver(root, operatorArgs(root)) : waiver(root, operatorArgs(root, { 'reason-file': '-' }), { input: bytes });
      ok(r, `write ${name} ${via}`);
      assert.ok(r.out.includes(`reason="${REASON}"`), r.out);
      const g = gate(root);
      assert.equal(g.rc, 0, JSON.stringify(g.json));
      assert.deepEqual(g.json.waiver, { by: 'operator', ref: RIDE, at: AT, reason: REASON });
      assert.ok(readState(root).includes(`Owner authority: ${AUTHORITY}`), readState(root));
    }
  }
  ok(run('node', [script(root, 'check-state.mjs')], root), 'check-state');
});

test('TEST-006 an agent waiver needs no authority, and replaced notes are printed', () => {
  const root = mkRepo();
  ok(state(root, 'set-validation', '--status', 'not_run', '--ref', RIDE, '--notes', 'an older note'), 'older note');
  const r = ok(waiver(root, operatorArgs(root, { by: 'agent', 'reason-file': '-', 'authority-file': null }), { input: 'docs only' }), 'agent waiver');
  assert.match(r.out, /an older note/);
  assert.equal(gate(root).json.reason, 'self_waived_by_agent');
  assert.ok(!readState(root).includes('Owner authority'));
});

test('TEST-006 a flush of another ride keeps the written waiver', () => {
  const root = mkRepo();
  write(path.join(root, 'reason.txt'), REASON);
  write(path.join(root, 'authority.txt'), AUTHORITY);
  ok(waiver(root, operatorArgs(root)), 'write');
  write(path.join(root, 'docs/ai/METRICS.jsonl'), '# ledger\n');
  write(path.join(root, 'PRICING.yaml'), 'schema_version: 2\nmodels: {}\n');
  ok(state(root, 'set-phase', '--ref', RIDE, '--phase', 'validation', '--status', 'in_progress'), 'phase one');
  ok(state(root, 'set-phase', '--ref', 'ride-two', '--phase', 'validation', '--status', 'done'), 'phase two');
  ok(state(root, 'append-run', '--ref', 'ride-two', '--role', 'Validation', '--model', 'claude-sonnet-5-5', '--started', AT, '--verdict', 'pass'), 'run');
  // ride-two's PASS arrives through its own set-validation; the note stays.
  ok(state(root, 'set-validation', '--status', 'pass', '--ref', 'ride-two'), 'ride-two pass');
  const f = ok(run('node', [script(root, 'metrics-flush.mjs'), '--state', statePath(root), '--metrics', 'docs/ai/METRICS.jsonl', '--pricing', 'PRICING.yaml', '--ticks', 'docs/ai/LOOP_TICKS.jsonl'], root), 'flush');
  assert.match(readState(root), /PRESERVED unflushed validation waiver/, f.all);
  assert.ok(readState(root).includes(`reason="${REASON}"`));
});

test('TEST-007 a waiver that is incomplete or not storable is refused before the write', () => {
  const root = mkRepo();
  const file = (name, bytes) => { fs.writeFileSync(path.join(root, name), bytes); return path.join(root, name); };
  file('reason.txt', REASON);
  file('authority.txt', AUTHORITY);
  const future = new Date(Date.now() + 3600e3).toISOString().replace(/\.\d+Z$/, 'Z');
  const bad = {
    'no actor': [{ by: null }, /--by/],
    'unknown actor': [{ by: 'owner' }, /--by/],
    'no ride': [{ ref: null }, /--ref/],
    'no time': [{ at: null }, /--at/],
    'impossible time': [{ at: '2026-13-45T99:00:00Z' }, /--at/],
    'future time': [{ at: future }, /future/],
    'no reason': [{ 'reason-file': null }, /--reason-file/],
    'reason file missing': [{ 'reason-file': path.join(root, 'none.txt') }, /cannot be read/],
    'empty reason': [{ 'reason-file': file('empty.txt', ' \n') }, /empty/],
    'double quote': [{ 'reason-file': file('quote.txt', 'said "no"') }, /double quote/],
    'two lines': [{ 'reason-file': file('two.txt', 'one\ntwo') }, /one line/],
    'second record': [{ 'reason-file': file('record.txt', 'x [AAI-VALIDATION-WAIVER v2') }, /record/],
    'invalid utf-8': [{ 'reason-file': file('latin.txt', Buffer.from([0x6b, 0xf9, 0xf2])) }, /UTF-8/],
    'no authority': [{ 'authority-file': null }, /--authority-file/],
    'empty authority': [{ 'authority-file': path.join(root, 'empty.txt') }, /empty/],
    'record in authority': [{ 'authority-file': path.join(root, 'record.txt') }, /record/],
    'authority with an agent': [{ by: 'agent' }, /--authority-file/],
    'both from standard input': [{ 'reason-file': '-', 'authority-file': '-' }, /standard input/],
    'another ride': [{ ref: 'ride-two' }, /ride-two/],
    'unknown flag': [{ reason: 'typed' }, /--reason/],
  };
  const before = readState(root);
  for (const [name, [over, cause]] of Object.entries(bad)) {
    const r = waiver(root, operatorArgs(root, over), { input: 'x' });
    assert.notEqual(r.rc, 0, `${name} must be refused: ${r.all}`);
    assert.match(r.err, cause, name);
    assert.equal(readState(root), before, `${name} must not write`);
  }
  const sub = waiver(root, operatorArgs(root), { env: { AAI_ROLE: 'subagent' } });
  assert.equal(sub.rc, 3, sub.all);
  assert.equal(readState(root), before, 'a subagent must not write');
  ok(waiver(root, operatorArgs(root)), 'the unchanged control');
});

test('TEST-007 a recorded verdict is never turned into a waiver', () => {
  for (const verdict of ['fail', 'pass']) {
    const root = mkRepo();
    write(path.join(root, 'reason.txt'), REASON);
    write(path.join(root, 'authority.txt'), AUTHORITY);
    ok(state(root, 'set-validation', '--status', verdict, '--ref', RIDE), verdict);
    const before = readState(root);
    const r = waiver(root, operatorArgs(root));
    assert.equal(r.rc, 1, r.all);
    assert.match(r.err, new RegExp(verdict));
    assert.equal(readState(root), before);
  }
});

test('TEST-007 a verdict recorded only on the ride itself is kept too', () => {
  for (const verdict of ['fail', 'pass']) {
    const root = mkRepo();
    write(path.join(root, 'reason.txt'), REASON);
    write(path.join(root, 'authority.txt'), AUTHORITY);
    ok(state(root, 'append-run', '--ref', RIDE, '--role', 'Planning', '--model', 'claude-opus-5-6', '--started', AT), 'append-run');
    ok(state(root, 'set-validation', '--status', verdict, '--ref', RIDE), verdict);
    // Another ride's flush resets last_validation and leaves the ride's own record.
    ok(state(root, 'set-validation', '--status', 'not_run', '--ref', 'ride-two'), 'other ride');
    const before = readState(root);
    assert.match(before, new RegExp(`validation:\\n        status: ${verdict}`));
    const r = waiver(root, operatorArgs(root));
    assert.equal(r.rc, 1, r.all);
    assert.match(r.err, new RegExp(`${RIDE}.*${verdict}`));
    assert.equal(readState(root), before);
    ok(state(root, 'set-validation', '--status', 'not_run', '--ref', RIDE), 'the reset after a remediation');
    ok(waiver(root, operatorArgs(root)), 'a ride without a verdict');
  }
});

test('TEST-007 a verdict spelled by hand is kept too', () => {
  const root = mkRepo();
  write(path.join(root, 'reason.txt'), REASON);
  write(path.join(root, 'authority.txt'), AUTHORITY);
  ok(state(root, 'append-run', '--ref', RIDE, '--role', 'Planning', '--model', 'claude-opus-5-6', '--started', AT), 'append-run');
  ok(state(root, 'set-validation', '--status', 'not_run', '--ref', RIDE), 'not_run');
  const fresh = readState(root);
  const last = /(\nlast_validation:\n  status:) not_run\n/;
  const own = /\n      validation:\n        status: not_run\n/;
  assert.match(fresh, last);
  assert.match(fresh, own);
  for (const spelled of ['"fail"', "'pass'", 'fail # by hand', 'FAIL', 'failed', 'waived', '>-\n          fail']) {
    const edits = {
      last: fresh.replace(last, (m, key) => `${key} ${spelled}\n`),
      own: fresh.replace(own, () => `\n      validation:\n        status: ${spelled}\n`),
      'own, one line': fresh.replace(own, () => `\n      validation: { status: ${spelled.split(/\s/)[0]} }\n`),
      'own, quoted ride': fresh.replace(own, () => `\n      validation:\n        status: ${spelled}\n`).replace(`\n    ${RIDE}:\n`, () => `\n    "${RIDE}":\n`),
    };
    for (const [where, text] of Object.entries(edits)) {
      assert.notEqual(text, fresh, where);
      fs.writeFileSync(statePath(root), text);
      const r = waiver(root, operatorArgs(root));
      assert.equal(r.rc, 1, `${spelled} in ${where}: ${r.all}`);
      assert.equal(readState(root), text, `${spelled} in ${where} must stay`);
      const direct = state(root, 'set-validation', '--status', 'not_run', '--ref', RIDE, '--keep-verdict');
      assert.equal(direct.rc, 1, `state.mjs, ${spelled} in ${where}: ${direct.all}`);
      assert.equal(readState(root), text);
    }
  }
  fs.writeFileSync(statePath(root), fresh);
  ok(waiver(root, operatorArgs(root)), 'not_run in both places');
});

test('TEST-006 a waiver write is not timed as the PR precondition check', () => {
  const root = mkRepo();
  const timed = { env: { NODE_TEST_CONTEXT: '', AAI_RESIDUE_IN_TEST: '' } }; // the recorder is off inside tests
  write(path.join(root, 'reason.txt'), REASON);
  write(path.join(root, 'authority.txt'), AUTHORITY);
  commitAll(root, 'texts');
  git(root, 'checkout', '-q', '-b', `change/${RIDE}`);
  ok(run('node', [script(root, 'branch-guard.mjs'), '--base', 'main', '--pr-run'], root, timed), 'open the PR run');
  const steps = () => fs.readFileSync(path.join(root, '.git/aai/pr-steps.jsonl'), 'utf8').split('\n')
    .filter((l) => l.includes('"tool":"validation-waiver.mjs"')).length;
  ok(waiver(root, operatorArgs(root), timed), 'write');
  assert.equal(steps(), 0, 'the write is no step');
  ok(waiver(root, ['--state', 'docs/ai/STATE.yaml'], timed), 'check');
  assert.equal(steps(), 2, 'the check is one step');
});

// A STATE written only by the tools, with every field append-run can write.
function toolState(root, verdict = 'not_run') {
  write(path.join(root, 'reason.txt'), REASON);
  write(path.join(root, 'authority.txt'), AUTHORITY);
  const runs = [['ride-zero', 'Planning'], [RIDE, 'Implementation'], ['RIDE-2', 'Code Review']];
  for (const [ref, role] of runs) {
    ok(state(root, 'append-run', '--ref', ref, '--role', role, '--model', 'claude-opus-5-6', '--started', AT, '--note', 'one: note\n# two', '--tokens-in', '1',
      '--tokens-out', '2', '--tdd-tests', '3', '--prompt-hash', 'a'.repeat(64), '--harness', 'claude', '--verdict', 'pass', '--requested-model', 'a: b',
      '--actual-model', 'claude-opus-5-6', '--requested-effort', 'high', '--effort-applied', 'param', '--cache-read', '4', '--cache-creation', '5'), `run of ${ref}`);
    ok(state(root, 'amend-run', '--ref', ref, '--role', role, '--started', AT, '--tokens-total', '9'), `amended run of ${ref}`);
  }
  ok(state(root, 'append-run', '--ref', RIDE, '--role', 'Validation', '--model', 'claude-sonnet-5-5', '--started', AT, '--verdict', 'pass', '--tokens-total', '7'), 'second run');
  ok(state(root, 'set-validation', '--status', 'pass', '--ref', 'ride-zero', '--model', 'claude-sonnet-5-5'), 'another ride');
  ok(state(root, 'set-validation', '--status', verdict, '--ref', RIDE), 'the own record');
  ok(state(root, 'set-validation', '--status', 'not_run', '--ref', 'RIDE-2', '--evidence', 'docs/a: b.md', '--evidence', 'plain.md', '--notes', 'line one\nline # two'), 'the last status');
  return readState(root);
}

test('TEST-007 every form the tools write is accepted', () => {
  const root = mkRepo();
  const template = readState(root);
  const full = toolState(root);
  for (const field of ['tdd_tests', 'prompt_hash', 'cache_creation_tokens', 'amended_at_utc', 'usage_basis', 'requested_effort']) assert.ok(full.includes(`          ${field}: `), field);
  const accepted = {
    'the template': template,
    'every field': full,
    'CRLF': full.replace(/\n/g, '\r\n'),
    'the first template (work_items: {})': template.replace(/^ {2}work_items:$/m, '  work_items: {}'),
    'an entry without runs (agent_runs: [])': template.replace(/^ {2}work_items:$/m, `  work_items:\n    ${RIDE}:\n      human_time_minutes:\n        intake: 5\n        reviews: null\n      agent_runs: []`),
    'the first STATE creators (validator_ref)': template.replace(/^last_validation:\n(?: .*\n)*/m, () => 'last_validation:\n  status: not_run\n  run_at_utc: null\n'
      + '  validator_ref: .aai/VALIDATION.prompt.md\n  evidence_paths: []\n  notes: "No validation run yet."\n'),
    'no metrics block': template.replace(/^metrics:\n(?:[ #].*\n)*/m, () => ''),
    'blank lines and a comment between the blocks': full.replace('\nmetrics:\n', '\n\n# margin\n\nmetrics:\n'),
  };
  for (const [name, text] of Object.entries(accepted)) {
    fs.writeFileSync(statePath(root), text);
    ok(waiver(root, operatorArgs(root)), name);
    assert.equal(gate(root).rc, 0, name);
    ok(waiver(root, operatorArgs(root)), `${name}, written again`);
    ok(run('node', [script(root, 'check-state.mjs')], root), `check-state: ${name}`);
  }
  fs.writeFileSync(statePath(root), full);
  ok(state(root, 'set-validation', '--status', 'fail', '--ref', RIDE), 'a verdict');
  ok(state(root, 'reset-block', 'last_validation'), 'reset by a remediation');
  ok(state(root, 'set-validation', '--status', 'not_run', '--ref', RIDE), 'the own record');
  ok(waiver(root, operatorArgs(root)), 'after a reset');
});

test('TEST-007 a focus that moves before the state write refuses the waiver', () => {
  const root = mkRepo();
  toolState(root);
  // Another writer gets in between the check of the command and state.mjs.
  const real = script(root, 'state.mjs');
  const moved = real.replace(/state\.mjs$/, 'state-moved.mjs');
  fs.renameSync(real, moved);
  fs.writeFileSync(real, `import { spawnSync } from 'node:child_process';
const run = (...a) => spawnSync(process.execPath, [${JSON.stringify(moved)}, ...a], { stdio: 'inherit' }).status;
run('set-focus', '--type', 'intake_change', '--ref', 'ride-zero', '--path', 'z.md', '--state', ${JSON.stringify(statePath(root))});
process.exit(run(...process.argv.slice(2)));
`);
  const before = readState(root).split('\nlast_validation:\n')[1];
  const w = waiver(root, operatorArgs(root));
  assert.equal(w.rc, 1, w.all);
  assert.match(w.err, /the ride in focus is ride-zero, not ride-one; nothing written/);
  const cut = (s) => s.replace(/^updated_at_utc: .*$/m, '');
  assert.equal(cut(readState(root).split('\nlast_validation:\n')[1]), cut(before));
});

// Every value a state.mjs command takes, given empty or blank, or as text with
// a bare carriage return: refused, or stored in a form the waiver command reads.
test('TEST-007 an empty or blank value leaves STATE in the form the tools write', () => {
  const root = mkRepo();
  toolState(root);
  const full = readState(root);
  const commands = {
    'set-focus': [['--type', 'intake_change', '--ref', RIDE, '--path', 'p.md'], ['--path', '--spec-path']],
    'set-phase': [['--ref', RIDE, '--phase', 'validation', '--status', 'in_progress'], ['--path', '--spec-path']],
    'set-validation': [['--status', 'not_run', '--ref', RIDE], ['--model', '--evidence', '--notes']],
    'set-code-review': [['--status', 'not_run'], ['--scope', '--scope-path', '--base-ref', '--head-ref', '--report', '--notes']],
    'set-strategy': [['--selected', 'tdd', '--source', 'user'], ['--rationale']],
    'set-worktree': [['--user-decision', 'worktree', '--ref', RIDE], ['--base-ref', '--branch', '--path', '--inline-scope', '--rationale']],
    'set-tdd-cycle': [['--status', 'red'], ['--test-id', '--spec-path', '--test-path', '--red', '--green', '--refactor']],
    'set-human-input': [['--required', 'false'], ['--question', '--reason']],
    'append-run': [['--ref', RIDE, '--role', 'Planning', '--started', AT, '--model', 'claude-opus-5-6'],
      ['--note', '--requested-model', '--actual-model', '--prompt-hash', '--harness', '--verdict', '--tokens-in', '--tokens-total']],
  };
  let written = 0;
  for (const [command, [args, flags]] of Object.entries(commands)) {
    for (const flag of flags) {
      for (const value of ['', ' ', '\n \n', 'one\rtwo: x']) {
        const what = `${command} ${flag} ${JSON.stringify(value)}`;
        fs.writeFileSync(statePath(root), full);
        const at = args.indexOf(flag);
        const r = state(root, command, ...(at === -1 ? args : args.filter((_, i) => i !== at && i !== at + 1)), flag, value);
        if (r.rc !== 0) {
          assert.equal(readState(root), full, `${what}: refused but written`);
          continue;
        }
        written += 1;
        assert.doesNotMatch(readState(root), /\r|note: >-\n(?! {12}\S)/, what);
        if (command === 'set-human-input') continue;
        ok(state(root, 'set-validation', '--status', 'not_run', '--ref', RIDE, '--keep-verdict'), what);
      }
    }
  }
  assert.ok(written > 40, `only ${written} writes`);
  // The blank note that append-run wrote before this fix.
  const old = full.replace('          note: >-\n            one: note\n            # two\n', () => '          note: >-\n');
  assert.notEqual(old, full);
  fs.writeFileSync(statePath(root), old);
  ok(waiver(root, operatorArgs(root)), 'a blank note of an older version');
});

test('TEST-007 any other form is refused before the write, and the line is named', () => {
  const lastFail = (t, header, status) => t.replace('\nlast_validation:\n  status: not_run\n', () => `\n${header}\n${status}\n`);
  const own = `\n    ${RIDE}:\n`;
  // Each entry: the changed text, and the line the message must hold.
  const cases = (t) => {
    const ownAt = t.indexOf(own);
    const inOwn = (from, to) => t.slice(0, ownAt) + t.slice(ownAt).replace(from, () => to);
    const record = /\n {6}validation:\n {8}status: \S+\n {8}at: \S+/;
    const status = /\n {6}validation:\n {8}status: (\S+)/.exec(t.slice(ownAt))[1];
    const block = /\nmetrics:\n(?:[ #].*\n)+/.exec(t)[0];
    return {
      // validation round 6 B1
      'last: space before the colon': [t.replace('\nlast_validation:\n', '\nlast_validation :\n'), 'last_validation :'],
      'last: space before the colon, fail': [lastFail(t, 'last_validation :', '  status: fail'), 'last_validation :'],
      'last: quoted key': [lastFail(t, '"last_validation":', '  status: fail'), '\\"last_validation\\":'],
      'last: single-quoted key': [lastFail(t, "'last_validation':", '  status: fail'), "'last_validation':"],
      'last: question mark key': [lastFail(t, '? last_validation\n:', '  status: fail'), '? last_validation'],
      'last: flow under the key': [t.replace('\nlast_validation:\n  status: not_run\n', '\nlast_validation:\n  {status: fail}\n'), '  {status: fail}'],
      'last: flow on the key line': [t.replace('\nlast_validation:\n', '\nlast_validation: {status: fail}\n'), 'last_validation: {status: fail}'],
      'last: anchor': [t.replace('\nlast_validation:\n', '\nlast_validation: &v\n'), 'last_validation: &v'],
      'last: merge key': [t.replace('\nlast_validation:\n', '\nlast_validation:\n  <<: *v\n'), '  <<: *v'],
      'last: indented by 4': [t.replace('\nlast_validation:\n  status:', '\nlast_validation:\n    status:'), '    status: not_run'],
      'last: status key with a space': [t.replace('\n  status: not_run\n  run_at', '\n  status : not_run\n  run_at'), '  status : not_run'],
      'last: quoted status key': [t.replace('\n  status: not_run\n  run_at', '\n  "status": not_run\n  run_at'), '  \\"status\\": not_run'],
      'last: status twice': [t.replace('\n  status: not_run\n  run_at', '\n  status: not_run\n  status: not_run\n  run_at'), '  status: not_run'],
      'last: unknown field': [t.replace('\n  status: not_run\n  run_at', '\n  status: not_run\n  verdict: fail\n  run_at'), '  verdict: fail'],
      'last: comment inside': [t.replace('\n  status: not_run\n  run_at', '\n  status: not_run\n  # fail\n  run_at'), '  # fail'],
      'last: comment at the margin': [t.replace('\n  status: not_run\n  run_at', '\n  status: not_run\n# fail\n  run_at'), '# fail'],
      'last: blank line inside': [t.replace('\n  status: not_run\n  run_at', '\n  status: not_run\n\n  run_at'), ''],
      'last: continued status': [t.replace('\n  status: not_run\n  run_at', '\n  status: not_run\n    fail\n  run_at'), '    fail'],
      'last: kept notes': [t.replace('  notes: >-\n', '  notes: |+\n'), '  notes: |+'],
      'last: tab': [t.replace('\n  status: not_run\n  run_at', '\n  status:\tnot_run\n  run_at'), '  status:\\tnot_run'],
      // validation round 6 B2
      'own: ride key with a space': [inOwn(own, `\n    ${RIDE} :\n`), `    ${RIDE} :`],
      'own: record key with a space': [inOwn('\n      validation:\n', '\n      validation :\n'), '      validation :'],
      'own: metrics indented by 4': [t.replace(block, () => block.replace(/\n {2}(?=.)/g, '\n    ').replace(/^ {2}(?= )/gm, '    ')), '      work_items:'],
      'own: merge key in the ride': [inOwn(record, '\n      <<: *failed'), '      <<: *failed'],
      'own: merge key in the record': [inOwn('\n      validation:\n', '\n      validation:\n        <<: *failed\n'), '        <<: *failed'],
      'own: merge key in work_items': [t.replace('\n  work_items:\n', '\n  work_items:\n    <<: *all\n'), '    <<: *all'],
      'own: anchor on the ride': [inOwn(own, `\n    ${RIDE}: &r\n`), `    ${RIDE}: &r`],
      'own: alias as the record': [inOwn(record, '\n      validation: *failed'), '      validation: *failed'],
      'own: quoted ride': [inOwn(own, `\n    "${RIDE}":\n`), `    \\"${RIDE}\\":`],
      'own: quoted record key': [inOwn('\n      validation:\n', "\n      'validation':\n"), "      'validation':"],
      'own: question mark ride': [inOwn(own, `\n    ? ${RIDE}\n    :\n`), `    ? ${RIDE}`],
      'own: comment after the ride': [inOwn(own, `\n    ${RIDE}: # mine\n`), `    ${RIDE}: # mine`],
      'own: flow record': [inOwn(record, `\n      validation: {status: ${status}}`), `      validation: {status: ${status}}`],
      'own: flow ride': [t.replace('\n  work_items:\n', `\n  work_items:\n    {${RIDE}: {validation: {status: fail}}}\n`), `    {${RIDE}: {validation: {status: fail}}}`],
      'own: flow work_items': [t.replace(block, () => `\nmetrics:\n  work_items: {${RIDE}: {validation: {status: fail}}}\n`), `  work_items: {${RIDE}: {validation: {status: fail}}}`],
      'own: flow metrics': [t.replace(block, () => `\nmetrics: {work_items: {${RIDE}: {validation: {status: fail}}}}\n`), `metrics: {work_items: {${RIDE}: {validation: {status: fail}}}}`],
      'own: ride twice': [inOwn(own, `\n    ${RIDE}:\n      agent_runs: []\n    ${RIDE}:\n`), `    ${RIDE}:`],
      'own: record twice': [inOwn(record, `\n      validation:\n        status: not_run\n        at: ${AT}\n      validation:\n        status: fail\n        at: ${AT}`), '      validation:'],
      'own: record without a status': [inOwn(record, `\n      validation:\n        at: ${AT}`), '      validation:'],
      'own: extra field in the record': [inOwn(/(\n {6}validation:\n {8}status: \S+)/, `\n      validation:\n        status: ${status}\n        by: someone`), '        by: someone'],
      'own: status with a comment': [inOwn(/\n {6}validation:\n {8}status: \S+/, `\n      validation:\n        status: ${status} # by hand`), `        status: ${status} # by hand`],
      'own: comment before the status': [inOwn('\n      validation:\n', '\n      validation:\n# cut\n'), '# cut'],
      'own: unknown entry of the ride': [inOwn(own, `${own}      verdict: fail\n`), '      verdict: fail'],
      'cut off by a top-level value': [inOwn('\n      validation:\n', '\nnote: x\n      validation:\n'), '      validation:'],
      'cut off by a quoted top-level value': [inOwn('\n      validation:\n', '\nnote: "x"\n      validation:\n'), '      validation:'],
      'cut off by an empty top-level list': [inOwn('\n      validation:\n', '\nnote: []\n\n      validation:\n'), '      validation:'],
      'cut off by a top-level key': [inOwn('\n      validation:\n', '\nnote:\n      validation:\n'), '      validation:'],
      'cut off before the ride': [inOwn(own, `\nnote:\n# c\n    ${RIDE}:\n`), `    ${RIDE}:`],
      'cut off by a second stamp': [inOwn('\n      validation:\n', '\nupdated_at_utc: x\n      validation:\n'), '      validation:'],
      'metrics: space before the colon': [t.replace('\nmetrics:\n', '\nmetrics :\n'), 'metrics :'],
      'metrics: quoted key': [t.replace('\nmetrics:\n', '\n"metrics":\n'), '\\"metrics\\":'],
      'metrics: second key': [t.replace('\n  work_items:\n', '\n  items: x\n  work_items:\n'), '  items: x'],
      'work_items: space before the colon': [t.replace('\n  work_items:\n', '\n  work_items :\n'), '  work_items :'],
      'the whole file in one flow value': [`{last_validation: {status: not_run}, current_focus: {ref_id: ${RIDE}}}\n`, '{last_validation: {status: not_run}'],
      'a merge key at the margin': [`${t}<<: *all\n`, '<<: *all'],
      'a second document': [`${t}---\nlast_validation:\n  status: fail\n`, '---'],
      'an end mark': [`${t}...\n`, '...'],
      'a header inside a quoted value': [t.replace('\nlast_validation:\n', '\nnote: "x\n\nlast_validation:\n'), 'note: \\"x'],
    };
  };
  for (const verdict of ['fail', 'pass', 'not_run']) {
    const root = mkRepo();
    const text = toolState(root, verdict);
    for (const [name, [changed, line]] of Object.entries(cases(text))) {
      const what = `${name}, own record ${verdict}`;
      assert.notEqual(changed, text, `${what}: the case changes nothing`);
      fs.writeFileSync(statePath(root), changed);
      const w = waiver(root, operatorArgs(root));
      assert.notEqual(w.rc, 0, `${what}: accepted: ${w.all}`);
      assert.equal(readState(root), changed, `${what}: STATE changed: ${w.all}`);
      assert.ok(/line \d+/.test(w.err) && w.err.includes(line), `${what}: the line is not named: ${w.err}`);
      assert.match(w.err, /nothing written/, what);
      const direct = state(root, 'set-validation', '--status', 'not_run', '--ref', RIDE, '--keep-verdict');
      assert.notEqual(direct.rc, 0, `${what}: state.mjs accepted`);
      assert.equal(readState(root), changed, `${what}: state.mjs changed STATE`);
    }
    fs.writeFileSync(statePath(root), text);
    assert.equal(waiver(root, operatorArgs(root)).rc, verdict === 'not_run' ? 0 : 1, `the unchanged text, own record ${verdict}`);
  }
});

test('TEST-007 a waiver write changes no byte outside its own entries, or nothing at all', () => {
  const root = mkRepo();
  const r = rng(314);
  const full = toolState(root).split('\n');
  const from = full.indexOf('last_validation:');
  const to = full.findIndex((l) => l.startsWith('updated_at_utc:'));
  const mask = (text) => text.replace(/^( {2}run_at_utc|updated_at_utc| {8}at): \S+/gm, '$1: T');
  const odd = [...FOREIGN, ...CUT, '  status: fail', '      validation:', '        status: fail', '    ride-one:', '\t', '...', '    text', '  notes: null'];
  const counts = { written: 0, refused: 0 };
  for (let n = 0; n < 150; n += 1) {
    const lines = [...full];
    const at = from + r(to - from);
    const kind = r(5);
    if (kind === 1) lines.splice(at, 0, odd[r(odd.length)]);
    if (kind === 2) lines[at] = ` ${lines[at]}`;
    if (kind === 3) lines[at] = lines[at].replace(':', ' :');
    if (kind === 4) lines.splice(at, 1);
    const before = layout(lines.join('\n'), EOLS[r(EOLS.length)]);
    fs.writeFileSync(statePath(root), before);
    const w = waiver(root, operatorArgs(root));
    const after = readState(root);
    const what = `case ${n}, kind ${kind}, line ${at} ${JSON.stringify(full[at])}: ${w.all}`;
    if (w.rc !== 0) {
      assert.equal(after, before, `refused but written: ${what}`);
      assert.ok(kind !== 0 || /mixes line endings/.test(w.err), `a tool-written text must be accepted: ${what}`);
      counts.refused += 1;
      continue;
    }
    // Outside last_validation and the own record only the stamp may differ.
    const cut = (text) => {
      const t = mask(text.replace(/\r\n/g, '\n').replace(/\n$/, ''));
      return t.replace(/^last_validation:\n(?: .*\n)*/m, 'L\n').replace(/(\n {4}ride-one:\n(?: {6}.*\n)*?) {6}validation:\n(?: {8}.*\n){2}/, '$1');
    };
    assert.equal(cut(after), cut(before), what);
    assert.equal(/\r\n/.test(after), /\r\n/.test(before), what);
    counts.written += 1;
  }
  assert.ok(counts.written > 25 && counts.refused > 50, JSON.stringify(counts));
});

test('TEST-008 the unattended gate offers no command for an ambiguous scope', () => {
  const root = mkRepo();
  write(path.join(root, 'docs/my file.md'), 'x\n');
  const ask = (answer) => JSON.parse(run('node', [script(root, 'unattended-gate.mjs'), 'classify', '--trigger', 'HITL-8', '--ref', RIDE,
    '--question', 'q', '--answer', answer, '--ledger', path.join(root, 'decisions.jsonl'), '--json'], root).out);
  for (const answer of ['docs/my file.md', 'a.md;b.md', 'src/*.md']) assert.equal(ask(answer).target_command, '', answer);
  assert.equal(ask('docs/a.md docs/b.md').target_command, "node .aai/scripts/state.mjs set-code-review --scope 'docs/a.md docs/b.md'");
});

// --- static rows ----------------------------------------------------------------

const repoText = (rel) => fs.readFileSync(path.join(REPO, rel), 'utf8');

test('TEST-009 the RFC-0016 phase B row names its changes and its open part', () => {
  const rfc = repoText('docs/rfc/RFC-0016-downstream-pr-ceremony-reliability.md');
  const row = rfc.split('\n').filter((l) => /^\|\s*B\b/.test(l));
  assert.equal(row.length, 1, 'exactly one phase B row');
  for (const needle of ['SPEC-0320', 'SPEC-0326', 'partly delivered', 'open']) assert.ok(row[0].includes(needle), `${needle}: ${row[0]}`);
  assert.ok(!/not started/.test(row[0]), row[0]);
  assert.ok(!/Phases B through E/.test(rfc), 'the prose must not call phase B unreviewed');
});

test('TEST-010 the Windows job runs both writes and is triggered by their scripts', () => {
  const ps = repoText('tests/skills/typed-writes.Tests.ps1');
  for (const needle of ['--scope-path', 'validation-waiver.mjs', '--reason-file', 'check-committed-scope.mjs']) assert.ok(ps.includes(needle), needle);
  assert.ok(!/-Skip\b|Set-ItResult/.test(ps), 'no case may skip');
  const wf = repoText('.github/workflows/ps1-quality.yml').split('\n').map((l) => l.trim());
  for (const p of ["- '.aai/scripts/state.mjs'", "- '.aai/scripts/validation-waiver.mjs'", "- '.aai/scripts/lib/review-scope.mjs'", "- 'tests/skills/*.Tests.ps1'"]) {
    assert.equal(wf.filter((l) => l === p).length, 2, `${p} must be in the push and the pull_request list`);
  }
});

test('TEST-011 the prompts name the typed writes', () => {
  for (const f of ['.aai/PLANNING.prompt.md', '.aai/SKILL_HITL.prompt.md', '.aai/STATE_FALLBACK.md']) {
    assert.ok(repoText(f).includes('--scope-path'), f);
  }
  assert.ok(repoText('.aai/SKILL_PR.prompt.md').includes('validation-waiver.mjs write'), 'SKILL_PR');
});
