// ride-status.test.mjs - node:test cases of spec-ride-status-and-resume.
//
// Every case builds a throwaway git repository (git init -b main, its own
// user.email/user.name) holding a STATE, a frozen spec, an intake and the
// ledgers. Nothing runs in the shipping tree. The script under test is
// overridable through RIDE_STATUS_SCRIPT. Case names start with their spec
// TEST id (the suite selects by that prefix).

import test, { after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { recordFileName, rotatedFileName } from '../../../.aai/scripts/lib/mutation-record.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO = path.resolve(HERE, '..', '..', '..');
const SCRIPT = process.env.RIDE_STATUS_SCRIPT || path.join(REPO, '.aai', 'scripts', 'ride-status.mjs');
const DISPATCH = path.join(REPO, '.aai', 'scripts', 'orchestration-dispatch.mjs');
const TREE_HASH = pathToFileURL(path.join(REPO, '.aai', 'scripts', 'lib', 'tree-hash.mjs')).href;

const REF = 'demo';
const SPEC_REL = 'docs/specs/SPEC-9001-demo.md';
const INTAKE_REL = 'docs/issues/CHANGE-9001-demo.md';
const LABELS = ['ride:', 'current action:', 'evidence:', 'blocker:', 'next decision:', 'decisions:'];

const roots = [];
after(() => { for (const r of roots) fs.rmSync(r, { recursive: true, force: true }); });

function cleanEnv(extra = {}) {
  const env = { ...process.env };
  delete env.AAI_ROLE;
  Object.assign(env, {
    GIT_AUTHOR_NAME: 'AAI Fixture', GIT_AUTHOR_EMAIL: 'fixture@example.invalid',
    GIT_COMMITTER_NAME: 'AAI Fixture', GIT_COMMITTER_EMAIL: 'fixture@example.invalid',
    GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1',
  });
  for (const [k, v] of Object.entries(extra)) { if (v === undefined) delete env[k]; else env[k] = v; }
  return env;
}

function run(cmd, args, cwd, extraEnv = {}) {
  assert.ok(path.isAbsolute(cwd), `cwd must be absolute: ${cwd}`);
  const r = spawnSync(cmd, args, { cwd, encoding: 'utf8', env: cleanEnv(extraEnv), maxBuffer: 64 * 1024 * 1024 });
  return { status: r.status, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
}

function git(cwd, ...args) {
  const r = run('git', args, cwd);
  assert.equal(r.status, 0, `git ${args.join(' ')} failed: ${r.stderr}`);
  return r.stdout;
}

const sha = (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
const write = (file, text) => { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, text); };

// --- fixture world ----------------------------------------------------------------

function stateText(o) {
  const noFocus = o.noFocus === true;
  const list = (items, indent) => (items.length === 0 ? ' []' : `\n${items.map((p) => `${indent}- ${p}`).join('\n')}`);
  const out = [];
  out.push('project_status: active');
  if (o.dupKey) out.push('project_status: active');
  out.push('current_focus:');
  if (noFocus) {
    out.push('  type: none', '  ref_id: null', '  primary_path: null', '  spec_path: null');
  } else {
    out.push('  type: intake_change', `  ref_id: ${REF}`, `  primary_path: ${INTAKE_REL}`, `  spec_path: ${SPEC_REL}`);
  }
  if (noFocus) {
    out.push('active_work_items: []');
  } else {
    out.push('active_work_items:', `  - ref_id: ${REF}`, `    status: ${o.status ?? 'done'}`, `    phase: ${o.phase ?? 'planning'}`,
      `    primary_path: ${INTAKE_REL}`, `    spec_path: ${SPEC_REL}`);
  }
  out.push('implementation_strategy:', `  selected: ${o.strategy ?? 'tdd'}`, `  ref_id: ${noFocus ? 'null' : (o.stratRef ?? REF)}`);
  out.push('worktree:', `  recommendation: ${o.wtRec ?? 'not_needed'}`, `  user_decision: ${o.wtDec ?? 'worktree'}`);
  if (o.wtRef !== undefined) out.push(`  ref_id: ${o.wtRef}`);
  const rv = o.review ?? { required: false, status: 'not_run', paths: [] };
  out.push('code_review:', `  required: ${rv.required}`, `  status: ${rv.status}`, `  report_paths:${list(rv.paths, '    ')}`);
  const va = o.validation ?? { status: 'not_run', ref: null, paths: [] };
  out.push('last_validation:', `  status: ${va.status}`, `  ref_id: ${va.ref ?? 'null'}`, `  evidence_paths:${list(va.paths, '    ')}`);
  if (o.tdd) {
    out.push('tdd_cycle:', `  status: ${o.tdd.status}`, `  test_id: ${o.tdd.testId}`, `  spec_path: ${o.tdd.specPath ?? SPEC_REL}`);
  }
  const hi = o.human ?? { required: false, question: null };
  out.push('human_input:', `  required: ${hi.required}`, `  question: ${hi.question ?? 'null'}`, '  blocking_reason: null');
  if (o.runs) {
    out.push('metrics:', '  work_items:', `    ${REF}:`, '      agent_runs:');
    for (const role of o.runs) out.push(`        - role: ${role}`, '          model_id: claude-sonnet-5-5');
  }
  out.push('updated_at_utc: 2026-10-31T00:00:00Z');
  return `${out.join('\n')}\n`;
}

function specText(o) {
  const pr = (o.specPr ?? []).length === 0 ? '  pr: []' : `  pr:\n${o.specPr.map((n) => `    - ${n}`).join('\n')}`;
  return `---\nid: spec-demo\ntype: spec\nstatus: implementing\nceremony_level: 2\nlinks:\n${pr}\n---\n\n# Demo\n\nSPEC-FROZEN: true\n`;
}

function world(o = {}) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ride-status-'));
  roots.push(root);
  git(root, 'init', '-q', '-b', 'main');
  git(root, 'config', 'user.email', 'fixture@example.invalid');
  git(root, 'config', 'user.name', 'AAI Fixture');
  write(path.join(root, 'docs/TECHNOLOGY.md'), '# Tech\n');
  write(path.join(root, '.aai/workflow/WORKFLOW.md'), '# Workflow\n');
  write(path.join(root, '.aai/system/LOCKS.md'), '# Locks\n');
  write(path.join(root, SPEC_REL), specText(o));
  write(path.join(root, INTAKE_REL), `---\nid: CHANGE-9001\ntype: change\nstatus: implementing\nlinks:\n  pr: []\n---\n\n# Intake\n`);
  for (let i = 1; i <= (o.mutations ?? 0); i += 1) {
    write(path.join(root, `docs/ai/tdd/spec-demo/mutation-TEST-${String(i).padStart(3, '0')}.txt`), 'verdict: RED\n');
  }
  write(path.join(root, 'docs/ai/EVENTS.jsonl'), o.events ?? '');
  write(path.join(root, 'docs/ai/METRICS.jsonl'), o.metrics ?? '');
  const statePath = path.join(root, 'docs/ai/STATE.yaml');
  write(statePath, stateText(o));
  git(root, 'add', '-A');
  git(root, 'commit', '-q', '-m', 'fixture');
  return { root, statePath };
}

// Hermetic platform CLI: probes get a gh stub first on PATH, so provider
// fixtures can never reach the real CLI.
let defaultGh = null;
const defaultGhEnv = () => {
  if (!defaultGh) { defaultGh = ghStub(); defaultGh.answer('[]'); }
  return defaultGh.env;
};
const status = (w, ...extra) => run('node', [SCRIPT, ...extra, '--state', w.statePath, '--root', w.root], w.root, defaultGhEnv());
const probe = (w, ...extra) => run('node', [SCRIPT, 'probe', ...extra, '--state', w.statePath, '--root', w.root], w.root, defaultGhEnv());
const dispatcher = (w) => run('node', [DISPATCH, '--state', w.statePath, '--root', w.root], w.root);

const focusOpts = () => ({
  phase: 'implementation', status: 'in_progress', strategy: 'tdd',
  validation: { status: 'pass', ref: REF, paths: ['docs/ai/validation/VALIDATION-demo.md'] },
  review: { required: true, status: 'pass', paths: ['docs/ai/reports/REVIEW-demo.md'] },
  tdd: { status: 'GREEN', testId: 'TEST-9001' },
  mutations: 2,
  specPr: [77],
});

function labelLines(out) {
  const ls = out.trimEnd().split('\n');
  assert.equal(ls.length, 6, `status must print exactly six lines, got:\n${out}`);
  LABELS.forEach((l, i) => assert.ok(ls[i].startsWith(l), `line ${i + 1} must start with "${l}": ${ls[i]}`));
  return ls;
}

// --- TEST-9851 (spec-untrue-reports Spec-AC-10) ------------------------------------

test('TEST-9851 rotated mutation records are not counted', () => {
  const w = world(focusOpts());
  const dir = path.join(w.root, 'docs/ai/tdd/spec-demo');
  for (const name of [recordFileName('TEST-001'), recordFileName('TEST-002')]) assert.ok(fs.existsSync(path.join(dir, name)), name);
  write(path.join(dir, rotatedFileName('TEST-001', '2026-12-01T00:00:00Z')), 'verdict: RED\n');
  write(path.join(dir, rotatedFileName('TEST-001', '2026-12-01T00:00:00Z', 1)), 'verdict: RED\n');
  const r = status(w, '--json');
  assert.equal(r.status, 0, r.stderr);
  assert.equal(JSON.parse(r.stdout).evidence.tdd.mutation_records, 2);
});

// --- TEST-3144 .. TEST-3148 ---------------------------------------------------------

test('TEST-3144 text mode prints the six D2 lines in order with the fixture values', () => {
  const w = world(focusOpts());
  const r = status(w);
  assert.equal(r.status, 0, r.stderr);
  const ls = labelLines(r.stdout);
  assert.equal(ls[0], `ride: ${REF} (intake_change) spec=${SPEC_REL} ceremony=2`);
  assert.match(ls[1], /^current action: phase=implementation status=in_progress; dispatcher: dispatch rule 14 -> Metrics Flush/);
  assert.ok(ls[2].includes(`validation=pass for ${REF} docs/ai/validation/VALIDATION-demo.md`), ls[2]);
  assert.ok(ls[2].includes('review=pass required=true docs/ai/reports/REVIEW-demo.md'), ls[2]);
  assert.ok(ls[2].includes('tdd=GREEN mutation_records=2'), ls[2]);
  assert.ok(ls[2].endsWith('pr=77'), ls[2]);
  assert.equal(ls[3], 'blocker: none');
  assert.match(ls[4], /^next decision: loop: \/aai-loop - /);
  assert.match(ls[5], new RegExp(`^decisions: strategy=tdd ref=${REF} reused=true; worktree=not_needed/worktree ref_binding=none$`));
});

test('TEST-3145 --json carries the same values under the D2 keys', () => {
  const w = world(focusOpts());
  const r = status(w, '--json');
  assert.equal(r.status, 0, r.stderr);
  const j = JSON.parse(r.stdout);
  assert.equal(j.ref_id, REF);
  assert.equal(j.focus_type, 'intake_change');
  assert.equal(j.spec_path, SPEC_REL);
  assert.equal(j.ceremony_level, 2);
  assert.deepEqual({ phase: j.current_action.phase, status: j.current_action.status, verdict: j.current_action.verdict, rule: j.current_action.rule, role: j.current_action.role },
    { phase: 'implementation', status: 'in_progress', verdict: 'dispatch', rule: '14', role: 'Metrics Flush' });
  assert.deepEqual(j.evidence.validation, { status: 'pass', ref_id: REF, for_focus: true, evidence_paths: ['docs/ai/validation/VALIDATION-demo.md'] });
  assert.deepEqual(j.evidence.code_review, { required: true, status: 'pass', report_paths: ['docs/ai/reports/REVIEW-demo.md'] });
  assert.deepEqual(j.evidence.tdd, { status: 'GREEN', test_id: 'TEST-9001', mutation_records: 2 });
  assert.deepEqual(j.evidence.pr, ['77']);
  assert.equal(j.blocker.kind, 'none');
  assert.equal(typeof j.next_decision.actor, 'string');
  assert.equal(typeof j.next_decision.command, 'string');
  assert.equal(typeof j.next_decision.why, 'string');
  assert.deepEqual(j.decisions.strategy, { selected: 'tdd', ref_id: REF, reused: true });
  assert.deepEqual(j.decisions.worktree, { recommendation: 'not_needed', user_decision: 'worktree', ref_id: null, ref_binding: 'none' });
});

test('TEST-3146 a null focus prints ride: none, the five other labels, exit 0, and json ref_id null', () => {
  const w = world({ noFocus: true });
  const r = status(w);
  assert.equal(r.status, 0, r.stderr);
  const ls = labelLines(r.stdout);
  assert.equal(ls[0], 'ride: none (no current focus)');
  assert.match(ls[1], /^current action: phase=none status=none; dispatcher: /);
  assert.ok(ls[2].includes('validation=none'), ls[2]);
  assert.ok(ls[2].endsWith('pr=none'), ls[2]);
  const j = JSON.parse(status(w, '--json').stdout);
  assert.equal(j.ref_id, null);
  assert.equal(j.current_action.phase, null);
  assert.equal(status(w, '--json').status, 0);
});

test('TEST-3147 status and probe write nothing: tree hash and STATE bytes are identical', async () => {
  const { computeTreeHash } = await import(TREE_HASH);
  const fixtures = [world(focusOpts()), world({ noFocus: true }), world({ dupKey: true })];
  for (const w of fixtures) {
    for (const call of [() => status(w), () => status(w, '--json'), () => probe(w, '--json')]) {
      const hashBefore = computeTreeHash(w.root);
      const stateBefore = sha(w.statePath);
      const porcelainBefore = git(w.root, 'status', '--porcelain');
      const r = call();
      assert.equal(r.status, 0, `exit ${r.status}: ${r.stderr}`);
      assert.ok(r.stdout.length > 0, 'a report must be printed');
      assert.equal(computeTreeHash(w.root), hashBefore, 'tree hash changed');
      assert.equal(sha(w.statePath), stateBefore, 'STATE bytes changed');
      assert.equal(git(w.root, 'status', '--porcelain'), porcelainBefore, 'git status changed');
    }
  }
});

test('TEST-3148 current action equals the real dispatcher on five fixtures', () => {
  const fixtures = [
    ['tdd dispatch 9a', world({}), { verdict: 'dispatch', rule: '9a' }],
    ['human input rule 2', world({ human: { required: true, question: 'Which way?' } }), { verdict: 'no_action', rule: '2' }],
    ['flushed pass rule 14', world({
      phase: 'validation', status: 'in_progress',
      validation: { status: 'pass', ref: REF, paths: [] }, review: { required: true, status: 'pass', paths: [] },
      metrics: `${JSON.stringify({ ref_id: REF, date_utc: '2026-10-30', title: 'demo' })}\n`,
    }), { verdict: 'no_action', rule: '14' }],
    ['needs_llm review_staleness_unknown', world({
      phase: 'validation', status: 'in_progress', runs: ['Planning', 'TDD Implementation'],
      validation: { status: 'pass', ref: REF, paths: [] }, review: { required: true, status: 'pass', paths: [] },
    }), { verdict: 'needs_llm', reason: 'review_staleness_unknown' }],
    ['duplicate top-level key', world({ dupKey: true }), { verdict: 'needs_llm', reason: 'duplicate_top_level_key:project_status' }],
  ];
  for (const [name, w, want] of fixtures) {
    const d = JSON.parse(dispatcher(w).stdout);
    const sr = status(w, '--json');
    assert.equal(sr.status, 0, `${name}: ride-status exits 0 whatever the verdict: ${sr.stderr}`);
    const s = JSON.parse(sr.stdout).current_action;
    assert.equal(d.verdict, want.verdict, `${name}: fixture must produce the intended dispatcher verdict, got ${d.verdict}/${d.rule}`);
    if (want.rule) assert.equal(d.rule, want.rule, `${name}: dispatcher rule`);
    if (want.reason) assert.ok(d.reasons.includes(want.reason), `${name}: dispatcher reasons ${JSON.stringify(d.reasons)}`);
    assert.equal(s.verdict, d.verdict, `${name}: verdict`);
    assert.equal(s.rule, d.rule, `${name}: rule`);
    assert.equal(s.role, d.role, `${name}: role`);
    assert.deepEqual(s.reasons, d.reasons, `${name}: reasons`);
  }
});

// --- TEST-3149 .. TEST-3151 ---------------------------------------------------------

const json = (w) => {
  const r = status(w, '--json');
  assert.equal(r.status, 0, r.stderr);
  return JSON.parse(r.stdout);
};

test('TEST-3149 blocker kinds and the owner / loop split of the next decision', () => {
  const human = json(world({ human: { required: true, question: 'Which way should the ride go?' } }));
  assert.equal(human.blocker.kind, 'human_input');
  assert.equal(human.blocker.detail, 'Which way should the ride go?');
  assert.equal(human.next_decision.actor, 'owner');
  assert.equal(human.next_decision.command, '/aai-hitl');

  const failing = json(world({ phase: 'validation', status: 'in_progress', validation: { status: 'fail', ref: REF, paths: [] } }));
  assert.equal(failing.blocker.kind, 'failing_gate');
  assert.equal(failing.blocker.detail, 'validation');
  assert.equal(failing.next_decision.actor, 'loop');

  const llm = json(world({
    phase: 'validation', status: 'in_progress', runs: ['Planning', 'TDD Implementation'],
    validation: { status: 'pass', ref: REF, paths: [] }, review: { required: true, status: 'pass', paths: [] },
  }));
  assert.equal(llm.blocker.kind, 'needs_llm');
  assert.ok(llm.blocker.detail.includes('review_staleness_unknown'), llm.blocker.detail);
});

test('TEST-3150 next decision: pull request after flush, loop before it, worktree gate by recommendation', () => {
  const passing = {
    phase: 'validation', status: 'in_progress',
    validation: { status: 'pass', ref: REF, paths: [] }, review: { required: true, status: 'pass', paths: [] },
  };
  const flushed = json(world({ ...passing, metrics: `${JSON.stringify({ ref_id: REF, date_utc: '2026-10-30', title: 'demo' })}\n` }));
  assert.equal(flushed.current_action.rule, '14');
  assert.equal(flushed.next_decision.actor, 'loop');
  assert.equal(flushed.next_decision.command, '/aai-pr');

  const unflushed = json(world(passing));
  assert.equal(unflushed.current_action.role, 'Metrics Flush');
  assert.equal(unflushed.next_decision.actor, 'loop');
  assert.equal(unflushed.next_decision.command, '/aai-loop');

  const required = json(world({ wtRec: 'required', wtDec: 'undecided' }));
  assert.equal(required.current_action.rule, '8');
  assert.equal(required.next_decision.actor, 'owner');
  assert.equal(required.next_decision.command, '/aai-worktree gate');

  const recommended = json(world({ wtRec: 'recommended', wtDec: 'undecided' }));
  assert.equal(recommended.current_action.rule, '8');
  assert.equal(recommended.ceremony_level, 2);
  assert.equal(recommended.next_decision.actor, 'loop');
  assert.equal(recommended.next_decision.command, '/aai-loop');
});

test('TEST-3151 strategy reuse is bound to the focus ref; the worktree part prints ref_binding none', () => {
  const bound = world({ phase: 'planning', status: 'done', strategy: 'tdd', stratRef: REF });
  const b = json(bound);
  assert.equal(b.decisions.strategy.reused, true);
  assert.equal(b.current_action.role, 'TDD Implementation');
  assert.notEqual(b.current_action.rule, '7');
  assert.equal(b.decisions.worktree.ref_binding, 'none');
  assert.match(status(bound).stdout, /ref_binding=none$/m);

  const other = world({ phase: 'planning', status: 'done', strategy: 'tdd', stratRef: 'OTHER-1' });
  const o = json(other);
  assert.equal(o.decisions.strategy.reused, false);
  assert.equal(o.decisions.strategy.ref_id, 'OTHER-1');
  assert.equal(o.current_action.role, 'Planning');
  assert.equal(o.current_action.rule, '7');
  assert.equal(o.decisions.worktree.ref_binding, 'none');
  assert.match(status(other).stdout, /ref_binding=none$/m);
});

test('TEST-3165 the worktree decision reports the ride it is bound to', () => { // spec-worktree-decision-bound-to-ride TEST-006
  for (const [wtRef, wtDec, binding, ref] of [
    [REF, 'worktree', 'focus', REF], [`'${REF}'`, 'inline', 'focus', REF], ['OTHER-1', 'inline', 'other', 'OTHER-1'],
    [undefined, 'inline', 'none', null], ['null', 'inline', 'none', null], ['null', 'undecided', 'none', null],
  ]) {
    const w = world({ wtRec: 'recommended', wtDec, wtRef });
    const j = json(w);
    assert.deepEqual(j.decisions.worktree, { recommendation: 'recommended', user_decision: wtDec, ref_id: ref, ref_binding: binding });
    assert.match(status(w).stdout, new RegExp(`worktree=recommended/${wtDec} ref_binding=${binding}$`, 'm'));
    assert.equal(j.current_action.rule === '8', binding !== 'focus', `rule 8 agrees with the binding ${binding}`);
  }
});

// --- TEST-3152 .. TEST-3155 ---------------------------------------------------------

const BRANCH = 'feat/x';
const GITHUB_ORIGIN = 'https://github.com/example/ride-fixture.git';

function githubPull(number, headRefName = BRANCH, baseRefName = 'main') {
  return { number, headRefName, baseRefName, state: 'OPEN', isCrossRepository: false,
    url: `https://github.com/example/ride-fixture/pull/${number}` };
}

// A fixture clone of a real bare origin, on BRANCH. Returns the world plus the origin path.
function clonedWorld(o = {}, { push = true, branch = BRANCH, upstream = GITHUB_ORIGIN } = {}) {
  const w = world(o);
  const origin = fs.mkdtempSync(path.join(os.tmpdir(), 'ride-status-origin-'));
  roots.push(origin);
  git(origin, 'init', '-q', '--bare', '-b', 'main');
  git(origin, 'symbolic-ref', 'HEAD', 'refs/heads/main');
  git(w.root, 'config', `url.${origin}.insteadOf`, upstream);
  git(w.root, 'remote', 'add', 'origin', upstream);
  git(w.root, 'checkout', '-q', '-b', branch);
  if (push) git(w.root, 'push', '-q', '-u', 'origin', branch);
  return { ...w, origin };
}

const pushedOf = (w) => JSON.parse(probe(w, '--json', '--branch', BRANCH).stdout).effects.pushed;

test('TEST-3152 pushed: done at head, not_done naming both shas when ahead, not_done when absent, unknown without origin', () => {
  const w = clonedWorld(focusOpts());
  const head = git(w.root, 'rev-parse', BRANCH).trim();
  const done = pushedOf(w);
  assert.equal(done.state, 'done');
  assert.ok(done.detail.includes(head), done.detail);

  write(path.join(w.root, 'extra.txt'), 'one more\n');
  git(w.root, 'add', '-A');
  git(w.root, 'commit', '-q', '-m', 'ahead');
  const newHead = git(w.root, 'rev-parse', BRANCH).trim();
  const ahead = pushedOf(w);
  assert.equal(ahead.state, 'not_done');
  assert.ok(ahead.detail.includes(head) && ahead.detail.includes(newHead), ahead.detail);

  const never = clonedWorld(focusOpts(), { push: false });
  const absent = pushedOf(never);
  assert.equal(absent.state, 'not_done');
  assert.ok(absent.detail.includes('absent'), absent.detail);

  git(w.root, 'remote', 'remove', 'origin');
  const gone = pushedOf(w);
  assert.equal(gone.state, 'unknown');
  assert.ok(gone.detail.includes('no origin'), gone.detail);
});

// gh stub first on PATH: logs argv (one line per call), answers from files, writes nothing else.
function ghStub() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ride-status-gh-'));
  roots.push(dir);
  const bin = path.join(dir, 'bin');
  fs.mkdirSync(bin);
  const script = '#!/bin/sh\nprintf \'%s\\n\' "$*" >> "$GH_STUB_DIR/argv.log"\n'
    + 'if [ -f "$GH_STUB_DIR/rc" ]; then exit "$(cat "$GH_STUB_DIR/rc")"; fi\n'
    + 'cat "$GH_STUB_DIR/answer.json"\n';
  fs.writeFileSync(path.join(bin, 'gh'), script, { mode: 0o755 });
  const Git = run('sh', ['-c', 'command -v git'], REPO).stdout.trim();
  write(path.join(bin, 'git'), `#!/bin/sh
if [ "$1 $2" = "remote get-url" ]; then
  case "$*" in
    *--push*) "$AAI_REAL_GIT" config --get-all remote.origin.pushurl && exit 0 ;;
  esac
  exec "$AAI_REAL_GIT" config --get-all remote.origin.url
fi
exec "$AAI_REAL_GIT" "$@"
`);
  fs.chmodSync(path.join(bin, 'git'), 0o755);
  return {
    dir,
    answer(text) { fs.rmSync(path.join(dir, 'rc'), { force: true }); fs.writeFileSync(path.join(dir, 'answer.json'), text); },
    fail(rc) { fs.writeFileSync(path.join(dir, 'rc'), String(rc)); },
    calls() { try { return fs.readFileSync(path.join(dir, 'argv.log'), 'utf8').split('\n').filter(Boolean); } catch { return []; } },
    env: { PATH: `${bin}${path.delimiter}${process.env.PATH}`, GH_STUB_DIR: dir, AAI_REAL_GIT: Git },
  };
}

