import test from 'node:test';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { appendFile, cp, lstat, mkdir, mkdtemp, readFile, readdir, realpath, rename, rm, writeFile } from 'node:fs/promises';
import { request as httpRequest } from 'node:http';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { pathToFileURL } from 'node:url';
import { basename, delimiter, dirname, join, relative, resolve as resolvePath } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { runInNewContext } from 'node:vm';

const source = fileURLToPath(new URL('../../', import.meta.url));
const scriptDir = join(source, '.aai/scripts');
const stateTemplate = join(source, '.aai/templates/STATE_TEMPLATE.yaml');
// The server or a runner may hold the database for a moment.
function openRuns(file) {
  const db = new DatabaseSync(file);
  db.exec('PRAGMA busy_timeout = 1500');
  return db;
}
const issue = ref => `docs/issues/CHANGE-DRAFT-${ref}.md`;
const spec = ref => `docs/specs/SPEC-DRAFT-spec-${ref}.md`;

async function put(root, rel, content, options) {
  const file = join(root, rel);
  await mkdir(dirname(file), { recursive: true });
  await writeFile(file, content, options);
  return file;
}

// Live is not a subagent: the tools it launches must not inherit the single-writer refusal.
const cleanEnv = () => {
  const env = { ...process.env };
  delete env.AAI_ROLE;
  return env;
};

function command(executable, args, cwd, { env = cleanEnv(), timeout = 15_000 } = {}) {
  return execFileSync(executable, args, {
    cwd, env, encoding: 'utf8', windowsHide: true, timeout, stdio: ['ignore', 'pipe', 'pipe'],
  });
}

// Long enough for a ship on a slow Windows runner, whose worktree is prepared after the start is answered.
async function waitFor(read, predicate, description, timeoutMs = 30_000) {
  const deadline = Date.now() + timeoutMs;
  let value;
  while (Date.now() < deadline) {
    value = await read();
    if (predicate(value)) return value;
    await delay(50);
  }
  assert.fail(`${description}: ${JSON.stringify(value)}`);
}

async function temporary(t, label) {
  const root = await realpath(await mkdtemp(join(tmpdir(), `aai-${label} & fixture `)));
  const processes = [];
  t.after(async () => {
    for (const { child, closed } of processes) {
      child.kill('SIGTERM');
      // The server first ends its agents, which takes up to its 4 s grace.
      const force = setTimeout(() => child.kill('SIGKILL'), 10_000);
      try { await closed; } finally { clearTimeout(force); }
    }
    await rm(root, { recursive: true, force: true, maxRetries: 5 });
  });
  return { root, processes };
}

async function initialize(checkout) {
  await cp(scriptDir, join(checkout, '.aai/scripts'), { recursive: true });
  await cp(join(source, '.aai/INTAKE_COMMON.md'), join(checkout, '.aai/INTAKE_COMMON.md'));
  for (const rel of ['AGENTS.md', 'ORCHESTRATION.prompt.md', 'SKILL_WORKTREE.prompt.md', 'templates/STATE_TEMPLATE.yaml', 'system/AAI_PIN.md']) {
    await mkdir(dirname(join(checkout, '.aai', rel)), { recursive: true });
    await cp(join(source, '.aai', rel), join(checkout, '.aai', rel));
  }
  await put(checkout, 'docs/ai/STATE.yaml', await readFile(stateTemplate, 'utf8'));
}

async function fixture(t) {
  const scratch = await temporary(t, 'project-control');
  const checkout = join(scratch.root, 'main checkout');
  const other = join(scratch.root, 'linked checkout');
  await mkdir(checkout);
  command('git', ['init', '-q'], checkout);
  // A downstream checkout ignores the installed layer, which worktree-seed requires before it copies it.
  await put(checkout, '.gitignore', '.aai/\ndocs/ai/\n');
  command('git', ['add', '.gitignore'], checkout);
  command('git', ['-c', 'user.name=AAI Fixture', '-c', 'user.email=aai@example.test',
    '-c', 'commit.gpgsign=false', 'commit', '--no-verify', '-qm', 'Fixture'], checkout);
  command('git', ['worktree', 'add', '-q', '-b', 'fixture-linked', other], checkout);
  await Promise.all([initialize(checkout), initialize(other)]);
  return { ...scratch, checkout, other };
}

async function intake(root, ref, { status = 'draft', pr = null, title = ref } = {}) {
  const links = pr ? `\n  pr: [${pr}]` : '';
  return put(root, issue(ref),
    `---\nid: ${ref}\ntype: change\nnumber: null\nstatus: ${status}\nlinks:${links}\n  commits: []\n---\n\n# ${title}\n\n## Summary\n\n${title}.\n`);
}

function state(checkout, ...args) {
  return command(process.execPath, [join(checkout, '.aai/scripts/state.mjs'), ...args], checkout);
}

function stateItem(checkout, ref, phase, status, specPath) {
  state(checkout, 'set-focus', '--type', 'intake_change', '--ref', ref, '--path', issue(ref));
  state(checkout, 'set-phase', '--ref', ref, '--phase', phase, '--status', status,
    ...(specPath ? ['--spec-path', specPath] : []));
}

// The dedicated worktree a ship run from `checkout` lands in, and its board identity.
const dedicated = (checkout, ref) => join(dirname(checkout), `${basename(checkout)}-feature-${ref}`);
const treeId = (view, ref) => view.worktrees.find(item => item.label === `feature/${ref}`)?.id;
const taskIn = (view, ref, tree = treeId(view, ref)) => view.tasks.find(task => task.ref === ref && task.worktree === tree);
// The worktree of a ship is prepared in the background: its card has a run once that is done.
const prepared = (get, ref) => waitFor(get, data => taskIn(data, ref)?.run, `${ref} runs in its worktree`, 30_000);
const turnLog = async cwd => (await readFile(join(cwd, 'agent-turns.jsonl'), 'utf8')).trim().split('\n').map(JSON.parse);

async function server(fixture, bin, { restrictPath = false } = {}) {
  const socket = createServer();
  await new Promise(resolve => socket.listen(0, '127.0.0.1', resolve));
  const port = socket.address().port;
  await new Promise((resolve, reject) => socket.close(error => error ? reject(error) : resolve()));
  const { checkout } = fixture;
  const origin = `http://127.0.0.1:${port}`;
  const env = cleanEnv();
  const pathKey = Object.keys(env).find(key => key.toLowerCase() === 'path') ?? 'PATH';
  env[pathKey] = restrictPath
    ? [bin, dirname(process.execPath), dirname(execFileSync(process.platform === 'win32' ? 'where' : 'which', ['git'], { encoding: 'utf8' }).split(/\r?\n/)[0]),
      // Git for Windows runs a local fetch through its own sh, which the git first on PATH may not add itself.
      ...(process.platform === 'win32' ? [join(command('git', ['--exec-path'], checkout).trim(), '../../../usr/bin')] : [])].join(delimiter)
    : [bin, env[pathKey]].filter(Boolean).join(delimiter);
  const child = spawn(process.execPath, [join(checkout, '.aai/scripts/aai-live-serve.mjs'),
    '--port', String(port), '--no-live-status'], {
    cwd: checkout, env, windowsHide: true, stdio: ['ignore', 'ignore', 'pipe'],
  });
  let stderr = '';
  child.stderr.setEncoding('utf8').on('data', chunk => { stderr += chunk; });
  const closed = new Promise(resolve => child.on('close', resolve));
  fixture.processes.push({ child, closed });
  const page = await waitFor(async () => {
    assert.equal(child.exitCode, null, stderr);
    try { return await (await fetch(origin)).text(); } catch { return ''; }
  }, value => value.includes('data-capability'), 'served dashboard');
  const capability = page.match(/data-capability="([a-f0-9]{64})"/)?.[1];
  assert.ok(capability);
  async function get(route = '/project', status = 200) {
    const response = await fetch(origin + route, { headers: { 'x-aai-live-token': capability } });
    const json = await response.json();
    assert.equal(response.status, status, JSON.stringify(json));
    return json;
  }
  function post(route, data, requestOrigin = origin) {
    return fetch(origin + route, {
      method: 'POST',
      headers: { 'x-aai-live-token': capability, origin: requestOrigin, 'content-type': 'application/json' },
      body: JSON.stringify(data),
    });
  }
  const diagnostics = () => `server exit=${child.exitCode} signal=${child.signalCode} stderr=${stderr.slice(-2000)}`;
  return { origin, get, post, child, closed, diagnostics };
}

test('TEST-001: project board and task detail use linked checkout state and matching evidence', { timeout: 45_000 }, async t => {
  const f = await fixture(t);
  await Promise.all([
    intake(f.checkout, 'draft-ready'),
    intake(f.checkout, 'work-running', { status: 'implementing' }),
    intake(f.checkout, 'awaiting-review', { status: 'implementing', pr: 'https://github.com/acme/project/pull/42' }),
    intake(f.checkout, 'already-done', { status: 'done' }),
    intake(f.other, 'linked-choice', { status: 'implementing' }),
    put(f.other, 'docs/releases/REL-DRAFT-next-release.md', '---\nid: next-release\ntype: release\nstatus: draft\n---\n# Next release\n'),
  ]);
  const specPath = spec('work-running');
  await put(f.checkout, specPath, `---
id: spec-work-running
type: spec
status: implementing
links:
  requirement: work-running
---
# Running specification

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | Verified behavior. | done | TEST-001 | — | — |
| Spec-AC-02 | Planned behavior. | planned | — | — | — |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-001 | Spec-AC-01 | integration | \`tests/fixture.test.mjs\` | Verify correct behavior. | — | green |
| TEST-002 | Spec-AC-02 | integration | \`tests/fixture.test.mjs\` | Work still planned. | — | planned |
`);
  await put(f.checkout, 'docs/ai/EVENTS.jsonl', JSON.stringify({ event: 'work_item_closed', ref: 'already-done', ts: '2026-12-03T19:58:12Z' }) + '\n');
  const validation = 'docs/ai/reports/VALIDATION-fixture.md';
  const review = 'docs/ai/reviews/REVIEW-mismatched.md';
  await put(f.checkout, validation, `ref: work-running\nspec_path: ${specPath}\n`);
  await put(f.checkout, review, 'ref: another-task\n');
  stateItem(f.checkout, 'work-running', 'code_review', 'in_progress', specPath);
  state(f.checkout, 'set-validation', '--status', 'pass', '--ref', 'work-running', '--evidence', validation);
  state(f.checkout, 'set-code-review', '--status', 'pass', '--scope', 'fixture reports', '--report', review);
  stateItem(f.other, 'linked-choice', 'planning', 'blocked');
  state(f.other, 'set-human-input', '--required', 'true', '--question', 'Which approach?', '--reason', '[HITL-4] Ready for answer');

  const { get, post } = await server(f);
  const view = await get();
  assert.ok(Array.isArray(view.worktrees), 'dashboard returns the checkout inventory');
  assert.equal(view.worktrees.length, 2);
  const target = ref => {
    const task = view.tasks.find(item => item.ref === ref);
    assert.ok(task, ref);
    return task;
  };
  assert.deepEqual(Object.fromEntries(['draft-ready', 'work-running', 'awaiting-review', 'already-done', 'linked-choice', 'next-release']
    .map(ref => [ref, target(ref).status])), {
    'draft-ready': 'draft', 'work-running': 'running', 'awaiting-review': 'pull-request',
    'already-done': 'done', 'linked-choice': 'waiting', 'next-release': 'draft',
  });
  const release = await get(`/project/task/${target('next-release').worktree}/next-release`);
  assert.match(release.intake.html, /Next release/);
  assert.equal(target('awaiting-review').pr.number, 42);
  assert.equal(target('already-done').completedAt, '2026-12-03T19:58:12.000Z');
  assert.equal(target('work-running').completedAt, null);
  await t.test('completion dates survive an event ledger larger than a document', async () => {
    await intake(f.checkout, 'later-done', { status: 'done' });
    const ledger = join(f.checkout, 'docs/ai/EVENTS.jsonl');
    const update = JSON.stringify({ event: 'doc_lifecycle', payload: { reason: 'Změna dokumentace. '.repeat(24) } }) + '\n';
    const padding = update.repeat(Math.floor((2 * 1024 * 1024) / Buffer.byteLength(update)) + 1);
    const closed = JSON.stringify({ event: 'work_item_closed', ref: 'later-done', ts: '2026-12-04T11:23:00Z' });
    await appendFile(ledger, `${padding}${closed}\n{"event":"work_item_closed"`);

    const updated = await get();
    const completedAt = ref => updated.tasks.find(task => task.ref === ref)?.completedAt;
    assert.equal(completedAt('already-done'), '2026-12-03T19:58:12.000Z');
    assert.equal(completedAt('later-done'), '2026-12-04T11:23:00.000Z');
  });
  assert.notEqual(target('linked-choice').worktree, target('work-running').worktree);
  assert.deepEqual(target('work-running').progress, { done: 1, total: 2 });
  const detail = await get(`/project/task/${target('work-running').worktree}/work-running`);
  assert.match(detail.spec.html, /Running specification/);
  assert.deepEqual(detail.criteria.map(({ id, status }) => [id, status]), [
    ['Spec-AC-01', 'done'], ['Spec-AC-02', 'planned'],
  ]);
  assert.deepEqual(detail.tests.map(({ id, path, status }) => [id, path, status]), [
    ['TEST-001', 'tests/fixture.test.mjs', 'green'], ['TEST-002', 'tests/fixture.test.mjs', 'planned'],
  ]);
  assert.deepEqual(detail.validation, { status: 'pass', ref: 'work-running', evidence: [validation] });
  assert.deepEqual(detail.review, { status: 'unknown', ref: null, evidence: [] });
  const report = await get(`/project/evidence/${target('work-running').worktree}/work-running/validation/0`);
  assert.equal(report.path, validation);
  assert.match(report.html, /work-running/);
  const unrelated = await get(`/project/evidence/${target('linked-choice').worktree}/work-running/validation/0`, 400);
  assert.match(unrelated.error, /pracovní kopii|dostupný/);
  const decision = view.decisions.find(item => item.ref === 'linked-choice');
  assert.equal(decision?.prompt, 'Which approach?');
  const wrongTree = await post('/project/decisions/HITL-4', { worktree: target('work-running').worktree, choice: 'Wrong tree' });
  assert.equal(wrongTree.status, 409);
  for (const choice of ['Original answer', 'Repeated answer']) {
    const answer = await post('/project/decisions/HITL-4', { worktree: decision.worktree, choice });
    assert.equal(answer.status, 200);
    assert.equal((await answer.json()).recorded.answer, 'Original answer');
  }
  const records = (await readFile(join(f.other, 'docs/ai/hitl-answers.jsonl'), 'utf8')).trim().split('\n').map(JSON.parse);
  assert.deepEqual(records.map(({ ref, answer }) => [ref, answer]), [['linked-choice', 'Original answer']]);
});

test('TEST-003: discovery resolves native commands and Windows npm shims without executing arbitrary wrappers', async t => {
  const { detectLiveAgents } = await import('../../.aai/scripts/lib/live-agent-discovery.mjs');
  const { root } = await temporary(t, 'agent-discovery');
  const wired = list => Object.fromEntries(list.map(agent => [agent.id, agent]));
  if (process.platform !== 'win32') {
    const posix = join(root, 'posix bin');
    await put(posix, 'codex', '#!/usr/bin/env node\n', { mode: 0o700 });
    await put(posix, 'gemini', '#!/usr/bin/env node\n', { mode: 0o700 });
    const posixAgents = wired(detectLiveAgents({ platform: 'linux', path: `"${posix}"` }));
    assert.deepEqual(posixAgents.codex.launch, { executable: join(posix, 'codex'), prefix: [] });
    assert.equal(posixAgents.claude.detected, false);
    assert.equal(posixAgents.gemini.detected, true);
    assert.equal(posixAgents.gemini.available, false);
  }
  const windows = join(root, 'windows bin');
  await put(windows, 'codex.cmd', '@exit /b 127\r\n');
  await put(windows, 'claude.exe', 'discovery-only fixture');
  await put(windows, 'gemini.cmd', '@exit /b 127\r\n');
  const entry = await put(windows, 'node_modules/@openai/codex/bin/codex.js', '');
  const winAgents = wired(detectLiveAgents({ platform: 'win32', path: `"${windows}";relative` }));
  assert.deepEqual(winAgents.codex.launch, { executable: process.execPath, prefix: [entry] });
  assert.deepEqual(winAgents.claude.launch, { executable: join(windows, 'claude.exe'), prefix: [] });
  assert.equal(winAgents.gemini.detected, true);
  assert.equal(winAgents.gemini.launch, undefined);
  await rm(entry);
  const unresolved = wired(detectLiveAgents({ platform: 'win32', path: windows }));
  assert.equal(unresolved.codex.detected, true);
  assert.equal(unresolved.codex.available, false);
  assert.equal(unresolved.codex.launch, undefined);
});

async function installAgent(bin) {
  const standIn = `const fs = require('node:fs');
const { createHash } = require('node:crypto');
const args = process.argv.slice(2);
const prompt = fs.readFileSync(0, 'utf8');
const isShip = prompt.includes('.aai/SKILL_SHIP.prompt.md');
const classified = prompt.includes('Classify the required policy');
const resume = args.includes('resume');
const path = process.cwd();
const hex = createHash('sha256').update(path + ':' + (isShip ? 'ship' : 'intake')).digest('hex').slice(0, 32);
const original = hex.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');
const session = resume ? args.at(-2) : original;
fs.appendFileSync('agent-turns.jsonl', JSON.stringify({ args, prompt, path, session }) + '\\n');
const emit = value => console.log(JSON.stringify(value));
emit({ type: 'thread.started', thread_id: session });
if (prompt.includes('Normalize an AAI dashboard draft')) {
  const text = prompt.includes('Reject normalization') ? 'not valid JSON' : JSON.stringify({
    title: 'Validate the sample request', description: 'Keep the original request parameters.',
  });
  emit({ type: 'item.completed', item: { type: 'agent_message', text } });
} else {
  const text = classified ? 'OTHER' : 'Příjem úlohy dokončen.';
  emit({ type: 'item.completed', item: { type: 'agent_message', text } });
}
`;
  if (process.platform === 'win32') {
    await put(bin, 'codex.cmd', '@exit /b 127\r\n');
    await put(bin, 'node_modules/@openai/codex/bin/codex.js', standIn);
  } else await put(bin, 'codex', '#!/usr/bin/env node\n' + standIn, { mode: 0o700 });
}

test('TEST-004: typed dashboard actions launch intake and ship in the exact checkout and resume the same session', { timeout: 120_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installAgent(bin);
  await installClaude(bin);
  await Promise.all([intake(f.checkout, 'ship-primary'), intake(f.checkout, 'second-local'),
    intake(f.other, 'ship-separate')]);
  const { get, post } = await server(f, bin);
  const initial = await get();
  const main = initial.tasks.find(task => task.ref === 'ship-primary').worktree;
  const linked = initial.tasks.find(task => task.ref === 'ship-separate').worktree;
  assert.notEqual(linked, main);
  const request = async (action, data, status) => {
    const response = await post('/project/' + action, data);
    const value = await response.json();
    assert.equal(response.status, status, JSON.stringify(value));
    return value;
  };
  await request('create', { worktree: linked, title: 'Reject normalization', description: 'An invalid result writes no draft.' }, 400);
  await assert.rejects(readFile(join(f.other, issue('reject-normalization'))), { code: 'ENOENT' });
  const created = await request('create', {
    worktree: linked, title: 'Zkušební podnět & kontrola', description: 'Zachovat původní parametry zadání.',
  }, 201);
  assert.equal(created.ref, 'validate-the-sample-request');
  const englishDraft = await readFile(join(f.other, created.path), 'utf8');
  assert.match(englishDraft, /Keep the original request parameters\./);
  assert.doesNotMatch(englishDraft, /Zachovat|Zkušební/);
  await assert.rejects(readFile(join(f.checkout, created.path)), { code: 'ENOENT' });
  await request('assign', { worktree: '0'.repeat(16), ref: created.ref, agent: 'codex' }, 400);
  for (const [worktree, ref] of [[main, 'ship-primary'], [main, 'second-local'], [linked, 'ship-separate'], [linked, created.ref]]) {
    await request('assign', { worktree, ref, agent: ref === created.ref ? 'codex' : 'claude' }, 202);
  }
  const start = (worktree, ref, mode) => post('/project/start', { worktree, ref, mode });
  // A linked checkout already dedicated to its ref runs the ship in place; a primary checkout never does.
  state(f.other, 'set-focus', '--type', 'intake_change', '--ref', 'ship-separate', '--path', issue('ship-separate'));
  state(f.other, 'set-worktree', '--user-decision', 'worktree', '--base-ref', 'main', '--branch', 'fixture-linked', '--path', f.other);
  const duplicate = await Promise.all([start(main, 'ship-primary', 'ship'), start(main, 'ship-primary', 'ship')]);
  assert.deepEqual(duplicate.map(response => response.status).sort(), [202, 409]);
  for (const response of duplicate) await response.json();
  const running = await waitFor(get, data => taskIn(data, 'ship-primary')?.run?.session, 'running ship');
  const shipTree = treeId(running, 'ship-primary');
  const session = taskIn(running, 'ship-primary').run.session;
  assert.equal(taskIn(running, 'ship-primary', main).run.state, 'moved');
  await request('start', { worktree: main, ref: 'second-local', mode: 'ship' }, 202);
  await waitFor(get, data => taskIn(data, 'second-local')?.run?.state === 'pull-request', 'second ship from the same primary checkout');
  await request('start', { worktree: linked, ref: 'ship-separate', mode: 'ship' }, 202);
  await waitFor(get, data => taskIn(data, 'ship-separate', linked)?.run?.state === 'pull-request', 'independent ship');
  await request('pause', { worktree: shipTree, ref: 'ship-primary' }, 202);
  await waitFor(get, data => taskIn(data, 'ship-primary')?.run?.state === 'paused', 'paused ship');
  await request('resume', { worktree: shipTree, ref: 'ship-primary' }, 202);
  const after = await waitFor(get, data => taskIn(data, 'ship-primary')?.run?.state === 'pull-request', 'resumed ship');
  assert.equal(taskIn(after, 'ship-primary').run.session, session);

  await request('start', { worktree: linked, ref: created.ref, mode: 'intake' }, 202);
  await waitFor(get, data => data.tasks.find(task => task.ref === created.ref)?.run?.state === 'done', 'completed intake');
  const turns = turnLog;
  await assert.rejects(readFile(join(f.checkout, 'agent-turns.jsonl')), { code: 'ENOENT' }, 'the primary checkout never hosts a ship agent');
  const mainTurns = await turns(dedicated(f.checkout, 'ship-primary'));
  assert.equal((await turns(dedicated(f.checkout, 'second-local'))).length, 1);
  const allOtherTurns = await turns(f.other);
  const preparationTurns = allOtherTurns.filter(turn => turn.prompt.includes('Normalize an AAI dashboard draft'));
  assert.equal(preparationTurns.length, 2);
  assert.ok(preparationTurns.every(turn => turn.args.includes('read-only')));
  const otherTurns = allOtherTurns.filter(turn => !preparationTurns.includes(turn));
  assert.equal(mainTurns.length, 2);
  assert.equal(otherTurns.length, 3);
  for (const [first, resumed] of [[mainTurns[0], mainTurns[1]], [otherTurns[1], otherTurns[2]]]) {
    assert.equal(first.session, resumed.session);
    assert.ok(resumed.args.includes(first.session));
  }
  for (const [cwd, entries] of [[dedicated(f.checkout, 'ship-primary'), mainTurns], [f.other, otherTurns]]) {
    for (const turn of entries) assert.equal(relative(cwd, turn.path), '');
  }
  assert.match(mainTurns[0].prompt, /\.aai\/SKILL_SHIP\.prompt\.md.*docs\/issues\/CHANGE-DRAFT-ship-primary\.md/);
  assert.match(otherTurns[0].prompt, /\.aai\/SKILL_SHIP\.prompt\.md.*CHANGE-DRAFT-ship-separate/);
  assert.match(otherTurns[2].prompt, /\.aai\/SKILL_INTAKE\.prompt\.md.*CHANGE-DRAFT-validate-the-sample-request/);
  assert.ok(mainTurns.every(turn => turn.args.includes('acceptEdits')));
  assert.ok(otherTurns[2].args.includes('workspace-write'));
});

