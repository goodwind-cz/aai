// hook-gate-budget.test.mjs - node:test cases for the time budget of the merge gate in .aai/scripts/hook-gate.mjs
// (id spec-merge-gate-hanging-call, TEST-8901 to TEST-8906). Runs on macOS, Linux and Windows.
// No case calls a real gh or the network. The stand-in gh is node under the name gh: `gh pr view ...` then runs the
// file pr.js of the fixture project (the gate starts gh there) and `gh api ...` runs api.js. A stand-in that hangs ends
// by itself after LIFE_MS and then gives a valid answer, so without the limit the merge would be allowed.
// No case judges by elapsed time: a case fails on the wrong decision, the wrong check name or a process left behind.
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { fileURLToPath } from 'node:url';
import { decide } from '../../../.aai/scripts/hook-gate.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const SCRIPTS = path.join(ROOT, '.aai/scripts');
const BASE_SHA = 'f43c5984';
const WIN = process.platform === 'win32';
const LIFE_MS = 60000;
const BUDGET_LINE = 'const MERGE_BUDGET_MS = 45000;';
const LANE = 'AAI_LANEB_MERGE';
const HEAD_SHA = 'a'.repeat(40);

const TMP = [];
after(() => { for (const d of TMP) fs.rmSync(d, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }); });
const scratch = (label) => {
  const d = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), `aai-hgbudget-${label}-`)));
  TMP.push(d);
  return d;
};
const put = (file, text, mode) => { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, text, mode ? { mode } : undefined); };
const git = (cwd, ...args) => {
  const r = spawnSync('git', ['-c', 'user.email=fixture@example.invalid', '-c', 'user.name=fixture', '-c', 'commit.gpgsign=false', '-c', 'core.autocrlf=false', ...args], { cwd, encoding: 'utf8' });
  assert.equal(r.status, 0, `git ${args.join(' ')}: ${r.stderr}`);
  return r.stdout.trim();
};
const payload = (command, cwd) => JSON.stringify({ hook_event_name: 'PreToolUse', tool_name: 'Bash', tool_input: { command }, ...(cwd ? { cwd } : {}) });

// ---- simulated programs -----------------------------------------------------------------------------------------
const OPERATOR = { AAI_OPERATOR_MERGE: '1' };
// Every path of the merge gate that starts a program, with the checks it runs, in order.
const PATHS = [
  ['a PR number', 'gh pr merge 42 --squash', OPERATOR, ['lane-gate.mjs']],
  ['a branch name', 'gh pr merge feature-x --squash', OPERATOR, ['gh pr view feature-x', 'lane-gate.mjs']],
  ['a URL', 'gh pr merge https://example.invalid/o/r/pull/42', OPERATOR, ['gh pr view https://example.invalid/o/r/pull/42', 'lane-gate.mjs']],
  ['no target', 'gh pr merge --squash', OPERATOR, ['gh pr view --json number', 'lane-gate.mjs']],
  ['two targets', 'gh pr merge 41 && gh pr merge feature-x', OPERATOR, ['lane-gate.mjs', 'gh pr view feature-x', 'lane-gate.mjs']],
  ['the Azure CLI', 'az repos pr update --id 42 --status completed', OPERATOR, ['lane-gate.mjs']],
  ['platform.mjs', 'node .aai/scripts/platform.mjs merge --pr 42', OPERATOR, ['lane-gate.mjs']],
  ['a lane marker', `${LANE}=1 gh pr merge 42 --squash --match-head-commit ${HEAD_SHA}`, { [LANE]: '1' },
    ['git rev-parse', 'git rev-parse', 'gh pr view 42 --json headRefOid', 'merge-policy.mjs --check --pr 42', 'lane-gate.mjs --sweep-check --pr 42']],
];
// Every check passes; `onRun(index, opts)` may replace the answer of one call.
function fakeDeps(calls, onRun = () => null, extra = {}) {
  return {
    which: () => true, exists: () => true, readFile: () => '', mtimeMs: () => 0,
    run: (cmd, args, opts = {}) => {
      const text = [cmd, ...args].join(' ');
      const i = calls.push(text) - 1;
      const own = onRun(i, opts);
      if (own) return own;
      const ok = (stdout) => ({ status: 0, stdout, stderr: '' });
      if (cmd === 'git') return ok('.git\n');
      if (cmd === 'gh') return ok(text.includes('headRefOid') ? `${HEAD_SHA}\n` : '42\n');
      if (text.includes('merge-policy.mjs')) return ok(`MERGE-POLICY allowed pr=42 lane=lane-b marker=${LANE} decision_ref=d@1 merge_reaches=nothing\n`);
      return ok('SWEEP-CHECK allowed\n');
    },
    ...extra,
  };
}
function assertOutOfTime(r, check, label) {
  assert.equal(r.code, 2, `${label}: must deny`);
  const [first, , third] = r.stderr.split('\n');
  assert.ok(first.startsWith('Merge denied: the check "') && first.endsWith('" did not finish in time, so this merge was not checked.'), `${label}: ${r.stderr}`);
  if (check) assert.ok(first.includes(check), `${label}: the message must name ${check}: ${first}`);
  assert.match(third, /^Try the merge again\./, label);
}

