// ride-start.test.mjs — spec-inherited-workspace-files: files that were dirty before a ride started.
// Each world is a scratch repository with a local bare origin. The start record is written by the real
// first tick (orchestration-dispatch.mjs --confirm) and read by the real gate (nothing-left-behind.mjs).
// Run one case: node --test --test-name-pattern TEST-8951 tests/skills/lib/ride-start.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const SCRIPTS = path.join(ROOT, '.aai/scripts');
const SCRATCH = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'aai-ride-start-')));
process.on('exit', () => { if (!process.env.KEEP_TEST_DIR) fs.rmSync(SCRATCH, { recursive: true, force: true }); });

const REF = 'demo-ride';
const INTAKE = `docs/issues/CHANGE-0001-${REF}.md`;
const SPEC = `docs/specs/SPEC-0001-spec-${REF}.md`;
const POSIX = process.platform !== 'win32';
let seq = 0;

const intake = (status) => `---
id: ${REF}
type: change
number: 1
status: ${status}
links:
  pr: []
  commits: []
---

# Change - Fixture

## Summary
- fixture.

## Acceptance Criteria
- AC-001: fixture.
`;
const SPEC_TEXT = `---
id: spec-${REF}
type: spec
number: 1
status: done
ceremony_level: 1
links:
  requirement: ${INTAKE}
  pr: []
  commits: []
---

# SPEC - Fixture

SPEC-FROZEN: true

## Implementation strategy
- Strategy: loop
- Rationale: fixture.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | fixture | done | commit deliver fixture | - | - |

## Test Plan

| Test ID | Spec-AC | Type | File path | Description | Status |
|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | unit | n/a | fixture | green |
`;
// Built from parts, so docs/INDEX.md does not list these fixtures as broken references of this file.
const DOC = (name) => `docs/issues/${name}.md`;
const CODE = `// see ${DOC('GONE')}\nexport const a = 1;\n`;