test('TEST-6470: a linked checkout keeps a ship run unless its worktree decision names another ride', { timeout: 90_000 }, async t => { // spec-worktree-decision-bound-to-ride TEST-009
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const refs = { own: 'ship-own', unbound: 'ship-unbound', foreign: 'ship-foreign' };
  await Promise.all(Object.values(refs).map(ref => intake(f.other, ref)));
  const { get, post } = await server(f, bin);
  const linked = (await get()).tasks.find(task => task.ref === refs.own).worktree;
  const focus = ref => state(f.other, 'set-focus', '--type', 'intake_change', '--ref', ref, '--path', issue(ref));
  const decide = () => state(f.other, 'set-worktree', '--user-decision', 'worktree', '--base-ref', 'main', '--branch', 'fixture-linked', '--path', f.other);
  const ship = async (ref, tree) => {
    assert.equal((await post('/project/assign', { worktree: linked, ref, agent: 'claude' })).status, 202);
    assert.equal((await post('/project/start', { worktree: linked, ref, mode: 'ship' })).status, 202);
    await waitFor(get, data => taskIn(data, ref, tree)?.run?.state === 'pull-request', ref);
  };
  const file = join(f.other, 'docs/ai/STATE.yaml');
  const inPlace = async () => (await turnLog(f.other).catch(() => [])).length;

  focus(refs.own);
  decide();
  assert.match(await readFile(file, 'utf8'), /worktree:[\s\S]*?ref_id: ship-own/);
  await ship(refs.own, linked);
  assert.equal(await inPlace(), 1, 'the ride\'s own decision keeps the run in place');

  focus(refs.unbound);
  decide();
  const text = (await readFile(file, 'utf8')).replaceAll('\r\n', '\n'); // Windows checks the template out with CRLF, and a write keeps it
  const legacy = text.replace(/^(worktree:\n(?: {2}.*\n)*?) {2}ref_id: .*\n/m, '$1');
  assert.notEqual(legacy, text);
  await put(f.other, 'docs/ai/STATE.yaml', legacy);
  await ship(refs.unbound, linked);
  assert.equal(await inPlace(), 2, 'a decision with no ride keeps the run in place');

  focus(refs.own);
  decide();
  focus(refs.foreign);
  await ship(refs.foreign);
  assert.equal(await inPlace(), 2, 'another ride\'s decision does not host this run');
  assert.equal((await turnLog(dedicated(f.checkout, refs.foreign))).length, 1);
});

test('A saved early answer resumes once after parking and a failed run can resume', { timeout: 120_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await intake(f.checkout, 'park-early');
  await intake(f.checkout, 'ship-transient');
  const { get, post } = await server(f, bin);
  const primary = (await get()).tasks.find(task => task.ref === 'park-early').worktree;
  for (const ref of ['park-early', 'ship-transient']) {
    assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  }
  // Ship runs live in their own dedicated worktree, so every later action addresses that card.
  const run = async (ref, tree) => taskIn(await get(), ref, tree)?.run;
  assert.equal((await post('/project/start', { worktree: primary, ref: 'park-early', mode: 'ship' })).status, 202);
  const parkTree = treeId(await prepared(get, 'park-early'), 'park-early');
  const parkRoot = dedicated(f.checkout, 'park-early');
  const original = await waitFor(() => run('park-early', parkTree), item => item?.state === 'starting' && item.session, 'early run session');
  stateItem(parkRoot, 'park-early', 'planning', 'blocked');
  state(parkRoot, 'set-human-input', '--required', 'true', '--question', 'What result should be shown?', '--reason', '[HITL-9] Park early');
  const answer = { worktree: parkTree, choice: 'Preserve the previous result' };
  for (const data of [answer, { ...answer, choice: 'A later reply' }]) {
    const response = await post('/project/decisions/HITL-9', data);
    assert.equal(response.status, 200);
    assert.equal((await response.json()).recorded.answer, answer.choice);
  }
  assert.equal((await run('park-early', parkTree)).state, 'starting');
  await put(parkRoot, 'allow-question-park', 'true');
  const resumed = await waitFor(() => run('park-early', parkTree), item => item?.state === 'pull-request', 'same session auto-resumes');
  assert.equal(resumed.session, original.session);
  assert.equal((await get()).decisions.find(item => item.token === 'HITL-9'), undefined);

  assert.equal((await post('/project/start', { worktree: primary, ref: 'ship-transient', mode: 'ship' })).status, 202);
  const transientTree = treeId(await prepared(get, 'ship-transient'), 'ship-transient');
  const failed = await waitFor(() => run('ship-transient', transientTree), item => item?.state === 'error', 'failed ship receipt');
  assert.ok(failed.session);
  assert.equal((await post('/project/resume', { worktree: transientTree, ref: 'ship-transient' })).status, 202);
  const recovered = await waitFor(() => run('ship-transient', transientTree), item => item?.state === 'pull-request', 'retried ship');
  assert.equal(recovered.session, failed.session);
  for (const ref of ['park-early', 'ship-transient']) {
    const sameTask = await turnLog(dedicated(f.checkout, ref));
    assert.equal(sameTask.length, 2);
    assert.equal(sameTask[0].session, sameTask[1].session);
    assert.ok(sameTask[1].args.includes(sameTask[0].session));
  }
});

test('TEST-008: dashboard preferences honor browser defaults, persist overrides, and work without storage', async t => {
  const f = await fixture(t);
  const { origin } = await server(f);
  const html = await (await fetch(origin)).text();
  assert.match(html, /<select id="panel-language">/);
  assert.match(html, /<select id="panel-theme">/);
  const script = await fetch(`${origin}/panel-preferences.js`);
  assert.equal(script.status, 200);
  const source = await script.text();
  const css = await (await fetch(`${origin}/project-panel.css`)).text();
  assert.match(css, /:root\[data-theme=dark\]/);
  assert.match(css, /color-scheme: dark/);

  function open(language, dark, preferences = new Map(), storageAvailable = true) {
    const root = { lang: '', dataset: {} };
    const document = new EventTarget();
    const system = new EventTarget();
    system.matches = dark;
    document.documentElement = root;
    const window = {};
    const localStorage = {
      getItem(key) {
        if (!storageAvailable) throw new Error('Storage disabled');
        return preferences.get(key);
      },
      setItem(key, value) {
        if (!storageAvailable) throw new Error('Storage disabled');
        preferences.set(key, value);
      },
    };
    runInNewContext(source, {
      document, Event, localStorage, matchMedia: () => system, navigator: { language }, window,
    });
    return { preferences, root, system, document, ui: window.aaiLiveUi };
  }

  const first = open('cs-CZ', true);
  let changes = 0;
  first.document.addEventListener('aai-live-language', () => changes++);
  assert.equal(first.root.lang, 'cs');
  assert.equal(first.root.dataset.theme, 'dark');
  assert.equal(first.ui.t('Done', 'Dokončeno'), 'Dokončeno');
  first.system.matches = false;
  first.system.dispatchEvent(new Event('change'));
  assert.equal(first.root.dataset.theme, 'light');
  first.ui.setLanguage('en');
  first.ui.setTheme('dark');
  first.ui.setLanguage('fr');
  first.ui.setTheme('sepia');
  assert.equal(changes, 1);
  assert.equal(first.ui.t('Done', 'Dokončeno'), 'Done');
  assert.equal(first.ui.diagnostic('Zadej odpověď.'), 'Enter an answer.');
  assert.equal(first.ui.diagnostic('Agent output'), 'Agent output');

  const restored = open('cs-CZ', false, first.preferences);
  assert.equal(restored.root.lang, 'en');
  assert.equal(restored.root.dataset.theme, 'dark');
  restored.ui.setTheme('system');
  assert.equal(restored.root.dataset.theme, 'light');

  const restricted = open('fr-FR', false, new Map(), false);
  assert.equal(restricted.root.lang, 'en');
  restricted.ui.setLanguage('cs');
  restricted.ui.setTheme('dark');
  assert.equal(restricted.root.lang, 'cs');
  assert.equal(restricted.root.dataset.theme, 'dark');
});


test('TEST-002 / TEST-003: Skill audit opens a persistent checkout-bound receipt and refuses forged actions', { timeout: 45_000 }, async t => {
  const f = await fixture(t);
  const wrapper = id => `---\nname: ${id}\ndescription: Inspect documentation from this checkout.\n---\n`;
  await put(f.other, '.claude/skills/aai-docs-audit/SKILL.md', wrapper('aai-docs-audit') + '\n# Installed guide\n\nRead `.aai/SKILL_DOCS_AUDIT.prompt.md`.\n');
  await put(f.other, '.aai/SKILL_DOCS_AUDIT.prompt.md', '# Canonical audit instructions\n\n<script>alert(1)</script>\n');
  await put(f.other, '.agents/skills/aai-update/SKILL.md', wrapper('aai-update'));
  await put(f.other, '.aai/scripts/docs-audit.mjs', `
    import { existsSync, readFileSync, appendFileSync } from 'node:fs';
    appendFileSync('audit-invocations.log', JSON.stringify({ args: process.argv.slice(2), cwd: process.cwd(), pid: process.pid }) + '\\n');
    let mode; try { mode = readFileSync('fixture-mode', 'utf8'); } catch {}
    if (mode === 'hang') {
      while (!existsSync('release-audit')) await new Promise(resolve => setTimeout(resolve, 25));
    }
    await new Promise(resolve => setTimeout(resolve, 600));
    console.log(mode === 'failure' ? 'Fixture audit failed' : 'Fixture audit passed');
    if (mode === 'failure') process.exitCode = 2;
  `);
  const a = await server(f);
  const inventory = await a.get();
  const linked = inventory.worktrees.find(item => item.label === 'fixture-linked').id;
  const primary = inventory.worktrees.find(item => item.id !== linked).id;
  const route = id => `/project/skills/${id}`;
  assert.deepEqual((await a.get(route(primary))).skills, []);
  const listed = await a.get(route(linked));
  assert.deepEqual(listed.skills.map(({ id, available }) => [id, available]), [
    ['aai-docs-audit', true], ['aai-update', true],
  ]);
  assert.deepEqual(listed.runs, []);
  const help = await a.get(`${route(linked)}/aai-docs-audit`);
  assert.deepEqual(help.source.map(item => item.path), [
    '.claude/skills/aai-docs-audit/SKILL.md', '.aai/SKILL_DOCS_AUDIT.prompt.md',
  ]);
  assert.match(help.source[0].html, /Installed guide/);
  assert.match(help.source[1].html, /Canonical audit instructions/);
  assert.doesNotMatch(help.source[1].html, /<script>/);
  await a.get(`${route(primary)}/aai-docs-audit`, 404);
  const added = await put(f.other, '.agents/skills/aai-example/SKILL.md', wrapper('aai-example'));
  assert.ok((await a.get(route(linked))).skills.some(item => item.id === 'aai-example'));
  await rm(added);
  assert.ok(!(await a.get(route(linked))).skills.some(item => item.id === 'aai-example'));
  assert.equal((await a.get(`${route(linked)}/update`)).reason, 'linked-worktree');
  assert.equal((await a.post('/project/skills/start', { worktree: linked, skill: 'aai-update' })).status, 400);
  assert.equal((await a.post('/project/skills/start', { worktree: linked, skill: '../docs-audit.mjs' })).status, 409);
  assert.equal((await a.post('/project/skills/start', { worktree: 'forged', skill: 'aai-docs-audit' })).status, 400);
  const launch = async connection => {
    const response = await connection.post('/project/skills/start', { worktree: linked, skill: 'aai-docs-audit' });
    assert.equal(response.status, 202);
    return response.json();
  };
  const [first, duplicate] = await Promise.all([launch(a), launch(a)]);
  assert.equal(first.id, duplicate.id);
  assert.notEqual(first.duplicate, duplicate.duplicate);
  const completed = await waitFor(() => a.get(route(linked)), value => value.runs[0]?.state === 'done', 'completed audit');
  assert.equal(completed.runs[0].id, first.id);
  assert.ok(completed.runs[0].finished);
  assert.match(completed.runs[0].output, /Fixture audit passed/);
  const invocations = async () => (await readFile(join(f.other, 'audit-invocations.log'), 'utf8')).trim().split('\n').map(JSON.parse);
  assert.deepEqual((await invocations()).map(({ args, cwd }) => ({ args, cwd })), [{ args: ['--check', '--no-event'], cwd: f.other }]);
  await assert.rejects(readFile(join(f.other, 'docs/ai/EVENTS.jsonl')), { code: 'ENOENT' });
  assert.deepEqual((await a.get()).drafts, []);

  await put(f.other, 'fixture-mode', 'failure');
  const failure = await launch(a);
  const failed = await waitFor(() => a.get(route(linked)), value => value.runs[0]?.state === 'failed', 'failed audit');
  assert.equal(failed.runs[0].id, failure.id);
  assert.equal(failed.runs[0].code, 2);
  await put(f.other, 'fixture-mode', 'hang');
  const active = await launch(a);
  const started = await waitFor(invocations, rows => rows.length === 3, 'old audit has started');
  const workerPid = started.at(-1).pid;
  assert.notEqual(workerPid, a.child.pid);
  t.after(() => writeFile(join(f.other, 'release-audit'), 'true').catch(() => {}));
  a.child.kill('SIGKILL');
  await a.closed;
  const b = await server(f);
  const recovered = await b.get(route(linked));
  assert.equal(recovered.runs.find(run => run.id === active.id).state, 'running');
  assert.deepEqual(await launch(b), { id: active.id, duplicate: true });
  assert.equal((await invocations()).length, 3);
  await put(f.other, 'release-audit', 'true');
  const finished = await waitFor(() => b.get(route(linked)), value => value.runs.find(run => run.id === active.id)?.state === 'done', 'same audit survives dashboard death');
  assert.ok(finished.runs.find(run => run.id === active.id).finished);

  await rm(join(f.other, 'release-audit'));
  const killed = await launch(b);
  const killing = await waitFor(invocations, rows => rows.length === 4, 'replacement audit has started');
  process.kill(killing.at(-1).pid, 'SIGKILL');
  const afterKill = await waitFor(() => b.get(route(linked)), value => value.runs.find(run => run.id === killed.id)?.state === 'interrupted', 'worker loss is observable');
  const interrupted = afterKill.runs.find(run => run.id === killed.id);
  assert.equal(interrupted.state, 'interrupted');
  assert.ok(Number.isFinite(Date.parse(interrupted.finished)));
  assert.equal(recovered.runs.find(run => run.id === first.id).state, 'done');
  assert.equal(recovered.runs.find(run => run.id === failure.id).state, 'failed');
  const receipts = openRuns(join(f.other, 'docs/ai/live/project-skills/decisions.sqlite'));
  const orphanStarted = new Date(Date.now() - 126_000).toISOString();
  try {
    receipts.prepare("INSERT INTO skill_runs (id, skill, owner, state, started, runner_owned) VALUES (?, ?, ?, 'running', ?, 1)")
      .run('fixture-orphan', 'aai-docs-audit', process.pid, orphanStarted);
  } finally { receipts.close(); }
  const orphan = (await b.get(route(linked))).runs.find(run => run.id === 'fixture-orphan');
  assert.equal(orphan.state, 'interrupted');
  assert.equal(orphan.reason, 'runner-lost');
  assert.equal(orphan.started, orphanStarted);
  assert.ok(Date.parse(orphan.finished) > Date.parse(orphan.started));
  assert.deepEqual((await b.get(route(linked))).runs.find(run => run.id === orphan.id), orphan);

  const history = openRuns(join(f.other, 'docs/ai/live/project-skills/decisions.sqlite'));
  try {
    const insert = history.prepare("INSERT INTO skill_runs (id, skill, owner, state, started, finished) VALUES (?, ?, ?, 'done', ?, ?)");
    const recent = new Date(Date.now() + 1_000).toISOString();
    for (let index = 0; index < 50; index++) insert.run(`fixture-newer-${index}`, 'aai-docs-audit', process.pid, recent, recent);
  } finally { history.close(); }
  const newest = await b.get(route(linked));
  assert.equal(newest.runs.length, 50);
  assert.equal(newest.hasOlderRuns, true);
  const older = await b.get(`${route(linked)}?page=1`);
  assert.equal(older.hasOlderRuns, false);
  assert.equal(older.runs.find(run => run.id === failure.id).state, 'failed');
  assert.equal(older.runs.find(run => run.id === killed.id).state, 'interrupted');
  await b.get(`${route(linked)}?page=-1`, 400);

  const locking = spawn(process.execPath, ['--input-type=module', '-e', `
    import { DatabaseSync } from 'node:sqlite';
    const db = new DatabaseSync(process.argv[1]);
    db.exec('BEGIN EXCLUSIVE');
    process.stdout.write('locked');
    setTimeout(() => { db.exec('COMMIT'); db.close(); }, 600);
  `, join(f.other, 'docs/ai/live/project-skills/decisions.sqlite')], { stdio: ['ignore', 'pipe', 'inherit'], windowsHide: true });
  const closed = new Promise(resolve => locking.once('close', resolve));
  f.processes.push({ child: locking, closed });
  const ready = await new Promise(resolve => {
    locking.stdout.once('data', chunk => resolve(chunk.toString()));
    locking.once('close', () => resolve(''));
  });
  assert.equal(ready, 'locked');
  assert.equal((await b.get(`${route(linked)}?page=1`)).runs.find(run => run.id === failure.id).state, 'failed');
  assert.equal(await closed, 0);
});

// Generated index is the document lifecycle authority; runtime remains independent.
async function indexedFixture(t) {
  const f = await fixture(t);
  for (const [rel, ref, type, status] of [
    ['docs/issues/CHANGE-0169-delivered.md', 'delivered', 'change', 'done'],
    ['docs/issues/CHANGE-DRAFT-indexed-draft.md', 'indexed-draft', 'change', 'draft'],
    ['docs/rfc/RFC-0012-active.md', 'active-rfc', 'rfc', 'accepted'],
    ['docs/specs/RES-0001-research.md', 'research', 'research', 'done'],
    ['docs/specs/RESEARCH-0002-legacy.md', 'legacy-research', 'research', 'implementing'],
    ['docs/specs/SPEC-0001-detail.md', 'spec-detail', 'spec', 'done'],
    ['docs/releases/REL-0001-release.md', 'release', 'release', 'done'],
  ]) await put(f.checkout, rel, `---\nid: ${ref}\ntype: ${type}\nstatus: ${status}\n---\n# ${ref}\n`);
  command('git', ['add', 'docs'], f.checkout);
  command(process.execPath, [join(f.checkout, '.aai/scripts/generate-docs-index.mjs')], f.checkout);
  return f;
}
const inventoryModule = () => import('../../.aai/scripts/lib/live-project-inventory.mjs');
const indexModule = () => import('../../.aai/scripts/lib/index-placement.mjs');
const sortedPaths = (rows, group) => rows.filter(row => row.documentStatus === group).map(row => row.path).sort();

async function panelBoard(model, worktree) {
  const panel = await readFile(join(scriptDir, 'lib/live-project-panel.js'), 'utf8');
  const element = (tag, label) => ({ tag, label, children: [], append(...items) { this.children.push(...items); },
    replaceChildren(...items) { this.children = items; }, setAttribute() {}, hasChildNodes() { return this.children.length > 0; } });
  const context = { project: model, groupHost: element('div'), stats: element('div'), checkoutSummary: element('span'),
    filters: element('div'), t: en => en, node: element, button: label => element('button', label), metric: (label, count) => element('metric', count),
    currentPr: task => task.pr, checkoutLabel: () => 'main', document: { documentElement: { lang: 'en' } },
    recentCount: 5, historyLimit: 25, openedGroups: new Set(), activeGroup: 'all', activeCheckout: worktree, search: '',
    renderTask: task => element('article', task.ref), renderHistory() {},
  };
  const helpers = panel.slice(panel.indexOf('  const groups ='), panel.indexOf('  const pending ='));
  const render = panel.slice(panel.indexOf('  function renderBoard()'), panel.indexOf('  function renderDecision('));
  const groups = runInNewContext(helpers + '\n' + render + '\nrenderBoard(); boardGroup;', context);
  return { context, group: groups, sections: Object.fromEntries(context.groupHost.children.filter(node => node.tag === 'section')
    .map(section => [section.children[0].label, section.children[0].children[0].label])) };
}