const prProbe = (w, stub) => {
  const r = run('node', [SCRIPT, 'probe', '--json', '--branch', BRANCH, '--state', w.statePath, '--root', w.root], w.root, stub.env);
  assert.equal(r.status, 0, r.stderr);
  return JSON.parse(r.stdout).effects.pr_open;
};

test('TEST-3153 pr_open: done with the listed number, not_done on an empty list, unknown on stub failure, skipped on platform none', () => {
  const w = clonedWorld(focusOpts());
  write(path.join(w.root, 'docs/ai/pr-config.yaml'), 'platform: github\n');
  const stub = ghStub();

  stub.answer(JSON.stringify([githubPull(41)]));
  const one = prProbe(w, stub);
  assert.equal(one.state, 'done');
  assert.deepEqual(one.prs, [41]);
  assert.ok(stub.calls().every((c) => c.includes(`--head ${BRANCH}`)), `head-branch list expected: ${stub.calls()}`);
  assert.ok(one.detail.includes('41'), one.detail);

  stub.answer('[]');
  assert.equal(prProbe(w, stub).state, 'not_done');

  stub.fail(1);
  assert.equal(prProbe(w, stub).state, 'unknown');

  const none = clonedWorld(focusOpts());
  write(path.join(none.root, 'docs/ai/pr-config.yaml'), 'platform: none\n');
  const quiet = ghStub();
  quiet.answer('[{"number":41}]');
  assert.equal(prProbe(none, quiet).state, 'skipped');
  assert.equal(quiet.calls().length, 0, 'platform none must not call the stub');
});