function handle(root) {
  const env = { ...process.env, GIT_CONFIG_GLOBAL: os.devNull, GIT_CONFIG_NOSYSTEM: '1' };
  for (const k of ['AAI_ROLE', 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'NODE_OPTIONS']) delete env[k];
  const w = { root, env };
  w.raw = (cmd, args) => spawnSync(cmd, args, { cwd: root, env, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  w.git = (...args) => {
    const r = w.raw('git', args);
    assert.equal(r.status, 0, `git ${args.join(' ')}: ${r.stderr}`);
    return r.stdout;
  };
  w.node = (script, ...args) => w.raw(process.execPath, [path.join(SCRIPTS, script), ...args]);
  w.must = (script, ...args) => {
    const r = w.node(script, ...args);
    assert.equal(r.status, 0, `${script} ${args.join(' ')}: ${r.stdout}${r.stderr}`);
    return r;
  };
  w.at = (rel) => path.join(root, rel);
  w.write = (rel, text) => { fs.mkdirSync(path.dirname(w.at(rel)), { recursive: true }); fs.writeFileSync(w.at(rel), text); };
  w.record = () => path.resolve(root, w.git('rev-parse', '--absolute-git-dir').trim(), 'aai/ride-start', `${REF}.json`);
  // The first tick of the ride. Returns its human text.
  w.tick = () => {
    const r = w.node('orchestration-dispatch.mjs', '--human', '--confirm');
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(JSON.parse(r.stdout).role, 'Planning', r.stdout);
    return r.stderr;
  };
  // The ride delivers: a branch, a committed change, closed documents and a recorded scope.
  w.ride = (...scope) => {
    w.git('checkout', '-q', '-b', `change/${REF}`);
    w.deliver();
    w.must('state.mjs', 'set-code-review', '--required', 'true', '--status', 'pass', ...(scope.length ? scope : ['--scope-path', 'src/feature.txt']));
  };
  w.deliver = () => {
    w.write('src/feature.txt', 'delivered\n');
    w.write(INTAKE, intake('done'));
    w.write(SPEC, SPEC_TEXT);
    w.git('add', 'src/feature.txt', INTAKE, SPEC);
    w.git('commit', '-q', '-m', `deliver ${REF} (spec-${REF})`, '--', 'src/feature.txt', INTAKE, SPEC);
  };
  w.gate = (...args) => {
    const r = w.node('nothing-left-behind.mjs', '--ref', REF, '--json', ...args);
    assert.ok(r.stdout.startsWith('{'), r.stdout + r.stderr);
    const json = JSON.parse(r.stdout);
    return { ...json, exit: r.status, kept: json.items.files_inherited, left: json.items.files_left,
      why: Object.fromEntries((json.files_left_reasons ?? []).map((x) => [x.path, x.reason])) };
  };
  return w;
}

function world() {
  const dir = path.join(SCRATCH, `w${seq += 1}`);
  const w = handle(path.join(dir, 'repo'));
  fs.mkdirSync(w.root, { recursive: true });
  w.git('init', '-q');
  w.git('symbolic-ref', 'HEAD', 'refs/heads/main');
  w.git('config', 'user.email', 'ride@example.com');
  w.git('config', 'user.name', 'ride');
  w.git('config', 'core.precomposeunicode', 'true');
  w.write('.gitignore', 'docs/ai/STATE.yaml*\ndocs/ai/LOOP_TICKS.jsonl\ndocs/INDEX.audit.md\n');
  w.write('.aai/workflow/WORKFLOW.md', 'fixture\n');
  w.write('.claude/skills/demo/SKILL.md', 'fixture\n');
  w.write('docs/TECHNOLOGY.md', '# Technology\n');
  w.write('docs/ai/EVENTS.jsonl', '');
  w.write('docs/ai/decisions.jsonl', '');
  w.write('docs/ai/docs-audit.yaml', 'legacy_until_date: 2099-01-01\nstale_after_days: 90\nscan_exclude: []\nbacklog_globs: []\nclose_gate: report-only\ndoc_number_guard: report-only\nprotected_paths_l3: []\n');
  w.write(INTAKE, intake('draft'));
  for (const name of ['notes.txt', 'gone.txt', 'other.txt', 'app/one.txt', 'app/two.txt']) w.write(name, `${name}\n`);
  w.write('tests/refs.mjs', CODE);
  w.write('tests/same.mjs', CODE);
  w.write('tests/dropped.mjs', CODE);
  w.write('run.sh', '#!/bin/sh\n');
  w.git('add', '-A');
  w.git('commit', '-q', '-m', 'base');
  const bare = path.join(dir, 'origin.git');
  assert.equal(w.raw('git', ['init', '-q', '--bare', bare]).status, 0);
  assert.equal(spawnSync('git', ['symbolic-ref', 'HEAD', 'refs/heads/main'], { cwd: bare, env: w.env }).status, 0);
  w.git('remote', 'add', 'origin', bare);
  w.git('push', '-q', 'origin', 'main');
  assert.notEqual(w.node('check-state.mjs', '--repair').status, null);
  w.must('state.mjs', 'set-focus', '--type', 'intake_change', '--ref', REF, '--path', INTAKE);
  return w;
}

const paths = (lines) => lines.map((l) => l.slice(3)).sort();
function clean(g) {
  assert.equal(g.exit, 0, JSON.stringify(g, null, 1));
  assert.deepEqual(g.left, []);
}

test('TEST-8951 foreign files that did not change are listed and do not block', () => {
  const w = world();
  const foreign = ['gone.txt', 'notes.txt', 'someone/new.txt'];
  w.write('notes.txt', 'edited by somebody else\n');
  w.write('someone/new.txt', 'new\n');
  fs.rmSync(w.at('gone.txt'));
  if (POSIX) {
    fs.chmodSync(w.at('run.sh'), 0o755);
    fs.symlinkSync('other.txt', w.at('link'));
    foreign.push('link', 'run.sh');
  }
  assert.match(w.tick(), new RegExp(`ride start of ${REF}: recorded ${foreign.length} file`));
  const record = JSON.parse(fs.readFileSync(w.record(), 'utf8'));
  assert.equal(record.ref, REF);
  assert.equal(record.checkout, fs.realpathSync.native(w.root));
  const prints = Object.fromEntries(record.files.map((f) => [f.path, f.fingerprint]));
  assert.deepEqual(Object.keys(prints).sort(), foreign.sort());
  assert.equal(prints['gone.txt'], 'absent');
  assert.match(prints['notes.txt'], /^file:-:[0-9a-f]{64}$/);
  if (POSIX) {
    assert.match(prints['run.sh'], /^file:x:[0-9a-f]{64}$/);
    assert.match(prints.link, /^symlink:[0-9a-f]{64}$/);
  }
  w.ride();
  const g = w.gate();
  clean(g);
  assert.deepEqual(paths(g.kept), foreign);
  assert.equal(g.files_inherited, foreign.length);
  const text = w.node('nothing-left-behind.mjs', '--ref', REF);
  assert.equal(text.status, 0);
  assert.match(text.stdout, /^## files_left: 0\n## files_inherited \(non-blocking\): \d\n(?:- .*\n)*- \?\? someone\/new\.txt\n/m);
  assert.equal(text.stdout.match(/^HINT: .*clean checkout\.$/gm)?.length, 1);
  assert.match(text.stdout, /\nCLEAN\n$/);
});

test('TEST-8952 a file that appeared or changed during the work blocks', () => {
  const w = world();
  for (const f of ['notes.txt', 'other.txt', 'mine.txt', 'back.txt']) w.write(f, 'before\n');
  fs.rmSync(w.at('gone.txt'));
  if (POSIX) {
    fs.chmodSync(w.at('run.sh'), 0o755);
    fs.symlinkSync('other.txt', w.at('link'));
  }
  w.tick();
  w.ride();
  assert.equal(w.gate().exit, 0);
  w.write('notes.txt', 'after!\n');
  w.write('gone.txt', 'back with another text\n');
  fs.rmSync(w.at('back.txt'));
  fs.rmSync(w.at('other.txt'));
  w.write('late.txt', 'made by the ride\n');
  const changed = ['gone.txt', 'notes.txt', 'other.txt'];
  if (POSIX) {
    w.write('run.sh', '#!/bin/sh\n# edited\n');
    fs.rmSync(w.at('link'));
    fs.symlinkSync('app/one.txt', w.at('link'));
    changed.push('link', 'run.sh');
  }
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), [...changed, 'late.txt'].sort());
  for (const f of changed) assert.equal(g.why[f], 'it changed since the work started');
  assert.equal(g.why['late.txt'], 'it was not dirty when the work started');
  assert.deepEqual(paths(g.kept), ['mine.txt']);
  assert.match(w.node('nothing-left-behind.mjs', '--ref', REF).stdout, /^- \?\? late\.txt \(it was not dirty when the work started\)$/m);
  if (POSIX) {
    fs.chmodSync(w.at('mine.txt'), 0o755);
    assert.equal(w.gate().why['mine.txt'], 'it changed since the work started');
  }
});

test('TEST-8953 a staged file blocks', () => {
  const w = world();
  for (const f of ['early.txt', 'later.txt', 'intent.txt', 'plain.txt']) w.write(f, 'before\n');
  w.git('add', 'early.txt');
  w.tick();
  w.ride();
  w.git('add', 'later.txt');
  w.git('add', '-N', 'intent.txt');
  w.git('mv', 'app/one.txt', 'app/moved.txt');
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), ['app/one.txt -> app/moved.txt', 'early.txt', 'intent.txt', 'later.txt']);
  for (const f of ['early.txt', 'later.txt', 'intent.txt', 'app/moved.txt']) assert.equal(g.why[f], 'it is staged, renamed or in conflict');
  assert.deepEqual(paths(g.kept), ['plain.txt']);
});

