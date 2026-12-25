// pr-timing.test.mjs — spec-pr-phase-timing: the step record of the PR ceremony and the digest that shows it.
// Everything runs in a scratch repository: origin is a GitHub ssh address whose transport is a stub that serves
// a local bare repository, and gh is a stub. Nothing reaches a real remote or host.
// Run one case: node --test --test-name-pattern TEST-8101 tests/skills/lib/pr-timing.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const SCRATCH = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'aai-pr-timing-')));
process.on('exit', () => { if (!process.env.KEEP_TEST_DIR) fs.rmSync(SCRATCH, { recursive: true, force: true }); });

const REF = 'demo-ride';
const BRANCH = `feat/${REF}`;
const STEPS = ['preconditions', 'numbering', 'staging', 'close', 'push', 'pr_create', 'pr_stamp'];
const IDENTITY = ['ref', 'repo', 'base', 'branch', 'head', 'run', 'attempt', 'step', 'tool', 'ts'];
let seq = 0;

// The two timed git commands exactly as SKILL_PR gives them, with the placeholders filled in.
const PROMPT = fs.readFileSync(path.join(ROOT, '.aai/SKILL_PR.prompt.md'), 'utf8');
const TIMED = Object.fromEntries([['staging', 'git add <path>'], ['push', 'git push -u origin <branch>']].map(([step, command]) => {
  const form = `node .aai/scripts/pr-step.mjs start ${step}; <pin-guard> && ${command}; node .aai/scripts/pr-step.mjs end ${step} --exit $?`;
  assert.equal(PROMPT.split(`\`${form}\``).length, 2, `SKILL_PR gives the ${step} command once`);
  return [step, (git, branch) => form.replace(command, git).replace('<pin-guard>', `node .aai/scripts/branch-guard.mjs --verify-pin --expect-branch ${branch}`)];
}));
const ADD = (what) => ['staging', `git add ${what}`];
const PUSH = ['push', `git push -q -u origin ${BRANCH}`];

const GH_STUB = `#!/usr/bin/env node
const fs = require('fs');
const a = process.argv.slice(2);
const made = process.env.STUB_PR_FILE;
const pr = { number: 7, url: 'https://github.com/example/widgets/pull/7', state: 'OPEN', isCrossRepository: false, headRefName: '${BRANCH}', baseRefName: 'main', isDraft: false };
if (a[0] === '--version') console.log('gh version 2.0.0');
else if (a[0] === 'auth') console.log('ok');
else if (a[0] === 'repo') {
  if (process.env.STUB_REPO_FAIL) { console.error('HTTP 404: Not Found'); process.exit(1); }
  console.log(JSON.stringify({ nameWithOwner: 'example/widgets', url: 'https://github.com/example/widgets' }));
} else if (a[0] === 'pr' && a[1] === 'list') console.log(JSON.stringify(fs.existsSync(made) ? [pr] : []));
else if (a[0] === 'pr' && a[1] === 'create') { fs.writeFileSync(made, 'x'); console.log(pr.url); }
else { console.error('unexpected gh ' + a.join(' ')); process.exit(9); }
`;