test('TEST-3153 PR resumption checks repository and both branches, and refuses ambiguity', () => {
  const w = clonedWorld(focusOpts());
  const stub = ghStub();
  write(path.join(w.root, 'docs/ai/pr-config.yaml'), 'platform: github\n');
  stub.answer(JSON.stringify([githubPull(40, BRANCH, 'release'), githubPull(41)]));
  assert.deepEqual(prProbe(w, stub).prs, [41]);
  const release = run('node', [SCRIPT, 'probe', '--json', '--base', 'release', '--root', w.root], w.root, stub.env);
  assert.equal(release.status, 0, release.stderr);
  assert.deepEqual(JSON.parse(release.stdout).effects.pr_open.prs, [40]);
  stub.answer(JSON.stringify([githubPull(41), githubPull(42)]));
  assert.equal(prProbe(w, stub).state, 'unknown');
  stub.answer(JSON.stringify([{ ...githubPull(41), url: 'https://github.com/example/other/pull/41' }]));
  assert.equal(prProbe(w, stub).state, 'unknown');
  stub.answer(JSON.stringify([{ ...githubPull(41), isCrossRepository: true }]));
  assert.equal(prProbe(w, stub).state, 'not_done');
  const called = stub.calls().length;
  git(w.root, 'remote', 'set-url', '--push', 'origin', 'https://github.com/example/wrong-target.git');
  assert.match(prProbe(w, stub).detail, /origin_fetch_push_mismatch/);
  assert.equal(stub.calls().length, called, 'inconsistent remotes stop before a provider read');
});

test('TEST-3153 Azure resumption binds to the repository and matches the exact target', async () => {
  const { findResumePr } = await import(pathToFileURL(path.join(REPO, '.aai/scripts/lib/platform-adapter.mjs')));
  const origin = 'https://dev.azure.com/aa-org/aa-project/_git/aa-repo';
  const w = clonedWorld(focusOpts(), { upstream: origin });
  const repository = { id: 'a1111111-1111-1111-1111-111111111111', webUrl: origin,
    project: { id: 'a2222222-2222-2222-2222-222222222222' } };
  const entry = (number, target, repo = repository) => ({ pullRequestId: number, status: 'active',
    sourceRefName: 'refs/heads/feat/x', targetRefName: `refs/heads/${target}`, repository: repo });
  let entries = [entry(40, 'release'), entry(41, 'main')];
  const runner = (command, argv) => {
    assert.equal(command, 'az');
    if (argv[1] === 'show') return { status: 0, stdout: JSON.stringify(repository) };
    assert.deepEqual(argv.slice(0, 3), ['repos', 'pr', 'list']);
    assert.equal(argv[argv.indexOf('--repository') + 1], repository.id);
    assert.equal(argv[argv.indexOf('--detect') + 1], 'false');
    return { status: 0, stdout: JSON.stringify(entries) };
  };
  const lookup = () => findResumePr({ platform: 'azure', root: w.root, origin,
    head: BRANCH, base: 'main', runner, hostPlatform: 'linux' });
  assert.equal(lookup().value?.number, 41);
  entries.push(entry(42, 'main'));
  assert.equal(lookup().reason, 'pr_ambiguous');
  entries = [entry(41, 'main', { ...repository, id: 'a3333333-3333-3333-3333-333333333333' })];
  assert.equal(lookup().ok, false);
});