test('TEST-8954 a file inside the recorded scope blocks', () => {
  const w = world();
  for (const f of ['named.txt', 'app/one.txt', 'Case.txt', 'caf\u00e9.txt', 'outside.txt']) w.write(f, 'before\n');
  w.tick();
  w.ride(...['src/feature.txt', 'named.txt', 'app/', 'case.TXT', 'cafe\u0301.txt'].flatMap((p) => ['--scope-path', p]));
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), ['Case.txt', 'app/one.txt', 'caf\u00e9.txt', 'named.txt'].sort());
  for (const reason of Object.values(g.why)) assert.equal(reason, 'it belongs to this pull request');
  assert.deepEqual(paths(g.kept), ['outside.txt']);
});

test('TEST-8955 a file the branch changed against its base blocks', () => {
  const w = world();
  w.write('notes.txt', 'before\n');
  w.write('other.txt', 'before\n');
  w.tick();
  w.ride();
  // The branch commits its own version of notes.txt; the worktree keeps the foreign one.
  const blob = spawnSync('git', ['hash-object', '-w', '--stdin'], { cwd: w.root, env: w.env, input: 'version of the ride\n', encoding: 'utf8' }).stdout.trim();
  w.git('update-index', '--cacheinfo', `100644,${blob},notes.txt`);
  w.git('commit', '-q', '-m', 'ride: notes');
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), ['notes.txt']);
  assert.equal(g.why['notes.txt'], 'it belongs to this pull request');
  assert.deepEqual(paths(g.kept), ['other.txt']);
});

test('TEST-8956 an input of the generated pages blocks', () => {
  const w = world();
  const inputs = ['.aai/custom.txt', '.claude/skills/mine/SKILL.md', 'docs/SKILL_CATALOG.html', 'docs/ai/roadmap.yaml', 'docs/dashboard-template.html', `docs/guides/${'deep'}/how.md`, DOC('CHANGE-DRAFT-other')];
  for (const f of [...inputs, 'docs/assets/logo.svg', 'documents.md']) w.write(f, 'before\n');
  w.tick();
  w.ride();
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), [...inputs].sort());
  for (const reason of Object.values(g.why)) assert.equal(reason, 'AAI or its generated documentation pages use it');
  assert.deepEqual(paths(g.kept), ['docs/assets/logo.svg', 'documents.md']);
});

test('TEST-8957 a source file that names other document paths than its committed version blocks', () => {
  const w = world();
  w.write('tests/refs.mjs', `${CODE}// and ${DOC('OTHER')}\n`);
  w.write('tests/same.mjs', `${CODE}export const b = 2;\n`);
  w.write('tests/untracked.mjs', `// ${DOC('OTHER')}\n`);
  fs.rmSync(w.at('tests/dropped.mjs'));
  w.tick();
  w.ride();
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), ['tests/dropped.mjs', 'tests/refs.mjs']);
  assert.deepEqual(paths(g.kept), ['tests/same.mjs', 'tests/untracked.mjs']);
});

test('TEST-8958 what cannot be read or classified blocks', () => {
  const w = world();
  fs.mkdirSync(w.at('nested'));
  assert.equal(spawnSync('git', ['init', '-q'], { cwd: w.at('nested'), env: w.env }).status, 0);
  w.write('nested/file.txt', 'x\n');
  w.write('plain.txt', 'x\n');
  const expected = ['nested/'];
  if (POSIX && process.getuid() !== 0) {
    w.write('locked.txt', 'x\n');
    fs.chmodSync(w.at('locked.txt'), 0);
    expected.push('locked.txt');
  }
  if (process.platform === 'linux') {
    fs.writeFileSync(Buffer.concat([Buffer.from(`${w.root}/`), Buffer.from([0x61, 0xff, 0x62])]), 'x\n');
    expected.push('a\ufffdb');
  }
  w.tick();
  w.ride();
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), expected.sort());
  for (const reason of Object.values(g.why)) assert.equal(reason, 'it cannot be read or classified');
  assert.deepEqual(paths(g.kept), ['plain.txt']);
});

// Every dirty path blocks and exactly one NOTE says why.
function blocksAll(w, dirty, note) {
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), [...dirty].sort());
  assert.deepEqual(g.kept, []);
  assert.match(g.files_inherited_note, note);
  const text = w.node('nothing-left-behind.mjs', '--ref', REF).stdout;
  assert.equal(text.split('\n').filter((l) => l.startsWith('NOTE: files_left')).length, 1, text);
}

test('TEST-8959 without a valid record of this ride and checkout everything blocks', () => {
  const w = world();
  w.write('notes.txt', 'before\n');
  w.write('new.txt', 'before\n');
  const dirty = ['new.txt', 'notes.txt'];
  w.tick();
  w.ride();
  assert.equal(w.gate().exit, 0);
  const good = fs.readFileSync(w.record(), 'utf8');

  const copy = `${w.root}-copy`;
  fs.cpSync(w.root, copy, { recursive: true, verbatimSymlinks: true });
  const c = handle(copy);
  assert.ok(fs.existsSync(c.record()));
  blocksAll(c, dirty, /names another checkout/);

  const linked = `${w.root}-linked`;
  w.git('worktree', 'add', '-q', '-b', 'side', linked);
  const l = handle(linked);
  fs.copyFileSync(w.at('docs/ai/STATE.yaml'), l.at('docs/ai/STATE.yaml'));
  l.write('new.txt', 'before\n');
  blocksAll(l, ['new.txt'], /has no record/);

  // A project in a subfolder of the repository.
  const sub = handle(w.at('app'));
  fs.mkdirSync(sub.at('docs/ai'), { recursive: true });
  fs.copyFileSync(w.at('docs/ai/STATE.yaml'), sub.at('docs/ai/STATE.yaml'));
  blocksAll(sub, [...dirty, 'app/docs/ai/STATE.yaml'], /not the top folder of the repository/);
  fs.rmSync(sub.at('docs'), { recursive: true });

  fs.writeFileSync(w.record(), good.replace(`"ref": "${REF}"`, '"ref": "another-ride"'));
  blocksAll(w, dirty, /names another ride, another-ride/);
  for (const broken of [good.slice(0, 40), '{}', good.replace('"schema": 1', '"schema": 2')]) {
    fs.writeFileSync(w.record(), broken);
    blocksAll(w, dirty, /cannot be read/);
  }
  fs.rmSync(w.record());
  blocksAll(w, dirty, /has no record/);
});