function world() {
  const dir = path.join(SCRATCH, `w${seq += 1}`);
  const root = path.join(dir, 'repo');
  const bare = path.join(dir, 'origin.git');
  const bin = path.join(dir, 'bin');
  fs.mkdirSync(bin, { recursive: true });
  fs.writeFileSync(path.join(bin, 'gh'), GH_STUB, { mode: 0o755 });
  // git calls: ssh [opts] <host> "git-receive-pack 'example/widgets.git'"; serve the bare repository instead.
  fs.writeFileSync(path.join(bin, 'stub-ssh'), `#!/usr/bin/env bash
for last; do :; done
case "$last" in
  git-receive-pack*) exec git receive-pack ${JSON.stringify(bare)} ;;
  git-upload-pack*) exec git upload-pack ${JSON.stringify(bare)} ;;
esac
exit 9
`, { mode: 0o755 });
  const env = { ...process.env, PATH: `${bin}${path.delimiter}${process.env.PATH}`, GIT_SSH_COMMAND: path.join(bin, 'stub-ssh'), GIT_SSH_VARIANT: 'ssh',
    STUB_PR_FILE: path.join(dir, 'pr-made'), GIT_CONFIG_GLOBAL: os.devNull, GIT_CONFIG_NOSYSTEM: '1', GIT_TERMINAL_PROMPT: '0' };
  for (const k of ['AAI_ROLE', 'GH_TOKEN', 'GITHUB_TOKEN', 'GH_HOST', 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE',
    'AAI_RESIDUE_IN_TEST', 'NODE_TEST_CONTEXT']) delete env[k];
  const w = { dir, root, bare, env };
  w.raw = (cmd, args, cwd = root) => spawnSync(cmd, args, { cwd, env: w.env, encoding: 'utf8' });
  w.git = (...args) => {
    const r = w.raw('git', args);
    assert.equal(r.status, 0, `git ${args.join(' ')}: ${r.stderr}`);
    return r.stdout.trim();
  };
  w.node = (script, args, cwd) => w.raw(process.execPath, [`.aai/scripts/${script}`, ...args], cwd);
  w.must = (script, ...args) => {
    const r = w.node(script, args);
    assert.equal(r.status, 0, `${script} ${args.join(' ')}: ${r.stdout}${r.stderr}`);
    assert.doesNotMatch(r.stderr, /pr-timing/);
    return r;
  };
  w.timed = ([step, git], { cwd, branch = BRANCH } = {}) => w.raw('bash', ['-c', TIMED[step](git, branch)], cwd);
  w.mustTimed = (command, at) => {
    const r = w.timed(command, at);
    assert.equal(r.status, 0, `${command[1]}: ${r.stdout}${r.stderr}`);
    assert.doesNotMatch(r.stderr, /pr-timing/);
  };
  w.write = (rel, text) => {
    fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
    fs.writeFileSync(path.join(root, rel), text);
  };
  w.file = path.join(root, '.git', 'aai', 'pr-steps.jsonl');
  w.lines = () => (fs.existsSync(w.file) ? fs.readFileSync(w.file, 'utf8').trim().split('\n').map((l) => JSON.parse(l)) : []);
  w.ceremony = (ref = REF) => JSON.parse(w.must('loop-digest.mjs', '--json', '--ref', ref).stdout).prCeremony;

  assert.equal(spawnSync('git', ['init', '-q', '--bare', '-b', 'main', bare], { env }).status, 0);
  fs.mkdirSync(root);
  fs.cpSync(path.join(ROOT, '.aai'), path.join(root, '.aai'), { recursive: true, filter: (s) => !s.endsWith(`${path.sep}cache`) });
  for (const [k, v] of [['user.email', 't@t'], ['user.name', 't'], ['commit.gpgsign', 'false'], ['core.hooksPath', path.join(dir, 'no-hooks')]]) {
    if (!fs.existsSync(path.join(root, '.git'))) w.git('init', '-q', '-b', 'main');
    w.git('config', k, v);
  }
  w.git('remote', 'add', 'origin', 'git@github.com:example/widgets.git');
  w.write('.gitignore', 'docs/ai/STATE.yaml\ndocs/ai/LOOP_TICKS.jsonl\ndocs/INDEX.audit.md\n');
  w.write('docs/ai/EVENTS.jsonl', '');
  w.write('app.txt', 'one\n');
  w.write(`docs/issues/CHANGE-DRAFT-${REF}.md`, `---\nid: ${REF}\ntype: change\nnumber: null\nstatus: draft\nuser_visible: false\nproduct_doc: skip — fixture\nlinks:\n  pr: []\n  commits: []\n---\n\n# Demo ride\n\n## Summary\n\n- A demo.\n`);
  w.git('add', '-A');
  w.git('commit', '-qm', 'base');
  w.git('push', '-q', '-u', 'origin', 'main');
  w.git('checkout', '-qb', BRANCH);
  w.must('check-state.mjs', '--repair');
  w.must('state.mjs', 'set-focus', '--type', 'intake_change', '--ref', REF, '--path', `docs/issues/CHANGE-DRAFT-${REF}.md`);
  w.must('state.mjs', 'set-validation', '--status', 'pass', '--ref', REF, '--notes', 'fixture');
  w.must('branch-guard.mjs', '--pin');
  return w;
}

const open = (w) => w.must('branch-guard.mjs', '--base', 'main', '--pr-run');
function preflightArgs(w) {
  const f = path.join(w.dir, 'preflight.json');
  fs.writeFileSync(f, JSON.stringify({ schema_version: 1, repo_root: w.root, remote_name: 'origin', source_branch: BRANCH, target_branch: 'main', repository: 'example/widgets' }));
  return ['--input', f, '--json'];
}
const ends = (w) => w.lines().filter((l) => l.phase === 'end').map((l) => [l.step, l.tool, l.outcome, l.exit_code]);