test('TEST-3163 PR resumption finishes a push-before-create and offers the pending stamp after create', () => {
  const w = clonedWorld({ noFocus: true, events: closeLineOf(REF) }, { branch: 'feat/demo' });
  const stub = ghStub();
  write(path.join(w.root, 'docs/ai/pr-config.yaml'), 'platform: github\n');
  write(path.join(w.root, INTAKE_REL), '---\nid: demo\ntype: issue\nnumber: 9001\nstatus: done\nlinks:\n  pr:\n    - TBD\n---\n\n# Demo\n');
  git(w.root, 'add', INTAKE_REL);
  git(w.root, 'commit', '-qm', 'close demo');
  git(w.root, 'push', '-q', 'origin', 'feat/demo');
  stub.answer('[]');
  assert.equal(resumeOf(w, null, stub.env), 'resume: pr_step5 ref=demo');
  stub.answer(JSON.stringify([githubPull(41, 'feat/demo')]));
  assert.equal(resumeOf(w, null, stub.env), 'resume: pr_step5 ref=demo');
  const stamp = run('node', [path.join(REPO, '.aai/scripts/close-work-item.mjs'), '--ref', REF, '--stamp-pr', '41'], w.root);
  assert.equal(stamp.status, 0, stamp.stderr);
  assert.match(fs.readFileSync(path.join(w.root, INTAKE_REL), 'utf8'), /- 41/);
  assert.equal(resumeOf(w, null, stub.env), 'resume: pr_step5 ref=demo', 'uncommitted stamp still needs publication');
  git(w.root, 'add', INTAKE_REL);
  git(w.root, 'commit', '-qm', 'link demo');
  git(w.root, 'push', '-q', 'origin', 'feat/demo');
  assert.equal(resumeOf(w, null, stub.env), 'resume: merge pr=41');
});

test('TEST-3163 A pending stamp on a linked spec prevents a premature merge verdict', () => {
  const w = clonedWorld({ noFocus: true, events: closeLineOf(REF) }, { branch: 'feat/demo' });
  const stub = ghStub();
  stub.answer(JSON.stringify([githubPull(41, 'feat/demo')]));
  write(path.join(w.root, INTAKE_REL), '---\nid: "demo"\ntype: change\nstatus: done\nlinks:\n  pr: [41]\n---\n\n# Demo\n');
  for (const requirement of [INTAKE_REL, 'CHANGE-9001']) {
    write(path.join(w.root, SPEC_REL), `---\nid: spec-demo\ntype: spec\nstatus: done\nlinks:\n  requirement: ${requirement}\n  pr: [TBD]\n---\n\n# Spec\n`);
    git(w.root, 'add', INTAKE_REL, SPEC_REL);
    git(w.root, 'commit', '-qm', 'close demo');
    git(w.root, 'push', '-q', 'origin', 'feat/demo');
    assert.equal(resumeOf(w, null, stub.env), 'resume: pr_step5 ref=demo');
  }
  fs.unlinkSync(path.join(w.root, SPEC_REL));
  assert.equal(resumeOf(w, null, stub.env), 'resume: pr_step5 ref=demo', 'a local deletion cannot hide a committed TBD stamp');
  git(w.root, 'checkout', '-q', 'main');
  const otherBranch = run('node', [SCRIPT, 'probe', '--json', '--branch', 'feat/demo', '--root', w.root], w.root, stub.env);
  assert.equal(otherBranch.status, 0, otherBranch.stderr);
  assert.equal(JSON.parse(otherBranch.stdout).resume, 'pr_step5 ref=demo', 'explicit branch proof comes from its own tree');
});

// spec-large-ledger-loses-committed-lines Spec-AC-04: the close ledger of a named branch is read through git.
test('TEST-7956 a named closed branch resumes with a ledger over 1 MiB; an unreadable ledger is an error', () => {
  const filler = `${JSON.stringify({ v: 1, event: 'ac_status', ref: 'filler', pad: 'x'.repeat(240) })}\n`.repeat(5000);
  const w = clonedWorld({ noFocus: true, events: filler + closeLineOf(REF) }, { branch: 'feat/demo' });
  git(w.root, 'checkout', '-q', '-b', 'feat/no-ledger');
  git(w.root, 'rm', '-q', 'docs/ai/EVENTS.jsonl');
  git(w.root, 'commit', '-qm', 'no ledger');
  git(w.root, 'checkout', '-q', 'main');
  const stub = ghStub();
  stub.answer('[]');
  const named = (branch) => run('node', [SCRIPT, 'probe', '--json', '--branch', branch, '--root', w.root], w.root, stub.env);
  const resume = (branch) => {
    const r = named(branch);
    assert.equal(r.status, 0, r.stderr);
    return JSON.parse(r.stdout).resume;
  };
  assert.ok(git(w.root, 'cat-file', '-s', 'feat/demo:docs/ai/EVENTS.jsonl').trim() > 1024 * 1024, 'fixture ledger is over 1 MiB');
  assert.equal(resume('feat/demo'), 'pr_step5 ref=demo');
  assert.equal(resume('feat/no-ledger'), 'none');
  assert.equal(resume('feat/unknown'), 'none');

  const oid = git(w.root, 'rev-parse', 'feat/demo:docs/ai/EVENTS.jsonl').trim();
  const loose = path.join(w.root, '.git/objects', oid.slice(0, 2), oid.slice(2));
  fs.rmSync(loose);
  const broken = named('feat/demo');
  assert.notEqual(broken.status, 0, `an unreadable ledger must not answer: ${broken.stdout}`);
  assert.match(broken.stderr, /docs\/ai\/EVENTS\.jsonl/);
});

test('TEST-5104 An uncertain create is durable and cannot issue a second create', () => {
  const w = clonedWorld({ noFocus: true, events: closeLineOf(REF) }, { branch: 'feat/demo' });
  const stub = ghStub();
  const bodyFile = path.join(stub.dir, 'body.md');
  write(bodyFile, 'Test description\n');
  stub.answer('[]');
  write(path.join(stub.dir, 'bin/gh'), `#!/bin/sh
printf '%s\\n' "$*" >> "$GH_STUB_DIR/argv.log"
if [ "$2" = create ]; then exit 1; fi
cat "$GH_STUB_DIR/answer.json"
`);
  const create = () => run('node', [path.join(REPO, '.aai/scripts/platform.mjs'), 'pr-create',
    '--title', 'test', '--head', 'feat/demo', '--base', 'main', '--body-file', bodyFile,
    '--resume-ref', REF, '--repo-root', w.root], w.root, stub.env);
  assert.equal(create().status, 1);
  assert.equal(resumeOf(w, null, stub.env), 'resume: pr_lookup_retry ref=demo');
  const retry = create();
  assert.equal(retry.status, 3);
  assert.match(retry.stderr, /pr_create_uncertain/);
  assert.equal(stub.calls().filter(call => call.startsWith('pr create ')).length, 1);
  stub.answer(JSON.stringify([githubPull(41, 'feat/demo')]));
  assert.match(create().stdout, /PR https:.*pull\/41/);
  assert.equal(stub.calls().filter(call => call.startsWith('pr create ')).length, 1);
});

test('TEST-5104 failed attempt-record write does not leave a pending create', async () => {
  const { recordPrCreateAttempt } = await import(pathToFileURL(path.join(REPO, '.aai/scripts/lib/pr-resume.mjs')));
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ride-attempt-'));
  roots.push(root);
  const marker = path.join(root, 'attempt');
  const realWriteFile = fs.writeFileSync;
  const realWrite = fs.writeSync;
  const originalNoHardlink = process.env.AAI_RUNTIME_FILE_NO_HARDLINK;
  const failWrite = () => { throw Object.assign(new Error('injected write failure'), { code: 'ENOSPC' }); };
  try {
    process.env.AAI_RUNTIME_FILE_NO_HARDLINK = '1';
    fs.writeFileSync = (file, body, options) => {
      if (file === marker && options?.flag === 'wx') {
        realWriteFile(file, '', options);
        failWrite();
      }
      return realWriteFile(file, body, options);
    };
    fs.writeSync = failWrite;
    let result;
    try { result = recordPrCreateAttempt(marker); } catch (error) { result = { status: 'error', code: error.code }; }
    assert.deepEqual(result, { status: 'error', code: 'ENOSPC' });
    assert.equal(fs.existsSync(marker), false, 'a failed write must not imply a provider create was attempted');
  } finally {
    fs.writeFileSync = realWriteFile;
    fs.writeSync = realWrite;
    if (originalNoHardlink === undefined) delete process.env.AAI_RUNTIME_FILE_NO_HARDLINK;
    else process.env.AAI_RUNTIME_FILE_NO_HARDLINK = originalNoHardlink;
  }
  assert.deepEqual(recordPrCreateAttempt(marker), { status: 'claimed' });
  assert.deepEqual(recordPrCreateAttempt(marker), { status: 'held' });
});

test('TEST-3154 the probe only reads: stub argv holds pr list --head calls and the bare origin refs do not change', () => {
  const w = clonedWorld(focusOpts());
  write(path.join(w.root, 'docs/ai/pr-config.yaml'), 'platform: github\n');
  const stub = ghStub();
  const refsBefore = git(w.origin, 'for-each-ref');
  const lsBefore = git(w.root, 'ls-remote', 'origin');
  for (const answer of [JSON.stringify([githubPull(41)]), '[]']) { stub.answer(answer); prProbe(w, stub); }
  stub.fail(1); prProbe(w, stub);
  const calls = stub.calls();
  assert.equal(calls.length, 3);
  for (const c of calls) {
    assert.ok(c.startsWith('pr list '), c);
    assert.ok(c.includes(`--head ${BRANCH}`), c);
    assert.ok(!/\b(create|edit|merge|close|comment)\b/.test(c), c);
  }
  assert.equal(git(w.origin, 'for-each-ref'), refsBefore);
  assert.equal(git(w.root, 'ls-remote', 'origin'), lsBefore);
});