test('TEST-8960 when the own paths of the ride cannot be told everything blocks', () => {
  const w = world();
  w.write('notes.txt', 'before\n');
  w.write('two words.txt', 'before\n');
  const dirty = ['notes.txt', 'two words.txt'];
  w.tick();
  w.ride('--scope', 'main...HEAD');
  clean(w.gate());
  const state = w.at('docs/ai/STATE.yaml');
  const good = fs.readFileSync(state, 'utf8');
  const put = (text) => fs.writeFileSync(state, text);

  put(good.replace(`scope_ref_id: ${REF}`, 'scope_ref_id: another-ride'));
  blocksAll(w, dirty, /belongs to another-ride/);
  put(good.replace(`scope_ref_id: ${REF}`, 'scope_ref_id: null'));
  assert.equal(w.gate().exit, 0);
  put(good.replace('main...HEAD', 'src/feature.txt two words.txt'));
  blocksAll(w, dirty, /ambiguous/);
  put(good.replace('main...HEAD', 'app/one.txt'));
  blocksAll(w, dirty, /covers nothing this branch changed/);
  put(good.replace('main...HEAD', 'src/feature.txt nosuch...HEAD'));
  blocksAll(w, dirty, /cannot expand the range/);
  put(good.replace(/^ {2}scope: .*\n(?: {4}.*\n)*/m, '  scope: null\n'));
  blocksAll(w, dirty, /no review scope is recorded/);
  fs.rmSync(state);
  blocksAll(w, dirty, /STATE\.yaml cannot be read/);
  put(good);
  w.git('checkout', '-q', 'main');
  blocksAll(w, dirty, /changed against its base cannot be listed/);
});

test('TEST-8961 no record is made once the branch or the spec shows that the ride has started', () => {
  const late = (prepare, reason) => {
    const w = world();
    prepare(w);
    w.write('mine.txt', 'made by the ride\n');
    const text = w.tick();
    assert.match(text, /not recorded/);
    assert.match(text, reason);
    assert.ok(!fs.existsSync(w.record()));
    return w;
  };
  const w = late((x) => { x.git('checkout', '-q', '-b', 'early'); x.write('src/early.txt', 'x\n'); x.git('add', 'src'); x.git('commit', '-q', '-m', 'early'); }, /HEAD holds 1 commit\(s\) that origin\/main does not/);
  w.ride();
  blocksAll(w, ['mine.txt'], /has no record/);
  late((x) => x.write(`docs/specs/SPEC-DRAFT-spec-${REF}.md`, 'draft\n'), /its spec docs\/specs\/SPEC-DRAFT/);
  late((x) => x.must('state.mjs', 'set-worktree', '--base-ref', 'nosuch'), /cannot be compared with its base: the base nosuch does not resolve/);
});

test('TEST-8962 no record is made once a role run or a tick shows that the ride has started', () => {
  const runs = world();
  runs.write('mine.txt', 'made by the ride\n');
  runs.must('state.mjs', 'append-run', '--ref', REF, '--role', 'Planning', '--model', 'claude-opus-5-5', '--started', '2026-01-01T00:00:00Z', '--verdict', 'none', '--note', 'usage_capture=none');
  assert.match(runs.tick(), /not recorded, because a role has already run/);
  assert.ok(!fs.existsSync(runs.record()));
  const ticks = world();
  ticks.write('mine.txt', 'made by the ride\n');
  ticks.write('docs/ai/LOOP_TICKS.jsonl', `${JSON.stringify({ type: 'tick', role: 'Planning', scope: REF })}\n`);
  assert.match(ticks.tick(), /not recorded, because docs\/ai\/LOOP_TICKS\.jsonl holds a tick/);
  assert.ok(!fs.existsSync(ticks.record()));
});

test('TEST-8963 a resumed ride keeps its first record', () => {
  const w = world();
  w.write('notes.txt', 'before\n');
  w.tick();
  const first = fs.readFileSync(w.record());
  w.write('mine.txt', 'made by the ride\n');
  assert.doesNotMatch(w.tick(), /ride start of/);
  assert.deepEqual(fs.readFileSync(w.record()), first);
  w.ride();
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), ['mine.txt']);
  assert.deepEqual(paths(g.kept), ['notes.txt']);
});

test('TEST-8964 file names are read exactly', () => {
  const w = world();
  const names = ['two  words.txt', '\u017elu\u0165ou\u010dk\u00fd k\u016f\u0148.txt', "it's.txt"];
  if (POSIX) names.push(' leading.txt', 'trailing.txt ', 'say "hi".txt', 'a -> b.txt', 'back\\slash.txt', 'line\nbreak.txt');
  for (const n of names) w.write(n, 'before\n');
  w.tick();
  assert.deepEqual(JSON.parse(fs.readFileSync(w.record(), 'utf8')).files.map((f) => f.path).sort(), [...names].sort());
  w.ride();
  const g = w.gate();
  clean(g);
  assert.deepEqual(paths(g.kept), names.map((n) => (n.includes('\n') ? JSON.stringify(n) : n)).sort());
  for (const n of names) w.write(n, 'after\n');
  const after = w.gate();
  assert.equal(after.exit, 1);
  assert.deepEqual(after.kept, []);
  assert.deepEqual(after.files_left_reasons.map((x) => x.path).sort(), [...names].sort());
});