test('TEST-8101 a complete ceremony records its seven steps and leaves nothing to commit', () => {
  const w = world();
  open(w);
  w.must('validation-waiver.mjs', '--state', 'docs/ai/STATE.yaml');
  w.must('pr-preflight.mjs', ...preflightArgs(w));
  w.must('allocate-doc-number.mjs', '--path', `docs/issues/CHANGE-DRAFT-${REF}.md`, '--base-ref', 'origin/main');
  const doc = fs.readdirSync(path.join(w.root, 'docs/issues')).find((f) => f.endsWith(`-${REF}.md`));
  assert.doesNotMatch(doc, /DRAFT/);
  w.write('app.txt', 'two\n');
  w.mustTimed(ADD('app.txt docs'));
  w.must('close-work-item.mjs', '--ref', REF, '--review', 'none', '--pr', 'TBD');
  w.mustTimed(ADD('docs'));
  w.git('commit', '-qm', 'feat: demo');
  assert.equal(w.git('status', '--porcelain'), '', 'the record does not dirty the tree after the commit');
  w.mustTimed(PUSH);
  const body = path.join(w.dir, 'body.md');
  fs.writeFileSync(body, '## Summary\ndemo\n');
  assert.match(w.must('platform.mjs', 'pr-create', '--title', 'demo', '--base', 'main', '--head', BRANCH, '--body-file', body, '--resume-ref', REF).stdout, /pull\/7/);
  w.must('close-work-item.mjs', '--ref', REF, '--stamp-pr', '7');
  w.mustTimed(ADD('docs'));
  w.git('commit', '-qm', 'docs: stamp');
  w.mustTimed(PUSH);

  assert.equal(w.git('status', '--porcelain'), '', 'nothing is left uncommitted after the last push');
  assert.equal(w.git('rev-parse', 'HEAD'), w.raw('git', ['--git-dir', w.bare, 'rev-parse', BRANCH]).stdout.trim());
  const events = fs.readFileSync(path.join(w.root, 'docs/ai/EVENTS.jsonl'), 'utf8');
  assert.match(events, /work_item_closed/);
  assert.doesNotMatch(events, /pr_step/);
  assert.equal(w.raw('git', ['log', '--all', '-S', 'duration_ms', '--format=%H', '--', 'docs']).stdout, '');

  const lines = w.lines();
  assert.equal(new Set(lines.map((l) => l.run)).size, 1);
  for (const l of lines) {
    for (const k of IDENTITY) assert.ok(typeof l[k] === 'string' && l[k] !== '', `${k} in ${JSON.stringify(l)}`);
    assert.deepEqual([l.ref, l.repo, l.base, l.branch], [REF, 'example/widgets', 'main', BRANCH]);
    assert.match(l.head, /^[0-9a-f]{40}$/);
  }
  assert.equal(new Set(lines.map((l) => l.head)).size, 3, 'each step names the head it ran on');
  const c = w.ceremony();
  assert.equal(c.runs.length, 1);
  const [run] = c.runs;
  assert.deepEqual(run.no_record, []);
  assert.deepEqual([...new Set(run.attempts.map((a) => a.step))].sort(), [...STEPS].sort());
  assert.deepEqual(run.attempts.filter((a) => a.step === 'preconditions').map((a) => a.tool), ['branch-guard.mjs', 'validation-waiver.mjs', 'pr-preflight.mjs']);
  for (const a of run.attempts) {
    assert.equal(a.outcome, 'ok', JSON.stringify(a));
    assert.ok(Number.isInteger(a.duration_ms) && a.duration_ms >= 0 && a.ended !== null);
  }
  assert.ok(run.recorded_ms > 0 && run.elapsed_ms > 0 && run.outside_ms >= 0);
});

test('TEST-8102 refused and failed steps are recorded with their exit code', () => {
  const w = world();
  open(w);
  w.must('state.mjs', 'set-validation', '--status', 'fail', '--ref', REF, '--notes', 'fixture');
  assert.equal(w.node('validation-waiver.mjs', ['--state', 'docs/ai/STATE.yaml']).status, 1);
  w.env.STUB_REPO_FAIL = '1';
  assert.equal(w.node('pr-preflight.mjs', preflightArgs(w)).status, 3);
  assert.equal(w.node('close-work-item.mjs', ['--ref', REF, '--review', 'none', '--expect-branch', 'feat/other']).status, 7);
  assert.equal(w.node('close-work-item.mjs', ['--ref', 'no-such-ride', '--review', 'none']).status, 2);
  assert.equal(w.timed(ADD('no-such-file')).status, 128);
  fs.renameSync(w.bare, `${w.bare}.gone`);
  const push = w.timed(PUSH);
  assert.equal(push.status, 128);
  assert.match(push.stderr, /Could not read from remote|does not appear to be a git repository/);
  assert.deepEqual(ends(w), [
    ['preconditions', 'branch-guard.mjs', 'ok', 0],
    ['preconditions', 'validation-waiver.mjs', 'refused', 1],
    ['preconditions', 'pr-preflight.mjs', 'refused', 3],
    ['close', 'close-work-item.mjs', 'refused', 7],
    ['close', 'close-work-item.mjs', 'failed', 2],
    ['staging', 'pr-step.mjs', 'failed', 128],
    ['push', 'pr-step.mjs', 'failed', 128],
  ]);
  for (const l of w.lines().filter((e) => e.phase === 'end')) assert.ok(l.duration_ms >= 0 && l.duration_ms < 120000, `${l.step} ${l.duration_ms}`);

  // The pin guard still stands in front of the git command: a moved HEAD writes nothing.
  w.git('checkout', '-q', '-b', `${BRANCH}-other`);
  open(w);
  w.write('app.txt', 'two\n');
  const guarded = w.timed(ADD('app.txt'));
  assert.equal(guarded.status, 7, guarded.stderr);
  assert.equal(w.git('diff', '--cached', '--name-only'), '');
  assert.deepEqual(ends(w).pop(), ['staging', 'pr-step.mjs', 'refused', 7]);
});

test('TEST-8102 an end without its own start is not recorded and keeps the exit code', () => {
  const w = world();
  open(w);
  const lone = () => {
    const before = w.lines().length;
    const r = w.node('pr-step.mjs', ['end', 'push', '--exit', '5']);
    assert.equal(r.status, 5);
    assert.match(r.stderr, /^NOTE pr-timing: the end of push is not recorded \(no start of this command\)/);
    assert.equal(w.lines().length, before);
  };
  lone();
  if (process.platform !== 'win32') { // another shell started a push and was cut off
    assert.equal(w.raw('bash', ['-c', 'node .aai/scripts/pr-step.mjs start push; exit 0']).status, 0);
    lone();
  }
  w.mustTimed(ADD('app.txt'));
  assert.deepEqual(ends(w).pop(), ['staging', 'pr-step.mjs', 'ok', 0]);
});