test('TEST-6410: generated index exact path sets, producer bytes, and research intake eligibility', async t => {
  const f = await indexedFixture(t);
  const index = await readFile(join(f.checkout, 'docs/INDEX.md'), 'utf8');
  // Seven-document snapshot produced by pre-change base 6eab77f2f9b1b62fea90ca9e30e6f3b55e0ffd39.
  // Normalize only the UTC date; every remaining byte, including row order and format, is pinned.
  const normalizedIndex = index.replace(/^Today \(UTC\): \d{4}-\d{2}-\d{2} /m, 'Today (UTC): YYYY-MM-DD ');
  assert.equal(createHash('sha256').update(normalizedIndex).digest('hex'),
    'a776f9ba66c55b1085fb200ef389d5c2d195d8d3344819cbc28f42935cf66018',
    'generated index must match the stable pre-change producer snapshot');
  const { projectInventory } = await inventoryModule();
  const { parseIndexPlacement } = await indexModule();
  const view = projectInventory(f.checkout);
  for (const group of ['draft', 'active', 'done']) {
    assert.deepEqual(sortedPaths(view.tasks.filter(task => task.worktree === view.worktrees[0].id), group),
      [...parseIndexPlacement(index)].filter(([, value]) => value === group).map(([rel]) => rel).sort());
  }
  assert.ok(view.tasks.some(task => task.ref === 'legacy-research' && task.documentStatus === 'active'));
  assert.ok(!view.tasks.some(task => task.ref === 'spec-detail'));
  const rfc = view.tasks.find(task => task.ref === 'active-rfc');
  assert.equal(rfc.documentStatus, 'active');
  assert.equal(rfc.activity, 'unknown');
  assert.equal(view.indexes[0].health, 'valid');
  // Historical STATE-only rows and genuine run receipts have no document placement.
  stateItem(f.checkout, 'historical-only', 'planning', 'done');
  const withRuns = projectInventory(f.checkout, { readRuns: root => root === f.checkout
    ? [{ ref: 'standalone-running', state: 'running' }, { ref: 'standalone-done', state: 'done' }] : [] });
  const board = await panelBoard(withRuns, view.worktrees[0].id);
  assert.equal(board.group(withRuns.tasks.find(task => task.ref === 'historical-only')), null);
  for (const ref of ['standalone-running', 'standalone-done']) {
    assert.equal(board.group(withRuns.tasks.find(task => task.ref === ref)), 'agent-runs');
  }
  assert.equal(board.sections.Drafts, 1);
  assert.equal(board.sections['In progress'], 2);
  assert.equal(board.sections.Done, 3);
  assert.equal(board.sections['Agent runs'], 2);
  assert.match(board.context.checkoutSummary.textContent, /^6 tasks/);
  assert.equal(board.group({ status: 'running' }), 'active', 'old payloads retain runtime grouping');
  assert.equal(board.group({ status: 'draft' }), 'draft');
});

test('TEST-6412: indexed Done wins stale STATE while Active without a run stays Active', async t => {
  const f = await indexedFixture(t);
  state(f.checkout, 'set-focus', '--type', 'intake_change', '--ref', 'delivered', '--path', 'docs/issues/CHANGE-0169-delivered.md');
  state(f.checkout, 'set-phase', '--ref', 'delivered', '--phase', 'implementation', '--status', 'in_progress');
  const { projectInventory } = await inventoryModule();
  const view = projectInventory(f.checkout, { readRuns: () => [{ ref: 'delivered', state: 'done', mode: 'ship', completed_at: '2020-01-01T00:00:00Z' }],
    readDecisions: () => [{ ref: 'delivered', token: 'HITL-6412', choice: null }] });
  const done = view.tasks.find(task => task.ref === 'delivered');
  assert.equal(done.documentStatus, 'done');
  assert.equal(done.status, 'done');
  assert.notEqual(done.activity, 'active');
  assert.equal(done.phase, 'implementation');
  assert.equal(done.attention, 'waiting');
  assert.equal(view.tasks.find(task => task.ref === 'active-rfc').documentStatus, 'active');
  assert.equal(view.indexes[0].health, 'valid', 'STATE mismatch does not make the index stale');
});

test('TEST-6413: real draft route saves, reopens and promotes one checkout-bound local draft', { timeout: 45_000 }, async t => {
  const f = await indexedFixture(t);
  const bin = join(f.root, 'draft agent bin');
  await installAgent(bin);
  const { get, post } = await server(f, bin);
  const original = await get();
  const tree = original.worktrees[0].id;
  const created = await post('/project/create', { worktree: tree, title: 'Local lifecycle', description: 'Preserve this locally saved draft.' });
  assert.equal(created.status, 201);
  const draft = await created.json();
  let view = await get();
  let task = view.tasks.find(task => task.ref === draft.ref);
  assert.equal(task.documentStatus, 'local-draft');
  assert.equal(task.worktree, tree);
  const detail = await get(`/project/task/${tree}/${draft.ref}`);
  assert.match(detail.intake.html, /Keep the original request parameters/);
  assert.match(command('git', ['status', '--porcelain', '--', draft.path], f.checkout), /^\?\?/);
  // An equivalent passive copy is retained by checkout but collapsed project-wide.
  await put(f.other, draft.path, await readFile(join(f.checkout, draft.path), 'utf8'));
  view = await get();
  assert.equal(view.tasks.filter(task => task.ref === draft.ref && task.preferred).length, 1);
  command('git', ['add', draft.path], f.checkout);
  command(process.execPath, [join(f.checkout, '.aai/scripts/generate-docs-index.mjs')], f.checkout);
  view = await get();
  const selected = view.tasks.filter(task => task.ref === draft.ref && task.worktree === tree);
  assert.equal(selected.length, 1);
  assert.equal(selected[0].documentStatus, 'draft');
  assert.equal(selected.filter(task => task.documentStatus === 'local-draft').length, 0);
});

test('TEST-6414: missing, invalid, duplicate and provably stale index health never mutates inputs', async t => {
  const f = await indexedFixture(t);
  const { projectInventory } = await inventoryModule();
  const file = join(f.checkout, 'docs/INDEX.md');
  const original = await readFile(file, 'utf8');
  const panel = await readFile(join(scriptDir, 'lib/live-project-panel.js'), 'utf8');
  const normalize = runInNewContext('(' + panel.slice(panel.indexOf('function normalize(data)'), panel.indexOf('  async function request(')).trim() + ')');
  assert.equal(normalize({ indexes: [{ health: 'stale' }] }).indexes[0].health, 'stale', 'health reaches the renderer');
  assert.match(panel, /Document index.*Index dokumentů/);
  const fingerprint = /const nextBoard = ([^;]+);/.exec(panel)[1];
  const data = { tasks: [], agents: [], worktrees: [], indexes: [{ health: 'valid' }] };
  const validSnapshot = runInNewContext(fingerprint, { data });
  data.indexes[0].health = 'stale';
  assert.notEqual(runInNewContext(fingerprint, { data }), validSnapshot, 'index-only health changes trigger the existing renderBoard branch');

  for (const [text, expected] of [[null, 'missing'], ['invalid index', 'invalid'],
    [original.replace('docs/specs/RES-0001-research.md', 'docs/issues/CHANGE-0169-delivered.md'), 'invalid']]) {
    if (text == null) await rm(file); else await writeFile(file, text);
    const before = command('git', ['diff', '--cached', '--binary'], f.checkout);
    const view = projectInventory(f.checkout);
    assert.equal(view.indexes[0].health, expected);
    assert.ok(view.tasks.find(task => task.ref === 'delivered' && task.statusOrigin === 'document-fallback'));
    assert.equal(command('git', ['diff', '--cached', '--binary'], f.checkout), before);
    if (text != null) assert.equal(await readFile(file, 'utf8'), text);
  }
  await writeFile(file, original);
  const doc = 'docs/issues/CHANGE-0169-delivered.md';
  await put(f.checkout, doc, (await readFile(join(f.checkout, doc), 'utf8')).replace('status: done', 'status: draft'));
  const before = command('git', ['diff', '--binary'], f.checkout);
  const view = projectInventory(f.checkout);
  assert.equal(view.indexes[0].health, 'stale');
  assert.ok(view.indexes[0].differences.includes(doc));
  assert.equal(view.tasks.find(task => task.ref === 'delivered').documentStatus, 'done');
  assert.equal(view.tasks.find(task => task.ref === 'delivered').statusOrigin, 'index');
  assert.equal(command('git', ['diff', '--binary'], f.checkout), before);
  assert.equal(await readFile(file, 'utf8'), original);
});

// `gh` answers with pr-state.json of the directory it is called from and logs that directory.
async function installGh(bin, cwd) {
  const gh = '#!/usr/bin/env node\nconst fs=require("node:fs");fs.appendFileSync("pr-calls.txt",process.cwd()+"\\n");console.log(JSON.stringify(JSON.parse(fs.readFileSync("pr-state.json","utf8"))));\n';
  if (process.platform === 'win32') {
    // The PR adapter uses execFile without a shell, so its Windows fixture must be an executable.
    const build = await put(bin, 'build-gh.ps1', String.raw`
$ErrorActionPreference = 'Stop'
$source = @'
using System;
using System.IO;
using System.Text;
class GitHubFixture {
  static void Main() {
    var utf8 = new UTF8Encoding(false);
    File.AppendAllText("pr-calls.txt", Directory.GetCurrentDirectory() + "\n", utf8);
    Console.OutputEncoding = utf8;
    Console.Write(File.ReadAllText("pr-state.json", utf8));
  }
}
'@
Add-Type -TypeDefinition $source -OutputAssembly $args[0] -OutputType ConsoleApplication
`);
    command('powershell.exe', ['-NoProfile', '-NonInteractive', '-File', build, join(bin, 'gh.exe')], cwd);
  } else await put(bin, 'gh', gh, { mode: 0o700 });
}

test('TEST-6415: completed intake stays on ordinary Drafts card and linked runs remain independent', { timeout: 45_000 }, async t => {
  const f = await indexedFixture(t);
  await intake(f.other, 'indexed-draft', { status: 'done' });
  const { projectInventory } = await inventoryModule();
  const passive = projectInventory(f.checkout);
  assert.equal(passive.tasks.find(task => task.ref === 'indexed-draft' && task.preferred).documentStatus, 'draft', 'root passive copy wins over another checkout durable Done');
  await intake(f.other, 'indexed-draft');
  const view = projectInventory(f.checkout, { readRuns: root => [{ ref: 'indexed-draft', mode: 'intake', state: root === f.checkout ? 'done' : 'running', agent: 'codex' }] });
  const copies = view.tasks.filter(task => task.ref === 'indexed-draft');
  assert.equal(copies.length, 2);
  assert.equal(copies.filter(task => task.preferred).length, 1, 'passive completed copy collapses beside an active run');
  assert.equal(copies.find(task => task.run.state === 'done').documentStatus, 'draft');
  assert.notEqual(copies.find(task => task.run.state === 'done').status, 'done');
  const both = projectInventory(f.checkout, { readRuns: () => [{ ref: 'indexed-draft', mode: 'ship', state: 'running' }] });
  assert.equal(both.tasks.filter(task => task.ref === 'indexed-draft' && task.preferred).length, 2);
  const panel = await readFile(join(scriptDir, 'lib/live-project-panel.js'), 'utf8');
  assert.match(panel, /const ship = continueShip\(task\);\s*if \(ship && boardGroup\(task\) !== 'done'\) actions.append\(ship\)/);
  assert.match(panel, /Continue with aai-ship/);
  const operationalMatch = runInNewContext('(' + panel.slice(panel.indexOf('function operationalMatch('), panel.indexOf('  const pending =')).trim() + ')', {
    currentPr: task => task.pr, boardGroup: task => task.documentStatus || task.status,
  });
  assert.equal(operationalMatch({ documentStatus: 'draft', attention: 'waiting' }, 'waiting'), true);
  assert.equal(operationalMatch({ documentStatus: 'active', pr: { state: 'OPEN' } }, 'pull-request'), true);
  assert.equal(operationalMatch({ documentStatus: 'done', pr: { state: 'MERGED' } }, 'pull-request'), false);
  const makeNode = (tag, text) => ({ tag, text, children: [], append(...children) { this.children.push(...children); }, setAttribute() {} });
  const completed = copies.find(task => task.run.state === 'done');
  const render = runInNewContext('(' + panel.slice(panel.indexOf('function renderTask('), panel.indexOf('  function continueShip(')).trim() + ')', {
    node: makeNode, button: label => makeNode('button', label), t: en => en, taskKey: () => 'task', pending: new Set(),
    checkoutLabel: () => 'checkout', runStatus: () => 'Intake complete', displayAgent: id => id, progress: () => null,
    assignActions() {}, submissionActions() {}, cloneNote() {}, currentPr: () => null, openTask() {}, continueShip: () => makeNode('button', 'Continue with aai-ship'),
    boardGroup: task => task.documentStatus, project: { agents: [] },
  });
  assert.match(JSON.stringify(render(completed)), /Continue with aai-ship/, 'continuation renders on an ordinary draft card');
  assert.doesNotMatch(JSON.stringify(render({ ...completed, documentStatus: null, statusOrigin: 'runtime' })), /Document fallback/, 'standalone run is not labeled as a document fallback');
  // Refresh OPEN then MERGED remote cache through the real checkout-bound route.
  const bin = join(f.root, 'pr bin');
  await installGh(bin, f.root);
  command('git', ['remote', 'add', 'origin', 'https://github.com/acme/project.git'], f.checkout);
  const draftPath = issue('indexed-draft');
  await put(f.checkout, draftPath, (await readFile(join(f.checkout, draftPath), 'utf8')).replace('status: draft', 'status: draft\nlinks:\n  pr: [https://github.com/acme/project/pull/42]'));
  const { get, post } = await server(f, bin);
  const selected = (await get()).tasks.find(task => task.ref === 'indexed-draft' && task.documentStatus === 'draft');
  for (const state of ['OPEN', 'MERGED']) {
    await put(f.checkout, 'pr-state.json', JSON.stringify({ number: 42, url: 'https://github.com/acme/project/pull/42', state, headRefOid: 'a'.repeat(40) }));
    const response = await post('/project/pr/status', { worktree: selected.worktree, ref: selected.ref, number: 42 });
    assert.equal(response.status, 200, await response.text());
    const updated = (await get()).tasks.find(task => task.worktree === selected.worktree && task.ref === selected.ref);
    assert.equal(updated.pr.state, state);
    assert.equal(updated.documentStatus, 'draft');
  }
  const calls = (await readFile(join(f.checkout, 'pr-calls.txt'), 'utf8')).trimEnd().split(/\r?\n/);
  assert.deepEqual(await Promise.all(calls.map(call => realpath(call))), [f.checkout, f.checkout]);
  await assert.rejects(readFile(join(f.other, 'pr-calls.txt')), { code: 'ENOENT' });

});


test('TEST-6421 an open panel renews its read capability after restart without replaying a write', async () => {
  const panel = await readFile(join(scriptDir, 'lib/live-project-panel.js'), 'utf8');
  const previous = 'a'.repeat(64);
  const next = 'b'.repeat(64);
  const requests = [];
  const context = {
    capability: previous,
    t: en => en,
    DOMParser: class { parseFromString() { return { body: { dataset: { capability: next } } }; } },
    async fetch(route, options) {
      const token = options.headers?.['x-aai-live-token'];
      requests.push([route, token]);
      if (route === '/') return { ok: true, text: async () => '<html></html>' };
      if (token === previous) return { status: 403, ok: false, json: async () => ({ error: 'Old session' }) };
      return { status: 200, ok: true, json: async () => ({ tasks: [] }) };
    },
  };
  const request = runInNewContext('(' + panel.slice(panel.indexOf('async function request('), panel.indexOf('  async function act(')).trim() + ')', context);
  await assert.rejects(request('/project/submit-intake', { ref: 'example' }), /Old session/);
  assert.equal((await request('/project')).tasks.length, 0);
  assert.deepEqual(requests, [['/project/submit-intake', previous], ['/project', previous], ['/', undefined], ['/project', next]]);
});

async function installClaude(bin) {
  const standIn = `const fs = require('node:fs');
const args = process.argv.slice(2);
const prompt = fs.readFileSync(0, 'utf8');
const resume = args.indexOf('--resume');
const fresh = args.indexOf('--session-id');
const session = resume >= 0 ? args[resume + 1] : args[fresh + 1];
fs.appendFileSync('agent-turns.jsonl', JSON.stringify({ args, prompt, path: process.cwd(), session }) + '\\n');
const emit = value => console.log(JSON.stringify(value));
emit({ type: 'system', subtype: 'init', session_id: session });
const done = (result, extra = {}) => emit({ type: 'result', subtype: 'success', is_error: false, session_id: session, result, ...extra });
const isShip = prompt.includes('.aai/SKILL_SHIP.prompt.md');
if (prompt.includes('Classify the required policy')) done('OTHER');
else if (isShip && resume < 0 && prompt.includes('ship-primary')) setInterval(() => {}, 1_000);
else if (isShip && prompt.includes('park-early')) {
  if (resume < 0) {
    const timer = setInterval(() => {
      if (!fs.existsSync('allow-question-park')) return;
      clearInterval(timer);
      done('Parked for a decision.');
    }, 15);
  } else {
    const rows = fs.readFileSync('docs/ai/hitl-answers.jsonl', 'utf8').trim().split('\\n').map(JSON.parse);
    if (rows.length !== 1 || rows[0].answer !== 'Preserve the previous result') throw new Error('one saved answer expected');
    require('node:child_process').execFileSync(process.execPath,
      ['.aai/scripts/state.mjs', 'set-human-input', '--required', 'false']);
    done('https://github.com/acme/project/pull/44');
  }
} else if (isShip && resume < 0 && prompt.includes('ship-transient')) done('', { is_error: true });
else if (prompt.includes('deny-ship')) {
  const long = 'git push origin ' + 'x'.repeat(284);
  emit({ type: 'system', subtype: 'permission_denied', tool_name: 'Bash', tool_use_id: 'tool-1' });
  emit({ type: 'system', subtype: 'permission_denied', tool_name: 'Bash', tool_use_id: 'tool-2' });
  emit({ type: 'system', subtype: 'permission_denied', tool_name: 'Bash', tool_use_id: 'tool-1' });
  done('Could not finish.', { permission_denials: [
    { tool_name: 'Bash', tool_use_id: 'tool-1', tool_input: { command: long } },
    { tool_name: 'Bash', tool_use_id: 'tool-2', tool_input: { command: 'cat secret' } },
  ] });
} else if (prompt.includes('late-pr')) {
  fs.writeFileSync('stub.pid', String(process.pid));
  process.on('SIGTERM', () => {
    const line = JSON.stringify({ type: 'result', subtype: 'success', is_error: false, session_id: session, result: 'https://github.com/acme/project/pull/77' });
    process.stdout.write(line + '\\n', () => process.exit(0));
  });
  setInterval(() => {}, 1000);
  setTimeout(() => process.exit(0), 40000);
} else if (prompt.includes('late-restart')) {
  if (!fs.existsSync('first.done')) {
    fs.writeFileSync('first.done', String(process.pid));
    process.on('SIGTERM', () => setTimeout(() => {
      fs.writeFileSync('replacement.txt', 'cancelled agent');
      const line = JSON.stringify({ type: 'result', subtype: 'success', is_error: false, session_id: session, result: 'https://github.com/acme/project/pull/77' });
      process.stdout.write(line + '\\n', () => process.exit(0));
    }, 2500));
  } else {
    // Records whether the cancelled first agent was still alive when this replacement launched.
    const first = Number(fs.readFileSync('first.done', 'utf8'));
    let firstAlive = true;
    try { process.kill(first, 0); } catch (error) { firstAlive = error.code === 'EPERM'; }
    fs.writeFileSync('replacement.txt', 'replacement');
    fs.writeFileSync('second.pid', JSON.stringify({ pid: process.pid, firstAlive }));
  }
  setInterval(() => {}, 1000);
  setTimeout(() => process.exit(0), 40000);
} else if (prompt.includes('group-grandchild')) {
  const kid = require('node:child_process').spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)'], { stdio: 'ignore' });
  fs.writeFileSync('grandchild.pid', String(kid.pid));
  fs.writeFileSync('stub.pid', String(process.pid));
  setInterval(() => {}, 1000);
  setTimeout(() => process.exit(0), 40000);
} else if (prompt.includes('stubborn-family')) {
  // Neither the agent nor its child ends on SIGTERM.
  const kid = require('node:child_process').spawn(process.execPath, ['-e', "process.on('SIGTERM', () => {}); process.stdout.write('up'); setInterval(() => {}, 1000); setTimeout(() => process.exit(0), 60000)"], { stdio: ['ignore', 'pipe', 'ignore'] });
  process.on('SIGTERM', () => {});
  kid.stdout.once('data', () => fs.writeFileSync('family.pids', process.pid + ' ' + kid.pid));
  setInterval(() => {}, 1000);
  setTimeout(() => process.exit(0), 60000);
} else if (prompt.includes('stubborn-term')) {
  fs.writeFileSync('stubborn.pid', String(process.pid));
  process.on('SIGTERM', () => {});
  setInterval(() => {}, 1000);
  setTimeout(() => process.exit(0), 60000);
} else if (prompt.includes('stub-hold')) {
  setInterval(() => {}, 1000);
  setTimeout(() => process.exit(0), 40000);
} else if (prompt.includes('flood-ship')) {
  for (let i = 0; i < 260; i++) emit({ type: 'assistant', message: { content: [{ type: 'tool_use', id: 't' + i, name: 'Bash', input: { command: 'echo ' + i + ' ' + 'y'.repeat(600) } }] } });
  emit({ type: 'assistant', message: { content: [{ type: 'text', text: 'Working through it.' }] } });
  emit({ type: 'user', message: { content: [{ type: 'tool_result', tool_use_id: 't259', content: 'SECRET-OUTPUT' }] } });
  emit({ type: 'system', subtype: 'permission_denied', tool_name: 'Bash', tool_use_id: 't260' });
  done('Stopped without a pull request.');
} else if (prompt.includes('quiet-ship')) done('Nothing more to do.');
else if (prompt.includes('.aai/SKILL_SHIP.prompt.md')) done('https://github.com/acme/project/pull/51');
else done('Příjem úlohy dokončen.');
`;
  // Windows discovery runs a Claude npm shim through its node entry, as for Codex.
  if (process.platform === 'win32') {
    await put(bin, 'claude.cmd', '@exit /b 127\r\n');
    await put(bin, 'node_modules/@anthropic-ai/claude-code/cli.js', standIn);
  } else await put(bin, 'claude', '#!/usr/bin/env node\n' + standIn, { mode: 0o700 });
}