test('TEST-8965 the record is no file of the project', () => {
  const w = world();
  w.write('notes.txt', 'before\n');
  w.git('checkout', '-q', '-b', 'look');
  const before = w.git('status', '--porcelain', '--ignored', '--untracked-files=all');
  w.tick();
  assert.equal(w.git('status', '--porcelain', '--ignored', '--untracked-files=all'), before);
  assert.ok(fs.existsSync(w.record()));
  w.git('add', '-A');
  assert.equal(w.git('diff', '--cached', '--name-only').trim(), 'notes.txt');
});

test('TEST-8966 exit codes and former JSON fields keep their meaning', () => {
  const w = world();
  w.write('notes.txt', 'before\n');
  w.tick();
  w.ride();
  const g = JSON.parse(w.node('nothing-left-behind.mjs', '--ref', REF, '--json').stdout);
  const types = Object.fromEntries(Object.entries(g).map(([k, v]) => [k, v === null ? 'null' : Array.isArray(v) ? 'array' : typeof v]));
  assert.deepEqual(types, { ref: 'string', root: 'string', files_left: 'number', docs_open: 'number', audit_findings: 'number',
    audit_findings_outside_diff: 'number', audit_base_ref: 'string', audit_scope_note: 'null', registry_self_items: 'number', ref_mismatch: 'number',
    clean: 'boolean', audit_verdict: 'string', items: 'object', notes: 'array',
    files_inherited: 'number', files_inherited_note: 'null', files_left_reasons: 'array' });
  assert.deepEqual([g.clean, g.files_left, g.files_inherited, g.items.files_left, g.items.files_inherited, g.files_left_reasons], [true, 0, 1, [], [' M notes.txt'], []]);
  w.write('late.txt', 'x\n');
  const blocked = w.gate();
  assert.deepEqual([blocked.exit, blocked.clean, blocked.files_left, blocked.left], [1, false, 1, ['?? late.txt']]);
  assert.equal(w.node('nothing-left-behind.mjs').status, 2);
  fs.rmSync(w.at('late.txt'));
  w.git('checkout', '-q', '--', 'notes.txt');
  const empty = w.gate();
  assert.deepEqual([empty.exit, empty.files_left, empty.files_inherited, empty.files_inherited_note], [0, 0, 0, null]);
});

test('TEST-8969 a ride that is not the focus is recorded only when it did not start either', () => {
  const retarget = (prepare) => {
    const w = world();
    w.write(DOC('CHANGE-0009-old-ride'), intake('done').replace(REF, 'old-ride'));
    w.write('docs/ai/METRICS.jsonl', `${JSON.stringify({ ref_id: 'old-ride', type: 'work_item', date_utc: '2026-01-01', agent_runs: [{ role: 'Planning' }] })}\n`);
    w.git('add', '-A');
    w.git('commit', '-q', '-m', 'old ride');
    w.git('push', '-q', 'origin', 'main');
    w.must('state.mjs', 'set-focus', '--type', 'intake_change', '--ref', 'old-ride', '--path', DOC('CHANGE-0009-old-ride'));
    w.write('mine.txt', 'x\n');
    prepare(w);
    const text = w.tick();
    assert.match(text, /Decision rationale: rule 4a/);
    return { text, made: fs.existsSync(w.record()) };
  };
  const fresh = retarget(() => {});
  assert.ok(fresh.made, fresh.text);
  const ran = retarget((w) => w.must('state.mjs', 'append-run', '--ref', REF, '--role', 'Planning', '--model', 'claude-opus-5-5', '--started', '2026-01-01T00:00:00Z', '--verdict', 'none', '--note', 'usage_capture=none'));
  assert.ok(!ran.made);
  assert.match(ran.text, /not recorded, because a role has already run/);
  const phase = retarget((w) => w.must('state.mjs', 'set-phase', '--ref', REF, '--phase', 'implementation', '--status', 'in_progress'));
  assert.ok(!phase.made);
  assert.match(phase.text, /not recorded, because STATE has it in the phase implementation/);
});

test('TEST-8970 a spec with another file name is evidence that the ride has started', () => {
  const SHORTER = `docs/specs/${'SPEC-0007-shorter-name'}.md`;
  const shorter = (link) => (w) => w.write(SHORTER, `---\nid: spec-shorter-name\ntype: spec\nnumber: 7\nstatus: draft\nlinks:\n  requirement: ${link}\n---\n\n# Spec\n`);
  const tickAfter = (prepare) => {
    const w = world();
    prepare(w);
    const text = w.tick();
    return { text, made: fs.existsSync(w.record()) };
  };
  for (const link of [INTAKE, REF, 'CHANGE-0001']) {
    const r = tickAfter(shorter(link));
    assert.ok(!r.made, link);
    assert.match(r.text, /its spec docs\/specs\/SPEC-0007-shorter-name\.md exists/);
  }
  assert.ok(tickAfter(shorter(DOC('CHANGE-0002-another-demo-ride'))).made);
  const named = tickAfter((w) => {
    shorter('null')(w);
    w.must('state.mjs', 'set-focus', '--type', 'intake_change', '--ref', REF, '--path', INTAKE, '--spec-path', SHORTER);
  });
  assert.ok(!named.made);
  assert.match(named.text, /STATE names its spec docs\/specs\/SPEC-0007/);
});

test('TEST-8971 a file inside the recorded inline scope blocks', () => {
  const w = world();
  w.write('notes.txt', 'before\n');
  w.write('two words.txt', 'before\n');
  w.tick();
  w.ride();
  w.must('state.mjs', 'set-worktree', '--user-decision', 'inline', '--inline-scope', 'src/feature.txt notes.txt');
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), ['notes.txt']);
  assert.equal(g.why['notes.txt'], 'it belongs to this pull request');
  w.must('state.mjs', 'set-worktree', '--inline-scope', 'src/feature.txt two words.txt');
  blocksAll(w, ['notes.txt', 'two words.txt'], /ambiguous/);
});