test('TEST-8901 every check of every merge path denies by name when it runs out of time', () => {
  const root = scratch('unit');
  fs.mkdirSync(path.join(root, '.git')); // the lane path resolves the common git directory
  for (const [label, command, env, checks] of PATHS) {
    const input = { payload: payload(command, root), env, root };
    const seen = [];
    assert.deepEqual(decide('merge', input, fakeDeps(seen)), { code: 0, stderr: '' }, `${label}: allowed when every check answers`);
    assert.equal(seen.length, checks.length, `${label}: ${seen.join(' ; ')}`);
    checks.forEach((check, at) => {
      assert.ok(seen[at].includes(check), `${label}: call ${at} is ${seen[at]}, expected ${check}`);
      // `status 0` is a program that ended with a good answer while a child still held its pipe at the limit.
      for (const late of [{ status: null, stdout: '', stderr: '' }, { status: 0, stdout: '42\n', stderr: '' }]) {
        const calls = [];
        const r = decide('merge', input, fakeDeps(calls, (i) => (i === at ? { ...late, timedOut: true } : null)));
        assertOutOfTime(r, check, `${label}, call ${at}, status ${late.status}`);
        assert.equal(calls.length, at + 1, `${label}: no check starts after the one that ran out of time`);
      }
    });
  }
  const long = decide('merge', { payload: payload(`gh pr merge ${'x'.repeat(5000)}`), env: OPERATOR, root }, fakeDeps([], () => ({ status: null, timedOut: true })));
  assertOutOfTime(long, 'gh pr view xxx', 'a very long target');
  assert.ok(long.stderr.length < 700, 'a very long target is cut in the message');
});

test('TEST-8902 all checks of one decision share one budget of 45 s', () => {
  const root = scratch('shared');
  // 16 branch names, each needing a read and a sweep check, on a clock that only the calls move.
  const command = Array.from({ length: 16 }, (_, i) => `gh pr merge branch-${i}`).join(' && ');
  let clock = 1000;
  const given = [];
  const cost = 6000;
  const calls = [];
  const deps = fakeDeps(calls, (i, opts) => {
    assert.ok(Number.isInteger(opts.timeoutMs) && opts.timeoutMs > 0, `call ${i} has a time limit`);
    given.push(opts.timeoutMs);
    if (cost > opts.timeoutMs) { clock += opts.timeoutMs; return { status: null, timedOut: true }; }
    clock += cost;
    return null;
  }, { now: () => clock });
  const r = decide('merge', { payload: payload(command), env: OPERATOR, root }, deps);
  assertOutOfTime(r, null, 'sixteen slow targets');
  assert.deepEqual(given, [45000, 39000, 33000, 27000, 21000, 15000, 9000, 3000], 'each call gets what the earlier ones left');
  assert.equal(clock, 46000, 'the whole decision took the budget and no more');
  assert.match(r.stderr, /together have 45 seconds/);

  // A budget that is used up exactly: the next check does not start.
  clock = 0;
  const started = [];
  const exact = decide('merge', { payload: payload('gh pr merge feature-x'), env: OPERATOR, root, budgetMs: 5000 },
    fakeDeps(started, () => { clock += 5000; return null; }, { now: () => clock }));
  assertOutOfTime(exact, 'lane-gate.mjs', 'nothing left for the second check');
  assert.equal(started.length, 1);
});