test('TEST-8103 an interrupted push has no end and the resumed ceremony is a new run', async () => {
  const w = world();
  open(w);
  // The push reaches this hook and waits there until the whole group is killed.
  const hooks = path.join(w.dir, 'no-hooks');
  const reached = path.join(w.dir, 'reached');
  fs.mkdirSync(hooks);
  fs.writeFileSync(path.join(hooks, 'pre-push'), `#!/usr/bin/env bash\necho x > ${JSON.stringify(reached)}\nsleep 600\n`, { mode: 0o755 });
  const child = spawn('bash', ['-c', TIMED.push(PUSH[1], BRANCH)], { cwd: w.root, env: w.env, detached: true, stdio: 'ignore' });
  const gone = new Promise((resolve) => child.on('exit', resolve));
  while (!fs.existsSync(reached)) {
    assert.equal(child.exitCode, null, 'the push ended before the hook was reached');
    await new Promise((r) => { setTimeout(r, 20); });
  }
  process.kill(-child.pid, 'SIGKILL');
  await gone;
  fs.rmSync(hooks, { recursive: true });

  let c = w.ceremony();
  assert.equal(c.runs.length, 1);
  assert.deepEqual([c.runs[0].attempts[1].outcome, c.runs[0].attempts[1].duration_ms, c.runs[0].attempts[1].ended], ['no_end', null, null]);
  assert.deepEqual([c.runs[0].recorded_ms, c.runs[0].outside_ms], [null, null]);

  open(w);
  w.mustTimed(PUSH);
  c = w.ceremony();
  assert.equal(c.runs.length, 2);
  assert.notEqual(c.runs[0].run, c.runs[1].run);
  assert.deepEqual(c.runs[1].attempts.map((a) => [a.step, a.outcome, a.again_after]), [['preconditions', 'ok', null], ['push', 'ok', 'no_end']]);
  assert.equal(c.runs[0].attempts.length, 2, 'the first run is not extended');
  const md = w.must('loop-digest.mjs', '--ref', REF).stdout;
  assert.match(md, /\| push \| pr-step\.mjs \| [^|]+ \| unknown \| no end recorded \(interrupted or still running\) \|/);
  assert.match(md, /again after an attempt without an end/);

  // git itself killed, the shell alive: the end says interrupted.
  fs.mkdirSync(hooks);
  fs.writeFileSync(path.join(hooks, 'pre-push'), '#!/usr/bin/env bash\nkill -9 "$PPID"\n', { mode: 0o755 });
  w.write('app.txt', 'three\n');
  w.git('commit', '-qam', 'more');
  assert.equal(w.timed(PUSH).status, 137);
  assert.deepEqual(ends(w).pop(), ['push', 'pr-step.mjs', 'interrupted', 137]);
});

test('TEST-8104 runs of two rides stay apart, a refused opening takes no steps, credentials are not kept', () => {
  const w = world();
  w.git('remote', 'set-url', 'origin', 'https://someone:SYNTHETIC-SECRET@github.com/example/widgets.git');
  open(w);
  const other = path.join(w.dir, 'other');
  w.git('worktree', 'add', '-q', '-b', 'feat/second-ride', other, 'main');
  for (const args of [['check-state.mjs', '--repair'], ['state.mjs', 'set-focus', '--type', 'intake_change', '--ref', 'second-ride', '--path', 'docs/issues/x.md'], ['branch-guard.mjs', '--base', 'main', '--pr-run'], ['branch-guard.mjs', '--pin']]) {
    const r = w.node(args[0], args.slice(1), other);
    assert.equal(r.status, 0, `${args.join(' ')}: ${r.stderr}`);
  }
  assert.equal(w.timed(ADD('app.txt'), { cwd: other, branch: 'feat/second-ride' }).status, 0);
  w.mustTimed(ADD('app.txt'));
  const steps = (ref) => w.ceremony(ref).runs.map((r) => [r.ref, r.branch, r.attempts.length]);
  assert.deepEqual(steps(REF), [[REF, BRANCH, 2]]);
  assert.deepEqual(steps('second-ride'), [['second-ride', 'feat/second-ride', 2]]);
  assert.doesNotMatch(fs.readFileSync(w.file, 'utf8'), /SYNTHETIC|someone/);
  assert.equal(w.lines()[0].repo, 'example/widgets');

  // The record outlives the worktree, and the digest finds it from the main checkout.
  w.git('worktree', 'remove', '--force', other);
  assert.deepEqual(steps('second-ride'), [['second-ride', 'feat/second-ride', 2]]);

  w.git('checkout', '-q', 'main');
  assert.equal(w.node('branch-guard.mjs', ['--base', 'main', '--pr-run']).status, 1);
  const before = w.lines().length;
  assert.deepEqual(ends(w).pop(), ['preconditions', 'branch-guard.mjs', 'refused', 1]);
  w.must('branch-guard.mjs', '--pin');
  w.mustTimed(ADD('app.txt'), { branch: 'main' });
  assert.equal(w.lines().length, before, 'a refused opening is not extended');

  // Without a hosted origin the repository is the path of the main checkout.
  w.git('checkout', '-q', BRANCH);
  w.git('remote', 'remove', 'origin');
  open(w);
  assert.equal(w.lines().pop().repo, w.root);
});