test('TEST-8972 a document name with a line break and a folder named like a document block', { skip: !POSIX }, () => {
  const w = world();
  w.write('texts/other.txt', 'before\n');
  const broken = `docs/${'a'}\nb.md`;
  const folder = `docs/${'folder'}.md/inside.txt`;
  w.write(broken, 'before\n');
  w.write(folder, 'before\n');
  w.tick();
  w.ride();
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), [JSON.stringify(broken), folder].sort());
  assert.deepEqual(paths(g.kept), ['texts/other.txt']);
});

// A ride with one dirty foreign file; `base` prepares what main already holds.
function foreignText(base = () => {}) {
  const w = world();
  w.write('texts/foreign.txt', 'committed\n');
  base(w);
  w.git('add', '-A');
  w.git('commit', '-q', '-m', 'texts');
  w.git('push', '-q', 'origin', 'main');
  w.write('texts/foreign.txt', `// ${DOC('MISSING')}\n`);
  w.tick();
  w.ride();
  return w;
}
const byLink = (rel) => new RegExp(`^${rel.replaceAll('.', '\\.')} is a symbolic link`);

test('TEST-8973 with a committed symlink every dirty path blocks', () => {
  const none = foreignText().gate();
  clean(none);
  assert.deepEqual(paths(none.kept), ['texts/foreign.txt']);

  // Written to the index, so it runs where the system makes no links. Git then checks a link out as a plain file.
  const plain = foreignText((w) => {
    w.git('config', 'core.symlinks', 'false');
    w.write('tests/linked.mjs', '../texts/foreign.txt');
    const blob = w.git('hash-object', '-w', 'tests/linked.mjs').trim();
    w.git('update-index', '--add', '--cacheinfo', `120000,${blob},tests/linked.mjs`);
  });
  assert.ok(fs.lstatSync(plain.at('tests/linked.mjs')).isFile());
  assert.match(plain.git('ls-files', '-s', 'tests/linked.mjs'), /^120000 /);
  blocksAll(plain, ['texts/foreign.txt'], byLink('tests/linked.mjs'));
  if (!POSIX) return;

  const source = foreignText((w) => fs.symlinkSync('../texts/foreign.txt', w.at('tests/linked.mjs')));
  blocksAll(source, ['texts/foreign.txt'], byLink('tests/linked.mjs'));
  const document = foreignText((w) => fs.symlinkSync('../texts/foreign.txt', w.at(`docs/${'guide'}.md`)));
  blocksAll(document, ['texts/foreign.txt'], byLink(`docs/${'guide'}.md`));
  const chain = foreignText((w) => {
    fs.symlinkSync('../middle', w.at('tests/linked.mjs'));
    fs.symlinkSync('texts/foreign.txt', w.at('middle'));
  });
  blocksAll(chain, ['texts/foreign.txt'], byLink('middle'));
});

test('TEST-8974 a symlink on disk in a folder the generators read blocks every dirty path', { skip: !POSIX }, () => {
  const w = foreignText((x) => x.write('.gitignore', `${fs.readFileSync(x.at('.gitignore'), 'utf8')}ignored*\nnode_modules\n`));
  const dirty = ['texts/foreign.txt'];
  // Links the generators never read through do not matter.
  fs.mkdirSync(w.at('tests/node_modules'));
  fs.symlinkSync('../../texts', w.at('tests/node_modules/package'));
  fs.symlinkSync('texts/foreign.txt', w.at('ignored-at-the-top'));
  clean(w.gate());
  const cases = [
    [`docs/${'ignored'}.md`, '../texts/foreign.txt'], ['docs/ai/ignored', '../../texts'], ['.aai/ignored', '../texts'],
    ['.claude/skills/demo/ignored', '../../../texts/foreign.txt'], ['tests/ignored', '../texts'],
  ];
  for (const [link, target] of cases) {
    fs.symlinkSync(target, w.at(link));
    blocksAll(w, dirty, byLink(link));
    fs.rmSync(w.at(link));
  }
  fs.symlinkSync('../texts', w.at('tests/new'));
  blocksAll(w, [...dirty, 'tests/new'], byLink('tests/new'));
  fs.rmSync(w.at('tests/new'));
  // A folder moved away and replaced by a link: Git still tracks the files behind it.
  for (const [folder, moved] of [['tests', 'ignored-tests'], ['.claude', 'ignored-claude']]) {
    fs.renameSync(w.at(folder), w.at(moved));
    fs.symlinkSync(moved, w.at(folder));
    const g = w.gate();
    assert.equal(g.exit, 1);
    assert.deepEqual(g.kept, []);
    assert.match(g.files_inherited_note, byLink(folder));
    fs.rmSync(w.at(folder));
    fs.renameSync(w.at(moved), w.at(folder));
  }
  clean(w.gate());
});

test('TEST-8975 a folder that cannot be searched for symlinks blocks every dirty path', { skip: !POSIX || process.getuid() === 0 }, () => {
  const w = foreignText((x) => x.write('.gitignore', `${fs.readFileSync(x.at('.gitignore'), 'utf8')}ignored*\n`));
  clean(w.gate());
  fs.mkdirSync(w.at('tests/ignored'));
  fs.chmodSync(w.at('tests/ignored'), 0);
  try {
    blocksAll(w, ['texts/foreign.txt'], /^the folder tests\/ignored cannot be searched for symbolic links$/);
  } finally {
    fs.chmodSync(w.at('tests/ignored'), 0o755);
  }
});

const GIT_REASON = 'Git itself uses it in this repository';

test('TEST-8976 a file that Git applies when it stages or commits blocks', () => {
  const w = world();
  const files = ['.gitattributes', 'app/.gitattributes', 'app/deep/.gitignore', '.gitmodules'];
  w.git('config', 'filter.demo.clean', 'tr a-z A-Z');
  for (const f of files) w.write(f, f.endsWith('attributes') ? '*.html filter=demo\n' : '# none\n');
  w.write('app/gitattributes.txt', 'before\n');
  w.write('.gitignore', `${fs.readFileSync(w.at('.gitignore'), 'utf8')}# edited\n`);
  w.tick();
  w.ride();
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(paths(g.left), [...files, '.gitignore'].sort());
  for (const reason of Object.values(g.why)) assert.equal(reason, GIT_REASON);
  assert.deepEqual(paths(g.kept), ['app/gitattributes.txt']);
});