test('TEST-3155 closed and flushed come from the real ledgers; no focus gives not_applicable', () => {
  const ev = (o) => `${JSON.stringify({ ts: '2026-10-30T00:00:00Z', ...o })}\n`;
  const closeLine = ev({ event: 'work_item_closed', ref: REF, payload: {} });
  const reopenLine = ev({ event: 'doc_lifecycle', ref: REF, payload: { from: 'done', to: 'implementing' } });
  const effects = (w) => JSON.parse(probe(w, '--json').stdout).effects;

  assert.equal(effects(world({ ...focusOpts(), events: closeLine })).closed.state, 'done');
  assert.equal(effects(world({ ...focusOpts(), events: closeLine + reopenLine })).closed.state, 'not_done');
  assert.equal(effects(world({ ...focusOpts(), events: reopenLine + closeLine })).closed.state, 'done');
  assert.equal(effects(world(focusOpts())).closed.state, 'not_done');

  const flushRecord = `${JSON.stringify({ ref_id: REF, date_utc: '2026-10-30', title: 'demo' })}\n`;
  assert.equal(effects(world({ ...focusOpts(), metrics: flushRecord })).flushed.state, 'done');
  assert.equal(effects(world(focusOpts())).flushed.state, 'not_done');

  const none = effects(world({ noFocus: true }));
  assert.equal(none.closed.state, 'not_applicable');
  assert.equal(none.flushed.state, 'not_applicable');
});

const shipInput = () => {
  const t = fs.readFileSync(path.join(REPO, '.aai', 'SKILL_SHIP.prompt.md'), 'utf8');
  return t.slice(t.indexOf('\nINPUT'), t.indexOf('`no roadmap`'));
};

// The resume rule is one clause per probe `resume:` verdict; each clause runs to the next marker.
const MARKERS = ['`resume: merge pr=<n>`', '`resume: pr_step5 ref=<slug>`', '`resume: pr_lookup_retry ref=<slug>`', '`resume: loop`', '`resume: none`'];
const clauses = () => {
  const flat = shipInput().replace(/\s+/g, ' ');
  const at = MARKERS.map((m) => flat.indexOf(m));
  assert.ok(at.every((i) => i >= 0) && at.every((v, i) => i === 0 || v > at[i - 1]), `SKILL_SHIP INPUT must name the five resume markers in order: ${at}`);
  return MARKERS.map((m, i) => flat.slice(at[i], i + 1 < at.length ? at[i + 1] : flat.length));
};

test('TEST-3159 an invalid STATE reports ref_id null with blocker state_invalid, and SHIP INPUT stops on it before ride-select', () => {
  const bad = json(world({ ...focusOpts(), dupKey: true }));
  assert.equal(bad.ref_id, null);
  assert.equal(bad.blocker.kind, 'state_invalid');
  const none = json(world({ noFocus: true }));
  assert.equal(none.ref_id, null);
  assert.notEqual(none.blocker.kind, 'state_invalid');

  const input = shipInput();
  assert.ok(input.includes('state_invalid'), 'SKILL_SHIP INPUT must name blocker kind state_invalid');
  assert.ok(/STOP/.test(input.slice(input.indexOf('state_invalid'))), 'SKILL_SHIP INPUT must STOP on state_invalid');
});

const closeLineOf = (ref) => `${JSON.stringify({ ts: '2026-10-30T00:00:00Z', event: 'work_item_closed', ref, payload: {} })}\n`;
const reopenLineOf = (ref) => `${JSON.stringify({ ts: '2026-10-30T01:00:00Z', event: 'doc_lifecycle', ref, payload: { from: 'done', to: 'implementing' } })}\n`;
const resumeOf = (w, branch, env) => {
  const args = ['probe', '--state', w.statePath, '--root', w.root];
  const text = run('node', [SCRIPT, ...args], w.root, env ?? defaultGhEnv());
  assert.equal(text.status, 0, text.stderr);
  const jsn = run('node', [SCRIPT, ...args, '--json'], w.root, env ?? defaultGhEnv());
  const line = text.stdout.split('\n').find((l) => l.startsWith('resume: '));
  assert.ok(line, `probe must print a resume: line:\n${text.stdout}`);
  assert.equal(JSON.parse(jsn.stdout).resume, line.slice('resume: '.length), 'json resume key equals the text line');
  assert.equal(text.stdout.trimEnd().split('\n').pop(), line, 'resume: is the last probe line');
  return line;
};

test('TEST-3160 only an unclosed focus resumes the loop; a closed ride never reaches RUN step 2, and SHIP INPUT binds RUN step 2 to the loop verdict alone', () => {
  const inFlight = clonedWorld(focusOpts(), { branch: 'feat/demo' });
  assert.equal(resumeOf(inFlight), 'resume: loop');
  const closed = clonedWorld({ ...focusOpts(), events: closeLineOf(REF) }, { push: false, branch: 'feat/demo' });
  assert.notEqual(resumeOf(closed), 'resume: loop');
  const reopened = clonedWorld({ ...focusOpts(), events: closeLineOf(REF) + reopenLineOf(REF) }, { branch: 'feat/demo' });
  assert.equal(resumeOf(reopened), 'resume: loop', 'a close superseded by a reopen is an in-flight ride');

  const flat = shipInput().replace(/\s+/g, ' ');
  assert.equal(flat.split('RUN step 2').length - 1, 1, 'RUN step 2 is named exactly once in INPUT');
  const [, , , loop] = clauses();
  assert.ok(loop.includes('RUN step 2'), `the resume: loop clause must name RUN step 2: ${loop}`);
});

test('TEST-3161 the probe derives one resume verdict: merge, pr_step5, loop or none', () => {
  // A fresh feature branch with no ride and no commits (the validator repro): ride-select path.
  const fresh = clonedWorld({ noFocus: true }, { push: false, branch: 'feat/new-idea' });
  assert.equal(resumeOf(fresh), 'resume: none');
  // A feature branch whose only close event belongs to another ref.
  const other = clonedWorld({ noFocus: true, events: closeLineOf(REF) }, { push: false, branch: 'feat/other' });
  assert.equal(resumeOf(other), 'resume: none');
  // The base branch never resumes, even when a close event carries its name.
  const onMain = world({ noFocus: true, events: closeLineOf('main') });
  assert.equal(resumeOf(onMain), 'resume: none');
  // A close superseded by a reopen no longer proves a closed ride.
  const reopened = clonedWorld({ noFocus: true, events: closeLineOf(REF) + reopenLineOf(REF) }, { push: false, branch: 'feat/demo' });
  assert.equal(resumeOf(reopened), 'resume: none');
  // An invalid STATE resumes nothing (SHIP stops on blocker state_invalid first).
  assert.equal(resumeOf(world({ ...focusOpts(), dupKey: true })), 'resume: none');

  // Focus cleared by the close ceremony, nothing pushed: the ref comes from the close event for this branch.
  const cleared = clonedWorld({ noFocus: true, events: closeLineOf('spec-demo') + closeLineOf(REF) }, { push: false, branch: 'feat/demo' });
  assert.equal(resumeOf(cleared), `resume: pr_step5 ref=${REF}`);
  // Pushed behind a local commit is still not pushed at head.
  const behind = clonedWorld({ noFocus: true, events: closeLineOf(REF) }, { branch: 'feat/demo' });
  write(path.join(behind.root, 'extra.txt'), 'x\n');
  git(behind.root, 'add', '-A');
  git(behind.root, 'commit', '-q', '-m', 'ahead');
  assert.equal(resumeOf(behind), `resume: pr_step5 ref=${REF}`);
  // Focus still set and closed, no push: the focus ref.
  const focused = clonedWorld({ ...focusOpts(), events: closeLineOf(REF) }, { push: false, branch: 'feat/x' });
  assert.equal(resumeOf(focused), `resume: pr_step5 ref=${REF}`);

  // Pushed and an open PR: merge, naming the listed number, with focus cleared or still set.
  for (const o of [{ noFocus: true, events: closeLineOf(REF) }, { ...focusOpts(), events: closeLineOf(REF) }]) {
    const w = clonedWorld(o, { branch: 'feat/demo' });
    write(path.join(w.root, 'docs/ai/pr-config.yaml'), 'platform: github\n');
    const stub = ghStub();
    stub.answer(JSON.stringify([githubPull(520, 'feat/demo')]));
    assert.equal(resumeOf(w, null, stub.env), 'resume: merge pr=520');
    stub.answer('[]');
    assert.equal(resumeOf(w, null, stub.env), `resume: pr_step5 ref=${REF}`, 'no open PR: finish the PR');
  }
});

test('TEST-3162 SHIP INPUT binds each resume verdict to its own action, and the old non-base heuristic is gone', () => {
  const resumeClauses = clauses();
  assert.equal(resumeClauses.length, 5, 'all five ordered resume clauses must be independently tested');
  const [merge, step5, retry, loop, none] = resumeClauses;
  assert.ok(merge.includes('STOP') && merge.includes('`/aai-merge <n>`'), `merge clause: ${merge}`);
  assert.ok(!/SKILL_PR|RUN step 2|ride-select/.test(merge), `merge clause must not resume anything: ${merge}`);
  assert.ok(step5.includes('SKILL_PR') && step5.includes('PRECONDITIONS') && step5.includes('set-focus') && step5.includes('step 5'), `pr_step5 clause keeps the step 0 gate and names step 5: ${step5}`);
  assert.ok(!/RUN step 2|ride-select/.test(step5), `pr_step5 clause must not start the loop: ${step5}`);
  assert.match(retry, /^`resume: pr_lookup_retry ref=<slug>`[^]*retry/i);
  assert.match(retry, /reason and `\/aai-ship` to retry this ref/);
  assert.match(retry, /Never create while unknown, never run ride-select or intake/);
  assert.ok(loop.includes('RUN step 2') && !/SKILL_PR|ride-select\.mjs/.test(loop), `loop clause: ${loop}`);
  assert.ok(none.includes('ride-select.mjs show'), `none clause: ${none}`);
  const flat = shipInput().replace(/\s+/g, ' ');
  assert.ok(flat.includes('`node .aai/scripts/ride-status.mjs probe --retry-unknown`'), 'INPUT runs the probe for the resume: line');
  assert.ok(!flat.includes('non-base') && !flat.includes('pushed: not_done'), 'the prose heuristic is replaced by the resume: line');
});