test('TEST-8104 a run names the ride of its branch, never the focus of another ride', () => {
  const w = world();
  open(w);
  w.must('state.mjs', 'clear-focus', '--ref', REF); // SKILL_PR step 4c, before the commit and the push
  assert.equal(w.node('branch-guard.mjs', ['--base', 'main', '--pr-run']).status, 4);
  assert.deepEqual([w.lines().pop().outcome, w.lines().pop().ref], ['refused', REF]);
  assert.equal(w.ceremony().runs.length, 2);

  const v = world();
  v.git('checkout', '-qb', 'chore/bump-deps');
  assert.match(open(v).stdout, /no work item claimed/);
  v.must('branch-guard.mjs', '--pin');
  v.mustTimed(ADD('app.txt'), { branch: 'chore/bump-deps' });
  assert.equal(v.ceremony().runs.length, 0, 'the focused ride gets no run of another branch');
  assert.ok(v.lines().every((l) => l.ref === null));
  const md = v.must('loop-digest.mjs').stdout;
  assert.match(md, /## PR ceremony: ride unknown\n\n### Run 1 of 1/);
  assert.match(md, /\| staging \| pr-step\.mjs \|/);
});

test('TEST-8104 a script pointed at another checkout is recorded for that checkout', () => {
  const here = world();
  const there = world();
  open(here);
  open(there);
  const steps = (w) => ends(w).map(([step]) => step);
  const elsewhere = path.join(here.dir, 'body.md');
  fs.writeFileSync(elsewhere, 'demo\n');
  for (const cwd of [here.root, here.dir]) {
    const run = (script, ...args) => here.raw(process.execPath, [path.join(there.root, '.aai/scripts', script), ...args], cwd);
    assert.equal(run('pr-preflight.mjs', ...preflightArgs(there)).status, 0);
    run('platform.mjs', 'pr-create', '--title', 'demo', '--base', 'main', '--head', BRANCH, '--body-file', elsewhere, '--repo-root', there.root);
  }
  assert.deepEqual(steps(here), ['preconditions']);
  assert.deepEqual(steps(there), ['preconditions', 'preconditions', 'pr_create', 'preconditions', 'pr_create']);

  // A target that is no git checkout is refused, and the refusal belongs to the run of the caller.
  for (const root of [path.join(here.dir, 'gone'), here.dir]) {
    const input = path.join(here.dir, 'bad.json');
    fs.writeFileSync(input, JSON.stringify({ schema_version: 1, repo_root: root, remote_name: 'origin', source_branch: BRANCH, target_branch: 'main', repository: 'example/widgets' }));
    assert.equal(here.node('pr-preflight.mjs', ['--input', input, '--json']).status, 2);
    assert.deepEqual(ends(here).pop(), ['preconditions', 'pr-preflight.mjs', 'refused', 2]);
    here.node('platform.mjs', ['pr-create', '--title', 'demo', '--base', 'main', '--head', BRANCH, '--body-file', elsewhere, '--repo-root', root]);
    assert.equal(ends(here).pop()[0], 'pr_create');
  }
});

test('TEST-8105 an unreadable record is named by the digest, a missing one is not', () => {
  const w = world();
  const quiet = w.must('loop-digest.mjs');
  assert.equal(quiet.stderr, '');
  assert.equal(w.raw(process.execPath, [path.join(w.root, '.aai/scripts/loop-digest.mjs')], w.dir).stderr, '', 'no git checkout, nothing to report');
  fs.mkdirSync(path.dirname(w.file), { recursive: true });
  fs.writeFileSync(w.file, 'not json\n');
  for (const broken of ['lines', 'directory']) {
    if (broken === 'directory') { fs.rmSync(w.file); fs.mkdirSync(w.file); }
    const r = w.node('loop-digest.mjs', []);
    assert.equal(r.status, 0);
    assert.match(r.stderr, /^NOTE loop-digest: the PR timing record cannot be read \([^\n]+\)\n$/, broken);
    assert.equal(r.stdout.includes('PR ceremony'), false);
  }
  fs.rmSync(w.file, { recursive: true });
  open(w);
  fs.appendFileSync(w.file, 'not json\n');
  w.git('checkout', '-qb', 'feat/other');
  assert.match(w.node('loop-digest.mjs', []).stderr, /1 unreadable line\(s\).*no run of this branch/, 'readable runs of another branch do not hide it');
});

test('TEST-8105 the digest shows what was not measured as unknown', () => {
  const w = world();
  const none = w.must('loop-digest.mjs', '--ref', REF).stdout;
  assert.match(none, /No ceremony of this ride is recorded in this clone/);
  assert.doesNotMatch(w.must('loop-digest.mjs').stdout, /PR ceremony/);
  const id = (run, attempt, step) => ({ v: 1, type: 'pr_step', run, attempt, step, tool: 't.mjs', ref: REF, repo: 'example/widgets', base: 'main', branch: BRANCH, head: 'a'.repeat(40) });
  const start = (run, attempt, step, ts) => JSON.stringify({ ...id(run, attempt, step), phase: 'start', ts });
  const end = (run, attempt, step, ts, duration_ms) => JSON.stringify({ ...id(run, attempt, step), phase: 'end', ts, outcome: 'ok', exit_code: 0, duration_ms });
  fs.mkdirSync(path.dirname(w.file), { recursive: true });
  fs.writeFileSync(w.file, [
    start('r1', 'a1', 'close', '2026-01-01T10:00:00.000Z'), end('r1', 'a1', 'close', '2026-01-01T10:01:05.000Z', 65000),
    start('r1', 'a2', 'push', '2026-01-01T10:11:05.000Z'), end('r1', 'a2', 'push', '2026-01-01T10:11:05.500Z', 500),
    'not json', '{"type":"pr_step"}',
    start('r2', 'b1', 'push', '2026-01-01T12:00:00.000Z'), end('r2', 'b1', 'push', '2026-01-01T11:00:00.000Z', 40),
    start('r3', 'c1', 'push', '2026-01-01T13:00:00.000Z'), end('r3', 'c1', 'push', '2026-01-01T13:00:01.000Z', -5),
    start('r4', 'd1', 'push', '2026-01-01T14:00:00.000Z'),
  ].join('\n'));
  const c = w.ceremony();
  assert.equal(c.unreadable, 2);
  assert.deepEqual(c.runs.map((r) => [r.recorded_ms, r.elapsed_ms, r.outside_ms]), [
    [65500, 665500, 600000], [40, null, null], [null, 1000, null], [null, null, null],
  ]);
  for (const r of c.runs) {
    assert.deepEqual([r.human_wait_ms, r.tokens, r.cost_usd], [null, null, null]);
    for (const a of r.attempts) assert.ok(a.duration_ms === null || a.duration_ms >= 0);
  }
  assert.deepEqual(c.runs[0].no_record, ['preconditions', 'numbering', 'staging', 'pr_create', 'pr_stamp']);
  const md = w.must('loop-digest.mjs').stdout;
  assert.match(md, /\| close \| t\.mjs \| 2026-01-01T10:00:00\.000Z \| 1m 5s \| ok \|/);
  assert.match(md, /Outside recorded steps: 10m 0s/);
  assert.match(md, /No record in this run: preconditions, numbering, staging, pr_create, pr_stamp/);
  assert.equal(md.split('Human waiting: unknown. Tokens: unknown. Cost: unknown.').length, 5);
  assert.match(md, /NOTE: 2 unreadable line\(s\) skipped/);
  assert.doesNotMatch(md, /-\d+ ms|-\d+s/);
  const open4 = md.slice(md.indexOf('### Run 4 of 4'));
  assert.match(open4, /First to last record: unknown/, 'one lone start measures no time');
  assert.ok(!('prCeremony' in JSON.parse(w.must('loop-digest.mjs', '--json').stdout)));
  assert.equal(w.node('loop-digest.mjs', ['--ref']).status, 2);
});

test('TEST-8106 a record that cannot be written changes neither output nor exit code nor effect', () => {
  const plain = world();
  const broken = world();
  fs.mkdirSync(broken.file, { recursive: true });
  const both = (script, args) => [plain, broken].map((w) => w.node(script, args));
  let [a, b] = both('branch-guard.mjs', ['--base', 'main', '--pr-run']);
  assert.deepEqual([b.status, b.stdout], [a.status, a.stdout]);
  assert.equal(a.stderr, '');
  assert.match(b.stderr, /^NOTE pr-timing: the start of preconditions is not recorded \([^\n]+\); the step itself is not affected\n$/);
  for (const w of [plain, broken]) w.write('app.txt', 'two\n');
  [a, b] = [plain, broken].map((w) => w.timed(ADD('app.txt')));
  assert.deepEqual([a.status, b.status], [0, 0]);
  assert.match(b.stderr, /^NOTE pr-timing: the start of staging/);
  for (const w of [plain, broken]) assert.equal(w.git('diff', '--cached', '--name-only'), 'app.txt');
  for (const w of [plain, broken]) w.git('commit', '-qm', 'x');
  [a, b] = [plain, broken].map((w) => w.timed(PUSH));
  assert.deepEqual([a.status, b.status], [0, 0]);
  assert.equal(broken.raw('git', ['--git-dir', broken.bare, 'rev-parse', BRANCH]).stdout.trim(), broken.git('rev-parse', 'HEAD'));

  // A timing library that does not even load changes nothing for the git command.
  const lib = path.join(broken.root, '.aai/scripts/lib/pr-timing.mjs');
  const source = fs.readFileSync(lib);
  fs.writeFileSync(lib, 'throw new Error("broken");\n');
  for (const [args, code] of [[['start', 'push'], 0], [['end', 'push', '--exit', '0'], 0], [['end', 'push', '--exit', '128'], 128]]) {
    const r = broken.node('pr-step.mjs', args);
    assert.equal(r.status, code);
    assert.match(r.stderr, /^NOTE pr-timing: push is not recorded \(broken\)/);
  }
  fs.writeFileSync(lib, source);

  // A refusal stays a refusal, and a record lost between start and end is named.
  [a, b] = both('validation-waiver.mjs', ['--state', 'missing.yaml']);
  assert.deepEqual([b.status, b.stdout], [a.status, a.stdout]);
  assert.equal(b.status, 1);
  fs.writeFileSync(path.join(plain.dir, 'lose.mjs'), `import { timeStep } from ${JSON.stringify(path.join(plain.root, '.aai/scripts/lib/pr-timing.mjs'))};
import fs from 'node:fs';
timeStep('close', { tool: 'x' });
fs.rmSync(${JSON.stringify(plain.file)});
fs.mkdirSync(${JSON.stringify(plain.file)});
process.exit(3);
`);
  const lost = plain.raw(process.execPath, [path.join(plain.dir, 'lose.mjs')]);
  assert.equal(lost.status, 3);
  assert.match(lost.stderr, /^NOTE pr-timing: the end of close is not recorded/);
});

test('TEST-8107 outside a ceremony nothing is recorded; SKILL_PR names the recording commands', () => {
  const w = world();
  w.must('branch-guard.mjs', '--base', 'main');
  w.must('validation-waiver.mjs', '--state', 'docs/ai/STATE.yaml');
  w.must('pr-preflight.mjs', ...preflightArgs(w));
  w.must('allocate-doc-number.mjs', '--path', `docs/issues/CHANGE-DRAFT-${REF}.md`, '--base-ref', 'origin/main');
  w.mustTimed(ADD('docs'));
  w.must('close-work-item.mjs', '--ref', REF, '--review', 'none', '--pr', 'TBD');
  w.mustTimed(ADD('docs'));
  w.git('commit', '-qm', 'feat: demo');
  w.mustTimed(PUSH);
  const body = path.join(w.dir, 'body.md');
  fs.writeFileSync(body, '## Summary\ndemo\n');
  assert.match(w.must('platform.mjs', 'pr-create', '--title', 'demo', '--base', 'main', '--head', BRANCH, '--body-file', body, '--resume-ref', REF).stdout, /pull\/7/);
  w.must('close-work-item.mjs', '--ref', REF, '--stamp-pr', '7');
  assert.equal(fs.existsSync(w.file), false, 'none of the seven steps writes a record');
  for (const args of [[], ['git', 'push', 'origin', BRANCH], ['start'], ['start', 'commit'], ['start', 'push', 'x'], ['end', 'push'], ['end', 'push', '--exit', '0', 'x']]) {
    assert.equal(w.node('pr-step.mjs', args).status, 2, args.join(' '));
  }
  assert.equal(w.node('branch-guard.mjs', ['--pr-run', '--pin']).status, 4);

  const guard = PROMPT.indexOf('branch-guard.mjs --base <base> --pr-run`');
  assert.ok(guard > 0 && guard < PROMPT.indexOf('pr-preflight.mjs'));
  // No git command hides behind a script: permission rules and hooks see each one (TIMED holds the exact forms).
  assert.doesNotMatch(PROMPT, /\.mjs git /);
  assert.doesNotMatch(fs.readFileSync(path.join(ROOT, '.aai/scripts/pr-step.mjs'), 'utf8'), /child_process/);
  for (const [, args] of fs.readFileSync(path.join(ROOT, '.aai/scripts/lib/pr-timing.mjs'), 'utf8').matchAll(/\bgit\(\w+, \[([^\]]*)\]/g)) {
    assert.match(args, /^'(rev-parse|remote', 'get-url)'/, 'the recorder only reads the repository');
  }
});

test('TEST-8109 in a run marked as a test no script writes into the record of its checkout, and every suite that names such a script sets the mark', () => {
  const w = world();
  open(w);
  // Every caller of the recorder, in one shell. Most of them refuse here; a refusal is a record too.
  const input = path.join(w.dir, 'bad.json');
  fs.writeFileSync(input, '{}');
  const callers = ['branch-guard.mjs --base main --pr-run', 'validation-waiver.mjs --state docs/ai/STATE.yaml', `pr-preflight.mjs --input ${input} --json`,
    'allocate-doc-number.mjs --path docs/issues/none.md', 'close-work-item.mjs --ref none --review none', 'close-work-item.mjs --ref none --stamp-pr 7',
    'platform.mjs pr-create --title x --base main --head none --body-file none', 'pr-step.mjs start staging', 'pr-step.mjs end staging --exit 0'];
  const used = fs.readdirSync(path.join(ROOT, '.aai/scripts')).filter((f) => f.endsWith('.mjs') && fs.readFileSync(path.join(ROOT, '.aai/scripts', f), 'utf8').includes('/pr-timing.mjs')
    && f !== 'loop-digest.mjs');
  assert.deepEqual([...new Set(callers.map((c) => c.split(' ')[0]))].sort(), used.sort(), 'the list names every script that records');
  const all = callers.map((c) => `node .aai/scripts/${c}`).join('; ');

  const same = (before, what) => assert.ok(fs.readFileSync(w.file).equals(before), `${what} changed the record`);
  let before = fs.readFileSync(w.file);
  w.raw('bash', ['.aai/scripts/aai-run-tests.sh', 'bash', '-c', `${all}; echo x > ran`]);
  assert.ok(fs.existsSync(path.join(w.root, 'ran')), 'the test runner ran the scripts in this checkout');
  same(before, 'the test runner');
  w.env.NODE_TEST_CONTEXT = 'child-v8';
  w.raw('bash', ['-c', all]);
  delete w.env.NODE_TEST_CONTEXT;
  same(before, 'a node test file');

  // The same commands in the ceremony are recorded, the refused preflight with them.
  w.raw('bash', ['-c', all]);
  const added = ends(w).slice(1);
  assert.equal(added.length, callers.length - 1, 'start and end of pr-step.mjs are one step');
  assert.deepEqual(added.find(([, tool]) => tool === 'pr-preflight.mjs'), ['preconditions', 'pr-preflight.mjs', 'refused', 2]);

  // A suite started directly: the four that run these scripts in their own checkout.
  fs.cpSync(path.join(ROOT, 'tests/skills'), path.join(w.root, 'tests/skills'), { recursive: true });
  before = fs.readFileSync(w.file);
  for (const args of [['test-aai-pr-preflight.sh', 'test_004'], ['test-aai-pr-waiver.sh', '01'],
    ['test-aai-doctor.sh', 'test_439_argv1_guard_resolves_symlinks'], ['test-aai-metrics.sh', 'test_3740_recovery_then_flush_then_pr_gate']]) {
    const r = w.raw('bash', [`tests/skills/${args[0]}`, args[1]]);
    assert.equal(r.status, 0, `${args[0]}: ${r.stdout}${r.stderr}`);
    same(before, args[0]);
  }
  // Every other suite that names one of them has the same protection.
  const names = new RegExp(`(${used.join('|').replaceAll('.', '\\.')})`);
  const suites = fs.readdirSync(path.join(ROOT, 'tests/skills')).filter((f) => /^test-.*\.sh$/.test(f)).map((f) => [f, fs.readFileSync(path.join(ROOT, 'tests/skills', f), 'utf8')]);
  assert.deepEqual(suites.filter(([, text]) => names.test(text) && !/^\s*(export |process\.env\.)AAI_RESIDUE_IN_TEST ?= ?'?1/m.test(text)).map(([f]) => f), []);
});

test('TEST-8110 the exit value True exits 0, False, an empty and a missing one exit 1, all recorded as unknown', () => {
  const w = world();
  open(w);
  for (const [value, status] of [['True', 0], ['true', 0], ['False', 1], ['', 1], [undefined, 1], ['$?', 1]]) {
    // The shell of start and end is this process.
    w.must('pr-step.mjs', 'start', 'push');
    const r = w.node('pr-step.mjs', ['end', 'push', '--exit', ...(value === undefined ? [] : [value])]);
    assert.equal(r.status, status, `--exit ${value}`);
    assert.match(r.stderr, /^NOTE pr-step: "[^"]*" is no exit code, so the outcome of push is unknown; in PowerShell pass \$LASTEXITCODE\n$/);
    assert.deepEqual(ends(w).pop(), ['push', 'pr-step.mjs', 'unknown', null]);
  }
  if (process.platform !== 'win32') assert.equal(w.node('pr-step.mjs', ['end', 'push', '--exit', '256']).status, 1, 'the shell would cut 256 to 0');
  const last = w.ceremony().runs[0].attempts.pop();
  assert.deepEqual([last.outcome, last.exit_code], ['unknown', null]);
  assert.match(w.must('loop-digest.mjs', '--ref', REF).stdout, /\| push \| pr-step\.mjs \| [^|]+ \| [^|]+ \| unknown/);
  assert.match(PROMPT, /In PowerShell 7 write `\$LASTEXITCODE`\s+for `\$\?`/);
});

const NO_PWSH = spawnSync('pwsh', ['-NoProfile', '-Command', 'exit 0']).status === 0 ? false : 'pwsh not found';
test('TEST-8110 the timed form keeps the code of git in pwsh 7', { skip: NO_PWSH }, () => {
  const w = world();
  open(w);
  const line = (what, branch = BRANCH) => TIMED.staging(`git add ${what}`, branch);
  const ps = (cmd) => {
    fs.writeFileSync(path.join(w.dir, 'c.ps1'), `${cmd}\nexit $LASTEXITCODE\n`);
    const r = w.raw('pwsh', ['-NoProfile', '-File', path.join(w.dir, 'c.ps1')]);
    const staged = w.git('diff', '--cached', '--name-only');
    w.git('reset', '-q');
    return [r.status, staged, ends(w).pop().slice(2), r.stderr.includes('NOTE pr-step'), r.stderr.includes('Usage')];
  };
  w.write('app.txt', 'two\n');
  const coded = (...a) => line(...a).replace('$?', '$LASTEXITCODE');
  assert.deepEqual(ps(coded('app.txt')), [0, 'app.txt', ['ok', 0], false, false]);
  assert.deepEqual(ps(coded('no-such-file')), [128, '', ['failed', 128], false, false]);
  assert.deepEqual(ps(coded('app.txt', 'feat/other')), [6, '', ['refused', 6], false, false]);
  assert.deepEqual(ps(line('app.txt')), [0, 'app.txt', ['unknown', null], true, false]);
  assert.deepEqual(ps(line('no-such-file')), [1, '', ['unknown', null], true, false]);
  // `pwsh -Command` gives its caller only 0 or 1, for the plain git command as well.
  for (const what of ['app.txt', 'no-such-file']) {
    const [plain, timed] = [`git add ${what}`, coded(what)].map((c) => w.raw('pwsh', ['-NoProfile', '-Command', c]).status);
    assert.equal(timed, plain, what);
  }
});