// ---- real processes ---------------------------------------------------------------------------------------------
// The stand-in program. STUB_HANG names the argument that makes it hang, STUB_SHAPE how; it writes its pid and the pid
// of its child to STUB_PIDS first, and "ended" when it or its child lived to its own end. Without a match it answers as
// an open PR 71 would.
const STUB = `
const fs = require('node:fs');
const { spawn } = require('node:child_process');
const text = [require('node:path').basename(process.argv[1], '.js'), ...process.argv.slice(2)].join(' '); // node leaves the .js out of argv[1]
const pr = JSON.parse(fs.readFileSync(process.env.STUB_PR, 'utf8'));
const answer = () => {
  if (process.env.STUB_ANSWER === 'error') { process.stderr.write('stub: cannot reach the server\\n'); process.exitCode = 1; return; }
  if (process.env.STUB_ANSWER === 'useless') { console.log('hello'); return; }
  if (text.startsWith('git')) return;
  if (text.startsWith('api')) console.log('{"data":{"repository":{"pullRequest":{"isMergeQueueEnabled":false}}}}');
  else if (text.includes('-q .headRefOid')) console.log(pr.headRefOid);
  else if (text.includes('-q .number')) console.log(pr.number);
  else console.log(JSON.stringify(pr));
};
const hang = process.env.STUB_HANG;
if (!hang || !text.includes(hang)) { answer(); return; }
const shape = process.env.STUB_SHAPE;
const note = (pid) => fs.appendFileSync(process.env.STUB_PIDS, pid + '\\n');
if (shape === 'deaf') process.on('SIGTERM', () => {});
if (shape !== 'plain') {
  // The child holds the pipe of the gate, ignores SIGTERM and says when it is ready. On Windows node ends a child
  // together with its parent unless it is detached, and a child of a real gh is not ended that way.
  const child = spawn(process.execPath, ['-e', "process.on('SIGTERM', () => {}); process.send('up'); process.disconnect(); setTimeout(() => require('node:fs').appendFileSync(process.env.STUB_PIDS, 'ended' + require('node:os').EOL), ${LIFE_MS});"],
    { stdio: ['ignore', 'inherit', 'inherit', 'ipc'], cwd: require('node:os').tmpdir(), detached: process.platform === 'win32', windowsHide: true });
  note(child.pid);
  child.once('message', () => {
    note(process.pid);
    if (shape === 'gone') { answer(); child.unref(); process.exit(0); }
  });
  child.unref();
} else note(process.pid);
setTimeout(() => { note('ended'); answer(); process.exit(process.exitCode); }, ${LIFE_MS});
`;