test('TEST-3163 resume verdict hazards: a detached unclosed ride loops, merge needs a pushed head, an unknown PR list never claims a merge', () => {
  // B1: focus set and not closed on a detached HEAD is a ride in flight.
  const detached = clonedWorld(focusOpts(), { branch: 'feat/demo' });
  git(detached.root, 'checkout', '-q', '--detach');
  assert.equal(resumeOf(detached), 'resume: loop');
  // A detached HEAD with a closed focus or a cleared focus still resumes nothing.
  const detachedClosed = clonedWorld({ ...focusOpts(), events: closeLineOf(REF) }, { branch: 'feat/demo' });
  git(detachedClosed.root, 'checkout', '-q', '--detach');
  assert.equal(resumeOf(detachedClosed), 'resume: none');

  // B2: an open PR whose head is behind the local branch is finished by step 5 (push, skip the create).
  const ahead = clonedWorld({ noFocus: true, events: closeLineOf(REF) }, { branch: 'feat/demo' });
  write(path.join(ahead.root, 'docs/ai/pr-config.yaml'), 'platform: github\n');
  write(path.join(ahead.root, 'extra.txt'), 'x\n');
  git(ahead.root, 'add', '-A');
  git(ahead.root, 'commit', '-q', '-m', 'ahead');
  const stub = ghStub();
  stub.answer(JSON.stringify([githubPull(520, 'feat/demo')]));
  assert.equal(resumeOf(ahead, null, stub.env), `resume: pr_step5 ref=${REF}`);
  git(ahead.root, 'push', '-q', 'origin', 'feat/demo');
  assert.equal(resumeOf(ahead, null, stub.env), 'resume: merge pr=520');

  // NB-4: a failed provider read stays retryable when the local branch moves.
  stub.fail(1);
  assert.equal(resumeOf(ahead, null, stub.env), 'resume: pr_lookup_retry ref=demo');
  write(path.join(ahead.root, 'more.txt'), 'y\n');
  git(ahead.root, 'add', '-A');
  git(ahead.root, 'commit', '-q', '-m', 'ahead again');
  assert.equal(resumeOf(ahead, null, stub.env), 'resume: pr_lookup_retry ref=demo');
});

test('TEST-3164 the pr_step5 clause says where set-focus gets its flags and keeps the release-notes check', () => {
  const [, step5] = clauses();
  assert.ok(/--type/.test(step5) && /--path/.test(step5), `set-focus source of --type and --path: ${step5}`);
  assert.ok(/resume at step 5/i.test(step5) && /release-notes/i.test(step5), `clause must resume the existing commit and check its release notes: ${step5}`);
});