test('TEST-8977 a file in the hook folder of the repository blocks', () => {
  const w = world();
  const hooks = ['tools/hooks/lib/helper.sh', 'tools/hooks/pre-commit'];
  for (const f of [...hooks, 'tools/hooks-notes.txt']) w.write(f, 'before\n');
  w.tick();
  w.ride();
  clean(w.gate());
  const expect = (value, left) => {
    w.git('config', 'core.hooksPath', value);
    const g = w.gate();
    assert.deepEqual(paths(g.left), left, value);
    for (const reason of Object.values(g.why)) assert.equal(reason, GIT_REASON);
    assert.equal(g.exit, left.length ? 1 : 0);
  };
  expect('tools/hooks', hooks);
  expect('./app/../tools/hooks/', hooks);
  expect(w.at('tools/hooks'), hooks);
  expect('.', [...hooks, 'tools/hooks-notes.txt'].sort());
  expect('../elsewhere', []);
  if (!POSIX) return;
  fs.symlinkSync(w.at('tools/hooks'), `${w.root}-hooks`);
  expect(`${w.root}-hooks`, hooks);
});

test('TEST-8978 when core.hooksPath cannot be resolved everything blocks', () => {
  const w = world();
  w.write('notes.txt', 'before\n');
  w.tick();
  w.ride();
  clean(w.gate());
  w.git('config', 'core.hooksPath', '');
  blocksAll(w, ['notes.txt'], /^core\.hooksPath cannot be resolved$/);
  // Git refuses to run at all with this one, so its status cannot be read either.
  w.git('config', 'core.hooksPath', '~no-such-user-here/hooks');
  const g = w.gate();
  assert.equal(g.exit, 1);
  assert.deepEqual(g.kept, []);
  assert.match(g.left.join(), /^git status failed .*failed to expand user dir/);
});

test('TEST-8980 a file that a Git setting names, and a config file that Git read, blocks', () => {
  const w = world();
  const named = ['config/attributes', 'config/ignored'];
  const chain = ['config/first', 'config/second', 'config/third'];
  w.write('config/attributes', '*.html -text\n');
  w.write('config/ignored', '*.nothing\n');
  w.write('config/first', '[include]\n\tpath = second\n');
  w.write('config/second', '[includeIf "onbranch:change/**"]\n\tpath = third\n');
  w.write('config/third', '[demo]\n\tvalue = 1\n');
  w.write('config/unused', '[demo]\n\tvalue = 2\n');
  w.tick();
  w.ride();
  clean(w.gate());
  const expect = (left) => {
    const g = w.gate();
    assert.deepEqual(paths(g.left), left);
    for (const reason of Object.values(g.why)) assert.equal(reason, GIT_REASON);
    assert.ok(paths(g.kept).includes('config/unused'));
  };
  w.git('config', 'core.attributesFile', w.at('config/attributes'));
  expect(['config/attributes']);
  w.git('config', 'core.excludesFile', 'config/ignored');
  expect(named);
  w.git('config', 'include.path', '../config/first');
  expect([...named, ...chain].sort());
  w.git('config', 'core.attributesFile', '');
  w.git('config', 'core.excludesFile', '');
  expect(chain);
});

test('TEST-8979 a spec or an intake in a subfolder is evidence that the ride has started', () => {
  const late = (prepare, reason) => {
    const w = world();
    prepare(w);
    w.write('mine.txt', 'before the tick\n');
    assert.match(w.tick(), reason);
    assert.ok(!fs.existsSync(w.record()));
  };
  const named = `docs/specs/team/${'SPEC-0007'}-spec-${REF}.md`;
  late((w) => w.write(named, SPEC_TEXT), /its spec docs\/specs\/team\/SPEC-0007-spec-demo-ride\.md exists/);
  late((w) => {
    const moved = INTAKE.replace('issues/', 'issues/team/');
    fs.mkdirSync(path.dirname(w.at(moved)));
    fs.renameSync(w.at(INTAKE), w.at(moved));
    w.git('add', '-A');
    w.git('commit', '-q', '-m', 'move');
    w.git('push', '-q', 'origin', 'main');
    w.must('state.mjs', 'set-focus', '--type', 'intake_change', '--ref', REF, '--path', moved);
    w.write(`docs/specs/${'SPEC-0007'}-spec-other-name.md`, '---\nid: spec-other-name\ntype: spec\nnumber: 7\nstatus: draft\nlinks:\n  requirement: CHANGE-0001\n---\n\n# Spec\n');
  }, /its spec docs\/specs\/SPEC-0007-spec-other-name\.md exists/);
});