// A project with the merge layer, one lane, PR 71 with a sweep record, and the stand-in gh in .bin.
function makeProject(label, { withGh = true } = {}) {
  const dir = scratch(label);
  git(dir, 'init', '-q', '-b', 'main');
  for (const f of ['merge-policy.mjs', 'lane-gate.mjs', 'lib/cli-pipe-guard.mjs', 'lib/pr-sweep.mjs', 'lib/roadmap-model.mjs']) {
    put(path.join(dir, '.aai/scripts', f), fs.readFileSync(path.join(SCRIPTS, f)));
  }
  put(path.join(dir, '.aai/scripts/pre-commit-checks.sh'), '#!/usr/bin/env bash\necho "stub check"\n[ ! -f "$(dirname "$0")/../../.checks-fail" ]\n', 0o755);
  put(path.join(dir, 'docs/ai/merge-policy.yaml'), [
    'version: 1', 'kinds:', '  - id: docs', '    globs: ["docs/**"]', 'lanes:', '  - id: lane-b',
    '    decision_ref: budget-b@2026-10-03T22:01:00Z', '    decision_match: "MERGE LANE budget b"', '    signed_by: owner-login',
    '    kinds: [docs]', '    merge_reaches: nothing', '    max_ceremony: 3', `    marker: ${LANE}`, '',
  ].join('\n'));
  put(path.join(dir, 'docs/ai/decisions.jsonl'), `${JSON.stringify({ type: 'hitl_decision', ref_id: 'budget-b', ts: '2026-10-03T22:01:00Z', owner_signoff: true, actor: 'owner-login', decision: 'MERGE LANE budget b approved' })}\n`);
  put(path.join(dir, 'docs/ai/EVENTS.jsonl'), `${JSON.stringify({ v: 1, ts: '2026-01-01T00:00:00.000Z', actor: 't', event: 'pr_sweep', ref: 'budget', payload: { pr: 71, lane: 'heavy', reviewer_bots: 'none', threads_seen: 0, threads_unresolved: 0, outcome: 'internal_substituted' } })}\n`);
  put(path.join(dir, '.gitignore'), '.bin/\npr.js\napi.js\npr.json\npids-*\n');
  git(dir, 'add', '-A');
  git(dir, 'commit', '-q', '-m', 'base');
  const base = git(dir, 'rev-parse', 'HEAD');
  put(path.join(dir, 'docs/changed.md'), 'a docs change\n');
  git(dir, 'add', '-A');
  git(dir, 'commit', '-q', '-m', 'head');
  const head = git(dir, 'rev-parse', 'HEAD');
  put(path.join(dir, 'pr.json'), JSON.stringify({ number: 71, state: 'OPEN', isDraft: false, baseRefName: 'main', baseRefOid: base, headRefOid: head, reviews: [], mergeStateStatus: 'CLEAN', autoMergeRequest: null, statusCheckRollup: [{ state: 'SUCCESS' }], body: '' }));
  put(path.join(dir, 'pr.js'), STUB);
  put(path.join(dir, 'api.js'), STUB);
  const bin = path.join(dir, '.bin');
  fs.mkdirSync(bin);
  if (withGh) nodeAs(path.join(bin, WIN ? 'gh.exe' : 'gh'));
  return { dir, bin, head, lane: `${LANE}=1 gh pr merge 71 --squash --match-head-commit ${head}` };
}
function nodeAs(file) {
  if (!WIN) { fs.symlinkSync(process.execPath, file); return; }
  try { fs.linkSync(process.execPath, file); } catch { fs.copyFileSync(process.execPath, file); }
}