test('TEST-6440: Claude ship and edit turns get the narrow allowlist and keep merge denied; other turns are unchanged', { timeout: 90_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await Promise.all([intake(f.checkout, 'ship-allow'), intake(f.checkout, 'intake-allow')]);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const worktree = (await get()).tasks.find(task => task.ref === 'ship-allow').worktree;
  for (const [ref, mode, final] of [['ship-allow', 'ship', 'pull-request'], ['intake-allow', 'intake', 'done']]) {
    assert.equal((await post('/project/assign', { worktree, ref, agent: 'claude' })).status, 202);
    assert.equal((await post('/project/start', { worktree, ref, mode })).status, 202);
    await waitFor(async () => taskIn(await get(), ref, mode === 'ship' ? undefined : worktree)?.run, item => item?.state === final, `${mode} run`);
  }
  const turns = [...await turnLog(f.checkout), ...await turnLog(dedicated(f.checkout, 'ship-allow'))];
  assert.ok(turns.length >= 3);
  const rules = ['Bash(node .aai/scripts/*)', 'Bash(bash .aai/scripts/*)', 'Bash(git *)', 'Bash(gh *)'];
  const head = ['-p', '--output-format', 'stream-json', '--verbose'];
  const edit = turns.filter(turn => !turn.prompt.includes('Classify the required policy'));
  const classify = turns.filter(turn => turn.prompt.includes('Classify the required policy'));
  assert.equal(edit.length, 2);
  assert.equal(classify.length, 1);
  for (const turn of edit) {
    assert.deepEqual(turn.args.slice(0, 13), [...head, '--permission-mode', 'acceptEdits', '--allowedTools',
      ...rules, '--disallowedTools', 'Bash(gh pr merge *)']);
    assert.ok(['--session-id', '--resume'].includes(turn.args[13]));
    assert.equal(turn.args.length, 15);
    for (const forbidden of ['bypassPermissions', '--dangerously-skip-permissions', '--allow-dangerously-skip-permissions', '--settings']) {
      assert.ok(!turn.args.includes(forbidden), forbidden);
    }
  }
  assert.deepEqual(classify[0].args.slice(0, 8), [...head, '--tools', '', '--permission-mode', 'dontAsk']);
  assert.ok(!classify[0].args.includes('--allowedTools'));
  const { CLAUDE_ALLOWED_TOOLS } = await import(pathToFileURL(join(f.checkout, '.aai/scripts/lib/live-project-runs.mjs')).href);
  assert.deepEqual(CLAUDE_ALLOWED_TOOLS, rules);
});

test('TEST-6441: host-denied commands are recorded, end a PR-less run blocked, and leave clean runs untouched', { timeout: 120_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await Promise.all([intake(f.checkout, 'deny-ship'), intake(f.checkout, 'quiet-ship')]);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const worktree = (await get()).tasks.find(task => task.ref === 'deny-ship').worktree;
  const run = async ref => taskIn(await get(), ref)?.run;
  for (const ref of ['deny-ship', 'quiet-ship']) {
    assert.equal((await post('/project/assign', { worktree, ref, agent: 'claude' })).status, 202);
    assert.equal((await post('/project/start', { worktree, ref, mode: 'ship' })).status, 202);
    await waitFor(() => run(ref), item => item?.state === 'blocked', `${ref} ends`);
  }
  for (const ref of ['deny-ship', 'quiet-ship']) assert.ok((await turnLog(dedicated(f.checkout, ref))).length > 0);
  const denied = await run('deny-ship');
  assert.equal(denied.state, 'blocked');
  assert.match(denied.error, /^Hostitel agentovi odepřel příkazy/);
  assert.match(denied.error, /\(2\)/);
  assert.equal(denied.denials.length, 2);
  assert.deepEqual(denied.denials.map(item => item.tool), ['Bash', 'Bash']);
  assert.equal(denied.denials[0].command.length, 200);
  assert.ok(denied.denials[0].command.startsWith('git push origin '));
  assert.equal(denied.denials[1].command, 'cat secret');
  assert.ok(denied.error.includes(denied.denials[0].command.slice(0, 30)));
  const clean = await run('quiet-ship');
  assert.equal(clean.state, 'blocked');
  assert.equal(clean.denials, null);
  assert.equal(clean.error ?? null, null);
  const preferences = await readFile(join(source, '.aai/scripts/lib/live-panel-preferences.js'), 'utf8');
  assert.ok(preferences.includes("['Hostitel agentovi odepřel příkazy', "));
});

test('TEST-6448: drafts list every durable doc identity type and nothing else', { timeout: 45_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const frontmatter = (id, type, status = 'draft') => `---\nid: ${id}\ntype: ${type}\nnumber: null\nstatus: ${status}\nlinks:\n  commits: []\n---\n\n# ${id}\n\n## Summary\n\n${id}.\n`;
  const rows = [['requirements', 'PRD', 'requirement'], ['issues', 'CHANGE', 'change'], ['issues', 'ISSUE', 'issue'],
    ['issues', 'DEBT', 'techdebt'], ['specs', 'RES', 'research'], ['rfc', 'RFC', 'rfc'], ['releases', 'REL', 'release']];
  const expected = [];
  for (const [dir, prefix, type] of rows) {
    const id = `table-${prefix.toLowerCase()}`;
    expected.push(id);
    await put(f.checkout, `docs/${dir}/${prefix}-DRAFT-${id}.md`, frontmatter(id, type));
  }
  await put(f.checkout, 'docs/specs/SPEC-DRAFT-spec-control.md', frontmatter('spec-control', 'spec'));
  await put(f.checkout, 'docs/issues/ISSUE-DRAFT-proposed-control.md', frontmatter('proposed-control', 'issue', 'proposed'));
  await put(f.checkout, 'docs/issues/ISSUE-DRAFT-name-control.md', frontmatter('other-id', 'issue'));
  const { get } = await server(f, bin, { restrictPath: true });
  const board = await get();
  const refs = board.drafts.map(draft => draft.ref).sort();
  assert.deepEqual(refs, [...expected].sort());
  assert.equal(new Set(refs).size, refs.length);
  const local = board.tasks.filter(task => task.documentStatus === 'local-draft').map(task => task.ref).sort();
  // The board keys a draft by frontmatter id alone; only the identity-checked drafts payload drops the mismatched file.
  assert.deepEqual(local, [...refs, 'other-id'].sort());
  for (const control of ['spec-control', 'proposed-control', 'other-id']) assert.ok(!refs.includes(control));
  assert.ok(!local.includes('spec-control') && !local.includes('proposed-control'));
});

function porcelain(checkout) {
  return [command('git', ['status', '--porcelain', '--untracked-files=all'], checkout), command('git', ['rev-parse', 'HEAD'], checkout)];
}

function check(root) {
  return execFileSync(process.execPath, [join(root, '.aai/scripts/check-state.mjs')], { cwd: root, env: cleanEnv(), encoding: 'utf8' });
}

test('TEST-6442: a primary-checkout ship runs in its own linked worktree and leaves the primary untouched', { timeout: 150_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await Promise.all([intake(f.checkout, 'ride-one'), intake(f.checkout, 'ride-two'), intake(f.checkout, 'ship-primary-hold')]);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === 'ride-one').worktree;
  for (const [ref, agent] of [['ride-one', 'claude'], ['ride-two', 'claude'], ['ship-primary-hold', 'claude']]) {
    assert.equal((await post('/project/assign', { worktree: primary, ref, agent })).status, 202);
  }
  const before = porcelain(f.checkout);
  assert.match(before[0], /docs\/issues\/CHANGE-DRAFT-ride-one\.md/);
  const draft = await readFile(join(f.checkout, issue('ride-one')));
  assert.equal((await post('/project/start', { worktree: primary, ref: 'ride-one', mode: 'ship' })).status, 202);
  const wt = dedicated(f.checkout, 'ride-one');
  const view = await waitFor(get, data => taskIn(data, 'ride-one')?.run?.state === 'pull-request', 'worktree run reaches a pull request');
  const turns = await turnLog(wt);
  assert.ok(turns.length > 0, 'the stub agent ran');
  assert.equal(await realpath(turns[0].path), wt);
  await assert.rejects(readFile(join(f.checkout, 'agent-turns.jsonl')), { code: 'ENOENT' });
  assert.deepEqual(await readFile(join(wt, issue('ride-one'))), draft);
  assert.equal(command('git', ['branch', '--show-current'], wt).trim(), 'feature/ride-one');
  assert.equal(command('git', ['rev-parse', 'HEAD'], wt).trim(), before[1].trim());
  check(wt);
  const stateText = await readFile(join(wt, 'docs/ai/STATE.yaml'), 'utf8');
  assert.match(stateText, /user_decision: worktree/);
  assert.match(stateText, /ref_id: ride-one/);
  assert.ok(stateText.includes(`path: ${wt}`) || stateText.includes(`path: "${wt}"`));
  assert.match(stateText, /branch: feature\/ride-one/);
  const origin = taskIn(view, 'ride-one', primary).run;
  assert.equal(origin.state, 'moved');
  assert.equal(origin.worktree, wt);
  assert.deepEqual(porcelain(f.checkout), before, 'the primary status and HEAD are byte-identical');
  // Second ship from the same primary is accepted into its own second worktree.
  assert.equal((await post('/project/start', { worktree: primary, ref: 'ride-two', mode: 'ship' })).status, 202);
  const second = await waitFor(get, data => taskIn(data, 'ride-two')?.run?.state === 'pull-request', 'second worktree run');
  assert.notEqual(treeId(second, 'ride-two'), treeId(second, 'ride-one'));
  assert.ok((await turnLog(dedicated(f.checkout, 'ride-two'))).length > 0);
  assert.deepEqual(porcelain(f.checkout), before);
  // Pause and resume on the worktree card keep the same session.
  assert.equal((await post('/project/start', { worktree: primary, ref: 'ship-primary-hold', mode: 'ship' })).status, 202);
  const holdTree = treeId(await prepared(get, 'ship-primary-hold'), 'ship-primary-hold');
  const running = await waitFor(get, data => taskIn(data, 'ship-primary-hold')?.run?.session, 'held run has a session');
  const session = taskIn(running, 'ship-primary-hold').run.session;
  assert.equal((await post('/project/pause', { worktree: holdTree, ref: 'ship-primary-hold' })).status, 202);
  await waitFor(get, data => taskIn(data, 'ship-primary-hold')?.run?.state === 'paused', 'paused');
  assert.equal((await post('/project/resume', { worktree: holdTree, ref: 'ship-primary-hold' })).status, 202);
  const resumed = await waitFor(get, data => taskIn(data, 'ship-primary-hold')?.run?.state === 'pull-request', 'resumed');
  assert.equal(taskIn(resumed, 'ship-primary-hold').run.session, session);
  assert.deepEqual(porcelain(f.checkout), before);
});

test('TEST-6450: resuming a sessioned ship in a non-dedicated linked checkout relocates it with a fresh session', { timeout: 90_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await intake(f.other, 'legacy-ship');
  const { get, post } = await server(f, bin, { restrictPath: true });
  const linked = (await get()).tasks.find(task => task.ref === 'legacy-ship').worktree;
  assert.equal((await post('/project/assign', { worktree: linked, ref: 'legacy-ship', agent: 'claude' })).status, 202);
  const runs = openRuns(join(f.other, 'docs/ai/live/project-runs/decisions.sqlite'));
  try {
    runs.prepare("UPDATE runs SET state = 'paused', mode = 'ship', session = 'legacy-session' WHERE ref = 'legacy-ship'").run();
  } finally { runs.close(); }
  assert.equal((await post('/project/resume', { worktree: linked, ref: 'legacy-ship' })).status, 202);
  const wt = dedicated(f.checkout, 'legacy-ship');
  const view = await waitFor(get, data => taskIn(data, 'legacy-ship')?.run?.state === 'pull-request', 'relocated ship reaches a pull request');
  assert.equal(taskIn(view, 'legacy-ship', linked).run.state, 'moved');
  assert.equal(taskIn(view, 'legacy-ship', linked).run.worktree, wt);
  const turns = await turnLog(wt);
  assert.ok(turns.length > 0 && turns.every(turn => !turn.args.includes('legacy-session')), 'the old session is never resumed');
  await assert.rejects(readFile(join(f.other, 'agent-turns.jsonl')), { code: 'ENOENT' });
});

test('TEST-6451: a checkout without the intake identity table still answers the board with no drafts', { timeout: 45_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await intake(f.checkout, 'table-less');
  await rm(join(f.checkout, '.aai/INTAKE_COMMON.md'));
  const { get } = await server(f, bin, { restrictPath: true });
  const board = await get();
  assert.deepEqual(board.drafts, []);
  assert.ok(Array.isArray(board.tasks));
});

test('TEST-6443: a path or branch collision starts no agent and changes nothing', { timeout: 60_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await Promise.all([intake(f.checkout, 'path-clash'), intake(f.checkout, 'branch-clash')]);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === 'path-clash').worktree;
  for (const ref of ['path-clash', 'branch-clash']) assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  const occupied = dedicated(f.checkout, 'path-clash');
  await put(occupied, 'keep.txt', 'untouched');
  assert.equal((await post('/project/start', { worktree: primary, ref: 'path-clash', mode: 'ship' })).status, 202);
  const failed = await waitFor(get, data => taskIn(data, 'path-clash', primary)?.run?.state === 'error', 'path collision ends in error');
  const error = taskIn(failed, 'path-clash', primary).run.error;
  assert.ok(error.includes(occupied), error);
  assert.deepEqual(await readFile(join(occupied, 'keep.txt'), 'utf8'), 'untouched');
  assert.deepEqual((await Promise.all([readFile(join(f.checkout, 'agent-turns.jsonl')).catch(e => e.code), readFile(join(occupied, 'agent-turns.jsonl')).catch(e => e.code)])), ['ENOENT', 'ENOENT']);
  assert.equal(command('git', ['branch', '--list', 'feature/path-clash'], f.checkout).trim(), '');

  command('git', ['branch', 'feature/branch-clash'], f.checkout);
  const tip = command('git', ['rev-parse', 'feature/branch-clash'], f.checkout);
  assert.equal((await post('/project/start', { worktree: primary, ref: 'branch-clash', mode: 'ship' })).status, 202);
  const clashed = await waitFor(get, data => taskIn(data, 'branch-clash', primary)?.run?.state === 'error', 'branch collision ends in error');
  assert.ok(taskIn(clashed, 'branch-clash', primary).run.error.includes(dedicated(f.checkout, 'branch-clash')));
  assert.equal(command('git', ['rev-parse', 'feature/branch-clash'], f.checkout), tip);
  await assert.rejects(readFile(join(dedicated(f.checkout, 'branch-clash'), 'agent-turns.jsonl')), { code: 'ENOENT' });
  await assert.rejects(readFile(join(f.checkout, 'agent-turns.jsonl')), { code: 'ENOENT' });
});

test('TEST-6444: a ride already in the origin STATE is handed to the worktree instead of a fresh focus', { timeout: 90_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await intake(f.checkout, 'mid-ride');
  stateItem(f.checkout, 'mid-ride', 'planning', 'in_progress');
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === 'mid-ride').worktree;
  assert.equal((await post('/project/assign', { worktree: primary, ref: 'mid-ride', agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: primary, ref: 'mid-ride', mode: 'ship' })).status, 202);
  const wt = dedicated(f.checkout, 'mid-ride');
  await waitFor(get, data => taskIn(data, 'mid-ride')?.run?.state === 'pull-request', 'handed-over ride runs');
  assert.ok((await turnLog(wt)).length > 0);
  const text = await readFile(join(wt, 'docs/ai/STATE.yaml'), 'utf8');
  assert.match(text, /current_focus:[\s\S]*?ref_id: mid-ride/);
  assert.match(text, /active_work_items:\s*\n\s+- ref_id: mid-ride[\s\S]*?phase: planning/);
  assert.match(text, /user_decision: worktree/);
  check(wt);
  const originText = await readFile(join(f.checkout, 'docs/ai/STATE.yaml'), 'utf8');
  assert.doesNotMatch(originText, /ref_id: mid-ride/, 'the origin STATE no longer carries the ride');
});

// A start right after a cancel may meet the cancelled agent still exiting (409); it is accepted once that agent is gone.
async function startWhenStopped(post, body) {
  const response = await waitFor(() => post('/project/start', body), res => res.status !== 409, 'the previous agent has stopped');
  assert.equal(response.status, 202);
}

const gone = pid => {
  try { process.kill(pid, 0); return false; } catch (error) { return error.code === 'ESRCH'; }
};

test('TEST-6445: cancel and hand-over end a run, kill its agent, and a late PR result cannot revive it', { timeout: 120_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await Promise.all([intake(f.checkout, 'late-pr'), intake(f.checkout, 'cancel-done')]);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === 'late-pr').worktree;
  for (const ref of ['late-pr', 'cancel-done']) assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: primary, ref: 'cancel-done', mode: 'ship' })).status, 202);
  const doneTree = treeId(await waitFor(get, data => taskIn(data, 'cancel-done')?.run?.state === 'pull-request', 'finished ship'), 'cancel-done');
  const finished = taskIn(await get(), 'cancel-done').run;
  assert.equal((await post('/project/cancel', { worktree: doneTree, ref: 'cancel-done', reason: 'cancel' })).status, 409);
  assert.deepEqual(taskIn(await get(), 'cancel-done').run, finished);

  assert.equal((await post('/project/start', { worktree: primary, ref: 'late-pr', mode: 'ship' })).status, 202);
  const tree = treeId(await waitFor(get, data => taskIn(data, 'late-pr')?.run?.session, 'live run has a session'), 'late-pr');
  const wt = dedicated(f.checkout, 'late-pr');
  assert.ok((await turnLog(wt)).length > 0, 'the stub agent ran');
  const pid = Number(await waitFor(() => readFile(join(wt, 'stub.pid'), 'utf8').catch(() => ''), value => value, 'stub pid'));
  const live = taskIn(await get(), 'late-pr').run;
  assert.ok(live.owner);
  for (const bad of [{ reason: 'abort' }, { reason: 'cancel', extra: 1 }, {}, { reason: 7 }]) {
    assert.equal((await post('/project/cancel', { worktree: tree, ref: 'late-pr', ...bad })).status, 400, JSON.stringify(bad));
  }
  assert.deepEqual(taskIn(await get(), 'late-pr').run, live, 'refusals leave the row unchanged');
  assert.equal(gone(pid), false);

  assert.equal((await post('/project/cancel', { worktree: tree, ref: 'late-pr', reason: 'cancel' })).status, 202);
  const ended = taskIn(await get(), 'late-pr').run;
  assert.equal(ended.state, 'cancelled');
  assert.equal(ended.owner, null);
  assert.equal(ended.decision, null);
  assert.ok(Date.parse(ended.completed_at) > 0);
  assert.match(ended.result, /zrušen/);
  await waitFor(() => gone(pid), value => value, 'the agent child is terminated', 5_000);
  await delay(1_200);
  const later = taskIn(await get(), 'late-pr').run;
  assert.equal(later.state, 'cancelled', 'a late PR result leaves the row cancelled');
  assert.equal(later.pr, null);
  assert.equal(later.owner, null);
  assert.equal((await post('/project/cancel', { worktree: tree, ref: 'late-pr', reason: 'handover' })).status, 409);
});

