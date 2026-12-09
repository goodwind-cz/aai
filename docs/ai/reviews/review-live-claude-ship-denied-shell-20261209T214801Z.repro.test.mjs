import test from 'node:test';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { appendFile, cp, mkdir, mkdtemp, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { request as httpRequest } from 'node:http';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { basename, delimiter, dirname, join, relative } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { runInNewContext } from 'node:vm';

const source = fileURLToPath(new URL('../../', import.meta.url));
const scriptDir = join(source, '.aai/scripts');
const stateTemplate = join(source, '.aai/templates/STATE_TEMPLATE.yaml');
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

function command(executable, args, cwd) {
  return execFileSync(executable, args, {
    cwd, env: cleanEnv(), encoding: 'utf8', windowsHide: true, timeout: 15_000, stdio: ['ignore', 'pipe', 'pipe'],
  });
}

async function waitFor(read, predicate, description, timeoutMs = 10_000) {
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
      const force = setTimeout(() => child.kill('SIGKILL'), 2_000);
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
    ? [bin, dirname(process.execPath), dirname(execFileSync(process.platform === 'win32' ? 'where' : 'which', ['git'], { encoding: 'utf8' }).split(/\r?\n/)[0])].join(delimiter)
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
  return { origin, get, post, child, closed };
}

async function installClaude(bin) {
  const standIn = `const fs = require('node:fs');
const args = process.argv.slice(2);
const prompt = fs.readFileSync(0, 'utf8');
const resume = args.indexOf('--resume');
const fresh = args.indexOf('--session-id');
const session = resume >= 0 ? args[resume + 1] : args[fresh + 1];
fs.appendFileSync('agent-turns.jsonl', JSON.stringify({ args, path: process.cwd(), session }) + '\\n');
const emit = value => console.log(JSON.stringify(value));
emit({ type: 'system', subtype: 'init', session_id: session });
if (!fs.existsSync('first.done')) {
  fs.writeFileSync('first.done', String(process.pid));
  process.on('SIGTERM', () => setTimeout(() => {
    const line = JSON.stringify({ type: 'result', subtype: 'success', is_error: false, session_id: session, result: 'https://github.com/acme/project/pull/77' });
    process.stdout.write(line + '\\n', () => process.exit(0));
  }, 2500));
} else {
  fs.writeFileSync('second.pid', String(process.pid));
}
setInterval(() => {}, 1000);
setTimeout(() => process.exit(0), 40000);
`;
  await put(bin, 'claude', '#!/usr/bin/env node\n' + standIn, { mode: 0o700 });
}

test('REPRO: an aborted job late write lands on a re-assigned and restarted run of the same ref', { timeout: 60_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  await intake(f.checkout, 'race-ref');
  const { get, post } = await server(f, bin, { restrictPath: true });
  const ref = 'race-ref';
  const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
  const tree = treeId(await waitFor(get, data => taskIn(data, ref)?.run?.session, 'live run has a session'), ref);
  const wt = dedicated(f.checkout, ref);
  assert.equal((await post('/project/cancel', { worktree: tree, ref, reason: 'cancel' })).status, 202);
  assert.equal((await post('/project/assign', { worktree: tree, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: tree, ref, mode: 'ship' })).status, 202);
  await waitFor(() => readFile(join(wt, 'second.pid'), 'utf8').catch(() => ''), v => v, 'second run started');
  const fresh = taskIn(await get(), ref).run;
  console.log('AFTER RESTART', JSON.stringify({ state: fresh.state, owner: fresh.owner, pr: fresh.pr }));
  await delay(4_000);
  const after = taskIn(await get(), ref).run;
  console.log('AFTER LATE WRITE', JSON.stringify({ state: after.state, owner: after.owner, pr: after.pr }));
  assert.notEqual(after.state, 'pull-request', 'the aborted first job must not write over the restarted run');
  assert.equal(after.pr, null);
});