// The launcher and the module, copied so that the budget can be short; `source` is the module text.
function gateWith(source) {
  const dir = scratch('gate');
  fs.copyFileSync(path.join(SCRIPTS, 'claude-hook-gate.sh'), path.join(dir, 'claude-hook-gate.sh'));
  put(path.join(dir, 'hook-gate.mjs'), source);
  return dir;
}
const MODULE_TEXT = fs.readFileSync(path.join(SCRIPTS, 'hook-gate.mjs'), 'utf8');
function shortBudget(ms) {
  assert.equal(MODULE_TEXT.split(BUDGET_LINE).length, 2, 'the module holds the budget line once');
  return gateWith(MODULE_TEXT.replace(BUDGET_LINE, () => `const MERGE_BUDGET_MS = ${ms};`));
}
// One gate run through the launcher, or through the module alone. PATH is the only PATH-like name in the environment.
function runGate(gate, name, project, command, env = {}, { module = false, searchPath } = {}) {
  const clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => k.toUpperCase() !== 'PATH' && !/^(AAI_|GIT_|CLAUDE_|GH_|NODE_)/.test(k)));
  const [cmd, args] = module ? [process.execPath, [path.join(gate, 'hook-gate.mjs'), name]] : ['bash', [path.join(gate, 'claude-hook-gate.sh'), name]];
  const r = spawnSync(cmd, args, {
    cwd: project.dir, input: payload(command, project.dir), encoding: 'utf8',
    env: { ...clean, PATH: searchPath ?? `${project.bin}${path.delimiter}${process.env.PATH}`, CLAUDE_PROJECT_DIR: project.dir, STUB_PR: path.join(project.dir, 'pr.json'), ...env },
  });
  return { code: r.status, stderr: r.stderr, stdout: r.stdout };
}

// A signal still reaches a zombie: a process that ended and whose parent has not read its exit code. In a container whose
// PID 1 never does that it stays one, so `ps` has to tell it from a running process.
const alive = (pid) => {
  try { process.kill(pid, 0); } catch (e) { return e.code === 'EPERM'; }
  return WIN || !/^\s*Z/.test(spawnSync('ps', ['-o', 'stat=', '-p', String(pid)], { encoding: 'utf8' }).stdout ?? '');
};
const pause = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
// Runs a hanging case. A slow machine may use the budget up before the stand-in is ready; the budget then doubles, so
// the case always judges a stand-in that did hang. `ready` is the number of processes the shape records.
function hangingRun(project, command, env, { hang, shape, ready, module }) {
  for (let budget = 3000, n = 0; budget < LIFE_MS; budget *= 2, n += 1) {
    const pidFile = path.join(project.dir, `pids-${hang.replace(/\W+/g, '-')}-${shape}-${n}`);
    fs.writeFileSync(pidFile, '');
    const r = runGate(shortBudget(budget), 'merge', project, command, { ...env, STUB_HANG: hang, STUB_SHAPE: shape, STUB_PIDS: pidFile }, { module });
    const notes = fs.readFileSync(pidFile, 'utf8').split(/\r?\n/).filter(Boolean);
    const pids = notes.filter((l) => l !== 'ended').map(Number);
    if (pids.length === ready) {
      assert.ok(!notes.includes('ended'), `${hang} ${shape}: the gate waited until the stand-in ended by itself`);
      return { ...r, pids };
    }
    assertOutOfTime(r, null, `${hang} ${shape}: the budget of ${budget} ms ended before the stand-in was ready`);
  }
  throw new Error(`${hang} ${shape}: the stand-in never became ready`);
}
// A killed process may need a moment to end, so this waits, far below LIFE_MS.
function assertGone(pids, label) {
  for (let i = 0; i < 200 && pids.some(alive); i += 1) pause(100);
  assert.deepEqual(pids.filter(alive), [], `${label}: processes left behind`);
}
const SHAPES = [
  ['plain', 1, 'hangs'],
  ['deaf', 2, 'ignores SIGTERM, with a child on its pipe that ignores it too'],
  ['gone', 2, 'answers and ends but leaves a child on its pipe'],
];