// codex-ship-operator-experience: prompt contracts are not client UI evidence.
const prompt = (name) => fs.readFileSync(path.join(REPO, '.aai', name + '.prompt.md'), 'utf8');
test('TEST-5101 native question surface and identical numbered fallback', () => {
  for (const name of ['SKILL_SHIP', 'SKILL_HITL', 'SKILL_MERGE']) {
    const text = prompt(name) + fs.readFileSync(path.join(REPO,'.aai/ROLE_COMMON.md'),'utf8');
    assert.match(text, /request_user_input_async/);
    assert.match(text, /request_user_input.*Plan/);
    assert.match(text, /identical numbered options/);
    assert.match(text, /2–3.*recommended.*first/);
  }
});
test('TEST-5102 decision artifact binds explicit answer once and fails closed', () => {
  for (const name of ['SKILL_SHIP', 'SKILL_HITL', 'SKILL_MERGE']) {
    const text = prompt(name) + fs.readFileSync(path.join(REPO,'.aai/ROLE_COMMON.md'),'utf8');
    for (const term of ['current ref', 'question', 'applied once', 'blank answer refuses', 'stale', 'ambiguous']) assert.ok(text.includes(term), name + ': ' + term);
    assert.match(text, /PR.*head/);
  }
});
test('TEST-5103 a closed ride survives an unknown lookup whether the remote branch is current or behind', () => {
  for (const focused of [false, true]) {
    const w = clonedWorld({ ...(focused ? focusOpts() : { noFocus: true }), events: closeLineOf(REF) }, { branch: 'feat/demo' });
    write(path.join(w.root, 'docs/ai/pr-config.yaml'), 'platform: github\n');
    const stub = ghStub(); stub.fail(1);
    assert.equal(resumeOf(w, null, stub.env), 'resume: pr_lookup_retry ref=demo');
    stub.answer(JSON.stringify([githubPull(520, 'feat/demo')]));
    assert.equal(resumeOf(w, null, stub.env), 'resume: merge pr=520');

    git(w.root, 'commit', '-q', '--allow-empty', '-m', 'newer local close commit');
    stub.fail(1);
    assert.equal(resumeOf(w, null, stub.env), 'resume: pr_lookup_retry ref=demo', 'unpublished HEAD does not prove PR absence');
    stub.answer(JSON.stringify([githubPull(520, 'feat/demo')]));
    assert.equal(resumeOf(w, null, stub.env), 'resume: pr_step5 ref=demo', 'a known open PR with an older head needs the push path');
  }
});
test('TEST-5103 unrecorded generic GitLab resumes without a provider call while GitHub and Azure fail closed', () => {
  const w = clonedWorld({ noFocus: true, events: closeLineOf(REF) }, { branch: 'feat/demo' });
  const stub = ghStub(); stub.fail(1);
  const bin = path.join(stub.dir, 'bin');
  fs.copyFileSync(path.join(bin, 'gh'), path.join(bin, 'az'));
  write(path.join(bin, 'git'), '#!/bin/sh\n'
    + 'if [ "$1" = ls-remote ]; then shift 2; exec "$AAI_FIXTURE_GIT" ls-remote "$AAI_FIXTURE_ORIGIN" "$@"; fi\n'
    + 'exec "$AAI_FIXTURE_GIT" "$@"\n');
  fs.chmodSync(path.join(bin, 'git'), 0o755);
  const located = run('sh', ['-c', 'command -v git'], w.root);
  assert.equal(located.status, 0, located.stderr);
  const env = { ...stub.env, AAI_FIXTURE_GIT: located.stdout.trim(), AAI_FIXTURE_ORIGIN: w.origin };
  const lookup = (origin, recorded) => {
    git(w.root, 'remote', 'set-url', 'origin', origin);
    if (recorded) write(path.join(w.root, 'docs/ai/pr-config.yaml'), `platform: ${recorded}\n`);
    const result = run('node', [SCRIPT, 'probe', '--retry-unknown', '--json', '--root', w.root], w.root, env);
    assert.equal(result.status, 0, result.stderr);
    return JSON.parse(result.stdout);
  };
  for (const pushed of ['done', 'not_done']) {
    if (pushed === 'not_done') git(w.root, 'commit', '-q', '--allow-empty', '-m', 'unpublished close commit');
    const generic = lookup('https://gitlab.example.invalid/team/project.git');
    assert.equal(generic.effects.pushed.state, pushed);
    assert.equal(generic.resume, 'pr_step5 ref=demo');
    assert.equal(generic.effects.pr_open.state, 'skipped');
    assert.deepEqual(stub.calls(), [], 'generic Git must skip before invoking a provider CLI');
  }

  for (const [origin, recorded, argv] of [
    ['https://github.com/team/project.git', null, /^pr list /],
    ['https://dev.azure.com/team/project/_git/repo', null, /^repos show /],
    ['https://gitlab.example.invalid/team/project.git', 'github', null],
    ['https://gitlab.example.invalid/team/project.git', 'azure', null],
  ]) {
    const before = stub.calls().length;
    const provider = lookup(origin, recorded);
    assert.equal(provider.resume, 'pr_lookup_retry ref=demo');
    assert.equal(provider.effects.pr_open.state, 'unknown');
    const calls = stub.calls().slice(before);
    assert.equal(calls.length, argv ? 2 : 0);
    for (const call of calls) assert.match(call, argv);
  }
});
test('TEST-5104 ship retry executes only same-branch read-only lookups with an unpublished close commit', () => {
  const w = clonedWorld({ noFocus: true }, { branch: 'feat/demo' });
  write(path.join(w.root, 'docs/ai/EVENTS.jsonl'), closeLineOf(REF));
  git(w.root, 'add', 'docs/ai/EVENTS.jsonl');
  git(w.root, 'commit', '-q', '-m', 'close ride locally');
  write(path.join(w.root, 'docs/ai/pr-config.yaml'), 'platform: github\n');
  write(path.join(w.root, 'docs/ai/roadmap.yaml'), 'sentinel: do not select a new ride\n');
  const text = prompt('SKILL_SHIP');
  const command = text.match(/`node (\.aai\/scripts\/ride-status\.mjs) (probe --retry-unknown)`/);
  assert.ok(command, 'normal ship must invoke the deterministic retry command');
  assert.ok(text.indexOf(command[0]) < text.indexOf('ride-select.mjs show'));
  const stub = ghStub();
  write(path.join(stub.dir, 'bin/gh'), `#!/bin/sh
printf '%s\\n' "$*" >> "$GH_STUB_DIR/argv.log"
n=$(wc -l < "$GH_STUB_DIR/argv.log" | tr -d ' ')
if [ "$n" = 1 ] || [ -f "$GH_STUB_DIR/rc" ]; then exit 1; fi
cat "$GH_STUB_DIR/answer.json"
`);
  const files = ['docs/ai/STATE.yaml', 'docs/ai/EVENTS.jsonl', 'docs/ai/roadmap.yaml'];
  const before = files.map(f => sha(path.join(w.root, f)));
  const head = git(w.root, 'rev-parse', 'HEAD');
  const refs = git(w.root, 'show-ref');
  const remoteRef = git(w.root, 'ls-remote', 'origin', 'refs/heads/feat/demo');
  assert.notEqual(remoteRef.split('\t')[0], head.trim());
  const execute = () => {
    const r = run('node', [SCRIPT, ...command[2].split(' '), '--json', '--root', w.root], w.root, stub.env);
    assert.equal(r.status, 0, r.stderr);
    const value = JSON.parse(r.stdout);
    assert.equal(value.branch, 'feat/demo');
    assert.equal(value.effects.pushed.state, 'not_done');
    assert.deepEqual(Object.keys(value).sort(), ['branch', 'effects', 'ref_id', 'resume']);
    assert.equal(git(w.root, 'rev-parse', 'HEAD'), head);
    assert.equal(git(w.root, 'show-ref'), refs);
    assert.equal(git(w.root, 'ls-remote', 'origin', 'refs/heads/feat/demo'), remoteRef);
    assert.deepEqual(files.map(f => sha(path.join(w.root, f))), before);
    assert.ok(stub.calls().every(c => c.startsWith('pr list ') && c.includes('--head feat/demo')), stub.calls().join('\n'));
    return value;
  };
  // One initial unknown followed by an actual provider response in the SAME command.
  for (const [answer, expectedState, prs] of [
    [JSON.stringify([githubPull(520, 'feat/demo')]), 'done', [520]],
    ['[]', 'not_done', []],
  ]) {
    fs.rmSync(path.join(stub.dir, 'argv.log'), { force: true }); stub.answer(answer);
    const recovered = execute();
    assert.equal(recovered.resume, 'pr_step5 ref=demo');
    assert.equal(recovered.effects.pr_open.state, expectedState);
    assert.deepEqual(recovered.effects.pr_open.prs, prs);
    assert.equal(stub.calls().length, 2);
  }
  fs.rmSync(path.join(stub.dir, 'argv.log'), { force: true }); stub.fail(1);
  const unknown = execute();
  assert.equal(unknown.resume, 'pr_lookup_retry ref=demo');
  assert.equal(unknown.effects.pr_open.state, 'unknown'); assert.equal(stub.calls().length, 2);
  // A successful initial lookup has no retry fee.
  stub.answer(JSON.stringify([githubPull(520, 'feat/demo')]));
  assert.equal(execute().effects.pr_open.state, 'done');
  assert.equal(stub.calls().length, 3);
});
test('TEST-5104 standalone PR step 5 stops on unknown before push or create', () => {
  const text = prompt('SKILL_PR');
  const step = text.split('5. PLATFORM GATE + PUSH + PR:', 2)[1].split('5b. ', 1)[0];
  const command = step.indexOf('`node .aai/scripts/ride-status.mjs probe --retry-unknown`');
  const guard = step.indexOf('`pr_open: unknown`');
  const push = step.indexOf('; <pin-guard> && git push -u origin <branch>; ');
  const create = step.indexOf('`node .aai/scripts/platform.mjs pr-create');
  assert.ok(command >= 0 && command < guard && guard < push && push < create,
    'Step 5 must retry and then guard before any push or provider create');
  assert.match(step.slice(guard, push), /`pr_open: unknown`[^]*?STOP[^]*?before[^]*?push[^]*?create/);
  assert.match(step.slice(command, push), /`pr_open: done`[^]*?reuse the verified PR/);
  assert.match(step.slice(command, push), /`pr_open: skipped`[^]*?GENERIC MODE/);
});
test('TEST-5107 actual merge checkpoint is exactly three lines with detailed evidence elsewhere', () => {
  const ship = prompt('SKILL_SHIP');
  const section = ship.split('6. MERGE CHECKPOINT', 2)[1].split('STRICT RULES', 1)[0];
  const checkpoint = section.match(/```text\n([\s\S]*?)\n   ```/);
  assert.ok(checkpoint, 'the actual checkpoint must have a concrete template');
  const lines = checkpoint[1].split('\n').map(l => l.trim());
  assert.equal(lines.length, 3);
  assert.match(lines[0], /^Verified:.*<ref_id>.*<outcome>.*<PR URL>/);
  assert.match(lines[1], /^Now:/); assert.match(lines[2], /^Operator needed:/);
  assert.match(lines[2], /aai-merge/);
  const details = section.slice(0, section.indexOf('```text'));
  for (const field of ['PR body', 'diff stat', 'branch name', 'validation report path', 'review verdict path', 'product doc path', 'ride gate:', 'roadmap:', 'signs on merge:', 'merge authority']) assert.ok(details.includes(field), field);
  assert.doesNotMatch(ship, /Report the same summary|present exactly:\n\s+- scope/);
  assert.match(section, /only.*three.line checkpoint/s);
  const common = fs.readFileSync(path.join(REPO,'.aai/ROLE_COMMON.md'),'utf8');
  assert.match(common, /at most three.*lines/); assert.match(common, /Continue.*executable/s);
  for (const label of ['Verified:', 'Now:', 'Operator needed:']) assert.ok(common.includes(label), label);
});
test('TEST-5108 ride-status usage advertises the Stop context command', () => {
  const help = run('node', [SCRIPT, '--help'], REPO);
  assert.equal(help.status, 2);
  assert.match(help.stderr, /^       ride-status stop --context <path> \[--state <path>\] \[--root <dir>\]$/m);
});
test('TEST-5108 Codex Stop continues when the event cwd reaches the root through a symlink', () => {
  const w = world({phase:'implementation',status:'in_progress',strategy:'tdd'});
  const link = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'ride-status-link-')), 'project');
  roots.push(path.dirname(link));
  fs.symlinkSync(fs.realpathSync(w.root), link, 'dir');
  const hook = path.join(REPO,'.aai/scripts/codex-hook.mjs');
  const invoke = (args, event) => { const p=spawnSync(process.execPath,[hook,...args],{cwd:link,encoding:'utf8',input:event ? JSON.stringify(event):undefined,env:cleanEnv(defaultGhEnv())}); assert.equal(p.status,0,p.stderr); assert.equal(p.stderr,''); return p.stdout.trim(); };
  const e={hook_event_name:'UserPromptSubmit',session_id:'s1',turn_id:'t1',cwd:link,prompt:'$aai-ship',permission_mode:'default'};
  assert.match(invoke([],e),/additionalContext/); invoke(['ready','s1','t1']);
  const stop={...e,hook_event_name:'Stop',stop_hook_active:false}; delete stop.prompt;
  const out = invoke([],stop); assert.notEqual(out,'','a symlinked cwd must not yield as cwd_mismatch');
  assert.equal(JSON.parse(out).decision,'block');
  const claim = path.join(fs.realpathSync(w.root),'.git/aai/codex-stop','turn-'+crypto.createHash('sha256').update('s1\0t1').digest('hex')+'.json.consumed');
  for (const cwd of [path.dirname(link), path.join(link,'missing')]) {
    const p = spawnSync(process.execPath,[SCRIPT,'stop','--root',link,'--context',claim,'--json'],{cwd:link,encoding:'utf8',input:JSON.stringify({...stop,cwd}),env:cleanEnv(defaultGhEnv())});
    assert.equal(JSON.parse(p.stdout).reason,'cwd_mismatch',`foreign cwd ${JSON.stringify(cwd)} still yields`);
  }
});
test('TEST-5108 actual Codex hook payload arms one turn and fails closed', () => {
  const w = world({phase:'implementation',status:'in_progress',strategy:'tdd'});
  const hook = path.join(REPO,'.aai/scripts/codex-hook.mjs');
  const invoke = (args, event) => { const p=spawnSync(process.execPath,[hook,...args],{cwd:w.root,encoding:'utf8',input:event ? JSON.stringify(event):undefined,env:cleanEnv(defaultGhEnv())}); assert.equal(p.status,0,p.stderr); return p.stdout.trim(); };
  const e={hook_event_name:'UserPromptSubmit',session_id:'s1',turn_id:'t1',cwd:w.root,prompt:'$aai-ship',permission_mode:'default'};
  const stop={...e,hook_event_name:'Stop',stop_hook_active:false}; delete stop.prompt;
  const before=sha(w.statePath);
  assert.equal(invoke([],stop),'','off by default');
  const unarmed = spawnSync(process.execPath,[hook],{cwd:w.root,encoding:'utf8',input:JSON.stringify(stop),env:cleanEnv(defaultGhEnv())});
  assert.equal(unarmed.stdout,''); assert.equal(unarmed.stderr,'','ordinary unarmed Stop stays silent');
  assert.match(invoke([],e),/additionalContext/);
  assert.equal(invoke([],stop),'','unready yields and consumes turn');
  invoke(['ready','s1','t1']); assert.equal(invoke([],stop),'','consumed turn never revives');
  const arm=(turn,patch={})=>{e.turn_id=turn;stop.turn_id=turn;invoke([],{...e,...patch});invoke(['ready','s1',turn]);};
  arm('t2'); const result=JSON.parse(invoke([],stop)); assert.equal(result.decision,'block'); assert.match(result.reason,/\.aai\/.*prompt\.md/);
  assert.equal(invoke([],stop),'','duplicate Stop yields');
  arm('t3'); assert.equal(invoke([],{...stop,stop_hook_active:true}),'','client continuation yields');
  arm('interrupt'); invoke([],{...stop,hook_event_name:'Interrupt'}); assert.equal(invoke([],stop),'','explicit interrupt disarms');
  arm('t4'); assert.equal(invoke([],{...stop,permission_mode:'plan'}),'','plan mode yields');
  arm('t5'); invoke(['disarm','s1','t5']); assert.equal(invoke([],stop),'','inflight/decision disarm yields');
  for(const promptText of ['status','stop','please explain /aai-ship','']) { arm('negative-'+promptText,{prompt:promptText});assert.equal(invoke([],stop),'','fresh user intent revokes permission'); }
  arm('t6'); assert.equal(invoke([],{...stop,session_id:'other'}),'','other session');
  assert.equal(invoke([],{...stop,cwd:path.dirname(w.root)}),'','other cwd');
  arm('t7'); write(w.statePath,stateText({human:{required:true,question:'choose'}})); assert.equal(invoke([],stop),'','parked decision');
  write(w.statePath,stateText({noFocus:true})); arm('t8'); assert.equal(invoke([],stop),'','completed checkpoint');
  write(w.statePath,'broken: ['); arm('t9'); assert.equal(invoke([],stop),'','invalid state');
  const sidecars = path.join(w.root, '.git/aai/codex-stop');
  const fileFor = turn => path.join(sidecars, 'turn-' + crypto.createHash('sha256').update('s1\0' + turn).digest('hex') + '.json');
  write(w.statePath,stateText({noFocus:true}));
  const count = fs.readdirSync(sidecars).length;
  for (let i=0; i<5; i++) invoke([], {...e,turn_id:'idle-'+i});
  assert.equal(fs.readdirSync(sidecars).length, count, 'no active ride writes no sidecars');
  write(w.statePath,stateText({phase:'implementation',status:'in_progress',strategy:'tdd'}));
  arm('fresh');
  const old = new Date(Date.now() - 2*86400000), future = new Date(Date.now() + 2*86400000);
  for (const [name, time] of [['turn-old.json', old], ['turn-old.json.consumed', old], ['turn-old.json.tmp.1', old], ['turn-future.json', future]]) {
    write(path.join(sidecars,name),'{}'); fs.utimesSync(path.join(sidecars,name),time,time);
  }
  write(path.join(sidecars,'unowned.json'),'sentinel'); fs.utimesSync(path.join(sidecars,'unowned.json'),old,old);
  invoke([], {...e,turn_id:'gc'});
  assert.equal(fs.readFileSync(path.join(sidecars,'unowned.json'),'utf8'),'sentinel','GC touches only owned prefix');
  for (const name of ['turn-old.json','turn-old.json.consumed','turn-old.json.tmp.1','turn-future.json']) assert.equal(fs.existsSync(path.join(sidecars,name)),false,name);
  assert.equal(fs.existsSync(fileFor('fresh')),true,'fresh contexts survive cleanup');
  const stale = JSON.parse(fs.readFileSync(fileFor('fresh'),'utf8')); stale.created_at_ms=old.getTime(); write(fileFor('fresh'),JSON.stringify(stale));
  assert.equal(invoke([], {...stop,turn_id:'fresh'}),'','old context yields even with a fresh mtime');
  const direct = run('node',[SCRIPT,'stop','--root',w.root,'--context',fileFor('fresh'),'--json'],w.root,defaultGhEnv());
  assert.equal(JSON.parse(direct.stdout).reason,'context_stale','read-only Stop path enforces expiry');
  arm('corrupt'); write(fileFor('corrupt'),'{');
  const corrupt = spawnSync(process.execPath,[hook],{cwd:w.root,encoding:'utf8',input:JSON.stringify({...stop,turn_id:'corrupt'}),env:cleanEnv(defaultGhEnv())});
  assert.equal(corrupt.stdout,''); assert.match(corrupt.stderr,/corrupt/,'corrupt context degrades loudly');
  arm('portable');
  const portable = spawnSync(process.execPath,[hook],{cwd:w.root,encoding:'utf8',input:JSON.stringify({...stop,turn_id:'portable'}),env:cleanEnv({...defaultGhEnv(),AAI_RUNTIME_FILE_NO_HARDLINK:'1'})});
  assert.equal(JSON.parse(portable.stdout).decision,'block','portable exclusive claim');
  assert.equal(invoke([], {...stop,turn_id:'portable'}),'','portable claim also consumed once');
  write(w.statePath,stateText({phase:'implementation',status:'in_progress',strategy:'tdd'})); assert.equal(sha(w.statePath),before,'hook leaves STATE unchanged');
});
test('TEST-5109 full sweep binds a detached proof commit before invocation', () => {
  const text = prompt('VALIDATION').split('c2) SUITE SCOPE PER ROUND.', 2)[1].split('TWO ROUNDS MAX', 1)[0];
  const isolation = text.indexOf('temporary detached checkout');
  const scope = text.indexOf('explicit scope');
  const checkpoint = text.indexOf('scoped_test_commit');
  const head = text.indexOf('git rev-parse HEAD');
  const sweep = text.indexOf('bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh');
  const event = text.indexOf('--event full_sweep');
  assert.ok(0 <= isolation && isolation < scope && scope < checkpoint && checkpoint < head && head < sweep && sweep < event,
    'explicitly staged scope and exact HEAD must come from an isolated checkout before the sweep and event');
  assert.match(text, /Never commit on the\s+publication\s+branch or push the proof/);
  assert.match(text, /40-hex/);
  assert.match(text, /round-budget\.mjs sweep-plan/);
  assert.match(text, /tested.input.*gate/);
  assert.match(text, /changed tested input.*invalidates/);
});
test('TEST-5109 detached proof preserves publication HEAD and binds real sweep gates', async () => {
  const { readEvents, sweepPlan } = await import(pathToFileURL(path.join(REPO, '.aai/scripts/round-budget.mjs')).href);
  const { isStaleHeadSafeDelta } = await import(pathToFileURL(path.join(REPO, '.aai/scripts/lib/pr-sweep.mjs')).href);
  const w = world({ noFocus: true });
  const framework = 'tests/skills/test-framework.sh';
  const suite = 'tests/skills/suite-body.sh';
  const eventsPath = 'docs/ai/EVENTS.jsonl';
  write(path.join(w.root, framework), '#!/bin/sh\ngit rev-parse HEAD\n');
  git(w.root, 'add', framework);
  git(w.root, 'commit', '-qm', 'fixture sweep command');
  const publicationHead = git(w.root, 'rev-parse', 'HEAD').trim();
  const publicationBranch = git(w.root, 'symbolic-ref', 'HEAD');
  write(path.join(w.root, suite), 'echo tested\n');
  write(path.join(w.root, 'unrelated.txt'), 'exclude from proof\n');
  git(w.root, 'add', 'unrelated.txt');
  const publicationStatus = git(w.root, 'status', '--porcelain');

  const checkout = fs.mkdtempSync(path.join(os.tmpdir(), 'ride-sweep-proof-'));
  roots.push(checkout);
  git(w.root, 'worktree', 'add', '-q', '--detach', checkout, publicationHead);
  try {
    assert.equal(run('git', ['symbolic-ref', '-q', 'HEAD'], checkout).status, 1);
    write(path.join(checkout, suite), fs.readFileSync(path.join(w.root, suite)));
    git(checkout, 'add', suite);
    assert.equal(git(checkout, 'diff', '--cached', '--name-only').trim(), suite);
    git(checkout, 'commit', '-qm', 'scoped immutable test commit');
    assert.equal(git(checkout, 'status', '--porcelain'), '');
    const head = git(checkout, 'rev-parse', 'HEAD').trim();
    assert.match(head, /^[a-f0-9]{40}$/);
    assert.notEqual(head, publicationHead);
    const sweep = run('bash', [path.join(REPO, '.aai/scripts/aai-run-tests.sh'), 'bash', framework], checkout);
    assert.equal(sweep.status, 0, sweep.stderr);
    assert.ok(sweep.stdout.split('\n').includes(head), sweep.stdout);
    const append = path.join(REPO, '.aai/scripts/append-event.mjs');
    const event = run('node', [append, '--event', 'full_sweep', '--ref', REF, '--head', head,
      '--rc', String(sweep.status), '--run-id', 'test-fixture'], checkout);
    assert.equal(event.status, 0, event.stderr);
    const events = readEvents(path.join(checkout, eventsPath)).events;
    assert.equal(events.at(-1).payload.head, head);
    assert.equal(sweepPlan(events, REF, checkout).kind, 'reuse');
    assert.equal(sweepPlan(events, REF, w.root).reason, 'not-ancestor');

    git(checkout, 'add', eventsPath);
    git(checkout, 'commit', '-qm', 'close ledger only');
    const closeHead = git(checkout, 'rev-parse', 'HEAD').trim();
    assert.equal(sweepPlan(events, REF, checkout).kind, 'reuse');
    assert.equal(isStaleHeadSafeDelta(checkout, head, closeHead), true);
    write(path.join(checkout, suite), 'echo changed\n');
    git(checkout, 'add', suite);
    git(checkout, 'commit', '-qm', 'changed tested input');
    const changedHead = git(checkout, 'rev-parse', 'HEAD').trim();
    assert.equal(isStaleHeadSafeDelta(checkout, head, changedHead), false);
    const changedSource = '.aai/scripts/tested.mjs';
    write(path.join(checkout, changedSource), 'export {};\n');
    git(checkout, 'add', changedSource);
    git(checkout, 'commit', '-qm', 'changed source input');
    assert.equal(sweepPlan(events, REF, checkout).reason, 'code-delta');
    assert.equal(git(w.root, 'rev-parse', 'HEAD').trim(), publicationHead);
    assert.equal(git(w.root, 'symbolic-ref', 'HEAD'), publicationBranch);
    assert.equal(git(w.root, 'status', '--porcelain'), publicationStatus);
  } finally {
    git(w.root, 'worktree', 'remove', checkout);
  }
});
test('TEST-5110 prompt additions measured once in ledger and pin bumped', () => {
  const ledger = fs.readFileSync(path.join(REPO,'tests/skills/lib/prompt-diet-ledger.sh'),'utf8');
  assert.match(ledger, /JUSTIFIED_ADDITIONS\+=\( "[0-9]+ codex-ship-operator-experience /);
  const suite=fs.readFileSync(path.join(REPO,'tests/skills/test-aai-prompt-diet.sh'),'utf8');
  assert.ok(Number(suite.match(/local want_growth=([0-9]+)/)[1]) > 69585);
});