test('TEST-8967 every project file that a generator of a committed page opens is an input by the rule of the gate', async () => {
  const { isPageInput } = await import(pathToFileURL(path.join(SCRIPTS, 'lib/ride-start.mjs')).href);
  const { isSourceRefFile } = await import(pathToFileURL(path.join(SCRIPTS, 'lib/docs-model.mjs')).href);
  const dir = path.join(SCRATCH, `w${seq += 1}`);
  fs.mkdirSync(path.join(dir, 'home'), { recursive: true });
  const clone = path.join(dir, 'clone');
  const trace = path.join(dir, 'trace.cjs');
  const log = path.join(dir, 'log.txt');
  assert.equal(spawnSync('git', ['clone', '-q', '--local', ROOT, clone]).status, 0);
  const lines = (cmd, args) => spawnSync(cmd, args, { cwd: clone, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }).stdout.split('\n').filter(Boolean);
  const tracked = new Set(lines('git', ['-c', 'core.quotePath=false', 'ls-files']));
  fs.writeFileSync(trace, `const fs = require('fs'), path = require('path');
const root = fs.realpathSync(process.cwd()), append = fs.appendFileSync;
let busy = false;
const note = (kind, file) => { if (busy || typeof file !== 'string') return; busy = true; append(process.env.TRACE_LOG, kind + path.relative(root, path.resolve(file)).split(path.sep).join('/') + '\\n'); busy = false; };
for (const [name, kind, at] of [['readFileSync', 'R', 0], ['openSync', 'R', 0], ['writeFileSync', 'W', 0], ['renameSync', 'W', 1]]) {
  const real = fs[name];
  fs[name] = function (...args) { note(kind, args[at]); return real.apply(this, args); };
}
require('module').syncBuiltinESMExports();
`);
  const home = path.join(dir, 'home');
  const env = { ...process.env, HOME: home, USERPROFILE: home, NODE_OPTIONS: `--require ${JSON.stringify(trace)}`, TRACE_LOG: log };
  delete env.AAI_ROLE;
  const pages = {};
  const opened = new Set();
  // Every generator the repository has, so a new one is traced without a change here.
  for (const script of [...tracked].filter((p) => /^\.aai\/scripts\/generate-[^/]+\.mjs$/.test(p))) {
    fs.writeFileSync(log, '');
    const r = spawnSync(process.execPath, [script], { cwd: clone, env, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
    assert.equal(r.status, 0, `${script}: ${r.stderr}`);
    const seen = [...new Set(fs.readFileSync(log, 'utf8').split('\n'))].filter(Boolean).map((l) => [l[0], l.slice(1)]);
    const written = seen.filter(([kind, p]) => kind === 'W' && tracked.has(p)).map(([, p]) => p);
    if (written.length === 0) continue;
    pages[script] = written;
    for (const [kind, p] of seen) if (kind === 'R' && p && !p.startsWith('../') && !p.startsWith('.git/')) opened.add(p);
  }
  const names = Object.keys(pages).map((p) => p.replace(/^.*generate-|\.mjs$/g, ''));
  for (const name of ['dashboard', 'docs-hub', 'docs-index', 'factory-report', 'overview', 'userguide-rollup']) assert.ok(names.includes(name), `${name}: ${JSON.stringify(pages)}`);
  for (const sample of ['docs/ai/EVENTS.jsonl', '.claude/skills/aai-pr/SKILL.md', 'docs/product/ride-completion.md', 'docs/dashboard-template.html']) assert.ok(opened.has(sample), sample);
  assert.deepEqual([...opened, ...Object.values(pages).flat()].filter((p) => !isPageInput(p) && !isSourceRefFile(p)), []);
});

test('TEST-8981 the base is the recorded one, else the default branch of the remote, else main', () => {
  // A project whose default branch is `name`; `head` says whether origin/HEAD is set.
  const project = (name, head) => {
    const w = world();
    if (name !== 'main') {
      w.git('branch', '-m', 'main', name);
      w.git('push', '-q', 'origin', name);
      w.git('--git-dir', w.git('remote', 'get-url', 'origin').trim(), 'symbolic-ref', 'HEAD', `refs/heads/${name}`);
      w.git('push', '-q', 'origin', '--delete', 'main');
    }
    if (head) w.git('symbolic-ref', 'refs/remotes/origin/HEAD', `refs/remotes/origin/${name}`);
    w.write('notes.txt', 'before\n');
    return w;
  };
  const listed = (w) => { const g = w.gate(); clean(g); assert.deepEqual(paths(g.kept), ['notes.txt']); };

  const master = project('master', true);
  assert.match(master.tick(), /recorded 1 file/);
  master.ride();
  listed(master);
  master.git('checkout', '-q', 'master');
  blocksAll(master, ['notes.txt'], /HEAD is on the base branch master$/);

  const plain = project('main', false);
  assert.match(plain.tick(), /recorded 1 file/);
  plain.ride();
  listed(plain);

  const none = project('master', false);
  assert.match(none.tick(), /not recorded, because HEAD cannot be compared with its base: no base is recorded, origin\/HEAD names no branch that exists here, and there is no main/);
  assert.ok(!fs.existsSync(none.record()));
  none.ride();
  blocksAll(none, ['notes.txt'], /has no record/);

  // The recorded base wins over origin/HEAD, also when it does not resolve.
  const recorded = project('master', true);
  recorded.git('branch', 'develop');
  recorded.must('state.mjs', 'set-worktree', '--base-ref', 'develop');
  assert.match(recorded.tick(), /recorded 1 file/);
  recorded.ride();
  listed(recorded);
  recorded.must('state.mjs', 'set-worktree', '--base-ref', 'nosuch');
  blocksAll(recorded, ['notes.txt'], /cannot be listed: the base nosuch does not resolve$/);
});

test('TEST-8968 the ceremony text, the product document and the RFC describe the class', () => {
  const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8').replace(/\s+/g, ' ');
  const prompt = read('.aai/SKILL_PR.prompt.md');
  const gate = prompt.slice(prompt.indexOf('NOTHING-LEFT-BEHIND GATE'), prompt.indexOf('SHARED-PAGE PUSH CHECK'));
  assert.match(gate, /`files_inherited`/);
  assert.match(gate, /never stage, change or delete them/);
  const product = read('docs/product/ride-completion.md');
  assert.match(product, /files_inherited/);
  assert.match(product, /It compares each uncommitted file with one record made when the work started\. It does not know who changed a file\./);
  assert.match(product, /The check does not find every way in which a listed file can influence what is committed, for example through a script, a tool or a Git setting\./);
  assert.match(product, /own code may also depend on a listed file, so tests can pass locally and fail in a clean checkout\./);
  assert.match(product, /Projects with symbolic links get no benefit from the list\./);
  const row = read('docs/rfc/RFC-0016-downstream-pr-ceremony-reliability.md').match(/\| D \| [^|]*\| ([^|]*)\| ([^|]*)\|/);
  assert.match(row[1], /done/);
  assert.match(row[2], /CHANGE-0317/);
  assert.match(row[2], /wider inherited-baseline mode was not chosen/);
});