test('TEST-8903 a check that hangs denies through the launcher and leaves no process of its group', { skip: WIN && 'needs bash and process groups' }, async () => {
  // The parent becomes a program that never reads the exit code of its child, so the child stays a zombie.
  const parent = spawn('sh', ['-c', 'sh -c "exit 0" & echo $!; exec sleep 60'], { stdio: ['ignore', 'pipe', 'ignore'] });
  try {
    const [line] = await once(parent.stdout, 'data');
    assertGone([Number(String(line).trim())], 'a zombie');
    assert.ok(alive(parent.pid), 'its parent still runs');
  } finally { parent.kill('SIGKILL'); }
  const project = makeProject('hung');
  const { dir, bin, lane } = project;
  assert.deepEqual(runGate(gateWith(MODULE_TEXT), 'merge', project, 'gh pr merge feature-x', OPERATOR), { code: 0, stderr: '', stdout: '' }, 'operator path: allowed when gh answers');
  assert.deepEqual(runGate(gateWith(MODULE_TEXT), 'merge', project, lane, { [LANE]: '1' }), { code: 0, stderr: '', stdout: '' }, 'lane path: allowed when gh answers');
  for (const [shape, ready, what] of SHAPES) {
    const r = hangingRun(project, 'gh pr merge feature-x', OPERATOR, { hang: 'pr view feature-x', shape, ready });
    assertOutOfTime(r, 'gh pr view feature-x --json number', `operator path, gh ${what}`);
    assertGone(r.pids, `operator path, gh ${what}`);
  }
  // gh below merge-policy.mjs, at its first and at its last read.
  for (const hang of ['mergeStateStatus', 'api graphql']) {
    const r = hangingRun(project, lane, { [LANE]: '1' }, { hang, shape: 'deaf', ready: 2 });
    assertOutOfTime(r, 'merge-policy.mjs --check --pr 71', `lane path, gh ${hang}`);
    assertGone(r.pids, `lane path, gh ${hang}`);
  }
  // git below lane-gate.mjs: node under the name git cannot run `git rev-parse`, so a small sh stand-in starts the script.
  put(path.join(dir, 'git.js'), STUB);
  put(path.join(bin, 'git'), `#!/bin/sh\nexec "${process.execPath}" "${path.join(dir, 'git.js')}" "$@"\n`, 0o755);
  const r = hangingRun(project, 'gh pr merge 71', OPERATOR, { hang: 'git', shape: 'deaf', ready: 2 });
  assertOutOfTime(r, 'lane-gate.mjs --sweep-check --pr 71', 'operator path, git below the sweep check');
  assertGone(r.pids, 'operator path, git below the sweep check');
});

test('TEST-8904 a missing gh and every answer of gh decide as the module at f43c5984 did, only a hang denies', { skip: WIN && 'needs bash' }, () => {
  const old = spawnSync('git', ['show', `${BASE_SHA}:.aai/scripts/hook-gate.mjs`], { cwd: ROOT, encoding: 'utf8', maxBuffer: 1 << 24 });
  assert.equal(old.status, 0, `git show ${BASE_SHA} failed (a full-history checkout is required): ${old.stderr}`);
  const before = gateWith(old.stdout);
  const now = gateWith(MODULE_TEXT);
  const project = makeProject('answers');
  // node and every program of /usr/bin and /bin except gh, which hosted runners ship there.
  const noGh = scratch('nogh');
  fs.symlinkSync(process.execPath, path.join(noGh, 'node'));
  for (const d of ['/usr/bin', '/bin']) {
    for (const f of fs.readdirSync(d)) {
      if (f !== 'gh' && f !== 'node') { try { fs.symlinkSync(path.join(d, f), path.join(noGh, f)); } catch { /* linked from the other directory */ } }
    }
  }
  const commands = [
    ['gh pr merge 71', OPERATOR], ['gh pr merge 72', OPERATOR], ['gh pr merge feature-x', OPERATOR], ['gh pr merge --squash', OPERATOR],
    ['git merge feature-x', OPERATOR], ['az repos pr update --id 71 --status completed', OPERATOR], [project.lane, { [LANE]: '1' }], ['gh pr merge 71', {}],
  ];
  const seen = new Set();
  for (const [state, env, searchPath] of [['answers', {}], ['fails', { STUB_ANSWER: 'error' }], ['answers nonsense', { STUB_ANSWER: 'useless' }], ['is missing', {}, noGh]]) {
    for (const [command, marker] of commands) {
      const args = ['merge', project, command, { ...env, ...marker }, { searchPath }];
      const want = runGate(before, ...args);
      assert.deepEqual(runGate(now, ...args), want, `gh ${state}: ${command}`);
      seen.add(`${state} ${want.code}`);
    }
  }
  for (const state of ['answers', 'fails', 'answers nonsense', 'is missing']) for (const code of [0, 2]) assert.ok(seen.has(`${state} ${code}`), `gh ${state}: some command decides ${code}`);
  const hung = hangingRun(project, 'gh pr merge feature-x', OPERATOR, { hang: 'pr view', shape: 'plain', ready: 1 });
  assertOutOfTime(hung, 'gh pr view feature-x', 'the same gh hanging');
  assertGone(hung.pids, 'the same gh hanging');
});