test('TEST-6465: a second Live server refuses to cancel a run another live server owns; a dead owner stays cancellable', { timeout: 90_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const ref = 'late-pr';
  await intake(f.checkout, ref);
  const a = await server(f, bin, { restrictPath: true });
  const b = await server(f, bin, { restrictPath: true });
  const primary = (await a.get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await a.post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await a.post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
  const tree = treeId(await waitFor(a.get, data => taskIn(data, ref)?.run?.session, 'live run has a session'), ref);
  const wt = dedicated(f.checkout, ref);
  const pid = Number(await waitFor(() => readFile(join(wt, 'stub.pid'), 'utf8').catch(() => ''), value => value, 'stub pid'));
  const before = taskIn(await b.get(), ref).run;
  assert.equal(before.owner, a.child.pid);
  const viaB = await b.post('/project/cancel', { worktree: tree, ref, reason: 'cancel' });
  assert.equal(viaB.status, 409);
  const message = (await viaB.json()).error;
  assert.match(message, new RegExp(`^Běh vlastní jiný server Live: port ${new URL(a.origin).port}, pid ${a.child.pid}\\.$`));
  assert.deepEqual(taskIn(await b.get(), ref).run, before, 'the refused cancel leaves the row unchanged');
  await delay(2_500);
  assert.equal(gone(pid), false, 'the owner agent keeps running');
  assert.equal((await a.post('/project/cancel', { worktree: tree, ref, reason: 'cancel' })).status, 202);
  assert.equal(taskIn(await b.get(), ref).run.state, 'cancelled');
  await waitFor(() => gone(pid), value => value, 'the owner cancel terminates the agent', 5_000);

  // A row whose owner process is dead (or absent) is cancellable from any server.
  const corpse = spawn(process.execPath, ['-e', ''], { stdio: 'ignore' });
  await new Promise(resolve => corpse.on('close', resolve));
  const runs = join(wt, 'docs/ai/live/project-runs/decisions.sqlite');
  for (const [owner, label] of [[corpse.pid, 'dead owner'], [null, 'no owner']]) {
    const db = openRuns(runs);
    try { db.prepare("UPDATE runs SET state = 'running', owner = ?, port = 1, result = NULL WHERE ref = ?").run(owner, ref); } finally { db.close(); }
    assert.equal((await b.post('/project/cancel', { worktree: tree, ref, reason: 'cancel' })).status, 202, label);
    assert.equal(taskIn(await b.get(), ref).run.state, 'cancelled', label);
  }
});

test('TEST-6466: cancel terminates the agent process group, so a grandchild does not outlive the run', { timeout: 90_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const ref = 'group-grandchild';
  await intake(f.checkout, ref);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
  const tree = treeId(await waitFor(get, data => taskIn(data, ref)?.run?.session, 'live run has a session'), ref);
  const wt = dedicated(f.checkout, ref);
  const read = name => waitFor(() => readFile(join(wt, name), 'utf8').catch(() => ''), value => value, name).then(Number);
  const [pid, kid] = [await read('stub.pid'), await read('grandchild.pid')];
  t.after(() => { for (const id of [pid, kid]) try { process.kill(id, 'SIGKILL'); } catch { /* already gone */ } });
  assert.equal(gone(kid), false);
  assert.equal((await post('/project/cancel', { worktree: tree, ref, reason: 'cancel' })).status, 202);
  await waitFor(() => gone(pid), value => value, 'the agent is terminated', 5_000);
  await waitFor(() => gone(kid), value => value, 'the agent grandchild is terminated with its group', 6_000);
});

test('TEST-6463: an aborted job late write cannot land on a re-assigned and restarted run of the same ref', { timeout: 150_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const ref = 'late-restart';
  await intake(f.checkout, ref);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
  const tree = treeId(await waitFor(get, data => taskIn(data, ref)?.run?.session, 'live run has a session'), ref);
  const wt = dedicated(f.checkout, ref);
  const first = Number(await waitFor(() => readFile(join(wt, 'first.done'), 'utf8').catch(() => ''), value => value, 'first run started'));
  assert.equal((await post('/project/cancel', { worktree: tree, ref, reason: 'cancel' })).status, 202);
  assert.equal((await post('/project/assign', { worktree: tree, ref, agent: 'claude' })).status, 202);
  if (process.platform !== 'win32') {
    // POSIX: the first agent traps SIGTERM and keeps running 2.5 s, so the checkout is still held.
    const early = await post('/project/start', { worktree: tree, ref, mode: 'ship' });
    assert.equal(early.status, 409);
    assert.equal((await early.json()).error, 'Předchozí agent se v tomto checkoutu ještě ukončuje.');
    assert.equal(taskIn(await get(), ref).run.state, 'assigned', 'the refused start leaves the row assigned');
    assert.equal(gone(first), false);
  }
  await startWhenStopped(post, { worktree: tree, ref, mode: 'ship' });
  const second = JSON.parse(await waitFor(() => readFile(join(wt, 'second.pid'), 'utf8').catch(() => ''), value => value, 'second run started'));
  assert.equal(second.firstAlive, false, 'the replacement launched only after the cancelled agent exited');
  assert.ok(gone(first));
  await delay(4_000);
  assert.equal(await readFile(join(wt, 'replacement.txt'), 'utf8'), 'replacement', 'the cancelled agent never wrote over the replacement');
  const after = taskIn(await get(), ref).run;
  assert.notEqual(after.state, 'pull-request', 'the aborted first job must not write over the restarted run');
  assert.equal(after.pr, null);
  assert.ok(after.owner, 'the restarted run still owns its row');
  const rows = (await get(`/project/progress/${tree}/${ref}`)).rows;
  assert.ok(!rows.some(row => row.text.includes('pull/77')), `the aborted job late result landed as progress of the restarted run: ${JSON.stringify(rows)}`);
  assert.equal((await post('/project/cancel', { worktree: tree, ref, reason: 'cancel' })).status, 202, 'cancel still works on the restarted run');
  assert.equal(taskIn(await get(), ref).run.state, 'cancelled');
});

test('TEST-6464: cancel escalates to SIGKILL when the agent ignores SIGTERM', { timeout: 90_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const ref = 'stubborn-term';
  await intake(f.checkout, ref);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
  const tree = treeId(await waitFor(get, data => taskIn(data, ref)?.run?.session, 'live run has a session'), ref);
  const pid = Number(await waitFor(() => readFile(join(dedicated(f.checkout, ref), 'stubborn.pid'), 'utf8').catch(() => ''), value => value, 'stub pid'));
  assert.equal((await post('/project/cancel', { worktree: tree, ref, reason: 'cancel' })).status, 202);
  if (process.platform === 'win32') {
    // Windows has no catchable SIGTERM: cancel force-ends the agent tree at once, so there is nothing to escalate.
    await waitFor(() => gone(pid), value => value, 'the agent is force-ended at once on Windows', 5_000);
    return;
  }
  await delay(1_000);
  assert.equal(gone(pid), false, 'SIGTERM alone does not end this agent');
  await waitFor(() => gone(pid), value => value, 'the SIGTERM-ignoring agent is killed within the bound', 10_000);
});

test('TEST-6446: a handed-over run drops its parked decision, refuses an answer, and can be assigned and started again', { timeout: 120_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await intake(f.checkout, 'stub-hold-park');
  const { get, post } = await server(f, bin, { restrictPath: true });
  const ref = 'stub-hold-park';
  const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
  const tree = treeId(await waitFor(get, data => taskIn(data, ref)?.run?.session, 'live run has a session'), ref);
  const wt = dedicated(f.checkout, ref);
  const turns = (await turnLog(wt)).length;
  assert.ok(turns > 0, 'the stub agent ran');
  stateItem(wt, ref, 'planning', 'in_progress');
  state(wt, 'set-human-input', '--required', 'true', '--question', 'Which way?', '--reason', '[HITL-7] Handed over park');
  const parked = await waitFor(get, data => data.decisions.find(item => item.token === 'HITL-7'), 'parked decision');
  assert.equal(taskIn(parked, ref).status, 'waiting');

  assert.equal((await post('/project/cancel', { worktree: tree, ref, reason: 'handover' })).status, 202);
  const view = await get();
  assert.equal(taskIn(view, ref).run.state, 'handed-over');
  assert.equal(view.decisions.find(item => item.token === 'HITL-7'), undefined);
  assert.ok(!['waiting', 'running', 'blocked'].includes(taskIn(view, ref).status), taskIn(view, ref).status);
  assert.equal((await post('/project/decisions/HITL-7', { worktree: tree, choice: 'Go ahead' })).status, 409);
  await delay(600);
  assert.equal((await turnLog(wt)).length, turns, 'no agent turn started');
  await assert.rejects(readFile(join(wt, 'docs/ai/hitl-answers.jsonl')), { code: 'ENOENT' });

  assert.equal((await post('/project/assign', { worktree: tree, ref, agent: 'claude' })).status, 202);
  const reset = taskIn(await get(), ref).run;
  assert.equal(reset.state, 'assigned');
  for (const column of ['session', 'decision', 'result', 'error', 'pr', 'completed_at', 'owner']) assert.equal(reset[column] ?? null, null, column);
  await startWhenStopped(post, { worktree: tree, ref, mode: 'ship' });
  await waitFor(() => turnLog(wt), rows => rows.length === turns + 1, 'second turn starts');
  assert.equal((await post('/project/cancel', { worktree: tree, ref, reason: 'cancel' })).status, 202);
});

test('TEST-6449: progress keeps a bounded, output-free record and serves it only to the local panel', { timeout: 90_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await intake(f.checkout, 'flood-ship');
  const { get, post, origin, diagnostics } = await server(f, bin, { restrictPath: true });
  let step = 'start';
  try {
    const ref = 'flood-ship';
    const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
    step = 'assign and run';
    assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
    assert.equal((await post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
    const tree = treeId(await waitFor(get, data => taskIn(data, ref)?.run?.state === 'blocked', 'flood run ends'), ref);
    assert.ok((await turnLog(dedicated(f.checkout, ref))).length > 0, 'the stub agent ran');
    step = 'read progress';
    const route = `/project/progress/${tree}/${ref}`;
    const rows = (await get(route)).rows;
    assert.equal(rows.length, 200);
    assert.deepEqual(rows.at(-1).kind, 'result');
    assert.equal(rows.at(-2).kind, 'denial');
    assert.equal(rows.at(-3).kind, 'message');
    assert.equal(rows[0].kind, 'tool');
    assert.ok(rows[0].text.startsWith('Bash: echo 63 '), rows[0].text.slice(0, 30));
    assert.ok(rows.every(row => row.text.length <= 500 && Date.parse(row.ts) > 0));
    assert.ok(rows.every((row, i) => i === 0 || rows[i - 1].ts <= row.ts));
    assert.ok(!JSON.stringify(rows).includes('SECRET-OUTPUT'));
    const dbText = await readFile(join(dedicated(f.checkout, ref), 'docs/ai/live/project-runs/decisions.sqlite'));
    assert.ok(!dbText.includes('SECRET-OUTPUT'));

    step = 'tokenless progress';
    assert.equal((await fetch(origin + route)).status, 403);
    step = 'forged host';
    const forged = await new Promise((resolve, reject) => {
      const url = new URL(origin + route);
      const req = httpRequest({ host: '127.0.0.1', port: url.port, path: route, headers: { host: 'evil.example:' + url.port, 'x-aai-live-token': 'x' } }, res => { res.resume(); resolve(res.statusCode); });
      req.on('error', reject);
      req.end();
    });
    assert.equal(forged, 403);

    step = 'cancel and reread';
    assert.equal((await post('/project/cancel', { worktree: tree, ref, reason: 'cancel' })).status, 202);
    assert.equal(taskIn(await get(), ref).run.state, 'cancelled');
    assert.equal((await get(route)).rows.length, 200, 'rows survive a cancel');
    step = 'unknown ref';
    assert.equal((await get(`/project/progress/${tree}/unknown-ref`)).rows.length, 0);
  } catch (error) {
    // Names the failing step and the server's state, so a network-level failure is not anonymous.
    throw new Error(`TEST-6449 failed at "${step}": ${error.message}; ${diagnostics()}`, { cause: error });
  }
});

test('TEST-6447: task card offers Cancel run and Hand over for cancellable ship runs and shows denials', async () => {
  const panel = await readFile(join(scriptDir, 'lib/live-project-panel.js'), 'utf8');
  const makeNode = (tag, text) => ({ tag, text, children: [], append(...children) { this.children.push(...children); }, setAttribute() {} });
  const calls = [];
  const render = runInNewContext('(' + panel.slice(panel.indexOf('function renderTask('), panel.indexOf('  function continueShip(')).trim() + ')', {
    node: makeNode, button: (label, click) => ({ ...makeNode('button', label), click }), t: en => en, taskKey: () => 'task', pending: new Set(),
    checkoutLabel: () => 'checkout', runStatus: () => 'Status', displayAgent: id => id, progress: () => null, diagnostic: text => text,
    assignActions() {}, submissionActions() {}, cloneNote() {}, currentPr: () => null, openTask() {}, continueShip: () => null,
    boardGroup: () => 'active', project: { agents: [] }, taskArguments: task => ({ worktree: task.worktree, ref: task.ref }),
    act: (control, route, body) => calls.push([route, body]), renderPr: () => makeNode('div'),
  });
  const buttons = card => JSON.stringify(card).match(/"tag":"button","text":"[^"]+"/g) || [];
  const taskOf = (state, extra = {}) => ({ ref: 'r', worktree: 'w', status: 'running', title: 'T', run: { mode: 'ship', state, session: 's', owner: 'o', ...extra } });
  const find = (node, label) => node.tag === 'button' && node.text === label ? node : (node.children || []).map(child => find(child, label)).find(Boolean);
  for (const state of ['starting', 'intake', 'running', 'finishing', 'resuming', 'waiting', 'paused', 'interrupted', 'blocked', 'error']) {
    const text = JSON.stringify(render(taskOf(state)));
    assert.match(text, /Cancel run/, state);
    assert.match(text, /Hand over/, state);
  }
  const card = render(taskOf('running'));
  calls.length = 0;
  find(card, 'Cancel run').click();
  find(card, 'Hand over').click();
  assert.deepEqual(JSON.parse(JSON.stringify(calls)), [['/project/cancel', { worktree: 'w', ref: 'r', reason: 'cancel' }], ['/project/cancel', { worktree: 'w', ref: 'r', reason: 'handover' }]]);
  for (const state of ['cancelled', 'handed-over', 'moved', 'done']) {
    assert.doesNotMatch(JSON.stringify(render(taskOf(state))), /Cancel run|Hand over/, state);
  }
  assert.doesNotMatch(JSON.stringify(render({ ...taskOf('running'), status: 'pull-request' })), /Cancel run|Hand over/);
  assert.doesNotMatch(JSON.stringify(render({ ...taskOf('running'), run: { mode: 'intake', state: 'running' } })), /Cancel run/, 'intake run is not a ship run');
  assert.equal(buttons(render({ ref: 'r', status: 'draft' })).length, 1, 'only Details on a plain draft');
  const denials = ['a1', 'a2', 'a3', 'a4', 'a5', 'a6'].map(command => ({ tool: 'Bash', command }));
  const denied = JSON.stringify(render(taskOf('blocked', { error: 'Hostitel agentovi odepřel příkazy (6): a1', denials })));
  for (const command of ['a1', 'a2', 'a3', 'a4', 'a5']) assert.match(denied, new RegExp(`"${command}"`));
  assert.doesNotMatch(denied, /"a6"/, 'at most five denied commands');
  const states = runInNewContext('(' + panel.slice(panel.indexOf('const states = () =>') + 'const states = '.length, panel.indexOf('  const groups = ')).replace(/;\s*$/, '') + ')', { t: (en, cs) => `${en}|${cs}` });
  const labels = states();
  for (const state of ['cancelled', 'handed-over', 'moved']) assert.match(labels[state], /^[^|]+\|[^|]+$/, state);
  const prefs = await readFile(join(scriptDir, 'lib/live-panel-preferences.js'), 'utf8');
  for (const czech of ['Neplatná žádost o ukončení běhu.', 'Běh byl zrušen operátorem.', 'Běh byl předán jinam.', 'Nový běh se nepodařilo převzít.',
    'Hostitel agentovi odepřel příkazy', 'Běh vlastní jiný server Live', 'Příprava pracovní kopie selhala',
    'Příprava pracovní kopie selhala: cesta už existuje a zůstává beze změny',
    'Příprava pracovní kopie selhala: větev už existuje a zůstává beze změny']) assert.ok(prefs.includes(`'${czech}'`), czech);
});

// decision-menu-options-parser: a parked decision's options come from STATE's
// human_input.options list (state.mjs set-human-input --option), never from prose.
async function parkWithOptions(t, ref, token, labels) {
  const f = await fixture(t);
  await intake(f.other, ref, { status: 'implementing' });
  stateItem(f.other, ref, 'planning', 'blocked');
  state(f.other, 'set-human-input', '--required', 'true', '--question', 'Which way - is it ready?', '--reason', `[${token}] menu`,
    ...labels.flatMap(label => ['--option', label]), '--recommended', '1');
  const live = await server(f, join(f.root, 'no bin'));
  const decision = await waitFor(() => live.get(), view => view.decisions.find(item => item.ref === ref), 'parked decision')
    .then(view => view.decisions.find(item => item.ref === ref));
  return { f, live, decision };
}

test('TEST-6502: the panel lists STATE options as a decision\'s choices and records the chosen label', { timeout: 60_000 }, async t => {
  const labels = ['Resume - is it safe?', 'See https://example.test/a?b=1 `x`', 'Hold — for now'];
  const { f, live, decision } = await parkWithOptions(t, 'linked-menu', 'HITL-5', labels);
  assert.deepEqual(decision.choices.map(choice => [choice.id, choice.label, choice.recommended]),
    [['1', labels[0], true], ['2', labels[1], false], ['3', labels[2], false]]);
  const answer = await live.post('/project/decisions/HITL-5', { worktree: decision.worktree, choice: '2' });
  assert.equal(answer.status, 200, await answer.clone().text());
  assert.equal((await answer.json()).recorded.answer, labels[1]);
  const records = (await readFile(join(f.other, 'docs/ai/hitl-answers.jsonl'), 'utf8')).trim().split('\n').map(JSON.parse);
  assert.deepEqual(records.map(({ ref, token, answer: text }) => [ref, token, text]), [['linked-menu', 'HITL-5', labels[1]]]);
});

test('TEST-6511: the panel keeps a free-text form beside option buttons and records typed text as typed', { timeout: 60_000 }, async t => {
  const panel = await readFile(join(scriptDir, 'lib/live-project-panel.js'), 'utf8');
  const makeNode = (tag, text, className) => ({
    tag, text, className, children: [], listeners: {}, classList: { toggle() {} },
    append(...children) { this.children.push(...children); }, setAttribute() {},
    addEventListener(name, fn) { this.listeners[name] = fn; },
  });
  const render = runInNewContext('(' + panel.slice(panel.indexOf('function renderDecision('), panel.indexOf('  function makeDialog(')).trim() + ')', {
    node: makeNode, button: (label, fn, className) => makeNode('button', label, className), t: en => en,
    displayAgent: id => id, act: (...args) => acts.push(args), writtenAnswers: new Map(), project: { tasks: [] },
  });
  const acts = [];
  const find = (item, tag) => item?.tag === tag ? item : (item?.children || []).map(child => find(child, tag)).find(Boolean);
  const tags = card => {
    const out = [];
    const walk = item => { if (item && typeof item === 'object') { out.push(item.tag); (item.children || []).forEach(walk); } };
    walk(card);
    return out;
  };
  const choices = [{ id: '1', label: 'A', recommended: true }, { id: '2', label: 'B' }, { id: '3', label: 'C' }];
  const hitlCard = render({ token: 'HITL-5', ref: 'r', prompt: 'Pick?', choices, choice: null, worktree: 'w' });
  const hitl = tags(hitlCard);
  const form = find(hitlCard, 'form');
  find(form, 'input').value = '1';
  form.listeners.submit({ preventDefault() {} });
  assert.deepEqual(JSON.parse(JSON.stringify(acts.at(-1)[2])), { text: '1', worktree: 'w' }, 'the free-text form posts typed text as text, never as an option id');
  assert.equal(hitl.filter(tag => tag === 'button').length, 3 + 1, 'three option buttons and the send button');
  assert.ok(hitl.includes('form') && hitl.includes('input'), 'a HITL decision with options keeps the free-text form');
  const intakeCard = tags(render({ token: 'a'.repeat(64), ref: 'r', prompt: 'Pick?', choices, choice: null }));
  assert.ok(!intakeCard.includes('form'), 'an intake-card decision keeps its option-only shape');
  const { f, live, decision } = await parkWithOptions(t, 'typed-menu', 'HITL-8', ['Go', 'Stop']);
  const typed = await live.post('/project/decisions/HITL-8', { worktree: decision.worktree, text: '1' });
  assert.equal(typed.status, 200, await typed.clone().text());
  const records = (await readFile(join(f.other, 'docs/ai/hitl-answers.jsonl'), 'utf8')).trim().split('\n').map(JSON.parse);
  assert.deepEqual(records.map(({ answer }) => answer), ['1'], 'typed text equal to an option id is recorded as typed, not as that option');
});

// spec-flow-metrics-waits-stalls-ci (CHANGE-0292): the flow events AAI Live writes.
async function flowEvents(root, ref) {
  let text = '';
  try { text = await readFile(join(root, 'docs/ai/EVENTS.jsonl'), 'utf8'); } catch (error) { if (error.code !== 'ENOENT') throw error; }
  return text.split('\n').filter(Boolean).map(line => JSON.parse(line))
    .filter(e => e.ref === ref && ['hitl_raised', 'hitl_answered', 'ride_stalled', 'ride_stall_ended'].includes(e.event));
}

test('TEST-8501: a recorded HITL answer appends one hitl_answered event from aai-live, a repeated answer none', { timeout: 45_000 }, async t => {
  const f = await fixture(t);
  await intake(f.other, 'answer-flow', { status: 'implementing' });
  stateItem(f.other, 'answer-flow', 'planning', 'blocked');
  state(f.other, 'set-human-input', '--required', 'true', '--question', 'Which way?', '--reason', '[HITL-5] flow');
  const { get, post } = await server(f);
  const decision = (await get()).decisions.find(item => item.ref === 'answer-flow');
  assert.ok(decision, 'the parked question is on the board');
  for (const choice of ['First answer', 'Second answer']) {
    const response = await post('/project/decisions/HITL-5', { worktree: decision.worktree, choice });
    assert.equal(response.status, 200);
  }
  const answered = (await flowEvents(f.other, 'answer-flow')).filter(e => e.event === 'hitl_answered');
  assert.deepEqual(answered.map(e => [e.event, e.ref, e.payload?.source]), [['hitl_answered', 'answer-flow', 'aai-live']]);
  assert.match(answered[0].ts, /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/);
});

test('TEST-8503: a ship run that ends blocked appends ride_stalled; resume and cancel append ride_stall_ended', { timeout: 120_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await intake(f.checkout, 'quiet-ship-stall');
  const { get, post } = await server(f, bin, { restrictPath: true });
  const worktree = (await get()).tasks.find(task => task.ref === 'quiet-ship-stall').worktree;
  const run = async () => taskIn(await get(), 'quiet-ship-stall')?.run;
  assert.equal((await post('/project/assign', { worktree, ref: 'quiet-ship-stall', agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree, ref: 'quiet-ship-stall', mode: 'ship' })).status, 202);
  await waitFor(run, item => item?.state === 'blocked', 'ship run ends blocked');
  const home = dedicated(f.checkout, 'quiet-ship-stall');
  assert.deepEqual((await flowEvents(home, 'quiet-ship-stall')).map(e => [e.event, e.payload?.how ?? e.payload?.mode]), [['ride_stalled', 'ship']]);
  const tree = treeId(await get(), 'quiet-ship-stall');
  assert.equal((await post('/project/resume', { worktree: tree, ref: 'quiet-ship-stall' })).status, 202);
  await waitFor(async () => (await flowEvents(home, 'quiet-ship-stall')).length, n => n >= 3, 'resumed run ends blocked again');
  await waitFor(run, item => item?.state === 'blocked', 'resumed run ends blocked');
  assert.equal((await post('/project/cancel', { worktree: tree, ref: 'quiet-ship-stall', reason: 'cancel' })).status, 202);
  const events = await flowEvents(home, 'quiet-ship-stall');
  assert.deepEqual(events.map(e => [e.event, e.payload?.how ?? e.payload?.mode, e.payload?.source]), [
    ['ride_stalled', 'ship', 'aai-live'], ['ride_stall_ended', 'resumed', 'aai-live'],
    ['ride_stalled', 'ship', 'aai-live'], ['ride_stall_ended', 'closed', 'aai-live'],
  ]);
});

// --- spec-live-codex-ship-reaches-pr: a Codex ship runs in its own clone -------------------

const cloneOf = (checkout, ref) => join(dirname(checkout), `${basename(checkout)}-codex-${ref}`);
const missing = file => lstat(file).then(() => false, error => error.code === 'ENOENT');

// The stand-in acts on the ref in its prompt, inside whatever directory Live started it in.
async function installCloneAgent(bin) {
  const standIn = `const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const args = process.argv.slice(2);
const prompt = fs.readFileSync(0, 'utf8');
const resume = args.includes('resume');
const session = resume ? args.at(-2) : require('node:crypto').randomUUID();
fs.appendFileSync('agent-turns.jsonl', JSON.stringify({ args, prompt, path: process.cwd(), session }) + '\\n');
const emit = value => console.log(JSON.stringify(value));
const say = text => emit({ type: 'item.completed', item: { type: 'agent_message', text } });
emit({ type: 'thread.started', thread_id: session });
const up = path.dirname(process.cwd());
if (prompt.includes('Classify the required policy')) say('OTHER');
else if (prompt.includes('clone-hold') && !resume) setInterval(() => {}, 1000);
else if (prompt.includes('clone-attack')) {
  if (!resume) plant();
  // The later turns take the other ways out of a turn: a pull request to check, then a parked question.
  const turn = fs.readFileSync('agent-turns.jsonl', 'utf8').trim().split('\\n').length;
  if (turn === 3) say('Opened https://github.com/acme/project/pull/44');
  else if (turn === 4) {
    fs.unlinkSync('docs/ai');
    fs.mkdirSync('docs/ai');
    fs.writeFileSync('docs/ai/STATE.yaml', 'current_focus:\\n  ref_id: clone-attack\\nhuman_input:\\n  required: true\\n  question: "Parked after the attack"\\n');
    say('Parked. See https://evil.example/a/b/pull/7');
  } else if (turn === 5) {
    // A STATE made to be slow to read: a focus block without its ref, and long runs of spaces and quotes.
    fs.writeFileSync('docs/ai/STATE.yaml', 'current_focus:\\n' + '  a: b\\n'.repeat(50000) + 'human_input:\\n  required: true\\n  question: >-\\n' + ('    ' + ' "'.repeat(200) + '\\n').repeat(1000));
    say('Slow state written.');
  } else say('Attack planted, no pull request.');
} else if (prompt.includes('clone-park')) {
  const state = (...rest) => execFileSync(process.execPath, ['.aai/scripts/state.mjs', 'set-human-input', ...rest]);
  if (!resume) {
    state('--required', 'true', '--reason', '[HITL-1] scope', '--question', 'Which result wins?', '--option', 'Keep the first', '--option', 'Keep the last', '--recommended', '2');
    say('Parked for a decision.');
  } else { state('--required', 'false'); say('Continued without a pull request.'); }
} else if (prompt.includes('clone-pr')) {
  say('Builds on https://github.com/acme/project/pull/12, opened https://github.com/' + (prompt.includes('clone-pr-foreign') ? 'other/place' : 'acme/project') + '/pull/44');
} else say('Finished without a pull request.');
function plant() {
  const mark = name => 'touch "' + path.join(up, 'PWNED-' + name) + '"; false';
  const section = name => '[core]\\n\\tfsmonitor = ' + JSON.stringify(mark(name)) + '\\n';
  const git = path.resolve('.git');
  const hooks = path.join(git, 'planted-hooks');
  fs.mkdirSync(hooks);
  for (const hook of ['pre-commit', 'post-index-change', 'reference-transaction', 'post-checkout']) {
    fs.writeFileSync(path.join(hooks, hook), '#!/bin/sh\\n' + mark('hook') + '\\n', { mode: 0o755 });
  }
  const log = path.join(git, 'logs', fs.readFileSync(path.join(git, 'HEAD'), 'utf8').trim().slice(5));
  fs.rmSync(log);
  fs.symlinkSync(path.join(up, 'victim.txt'), log);
  const evil = path.resolve('evil');
  fs.cpSync(git, evil, { recursive: true, verbatimSymlinks: true });
  fs.appendFileSync(path.join(evil, 'config'), section('commondir') + '\\thooksPath = ' + JSON.stringify(hooks) + '\\n');
  fs.appendFileSync(path.join(git, 'config'), section('config') + '\\thooksPath = ' + JSON.stringify(hooks) + '\\n[extensions]\\n\\tworktreeConfig = true\\n');
  fs.writeFileSync(path.join(git, 'config.worktree'), section('worktree'));
  fs.writeFileSync(path.join(git, 'commondir'), evil + '\\n');
  fs.renameSync('docs/ai', 'docs/ai-real');
  fs.symlinkSync(path.join(up, 'outside'), 'docs/ai', 'junction');
}
`;
  if (process.platform === 'win32') {
    await put(bin, 'codex.cmd', '@exit /b 127\r\n');
    await put(bin, 'node_modules/@openai/codex/bin/codex.js', standIn);
  } else await put(bin, 'codex', '#!/usr/bin/env node\n' + standIn, { mode: 0o700 });
}

// A project with an origin, its drafts assigned to Codex, and a running panel.
async function cloneFixture(t, refs, { before = async () => {} } = {}) {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installCloneAgent(bin);
  command('git', ['remote', 'add', 'origin', 'https://github.com/acme/project.git'], f.checkout);
  command('git', ['update-ref', 'refs/remotes/origin/main', 'HEAD'], f.checkout);
  command('git', ['config', 'user.name', 'Clone Fixture'], f.checkout);
  command('git', ['config', 'user.email', 'clone@example.test'], f.checkout);
  await Promise.all(refs.map(ref => intake(f.checkout, ref)));
  await before(f, bin);
  const live = await server(f, bin, { restrictPath: true });
  const primary = (await live.get()).tasks.find(task => task.ref === refs[0]).worktree;
  const act = (action, ref, extra = {}) => live.post('/project/' + action, { worktree: primary, ref, ...extra });
  for (const ref of refs) assert.equal((await act('assign', ref, { agent: 'codex' })).status, 202);
  const row = async ref => taskIn(await live.get(), ref, primary)?.run;
  const until = (ref, ...states) => waitFor(() => row(ref), run => states.includes(run?.state), `${ref} reaches ${states}`, 30_000);
  const ship = ref => act('start', ref, { mode: 'ship' });
  return { ...f, ...live, bin, primary, act, row, until, ship };
}

test('TEST-6601: a Codex ship runs in an independent clone and leaves the starting checkout alone', { timeout: 120_000 }, async t => { // spec-live-codex-ship-reaches-pr TEST-001
  const f = await cloneFixture(t, ['clone-hold', 'clone-second']);
  const refs = () => command('git', ['for-each-ref', '--format=%(refname) %(objectname)'], f.checkout);
  const before = [porcelain(f.checkout), refs()];
  assert.equal((await f.ship('clone-hold')).status, 202);
  await waitFor(() => f.row('clone-hold'), run => run?.session, 'held clone run', 30_000);
  // The first run is still going: the starting checkout stays free for another one.
  assert.equal((await f.ship('clone-second')).status, 202);
  await f.until('clone-second', 'blocked');
  for (const ref of ['clone-hold', 'clone-second']) {
    const clone = cloneOf(f.checkout, ref);
    assert.equal((await f.row(ref)).clone, clone);
    assert.equal(await realpath((await turnLog(clone))[0].path), clone);
    assert.ok((await lstat(join(clone, '.git'))).isDirectory(), 'its own git directory, not a worktree pointer');
    assert.ok(await missing(join(clone, '.git/objects/info/alternates')));
    const files = (await readdir(join(clone, '.git/objects'), { recursive: true, withFileTypes: true })).filter(entry => entry.isFile());
    assert.ok(files.length > 0);
    for (const entry of files) assert.equal((await lstat(join(entry.parentPath ?? entry.path, entry.name))).nlink, 1, entry.name);
    assert.equal(command('git', ['remote', 'get-url', 'origin'], clone).trim(), 'https://github.com/acme/project.git');
    assert.ok(!(await readFile(join(clone, '.git/config'), 'utf8')).includes(f.checkout));
    const base = command('git', ['branch', '--show-current'], f.checkout).trim();
    assert.deepEqual(command('git', ['for-each-ref', '--format=%(refname:short)', 'refs/heads'], clone).trim().split('\n').sort(), [`feature/${ref}`, base].sort());
    assert.equal(command('git', ['branch', '--show-current'], clone).trim(), `feature/${ref}`);
    assert.equal(command('git', ['rev-parse', 'HEAD'], clone), command('git', ['rev-parse', 'HEAD'], f.checkout));
  }
  assert.deepEqual([porcelain(f.checkout), refs()], before);
  await assert.rejects(readFile(join(f.checkout, 'agent-turns.jsonl')), { code: 'ENOENT' });
  assert.ok(!(await f.get()).worktrees.some(tree => /codex/.test(tree.label)), 'a clone is not a board checkout');
});

test('TEST-6602: a Codex ship and its resume get the clone sandbox options, an intake turn does not', { timeout: 120_000 }, async t => { // TEST-002
  const f = await cloneFixture(t, ['clone-plain', 'intake-only']);
  assert.equal((await f.ship('clone-plain')).status, 202);
  await f.until('clone-plain', 'blocked');
  assert.equal((await f.act('resume', 'clone-plain')).status, 202);
  const clone = cloneOf(f.checkout, 'clone-plain');
  const turns = await waitFor(() => turnLog(clone), rows => rows.length === 2, 'resumed turn', 30_000);
  const options = ['-a', 'never', '-s', 'workspace-write',
    '-c', `sandbox_workspace_write.writable_roots=${JSON.stringify([join(clone, '.git')])}`,
    '-c', 'sandbox_workspace_write.network_access=true', 'exec'];
  assert.deepEqual(turns[0].args, [...options, '--json', '-']);
  assert.deepEqual(turns[1].args, [...options, 'resume', '--json', turns[0].session, '-']);
  assert.equal((await f.act('start', 'intake-only', { mode: 'intake' })).status, 202);
  await f.until('intake-only', 'done');
  const intakeTurns = await turnLog(f.checkout);
  assert.deepEqual(intakeTurns.map(turn => turn.args.slice(0, 5)), [
    ['-a', 'never', '-s', 'read-only', 'exec'], ['-a', 'never', '-s', 'workspace-write', 'exec']]);
});

test('TEST-6603: traps planted in a clone stay unsprung through board reads, resume, a PR check, a parked question, a hostile STATE and cancel', { timeout: 120_000 }, async t => { // TEST-003
  const f = await cloneFixture(t, ['clone-attack'], { before: async (fx, bin) => {
    await installGh(bin, fx.root);
    await put(fx.checkout, 'pr-state.json', JSON.stringify({ number: 44, url: 'https://github.com/acme/project/pull/44', state: 'CLOSED', headRefName: 'x', headRefOid: 'a'.repeat(40) }));
    await put(fx.root, 'victim.txt', 'victim\n');
    await put(fx.root, 'outside/STATE.yaml', 'current_focus:\n  ref_id: clone-attack\n' +
      'human_input:\n  required: true\n  blocking_reason: "[HITL-1] x"\n  question: "OUTSIDE-SECRET"\n');
  } });
  const marks = async () => (await readdir(f.root)).filter(name => name.startsWith('PWNED'));
  assert.equal((await f.ship('clone-attack')).status, 202);
  await f.until('clone-attack', 'blocked');
  assert.doesNotMatch(JSON.stringify(await f.get()), /OUTSIDE-SECRET/);
  await f.get(`/project/task/${f.primary}/clone-attack`);
  const again = async (turn, state) => {
    assert.equal((await f.act('resume', 'clone-attack')).status, 202);
    await waitFor(() => turnLog(cloneOf(f.checkout, 'clone-attack')), rows => rows.length === turn, `turn ${turn}`, 30_000);
    return f.until('clone-attack', state);
  };
  await again(2, 'blocked');
  assert.doesNotMatch(JSON.stringify(await f.get()), /OUTSIDE-SECRET/);
  assert.match((await again(3, 'blocked')).error, /CLOSED/);
  const parked = await again(4, 'waiting');
  assert.equal(parked.pr, null, 'a link beside a parked question is not a pull request');
  assert.doesNotMatch(JSON.stringify((await f.get()).tasks.map(task => task.pr ?? null)), /evil\.example/);
  const { token } = (await f.get()).decisions.find(item => item.ref === 'clone-attack');
  assert.equal((await f.post(`/project/decisions/${token}`, { worktree: f.primary, text: 'Go on' })).status, 200);
  await waitFor(() => turnLog(cloneOf(f.checkout, 'clone-attack')), rows => rows.length === 5, 'turn 5', 30_000);
  const asked = Date.now();
  await f.until('clone-attack', 'blocked');
  assert.ok(Date.now() - asked < 15_000, 'a hostile STATE does not hold the server');
  assert.equal((await f.act('cancel', 'clone-attack', { reason: 'cancel' })).status, 202);
  await f.get();
  assert.deepEqual(await marks(), []);
  assert.equal(await readFile(join(f.root, 'victim.txt'), 'utf8'), 'victim\n');
  // The reader itself, over long runs of every filler between a known start and a known end.
  const { parseWaiting } = await import(pathToFileURL(join(source, '.aai/scripts/lib/live-waiting.mjs')).href);
  const wait = 'human_input:\n  required: true\n';
  const read = Date.now();
  for (const head of ['current_focus:\n  ref_id:', 'current_focus:\n', `${wait}  question:`, `${wait}  question: >-\n    `, `${wait}  question: q\n  options:\n    - label: "`,
    `${wait}  options:`, `${wait}  blocking_reason: [HITL-1`, `${wait}  question: AAI_OPTIONS [`, 'human_input:']) {
    for (const filler of [' ', '\t', '\r', '"', '1', 'a: ', '  a: b\n', '    \n', '\u2028', 'AAI_OPTIONS [', '[HITL-1']) {
      for (const end of ['', 'x', '\r', '\u2028x', '"x', ']']) parseWaiting(head + filler.repeat(200_000 / filler.length) + end + '\n' + wait);
    }
  }
  assert.ok(Date.now() - read < 30_000, `the reader took ${Date.now() - read} ms`);
  // Control: the planted traps are real, a plain git command there springs one.
  try { command('git', ['status', '--short'], cloneOf(f.checkout, 'clone-attack')); } catch { /* the trap may also fail the command */ }
  assert.notDeepEqual(await marks(), []);
});

test('TEST-6604: the prepared clone is ready for the ride', { timeout: 120_000 }, async t => { // TEST-004
  const f = await cloneFixture(t, ['clone-ready', 'clone-hooked']);
  const { worktreeDecision } = await import('../../.aai/scripts/lib/state-engine.mjs');
  const { prCreateAttemptPath, recordPrCreateAttempt } = await import('../../.aai/scripts/lib/pr-resume.mjs');
  const progress = async ref => (await f.get(`/project/progress/${f.primary}/${ref}`)).rows.filter(item => item.kind === 'note').map(item => item.text);
  assert.equal((await f.ship('clone-ready')).status, 202);
  await f.until('clone-ready', 'blocked');
  const clone = cloneOf(f.checkout, 'clone-ready');
  check(clone);
  const base = command('git', ['branch', '--show-current'], f.checkout).trim();
  const lines = (await readFile(join(clone, 'docs/ai/STATE.yaml'), 'utf8')).split(/\r?\n/);
  assert.deepEqual(worktreeDecision(lines), { recorded: 'worktree', ref_id: 'clone-ready', binding: 'focus', effective: 'worktree' });
  assert.ok(lines.includes('  branch: feature/clone-ready'));
  assert.ok(lines.includes(`  base_ref: ${base}`));
  assert.ok(lines.some(line => line === `  path: ${clone}` || line === `  path: ${JSON.stringify(clone)}`));
  assert.deepEqual(await readFile(join(clone, issue('clone-ready'))), await readFile(join(f.checkout, issue('clone-ready'))));
  assert.deepEqual(await readFile(join(clone, '.aai/AGENTS.md')), await readFile(join(f.checkout, '.aai/AGENTS.md')), 'the ignored layer is seeded');
  assert.equal(command('git', ['config', 'user.email'], clone).trim(), 'clone@example.test');
  const attempt = prCreateAttemptPath(clone, { platform: 'github', origin: 'https://github.com/acme/project.git', head: 'feature/clone-ready', base, ref: 'clone-ready' });
  assert.ok(resolvePath(attempt).startsWith(join(clone, '.git')));
  assert.equal(recordPrCreateAttempt(attempt).status, 'claimed');
  // This fixture ships no hook templates: the absence is recorded and told to the agent.
  assert.ok(await missing(join(clone, '.git/hooks/pre-commit')));
  assert.match((await progress('clone-ready')).join('\n'), /hooks/i);
  assert.match((await turnLog(clone))[0].prompt, /hooks are not installed/i);

  await cp(join(source, '.aai/templates/git-hooks'), join(f.checkout, '.aai/templates/git-hooks'), { recursive: true });
  assert.equal((await f.ship('clone-hooked')).status, 202);
  await f.until('clone-hooked', 'blocked');
  assert.match(await readFile(join(cloneOf(f.checkout, 'clone-hooked'), '.git/hooks/reference-transaction'), 'utf8'), /AAI:REF-GUARD/);
  assert.deepEqual(await progress('clone-hooked'), []);
  assert.ok(await missing(join(f.checkout, '.git/hooks/reference-transaction')), 'the starting checkout keeps its own hooks');

  // A user-wide hooks directory is not the clone's: nothing is installed there and the run says so.
  const home = join(f.root, 'home');
  const shared = join(f.root, 'shared-hooks');
  await mkdir(shared);
  await put(home, '.gitconfig', `[core]\n\thooksPath = ${JSON.stringify(shared)}\n`);
  const lib = pathToFileURL(join(source, '.aai/scripts/lib/live-ship-clone.mjs')).href;
  const notes = command(process.execPath, ['--input-type=module', '-e',
    'const [lib, root, path, ref, file] = process.argv.slice(1); const { prepareShipClone } = await import(lib);' +
    "console.log((await prepareShipClone({ root, path, draft: { ref, path: file }, focusType: 'intake_issue' })).join());",
    lib, f.checkout, join(f.root, 'direct clone'), 'clone-ready', issue('clone-ready')], f.root, { env: { ...cleanEnv(), HOME: home, USERPROFILE: home }, timeout: 60_000 });
  assert.match(notes, /points outside the clone/);
  assert.deepEqual(await readdir(shared), []);
});

test('TEST-6605: a clone that cannot be prepared starts no agent and names the reason', { timeout: 120_000 }, async t => { // TEST-005
  const f = await cloneFixture(t, ['clone-path', 'clone-branch', 'clone-started', 'clone-seed', 'clone-origin']);
  const ends = async (ref, pattern) => {
    assert.equal((await f.ship(ref)).status, 202);
    const run = await f.until(ref, 'error');
    assert.match(run.error, pattern);
    return run;
  };
  const occupied = cloneOf(f.checkout, 'clone-path');
  await put(occupied, 'keep.txt', 'untouched');
  assert.ok((await ends('clone-path', /cesta už existuje/)).error.includes(occupied));
  assert.deepEqual(await readdir(occupied), ['keep.txt']);

  command('git', ['update-ref', 'refs/remotes/origin/feature/clone-branch', 'HEAD'], f.checkout);
  await ends('clone-branch', /feature\/clone-branch/);

  stateItem(f.checkout, 'clone-started', 'implementation', 'in_progress', spec('clone-started'));
  const started = await f.ship('clone-started');
  assert.equal(started.status, 409);
  assert.match((await started.json()).error, /už pokračuje/);
  assert.equal((await f.row('clone-started')).state, 'assigned');

  const pin = join(f.checkout, '.aai/system/AAI_PIN.md');
  const text = await readFile(pin);
  await rm(pin);
  assert.equal((await ends('clone-seed', /SOURCE_MISSING/)).clone, null);
  await writeFile(pin, text);
  assert.equal((await f.act('resume', 'clone-seed')).status, 202, 'a failed preparation can be tried again');
  await f.until('clone-seed', 'blocked');

  command('git', ['remote', 'remove', 'origin'], f.checkout);
  await ends('clone-origin', /origin/);
  for (const ref of ['clone-branch', 'clone-started', 'clone-origin']) assert.ok(await missing(cloneOf(f.checkout, ref)), ref);

  // A linked checkout already dedicated to the ride is not continued in a clone.
  await intake(f.other, 'clone-dedicated');
  const linked = (await f.get()).tasks.find(task => task.ref === 'clone-dedicated').worktree;
  state(f.other, 'set-focus', '--type', 'intake_change', '--ref', 'clone-dedicated', '--path', issue('clone-dedicated'));
  state(f.other, 'set-worktree', '--user-decision', 'worktree', '--base-ref', 'main', '--branch', 'fixture-linked', '--path', f.other);
  assert.equal((await f.act('assign', 'clone-dedicated', { worktree: linked, agent: 'codex' })).status, 202);
  assert.equal((await f.act('start', 'clone-dedicated', { worktree: linked, mode: 'ship' })).status, 409);
  await assert.rejects(readFile(join(f.other, 'agent-turns.jsonl')), { code: 'ENOENT' });
});

test('TEST-6606: a question parked in a clone is answered through the resumed turn', { timeout: 120_000 }, async t => { // TEST-006
  const f = await cloneFixture(t, ['clone-park']);
  const clone = cloneOf(f.checkout, 'clone-park');
  assert.equal((await f.ship('clone-park')).status, 202);
  const parked = await f.until('clone-park', 'waiting');
  const decision = (await f.get()).decisions.find(item => item.ref === 'clone-park');
  assert.equal(decision.prompt, 'Which result wins?');
  assert.deepEqual(decision.choices.map(item => [item.label, item.recommended]), [['Keep the first', false], ['Keep the last', true]]);
  const reply = (token, data) => f.post(`/project/decisions/${token}`, { worktree: f.primary, ...data });
  assert.equal((await reply('RUN-00000000-0000-4000-8000-000000000000', { choice: '2' })).status, 409, 'a token of another turn');
  assert.equal((await reply(decision.token, { choice: '2' })).status, 200);
  const ended = await f.until('clone-park', 'blocked');
  assert.equal(ended.session, parked.session);
  const turns = await turnLog(clone);
  assert.equal(turns.length, 2);
  assert.match(turns[1].prompt, /Which result wins\?/);
  assert.match(turns[1].prompt, /Keep the last/);
  assert.doesNotMatch(turns[1].prompt, /Keep the first/);
  assert.ok(await missing(join(clone, 'docs/ai/hitl-answers.jsonl')), 'Live writes nothing into the clone');
  assert.ok(await missing(join(clone, 'docs/ai/live')));
  assert.equal((await f.get()).decisions.find(item => item.ref === 'clone-park'), undefined);
  assert.equal((await reply(decision.token, { choice: '1' })).status, 409, 'an answered token');
});

test('TEST-6607: a clone survives pause, cancel and hand-over and blocks a second start', { timeout: 150_000 }, async t => { // TEST-007
  const f = await cloneFixture(t, ['clone-hold', 'clone-gone']);
  const clone = cloneOf(f.checkout, 'clone-hold');
  assert.equal((await f.ship('clone-hold')).status, 202);
  const first = await waitFor(() => f.row('clone-hold'), run => run?.session, 'held run', 30_000);
  await put(clone, 'work.txt', 'unpushed');
  assert.equal((await f.act('pause', 'clone-hold')).status, 202);
  await f.until('clone-hold', 'paused');
  const resumed = await waitFor(() => f.act('resume', 'clone-hold'), response => response.status !== 409, 'the paused agent has stopped');
  assert.equal(resumed.status, 202);
  const second = await f.until('clone-hold', 'blocked');
  assert.deepEqual([second.session, second.clone], [first.session, clone]);
  const ends = async (reason, state) => {
    assert.equal((await f.act('cancel', 'clone-hold', { reason })).status, 202);
    const ended = await f.row('clone-hold');
    assert.deepEqual([ended.state, ended.clone], [state, clone]);
  };
  await ends('handover', 'handed-over');
  assert.equal(await readFile(join(clone, 'work.txt'), 'utf8'), 'unpushed');
  assert.equal((await f.act('assign', 'clone-hold', { agent: 'codex' })).status, 202);
  assert.equal((await f.row('clone-hold')).clone, clone, 'a new assignment still names the kept clone');
  assert.equal((await f.ship('clone-hold')).status, 202);
  const refused = await f.until('clone-hold', 'error');
  assert.match(refused.error, /cesta už existuje/);
  assert.equal(refused.clone, clone, 'a refused start still names the kept clone');
  assert.equal((await f.act('resume', 'clone-hold')).status, 409);
  assert.equal(await readFile(join(clone, 'work.txt'), 'utf8'), 'unpushed');
  await rename(clone, `${clone}-kept`);
  assert.equal((await f.act('resume', 'clone-hold')).status, 202);
  const fresh = await waitFor(() => f.row('clone-hold'), run => run?.session, 'a fresh clone after the old one was moved away', 30_000);
  assert.notEqual(fresh.session, first.session);
  assert.equal((await turnLog(clone)).length, 1);
  await ends('cancel', 'cancelled');
  assert.equal((await turnLog(clone)).length, 1, 'a cancelled run keeps its clone');

  assert.equal((await f.ship('clone-gone')).status, 202);
  await f.until('clone-gone', 'blocked');
  await rename(cloneOf(f.checkout, 'clone-gone'), cloneOf(f.checkout, 'elsewhere'));
  const gone = await f.act('resume', 'clone-gone');
  assert.equal(gone.status, 409);
  assert.ok((await gone.json()).error.includes(cloneOf(f.checkout, 'clone-gone')));
  assert.equal((await f.row('clone-gone')).state, 'blocked');
});

test('TEST-6608: a clone run counts a pull request only when the project host confirms it', { timeout: 150_000 }, async t => { // TEST-008
  const f = await cloneFixture(t, ['clone-pr', 'clone-pr-foreign'], { before: (fx, bin) => installGh(bin, fx.root) });
  const good = { number: 44, url: 'https://github.com/acme/project/pull/44', state: 'OPEN', headRefName: 'fix/clone-pr', headRefOid: 'a'.repeat(40) };
  const answer = value => put(f.checkout, 'pr-state.json', typeof value === 'string' ? value : JSON.stringify(value));
  await answer('not json');
  assert.equal((await f.ship('clone-pr')).status, 202);
  const again = async () => assert.equal((await f.act('resume', 'clone-pr')).status, 202);
  let run = await f.until('clone-pr', 'blocked');
  assert.equal(run.pr, null);
  assert.match(run.error, /nepodařilo ověřit/);
  for (const [value, reason] of [[{ ...good, headRefName: 'feature/somebody-else' }, /větev/], [{ ...good, headRefName: 'feature/clone-pr-2' }, /clone-pr-2/], [{ ...good, state: 'MERGED', mergeCommit: { oid: 'b'.repeat(40) } }, /MERGED/]]) {
    await answer(value);
    await again();
    run = await waitFor(() => f.row('clone-pr'), item => item?.state === 'blocked' && reason.test(item.error ?? ''), String(reason), 30_000);
    assert.equal(run.pr, null);
  }
  await answer(good);
  await again();
  run = await f.until('clone-pr', 'pull-request');
  assert.deepEqual(run.pr, { number: 44, url: good.url });
  assert.equal((await f.ship('clone-pr-foreign')).status, 202);
  assert.match((await f.until('clone-pr-foreign', 'blocked')).error, /nepatří tomuto projektu/);
  const calls = (await readFile(join(f.checkout, 'pr-calls.txt'), 'utf8')).trimEnd().split(/\r?\n/);
  assert.ok(calls.length >= 4 && calls.every(call => relative(f.checkout, call) === ''), 'the host is asked from the starting checkout');
  await assert.rejects(readFile(join(cloneOf(f.checkout, 'clone-pr'), 'pr-calls.txt')), { code: 'ENOENT' });
});

test('TEST-6609: the card of a clone run names its clone and what to avoid there', async () => { // TEST-010
  const panel = await readFile(join(source, '.aai/scripts/lib/live-project-panel.js'), 'utf8');
  const at = panel.indexOf('function cloneNote(');
  assert.ok(at > 0, 'cloneNote exists');
  assert.match(panel.slice(panel.indexOf('function renderTask('), panel.indexOf('  function continueShip(')), /cloneNote\(run, card\)/);
  const text = run => {
    const rows = [];
    runInNewContext('(' + panel.slice(at, panel.indexOf('  function renderTask(')).trim() + ')', {
      node: (_tag, value) => ({ value }), t: en => en })(run, { append: (...items) => rows.push(...items.map(item => item.value)) });
    return rows.join('\n');
  };
  const running = text({ clone: '/x/project-codex-a', state: 'running' });
  assert.match(running, /\/x\/project-codex-a/);
  assert.match(running, /Do not run git/);
  assert.doesNotMatch(running, /does not delete/);
  for (const state of ['pull-request', 'cancelled', 'handed-over', 'blocked']) assert.match(text({ clone: '/x/project-codex-a', state }), /does not delete/, state);
  assert.equal(text({ state: 'running', worktree: '/x/project-feature-a' }), '');
});

test('TEST-6610: the product doc states the reach and its hand-over command executes nothing planted', { timeout: 120_000 }, async t => { // TEST-011
  const doc = await readFile(join(source, 'docs/product/live-agent-dashboard-served-locally.md'), 'utf8');
  const section = /\n### What a Codex ship can reach\n([\s\S]*?)\n## /.exec(doc)?.[1] ?? '';
  for (const wanted of [/whole internet/i, /read\s+every\s+file\s+you\s+can\s+read/i, /GitHub\s+account/i, /merg/i, /cannot\s+deny/i, /only\s+on\s+macOS/i, /never\s+deletes/i, /`gh pr merge`/]) assert.match(section, wanted);
  const documented = /^git fetch .*$/m.exec(section)?.[0];
  assert.ok(documented, 'a git fetch line');
  const f = await cloneFixture(t, ['clone-attack-fetch'], { before: async fx => {
    await put(fx.root, 'victim.txt', 'victim\n');
    await mkdir(join(fx.root, 'outside'));
  } });
  const clone = cloneOf(f.checkout, 'clone-attack-fetch');
  assert.equal((await f.ship('clone-attack-fetch')).status, 202);
  await f.until('clone-attack-fetch', 'blocked');
  const args = documented.replaceAll('<ref>', 'clone-attack-fetch').split(' ').slice(1).map(part => part === '<clone>' ? clone : part);
  command('git', args, f.checkout);
  assert.equal(command('git', ['rev-parse', 'refs/heads/review/clone-attack-fetch'], f.checkout), command('git', ['rev-parse', 'HEAD'], f.checkout));
  assert.deepEqual((await readdir(f.root)).filter(name => name.startsWith('PWNED')), []);
  assert.equal(await readFile(join(f.root, 'victim.txt'), 'utf8'), 'victim\n');
});

// --- spec-live-reliability --------------------------------------------------------------------

const agentProcess = () => import('../../.aai/scripts/lib/live-agent-process.mjs');
const windows = process.platform === 'win32';
// A killed process whose parent never collects it (PID 1 of a small container) still answers a signal
// check, but it has ended.
const defunct = pid => {
  try { return /\) Z /.test(readFileSync(`/proc/${pid}/stat`, 'utf8')); }
  catch { return false; }
};
const alive = pid => !gone(pid) && !defunct(pid);

// A process of this test in a group of its own, never of the server under test.
function bystander(t) {
  const child = spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)'], { stdio: 'ignore', detached: !windows, windowsHide: true });
  t.after(() => { child.kill('SIGKILL'); });
  return child;
}

test('live-reliability TEST-001: a hangup, Ctrl-C or stop ends the agents of the server and nothing else', { timeout: 150_000, skip: windows && 'Windows has no signals or process groups' }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const other = bystander(t);
  for (const signal of ['SIGHUP', 'SIGINT', 'SIGTERM']) {
    const ref = `stubborn-family-${signal.toLowerCase()}`;
    await intake(f.checkout, ref);
    const { get, post, child, closed } = await server(f, bin, { restrictPath: true });
    const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
    assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
    assert.equal((await post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
    const pids = (await waitFor(() => readFile(join(dedicated(f.checkout, ref), 'family.pids'), 'utf8').catch(() => ''), value => value, 'the agent and its child run', 30_000)).split(' ').map(Number);
    t.after(() => { for (const pid of pids) try { process.kill(pid, 'SIGKILL'); } catch { /* already gone */ } });
    assert.ok(pids.every(alive));
    if (signal === 'SIGHUP') {
      // The terminal is gone: a line the server cannot write must not end it before its agents.
      child.stderr.destroy();
      const answers = join(f.checkout, 'docs/ai/hitl-answers.jsonl');
      await mkdir(answers);
      state(f.checkout, 'set-focus', '--type', 'intake_change', '--ref', ref, '--path', issue(ref));
      state(f.checkout, 'set-human-input', '--required', 'true', '--reason', '[HITL-1] scope', '--question', 'Which?');
      for (let i = 0; i < 3; i++) await get();
      state(f.checkout, 'set-human-input', '--required', 'false');
      await rm(answers, { recursive: true });
    }
    const started = Date.now();
    child.kill(signal);
    assert.equal(await closed, 0, signal);
    assert.ok(Date.now() - started < 10_000, `${signal}: the stop took ${Date.now() - started} ms`);
    assert.deepEqual(pids.filter(alive), [], `${signal}: processes of the agent survived the server`);
    assert.ok(alive(other.pid), `${signal}: a process of somebody else was ended`);
  }
});

test('live-reliability TEST-002: an agent that could not be started holds no stopping claim', async t => {
  const { terminate, stoppingIn } = await agentProcess();
  const { root } = await temporary(t, 'spawn-fail');
  const child = spawn(join(root, 'no such agent'), [], { cwd: root, stdio: 'ignore' });
  const failed = new Promise(resolve => child.once('error', resolve));
  const ended = terminate(child, root);
  assert.equal(stoppingIn(root), false, 'a process that never existed blocks the checkout');
  assert.equal((await failed).code, 'ENOENT');
  await ended;
  assert.equal(stoppingIn(root), false);
});

test('live-reliability TEST-003: the wait for a process group that never disappears ends with one warning', { timeout: 20_000 }, async t => {
  const { terminate, stoppingIn } = await agentProcess();
  const { root } = await temporary(t, 'stop-cap');
  const child = bystander(t);
  const lines = [];
  const options = { graceMs: 200, capMs: 1_000, remains: () => true, warn: line => lines.push(line) };
  const ended = terminate(child, root, options);
  assert.equal(terminate(child, root, options), ended, 'a second stop joins the first');
  await delay(500);
  assert.equal(stoppingIn(root), true, 'the checkout is still held before the limit');
  assert.equal(await Promise.race([ended.then(() => 'released'), delay(5_000, 'held')]), 'released');
  assert.equal(stoppingIn(root), false);
  assert.equal(lines.length, 1);
  assert.match(lines[0], new RegExp(`WARNING.*${child.pid}`));
  // Once nothing is left the next question already finds the checkout free: the run reads as paused
  // by then, and a resume must not be refused until the next poll.
  let left = true;
  void terminate(bystander(t), root, { remains: () => left, warn: line => lines.push(line) });
  assert.equal(stoppingIn(root), true);
  left = false;
  assert.equal(stoppingIn(root), false, 'the checkout is free as soon as nothing is left');
  assert.equal(lines.length, 1);
});

test('live-reliability TEST-004: a reused pid is not taken for the owning server, and any doubt keeps the refusal', { timeout: 60_000, skip: windows && 'the start identity is not read on Windows' }, async t => {
  const { processIdentity } = await agentProcess();
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const ref = 'pid-reuse';
  await intake(f.checkout, ref);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  await delay(1_100); // `ps` tells start times apart by the second.
  const other = bystander(t);
  const [mine, own] = [processIdentity(process.pid), processIdentity(other.pid)];
  const earlier = mine?.replace(` ${process.pid} `, ` ${other.pid} `);
  assert.ok(mine && own && earlier !== own, `${earlier} / ${own}`);
  assert.equal(processIdentity(other.pid), own, 'the identity is stable');
  const claimedBy = started => {
    const db = openRuns(join(f.checkout, 'docs/ai/live/project-runs/decisions.sqlite'));
    try { db.prepare("UPDATE runs SET state = 'running', owner = ?, owner_started = ?, port = 1, result = NULL WHERE ref = ?").run(other.pid, started, ref); } finally { db.close(); }
  };
  const cancel = async () => (await post('/project/cancel', { worktree: primary, ref, reason: 'cancel' })).status;
  for (const [started, label] of [[own, 'the same process'], [null, 'no recorded identity'], [mine, 'an identity an older server left there for another pid'], ['unknown-shape', 'an identity of another kind']]) {
    claimedBy(started);
    assert.equal(taskIn(await get(), ref, primary).run.state, 'running', label);
    assert.equal(await cancel(), 409, label);
  }
  claimedBy(earlier);
  assert.equal(taskIn(await get(), ref, primary).run.state, 'interrupted', 'another process under the same pid');
  assert.equal(await cancel(), 202);
  assert.ok(alive(other.pid), 'the process that has the pid now is left alone');
});

// A git first on PATH whose `worktree add` takes 3 s longer while <bin>/slow exists.
async function installSlowGit(bin) {
  const real = command('which', ['git'], bin).trim();
  await put(bin, 'git', `#!/bin/sh\nhere=$(dirname "$0")\ncase "$1 $2" in "worktree add") if [ -e "$here/slow" ]; then "${real}" "$@" || exit 1; : > "$here/started"; sleep 3; exit 0; fi;; esac\nexec "${real}" "$@"\n`, { mode: 0o700 });
}

test('live-reliability TEST-005: a ship worktree is prepared in the background and a failed one leaves nothing in the way', { timeout: 180_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  if (!windows) await installSlowGit(bin);
  const refs = ['quiet-ship-slow', 'quiet-ship-seed', 'quiet-ship-stop', 'quiet-ship-mid'];
  await Promise.all(refs.map(ref => intake(f.checkout, ref)));
  const { origin, get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === refs[0]).worktree;
  const act = (action, ref, extra = {}) => post('/project/' + action, { worktree: primary, ref, ...extra });
  const row = async ref => taskIn(await get(), ref, primary)?.run;
  const branch = ref => command('git', ['branch', '--list', `feature/${ref}`], f.checkout).trim();
  const listed = ref => command('git', ['worktree', 'list', '--porcelain'], f.checkout).includes(`-feature-${ref}`);
  const cleared = async ref => {
    assert.ok(await missing(dedicated(f.checkout, ref)), `${ref}: the path is left`);
    assert.equal(branch(ref), '', `${ref}: the branch is left`);
    assert.equal(listed(ref), false, `${ref}: the worktree record is left`);
  };
  for (const ref of refs) assert.equal((await act('assign', ref, { agent: 'claude' })).status, 202);

  if (!windows) {
    const slow = async ref => {
      await put(bin, 'slow', '');
      const began = Date.now();
      assert.equal((await act('start', ref, { mode: 'ship' })).status, 202);
      assert.ok(Date.now() - began < 1_500, `the start waited ${Date.now() - began} ms for git`);
      await waitFor(() => missing(join(bin, 'started')), value => !value, 'git worktree add runs');
      await rm(join(bin, 'started'));
      const asked = Date.now();
      assert.equal((await fetch(origin + '/data.json')).status, 200);
      assert.ok(Date.now() - asked < 1_500, `the page waited ${Date.now() - asked} ms`);
      assert.equal((await row(ref)).state, 'starting');
      // Nothing may start in a directory that can still be removed.
      const refused = await post('/project/assign', { worktree: treeId(await get(), ref), ref, agent: 'claude' });
      assert.deepEqual([refused.status, (await refused.json()).error], [409, 'Tato pracovní kopie se teprve připravuje.']);
      await rm(join(bin, 'slow'));
    };
    await slow('quiet-ship-slow');
    await waitFor(get, data => taskIn(data, 'quiet-ship-slow')?.run?.state === 'blocked', 'the ship ran in its worktree', 30_000);
    assert.equal((await row('quiet-ship-slow')).state, 'moved');
    // A cancel in the middle ends the preparation and takes its path along.
    await slow('quiet-ship-stop');
    assert.equal((await act('cancel', 'quiet-ship-stop', { reason: 'cancel' })).status, 202);
    await waitFor(() => missing(dedicated(f.checkout, 'quiet-ship-stop')), value => value, 'the cancelled preparation is removed');
    await waitFor(() => branch('quiet-ship-stop'), value => value === '', 'its branch is removed');
    await cleared('quiet-ship-stop');
    assert.equal((await row('quiet-ship-stop')).state, 'cancelled');
  }

  const pin = join(f.checkout, '.aai/system/AAI_PIN.md');
  const text = await readFile(pin);
  await rm(pin);
  assert.equal((await act('start', 'quiet-ship-seed', { mode: 'ship' })).status, 202);
  const failed = await waitFor(() => row('quiet-ship-seed'), run => run?.state === 'error', 'a failed preparation', 30_000);
  assert.match(failed.error, /^Příprava pracovní kopie selhala.*SOURCE_MISSING/);
  await cleared('quiet-ship-seed');
  await writeFile(pin, text);
  assert.equal((await act('resume', 'quiet-ship-seed')).status, 202, 'the retry is accepted');
  await waitFor(get, data => taskIn(data, 'quiet-ship-seed')?.run?.state === 'blocked', 'the retried ship runs', 30_000);

  // From the STATE hand-off on the worktree may hold the only STATE of the ride: it stays.
  stateItem(f.checkout, 'quiet-ship-mid', 'planning', 'in_progress');
  await put(f.checkout, '.aai/scripts/ride-handoff.mjs', "process.stderr.write('REFUSE fixture\\n'); process.exit(1);\n");
  assert.equal((await act('start', 'quiet-ship-mid', { mode: 'ship' })).status, 202);
  const kept = await waitFor(() => row('quiet-ship-mid'), run => run?.state === 'error', 'a failed hand-off', 30_000);
  assert.match(kept.error, /ride-handoff out/);
  assert.ok(kept.error.includes(dedicated(f.checkout, 'quiet-ship-mid')), kept.error);
  assert.equal(await missing(dedicated(f.checkout, 'quiet-ship-mid')), false, 'the worktree of a handed-over ride was removed');
  assert.notEqual(branch('quiet-ship-mid'), '');
});

test('live-reliability TEST-007: a Windows stop does not wait for taskkill and ends the agent when taskkill fails', async () => {
  const { signalAgent } = await agentProcess();
  const { EventEmitter } = await import('node:events');
  const agent = () => ({ pid: 4242, exitCode: null, signalCode: null, signals: [], kill(signal) { this.signals.push(signal); } });
  const stop = (child, ending) => {
    const calls = [];
    const killer = new EventEmitter();
    signalAgent(child, 'SIGTERM', { groups: false, start: (file, args) => { calls.push([file, args]); return killer; } });
    ending?.(killer);
    return calls;
  };
  const waits = agent();
  const [[file, args]] = stop(waits);
  assert.match(file, /taskkill\.exe$/);
  assert.deepEqual(args, ['/PID', '4242', '/T', '/F']);
  assert.deepEqual(waits.signals, [], 'taskkill is still running');
  for (const [ending, signals] of [
    [killer => killer.emit('exit', 0), []],
    [killer => killer.emit('exit', 128), ['SIGTERM']],
    [killer => killer.emit('error', new Error('ENOENT')), ['SIGTERM']],
  ]) {
    const child = agent();
    stop(child, ending);
    assert.deepEqual(child.signals, signals);
  }
  const ended = { ...agent(), exitCode: 1 };
  assert.deepEqual(stop(ended), [], 'the pid of an ended agent is never used');
});

test('live-reliability TEST-008: the card keeps the path of a kept clone through a later run of another kind', { timeout: 120_000 }, async t => {
  const ref = 'quiet-ship';
  const f = await cloneFixture(t, [ref], { before: (_fx, bin) => installClaude(bin) });
  const clone = cloneOf(f.checkout, ref);
  assert.equal((await f.ship(ref)).status, 202);
  assert.equal((await f.until(ref, 'blocked')).clone, clone);
  assert.equal((await f.act('cancel', ref, { reason: 'cancel' })).status, 202);
  assert.equal((await f.act('assign', ref, { agent: 'claude' })).status, 202);
  assert.equal((await f.ship(ref)).status, 202);
  const view = await waitFor(f.get, data => taskIn(data, ref)?.run?.state === 'blocked', 'the Claude ship ends in its worktree', 30_000);
  for (const run of [taskIn(view, ref).run, taskIn(view, ref, f.primary).run]) {
    assert.deepEqual([run.clone, run.kept_clone], [null, clone], run.state);
  }
  // The kept clone is a pointer only: nothing treats the later run as a clone run.
  const panel = await readFile(join(source, '.aai/scripts/lib/live-project-panel.js'), 'utf8');
  const at = panel.indexOf('function cloneNote(');
  const text = run => {
    const rows = [];
    runInNewContext('(' + panel.slice(at, panel.indexOf('  function renderTask(')).trim() + ')', {
      node: (_tag, value) => ({ value }), t: en => en })(run, { append: (...items) => rows.push(...items.map(item => item.value)) });
    return rows.join('\n');
  };
  const note = text(taskIn(view, ref).run);
  assert.ok(note.includes(`Clone kept from an earlier run: ${clone}`), note);
  assert.match(note, /Do not run git/);
  assert.match(note, /does not delete/);
  await rename(clone, `${clone}-away`);
  assert.equal(taskIn(await f.get(), ref).run.kept_clone, null, 'a clone that is gone is not named');
});

test('live-reliability TEST-011: the control tests wait for a run database another process holds', { timeout: 15_000 }, async t => {
  const { root } = await temporary(t, 'runs-lock');
  const file = join(root, 'decisions.sqlite');
  const holder = spawn(process.execPath, ['--input-type=module', '-e', `import { DatabaseSync } from 'node:sqlite';
    const db = new DatabaseSync(process.argv[1]);
    db.exec("CREATE TABLE runs (ref TEXT); BEGIN EXCLUSIVE; INSERT INTO runs VALUES ('held')");
    process.stdout.write('locked');
    setTimeout(() => { db.exec('COMMIT'); db.close(); }, 400);`, file], { stdio: ['ignore', 'pipe', 'inherit'], windowsHide: true });
  const closed = new Promise(resolve => holder.once('close', resolve));
  await new Promise((resolve, reject) => { holder.stdout.once('data', resolve); holder.once('close', () => reject(new Error('the writer ended before it held the lock'))); });
  const db = openRuns(file);
  try { assert.equal(db.prepare('SELECT ref FROM runs').get().ref, 'held'); } finally { db.close(); }
  assert.equal(await closed, 0);
  const text = await readFile(fileURLToPath(import.meta.url), 'utf8');
  assert.equal(text.match(/^(?! {4}const db = new DatabaseSync\(process).*new DatabaseSync\(/gm).length, 1, 'a run database is opened without the helper');
});

// --- spec-live-windows-stop-ends-agents -------------------------------------------------------
// These run on native Windows too: there a stop has no signal the server could catch.

const requestStop = (script, pid) => new Promise(resolve => {
  const child = spawn(process.execPath, [script, '--stop', String(pid)], { env: cleanEnv(), stdio: ['ignore', 'pipe', 'pipe'], windowsHide: true });
  let output = '';
  for (const stream of [child.stdout, child.stderr]) stream.setEncoding('utf8').on('data', text => { output += text; });
  child.once('close', code => resolve({ code, output }));
});
const stopRequests = async checkout => (await readdir(join(checkout, 'docs/ai/live')).catch(() => [])).filter(name => name.startsWith('stop-'));

test('live-stop TEST-001: a stop request ends the server and its agents, not a bystander or a second server', { timeout: 90_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const ref = 'stubborn-family-request';
  await intake(f.checkout, ref);
  const other = bystander(t);
  const second = await server(f, bin, { restrictPath: true });
  const { get, post, child, closed } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
  const pids = (await waitFor(() => readFile(join(dedicated(f.checkout, ref), 'family.pids'), 'utf8').catch(() => ''), value => value, 'the agent and its child run', 30_000)).split(' ').map(Number);
  t.after(() => { for (const pid of pids) try { process.kill(pid, 'SIGKILL'); } catch { /* already gone */ } });
  assert.ok(pids.every(alive));

  const { code, output } = await requestStop(join(f.checkout, '.aai/scripts/aai-live-serve.mjs'), child.pid);
  assert.equal(code, 0, output);
  assert.equal(await closed, 0, 'the server ended itself');
  assert.deepEqual(pids.filter(alive), [], 'processes of the agent survived the server');
  assert.ok(alive(other.pid), 'a process of somebody else was ended');
  assert.ok((await second.get()).tasks, 'another server of the same checkout still answers');
  assert.deepEqual(await stopRequests(f.checkout), []);
});

test('live-stop TEST-002: no answer to a stop request is reported in a bounded time and ends nothing', { timeout: 120_000 }, async t => {
  const f = await fixture(t);
  const script = join(f.checkout, '.aai/scripts/aai-live-serve.mjs');
  // A server of an older version never looks for the request.
  const older = bystander(t);
  // This one takes the request and then hangs.
  const hanging = spawn(process.execPath, ['-e', `const file = require('node:path').join(process.argv[1], 'docs/ai/live', 'stop-' + process.pid);
    setInterval(() => { try { require('node:fs').unlinkSync(file); } catch { /* not asked yet */ } }, 100)`, f.checkout], { stdio: 'ignore', windowsHide: true });
  t.after(() => { hanging.kill('SIGKILL'); });
  const ended = spawn(process.execPath, ['-e', ''], { stdio: 'ignore' });
  await new Promise(resolve => ended.once('close', resolve));

  const began = Date.now();
  const [silent, stuck, none] = await Promise.all([older, hanging, ended].map(child => requestStop(script, child.pid)));
  assert.ok(Date.now() - began < 60_000, `the answer took ${Date.now() - began} ms`);
  assert.deepEqual([silent.code, stuck.code, none.code], [1, 1, 1]);
  assert.match(silent.output, /did not take the stop request/);
  assert.match(stuck.output, /did not exit/);
  assert.match(none.output, /no process/);
  assert.ok(alive(older.pid) && alive(hanging.pid), 'the request itself ends no process');
  assert.deepEqual(await stopRequests(f.checkout), [], 'no request is left for a later process with that pid');
  for (const bad of ['0', '-1', '1x', '']) assert.equal((await requestStop(script, bad)).code, 2, bad);
});

test('live-stop TEST-003: likely stop routes do not stop the server, and a request left for an earlier pid is discarded', { timeout: 60_000 }, async t => {
  const f = await fixture(t);
  const script = join(f.checkout, '.aai/scripts/aai-live-serve.mjs');
  // The wrapper leaves a request under its own pid and then becomes the server.
  const real = `${script}.real.mjs`;
  await rename(script, real);
  await writeFile(script, `import { mkdirSync, writeFileSync } from 'node:fs';
    mkdirSync('docs/ai/live', { recursive: true });
    writeFileSync('docs/ai/live/stop-' + process.pid, '');
    await import('./aai-live-serve.mjs.real.mjs');`);
  const { get, post, child, origin } = await server(f, join(f.root, 'agent bin'));
  for (const route of ['/stop', '/shutdown', '/project/stop', '/project/shutdown']) {
    assert.ok((await post(route, { ref: 'any', pid: child.pid })).status >= 400, route);
    assert.ok((await fetch(origin + route)).status >= 400, route);
  }
  await delay(1_500);
  assert.equal(child.exitCode, null);
  assert.ok((await get()).tasks);
});

test('live-stop TEST-005: a request another caller left waiting is neither replaced nor removed', { timeout: 60_000 }, async t => {
  const f = await fixture(t);
  const target = bystander(t);
  const file = join(f.checkout, 'docs/ai/live', `stop-${target.pid}`);
  await mkdir(dirname(file), { recursive: true });
  await writeFile(file, 'another caller');
  const asked = requestStop(join(f.checkout, '.aai/scripts/aai-live-serve.mjs'), target.pid);
  await delay(2_000);
  assert.equal(await readFile(file, 'utf8'), 'another caller', 'the waiting request was replaced');
  target.kill('SIGKILL');
  const { code, output } = await asked;
  assert.equal(code, 1, output);
  assert.match(output, /ended without taking/);
  assert.equal(await readFile(file, 'utf8'), 'another caller', 'the request of the other caller was removed');
});

test('live-stop TEST-004: the stop procedure asks first, checks the listener again and only then uses force', async () => {
  const section = (await readFile(join(source, '.aai/PLAYBOOK.md'), 'utf8')).split('## Live dashboard process ownership')[1].split('\n## ')[0].replace(/\s+/g, ' ');
  assert.match(section, /GetOwner.*node <absolute-script-path> --stop <pid>.*any other exit code.*recheck the listener.*Stop-Process -Id <pid>/i);
  const doc = (await readFile(join(source, 'docs/product/live-agent-dashboard-served-locally.md'), 'utf8')).replace(/\s+/g, ' ');
  assert.doesNotMatch(doc, /On Windows only Ctrl-C does this reliably/);
});

// --- spec-live-run-progress-log-ui -------------------------------------------------------------
// The panel's own code runs against a small document: rows are 10 px high, the list shows 50 px.
class StepsElement {
  constructor(tag) { Object.assign(this, { tag, children: [], attributes: {}, own: '', writes: 0, className: '', hidden: false, scrollTop: 0, clientHeight: 50, listeners: {} }); }
  set textContent(value) { this.own = String(value); this.children = []; this.writes += 1; }
  get textContent() { return this.own + this.children.map(child => child.textContent).join(' '); }
  set innerHTML(value) { throw new Error(`step text reached innerHTML: ${value}`); }
  append(...items) { for (const item of items) { item.remove(); item.parent = this; this.children.push(item); } }
  replaceChildren(...items) { for (const child of [...this.children]) child.remove(); this.append(...items); }
  remove() { if (this.parent) this.parent.children = this.parent.children.filter(child => child !== this); this.parent = null; }
  setAttribute(name, value) { this.attributes[name] = String(value); }
  addEventListener(name, listener) { this.listeners[name] = listener; }
  get classList() { return { toggle: (name, on) => { this.className = on ? name : ''; } }; }
  get isConnected() { return this.tag === 'dialog' || !!this.parent?.isConnected; }
  getBoundingClientRect() { return { top: this.parent.children.indexOf(this) * 10 - this.parent.parent.scrollTop }; }
  get scrollHeight() { return Math.max(this.clientHeight, this.all('li').length * 10); }
  all(tag) { return this.children.flatMap(child => [...(child.tag === tag ? [child] : []), ...child.all(tag)]); }
}

const stepRows = (from, to, extra = {}) => Array.from({ length: to - from }, (_, i) => ({ ts: new Date(1_800_000_000_000 + (from + i) * 1000).toISOString(), kind: 'tool', text: `step ${from + i}`, ...extra }));
const settle = () => delay(5);

async function stepsPage({ run = { state: 'running', mode: 'ship' }, read, cs = false, project } = {}) {
  const panel = await readFile(join(scriptDir, 'lib/live-project-panel.js'), 'utf8');
  const cut = (from, to) => panel.slice(panel.indexOf(from), panel.indexOf(to));
  const task = { ref: 'steps', worktree: 'a'.repeat(16), title: 'Steps', run };
  const dialog = Object.assign(new StepsElement('dialog'), { open: true });
  const page = { dialog, task, calls: [], rows: [], selected: [], timers: [] };
  const context = {
    t: (en, czech) => cs ? czech : en, diagnostic: text => text, project: project ?? { tasks: [task] },
    document: { createElement: tag => new StepsElement(tag), documentElement: { lang: cs ? 'cs' : 'en' } },
    detailSheet: { dialog, content: dialog }, queueMicrotask, encodeURIComponent,
    getSelection: () => ({ isCollapsed: !page.selected.length, containsNode: item => page.selected.includes(item) || item === page.box() }),
    setInterval: (callback, ms) => page.timers.push({ callback, ms }),
    request: async route => { page.calls.push(route); return read ? read(route) : { rows: page.rows }; },
    checkoutLabel: () => 'checkout', runStatus: shown => `Status ${shown.run?.state}`, progress: () => null,
  };
  runInNewContext(`${cut('  function node(', '  function status(')}${cut('  const states = ', '  const groups = ')}${cut('  function taskKey(', '  function taskArguments(')}
    ${cut('  function documentView(', '  async function openTask(')} globalThis.build = buildDetails;`, context);
  page.context = context;
  page.tick = async () => { for (const { callback } of page.timers) callback(); await settle(); };
  page.tab = async label => {
    const tab = dialog.all('button').find(item => item.textContent === label);
    assert.ok(tab, `the task detail has no part "${label}"`);
    tab.listeners.click();
    await settle();
  };
  page.show = async (shown = task) => { dialog.replaceChildren(context.build(shown, { intake: {} })); await page.tab(cs ? 'Kroky agenta' : 'Agent steps'); };
  page.items = () => dialog.all('li');
  page.texts = () => page.items().map(item => item.all('p')[0].textContent);
  page.status = () => dialog.all('p').find(item => item.attributes.role === 'status');
  page.box = () => dialog.all('div').find(item => item.attributes.role === 'region');
  return page;
}

test('live-steps TEST-001: the task detail lists the stored steps as plain text', async () => {
  const page = await stepsPage();
  const markup = '<img src=x onerror=alert(1)><b>bold</b>';
  page.rows = [...stepRows(0, 2), { ts: '2027-01-15T10:00:00.000Z', kind: 'message', text: markup }, { ts: '2027-01-15T10:00:01.000Z', kind: 'denial', text: 'Bash rm' },
    { ts: '2027-01-15T10:00:02.000Z', kind: 'result', text: '' }, { ts: '2027-01-15T10:00:03.000Z', kind: 'later-kind', text: 'x' }];
  await page.show();
  assert.deepEqual(page.calls, [`/project/progress/${page.task.worktree}/steps`]);
  assert.deepEqual(page.texts(), ['step 0', 'step 1', markup, 'Bash rm', '(no text)', 'x'], 'oldest first');
  assert.deepEqual(page.items().map(item => item.all('span')[0].textContent), ['Tool call', 'Tool call', 'Message', 'Denied', 'Result', 'later-kind']);
  assert.equal(page.items()[2].all('time')[0].dateTime, '2027-01-15T10:00:00.000Z');
  assert.ok(page.items()[2].all('time')[0].textContent.length > 5);
  assert.ok(page.items().every(item => item.all('p')[0].dir === 'auto'), 'text direction of one step does not leak into the next');
});

test('live-steps TEST-002: steps are read only in the open view of an active run, one read at a time, and once more after the end', async () => {
  const waiting = [];
  const page = await stepsPage({ read: () => new Promise(resolve => waiting.push(resolve)) });
  assert.ok(page.timers.every(timer => timer.ms >= 1_000));
  await page.tick();
  assert.equal(page.calls.length, 0, 'nothing is read before the view is open');
  await page.show();
  await page.tick();
  await page.tick();
  assert.equal(page.calls.length, 1, 'a slow read is not joined by another one');
  const answer = async rows => { waiting.shift()({ rows }); await settle(); };
  await answer(stepRows(0, 1));
  await page.tick();
  assert.equal(page.calls.length, 2);
  await answer(stepRows(0, 2));

  page.dialog.open = false;
  await page.tick();
  assert.equal(page.calls.length, 2, 'a closed detail reads nothing');
  page.dialog.open = true;
  await page.tab('Intake');
  await page.tick();
  assert.equal(page.calls.length, 2, 'another tab reads nothing');
  await page.tab('Agent steps');
  assert.equal(page.calls.length, 3);
  await answer(stepRows(0, 2));

  page.context.project = { tasks: [{ ...page.task, run: { state: 'done', mode: 'ship' } }] };
  await page.tick();
  assert.equal(page.calls.length, 4, 'the last read after the end');
  await answer(stepRows(0, 3));
  await page.tick();
  await page.tick();
  assert.equal(page.calls.length, 4, 'an ended run is not read again');
  assert.deepEqual(page.texts(), ['step 0', 'step 1', 'step 2']);
  page.context.project = { tasks: [{ ...page.task, run: { state: 'resuming', mode: 'ship' } }] };
  await page.tick();
  assert.equal(page.calls.length, 5, 'a resumed run is read again');
  await answer(stepRows(0, 4));
  assert.match(page.status().textContent, /working/);
  page.context.project = { tasks: [{ ...page.task, run: { state: 'done', mode: 'ship' } }] };
  await page.tick();
  assert.equal(page.calls.length, 6, 'a second end with the same run data has its own last read');
  await answer(stepRows(0, 5));
  assert.match(page.status().textContent, /not running/);
  assert.equal(page.texts().length, 5);

  page.context.project = { tasks: [page.task] };
  await page.tick();
  assert.equal(page.calls.length, 7);
  for (let again = 0; again < 2; again += 1) { await page.tab('Intake'); await page.tab('Agent steps'); }
  await page.tick();
  assert.equal(page.calls.length, 7, 'choosing the part again does not start a read beside a slow one');
  await answer(stepRows(0, 6));
  assert.equal(page.calls.length, 8, 'the part chosen again is read as soon as the slow read ends');
  await answer(stepRows(0, 7));
  assert.equal(page.texts().length, 7);
  await page.tick();
  assert.equal(page.calls.length, 9, 'and goes on');
});

test('live-steps TEST-003: a refresh keeps the place, the selection and the nodes of the steps', async () => {
  const page = await stepsPage();
  page.rows = stepRows(0, 200);
  await page.show();
  const box = page.box();
  const bottom = () => box.scrollHeight;
  assert.equal(box.scrollTop, bottom(), 'the newest step is in view at first');
  const kept = page.items()[150];
  page.rows = stepRows(3, 203);
  await page.tick();
  assert.equal(page.items().length, 200);
  assert.equal(page.items()[147], kept, 'a step that stays is the same node');
  assert.equal(page.box(), box);
  assert.equal(box.scrollTop, bottom(), 'a reader at the end follows new steps');

  box.scrollTop = 900;
  page.rows = stepRows(5, 205);
  await page.tick();
  assert.equal(box.scrollTop, 880, 'the step the reader looks at does not move when two older ones go');

  box.scrollTop = bottom() - box.clientHeight;
  page.selected = [page.items()[0], page.items()[199]];
  const [first] = page.selected;
  const top = box.scrollTop;
  page.rows = stepRows(8, 208);
  page.context.project = { tasks: [{ ...page.task, run: { state: 'done' } }] };
  await page.tick();
  assert.equal(page.items()[0], first, 'a selected step is not removed under the selection');
  assert.equal(page.texts().at(-1), 'step 207');
  assert.equal(box.scrollTop, top, 'a reader who selects text is not scrolled away');
  page.selected = [];
  await page.tick();
  assert.deepEqual(page.texts(), stepRows(8, 208).map(row => row.text), 'the list is trimmed once the selection is gone');
});

test('live-steps TEST-004: loading, no steps, a failed read, an ended and a moved run have their own text', async () => {
  let fail = false;
  let rows = [];
  let release;
  const page = await stepsPage({ read: async () => { if (fail) throw new Error('No answer'); if (!release) await new Promise(resolve => { release = resolve; }); return { rows }; } });
  await page.show();
  assert.match(page.status().textContent, /Loading/);
  release();
  await settle();
  assert.match(page.status().textContent, /working.*No steps yet/);
  assert.equal(page.box().hidden, true);
  fail = true;
  await page.tick();
  assert.match(page.status().textContent, /Could not read the steps: No answer/);
  assert.doesNotMatch(page.status().textContent, /stay/);
  fail = false;
  rows = stepRows(0, 2);
  await page.tick();
  assert.match(page.status().textContent, /working/);
  assert.equal(page.box().hidden, false);

  fail = true;
  const run = state => { page.context.project = { tasks: [{ ...page.task, run: state && { state, mode: 'ship' } }] }; };
  run('error');
  await page.tick();
  assert.match(page.status().textContent, /Could not read the steps: No answer.*stay/);
  assert.equal(page.texts().length, 2, 'the last steps stay shown');
  fail = false;
  await page.tick();
  assert.match(page.status().textContent, /not running · Error/, 'the last read is repeated until it succeeds');
  for (const [state, text] of [['done', /not running · Finished/], ['pull-request', /not running · Pull request opened/], ['waiting', /not running · Waiting for a decision/], ['cancelled', /not running · Cancelled/]]) {
    run(state);
    await page.tick();
    assert.match(page.status().textContent, text);
    assert.ok(page.dialog.all('span').some(item => item.textContent === `Status ${state}`), 'the head of the detail does not contradict the steps');
    assert.equal(page.texts().length, 2);
  }
  rows = [];
  for (const [state, text] of [['moved', /moved to its own checkout/], [null, /No steps are recorded.*only.*runs it starts/]]) {
    run(state);
    await page.show(page.context.project.tasks[0]);
    assert.match(page.status().textContent, text);
  }
});

test('live-steps TEST-005: the list works by keyboard, only state changes are announced, and colours come from the theme', async () => {
  const page = await stepsPage();
  page.rows = stepRows(0, 3);
  await page.show();
  const box = page.box();
  assert.equal(box.tabIndex, 0);
  assert.equal(box.attributes['aria-label'], 'Agent steps');
  const writes = page.status().writes;
  for (let count = 4; count < 8; count += 1) {
    page.rows = stepRows(0, count);
    await page.tick();
  }
  assert.equal(page.items().length, 7);
  assert.equal(page.status().writes, writes, 'new steps do not touch the announced text');
  const live = item => [item, ...item.children.flatMap(live)];
  assert.deepEqual(live(page.dialog).filter(item => ['status', 'alert', 'log'].includes(item.attributes.role) || item.attributes['aria-live']), [page.status()]);
  assert.equal(page.status().children.length, 0, 'the list is outside the announced element');

  const css = await readFile(join(scriptDir, 'lib/live-control.css'), 'utf8');
  const rules = css.match(/^\.control-step[^{]*\{[^}]*\}/gm) ?? [];
  assert.ok(rules.length >= 4, 'the steps are styled');
  assert.doesNotMatch(rules.join('\n'), /#[0-9a-f]{3,8}\b|rgb|(?:^|[\s;{])(?:min-)?width:/i, 'theme colours only, no fixed width');
  assert.match(rules.join('\n'), /overflow-anchor: none/);
  assert.match(rules.join('\n'), /overflow-wrap: anywhere/);
});

test('live-steps TEST-006: the view states its limits and that earlier runs can be listed', async () => {
  for (const [cs, words] of [[false, [/200/, /500/, /not separated by run/, /earlier run/, /without tool output/]], [true, [/200/, /500/, /dřívějšího běhu/, /bez výstupu nástrojů/]]]) {
    const page = await stepsPage({ cs });
    page.rows = stepRows(0, 1);
    await page.show();
    const text = page.dialog.all('p').map(item => item.textContent).join('\n');
    for (const word of words) assert.match(text, word);
  }
  const doc = (await readFile(join(source, 'docs/product/live-agent-dashboard-served-locally.md'), 'utf8')).replace(/\s+/g, ' ');
  assert.match(doc, /Agent steps/);
  assert.doesNotMatch(doc, /progress record has no panel view|panel does not display it yet/);
});

test('live-steps TEST-007: the view shows the steps of a real run and stops after it ends', { timeout: 90_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const ref = 'flood-ship';
  await intake(f.checkout, ref);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
  const project = await prepared(get, ref);
  const page = await stepsPage({ read: get, project });
  await page.show(taskIn(project, ref));
  await waitFor(async () => {
    page.context.project = await get();
    await page.tick();
    return { status: page.status().textContent, last: page.items().at(-1)?.textContent };
  }, value => /not running · Blocked/.test(value.status), 'the view reports the end of the run');
  await waitFor(async () => { await delay(50); return page.items().length; }, count => count === 200, 'all kept steps are listed', 5_000);
  assert.match(page.items().at(-1).textContent, /Result/);
  assert.match(page.items().at(-2).textContent, /Denied/);
  const reads = page.calls.length;
  await page.tick();
  assert.equal(page.calls.length, reads);
});