test('TEST-8905 the commit, state-dump and stop-nudge gates have no limit', { skip: WIN && 'needs bash' }, () => {
  // 1 ms: far too short for any program, so a gate that had the limit could not wait for its check.
  const gate = shortBudget(1);
  const project = makeProject('others');
  assert.deepEqual(runGate(gate, 'commit', project, 'git commit -m x'), { code: 0, stderr: '', stdout: '' });
  put(path.join(project.dir, '.checks-fail'), '');
  const denied = runGate(gate, 'commit', project, 'git commit -m x');
  assert.equal(denied.code, 2);
  assert.equal(denied.stderr, [
    'AAI pre-commit gate blocked this commit (.aai/scripts/pre-commit-checks.sh exited non-zero):', 'stub check',
    'Fix the reported errors, then retry the commit. (Hook mirrors the existing gate; RFC-0010.)', ''].join('\n'));
  assert.equal(runGate(gate, 'state-dump', project, "python -c \"yaml.dump(d, open('docs/ai/STATE.yaml','w'))\"").code, 2);
  assert.equal(runGate(gate, 'state-dump', project, 'ls').code, 0);
  put(path.join(project.dir, 'docs/ai/STATE.yaml'), '  status: in_progress\n');
  const nudge = runGate(gate, 'stop-nudge', project, 'x');
  assert.equal(nudge.code, 0);
  assert.match(nudge.stdout, /^AAI wrap-up nudge:/);
  // The commit check is started without any limit, whatever the clock says; the merge check on the same clock is not.
  let clock = 0;
  const limits = [];
  const deps = fakeDeps([], (i, opts) => { limits.push(opts.timeoutMs); clock += 3600000; return null; }, { now: () => clock });
  const input = (command) => ({ payload: payload(command), env: OPERATOR, root: project.dir });
  assert.equal(decide('commit', input('git commit -m x'), deps).code, 0);
  assert.deepEqual(limits, [undefined]);
  assertOutOfTime(decide('merge', input('gh pr merge feature-x'), deps), 'lane-gate.mjs', 'the merge gate on the same clock');
  assertOutOfTime(runGate(gate, 'merge', project, 'gh pr merge 71', OPERATOR), 'lane-gate.mjs', 'the merge gate with the same module');
});

test('TEST-8906 the module alone denies a hanging gh on every platform and ends the process it started', (t) => {
  const project = makeProject('module');
  for (const [shape, ready, what] of SHAPES) {
    const r = hangingRun(project, 'gh pr merge feature-x', OPERATOR, { hang: 'pr view feature-x', shape, ready, module: true });
    assertOutOfTime(r, 'gh pr view feature-x --json number', `gh ${what}`);
    const own = r.pids[ready - 1];
    assertGone(WIN ? [own] : r.pids, `gh ${what}`);
    if (WIN && ready === 2) {
      t.diagnostic(`${shape}: the child of gh is ${alive(r.pids[0]) ? 'still running' : 'gone'} after the deny`);
      try { process.kill(r.pids[0], 'SIGKILL'); } catch { /* it is gone */ }
      assertGone(r.pids, `gh ${what}, after the test ended the child`);
    }
  }
});
