import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { appendFile, cp, mkdir, mkdtemp, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { delimiter, dirname, join, relative } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath, pathToFileURL } from 'node:url';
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

function command(executable, args, cwd) {
  return execFileSync(executable, args, {
    cwd, encoding: 'utf8', windowsHide: true, timeout: 15_000, stdio: ['ignore', 'pipe', 'pipe'],
  });
}

async function waitFor(read, predicate, description, timeout = 10_000) {
  const started = Date.now();
  const deadline = started + timeout;
  let value;
  while (Date.now() < deadline) {
    value = await read();
    if (predicate(value)) return value;
    await delay(50);
  }
  assert.fail(`${description}: timed out after ${Date.now() - started} ms (deadline ${timeout} ms); last observed: ${JSON.stringify(value)}`);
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
  await put(checkout, 'docs/ai/STATE.yaml', await readFile(stateTemplate, 'utf8'));
}

async function fixture(t) {
  const scratch = await temporary(t, 'project-control');
  const checkout = join(scratch.root, 'main checkout');
  const other = join(scratch.root, 'linked checkout');
  await mkdir(checkout);
  command('git', ['init', '-q'], checkout);
  command('git', ['-c', 'user.name=AAI Fixture', '-c', 'user.email=aai@example.test',
    '-c', 'commit.gpgsign=false', 'commit', '--allow-empty', '--no-verify', '-qm', 'Fixture'], checkout);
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

async function server(fixture, bin) {
  const socket = createServer();
  await new Promise(resolve => socket.listen(0, '127.0.0.1', resolve));
  const port = socket.address().port;
  await new Promise((resolve, reject) => socket.close(error => error ? reject(error) : resolve()));
  const { checkout } = fixture;
  const origin = `http://127.0.0.1:${port}`;
  const ghConfig = join(fixture.root, 'gh');
  await mkdir(ghConfig, { recursive: true });
  const env = { ...process.env, GIT_ALLOW_PROTOCOL: 'file', GIT_TERMINAL_PROMPT: '0', GH_CONFIG_DIR: ghConfig };
  const pathKey = Object.keys(env).find(key => key.toLowerCase() === 'path') ?? 'PATH';
  env[pathKey] = [bin, env[pathKey]].filter(Boolean).join(delimiter);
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

// Same real served-panel HTTP harness as the project-control regression suite.
async function updateFixture(t) {
  const f = await fixture(t);
  const upstream = join(f.root, 'upstream source');
  await mkdir(upstream);
  command('git', ['init', '-q', '-b', 'main'], upstream);
  await put(upstream, '.aai/scripts/fixture-sync.mjs', `
import { readFileSync, writeFileSync, appendFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
const target=process.argv[2];
appendFileSync(join(target,'sync-calls'), 'sync\\n');
console.log('fixture sync started');
if(existsSync(join(target,'sync-delay'))) await delay(Number(readFileSync(join(target,'sync-delay'),'utf8')));
const syncGate = join(target, 'sync-gate');
const gateDeadline = Date.now() + 20000;
while (existsSync(syncGate)) {
  if (Date.now() >= gateDeadline) throw new Error('test did not release the updater gate');
  await delay(50);
}
if(existsSync(join(target,'sync-fail'))) { console.log('failure diagnostic '+ 'x'.repeat(30000)); process.exit(7); }
const here=fileURLToPath(new URL('../..',import.meta.url));
const sha=execFileSync('git',['-C',here,'rev-parse','HEAD'],{encoding:'utf8'}).trim();
writeFileSync(join(target,'.aai/system/AAI_PIN.md'), '- Template commit: '+sha+'\\n- Canonical repo: '+${JSON.stringify(pathToFileURL(upstream).href)}+'\\n');
console.log('fixture synced '+sha);
`);
  await put(upstream, '.aai/scripts/aai-sync.sh', '#!/usr/bin/env bash\nnode "$(dirname "$0")/fixture-sync.mjs" "$1"\n');
  await put(upstream, '.aai/scripts/aai-sync.ps1', 'param([string]$TargetRoot)\n& node (Join-Path $PSScriptRoot "fixture-sync.mjs") $TargetRoot\nexit $LASTEXITCODE\n');
  const commit = () => {
    command('git', ['add', '.'], upstream);
    command('git', ['-c', 'user.name=AAI Fixture', '-c', 'user.email=aai@example.test', '-c', 'commit.gpgsign=false', 'commit', '--no-verify', '--allow-empty', '-qm', 'upstream'], upstream);
    return command('git', ['rev-parse', 'HEAD'], upstream).trim();
  };
  const old = commit();
  await put(upstream, 'version', 'new\n');
  const head = commit();
  for (const checkout of [f.checkout, f.other]) {
    await put(checkout, '.agents/skills/aai-update/SKILL.md', '---\nname: aai-update\ndescription: Update installed AAI.\n---\nRead .aai/SKILL_UPDATE.prompt.md\n');
    await put(checkout, '.agents/skills/aai-docs-audit/SKILL.md', '---\nname: aai-docs-audit\ndescription: Audit documents.\n---\n');
    await put(checkout, '.aai/system/AAI_PIN.md', `- Template commit: ${old}\n- Canonical repo: ${upstream}\n`);
    await put(checkout, '.aai/scripts/update-doctor-report.mjs', 'console.log("fixture doctor");\n');
    await put(checkout, '.aai/scripts/install-pre-commit-hook.mjs', 'console.log("fixture hooks");\n');
  }
  return { ...f, upstream, old, head, commit };
}
async function selected(f, panel) {
  const board = await panel.get();
  return board.worktrees.find(item => item.label !== 'fixture-linked').id;
}
const discoveryRoute = id => `/project/skills/${id}/update`;
const historyRoute = id => `/project/skills/${id}`;
async function done(panel, id, receipt, timeout = 10_000) {
  return waitFor(async () => (await panel.get(historyRoute(id))).runs.find(row => row.id === receipt), row => row && row.state !== 'running', 'terminal update receipt', timeout);
}
function receiptDb(f) { return join(f.checkout, 'docs/ai/live/project-skills/decisions.sqlite'); }
// The panel writes to this database when a runner exits, also after the row says
// that the run has ended, so a read waits for a short lock as the panel's own does.
function readReceipt(file, id) {
  const db = new DatabaseSync(file, { readOnly: true });
  try {
    db.exec('PRAGMA busy_timeout = 1500');
    return db.prepare('SELECT * FROM skill_runs WHERE id = ?').get(id);
  } finally { db.close(); }
}
async function start(panel, id, token, extra = {}) {
  const response = await panel.post('/project/skills/start', { worktree: id, skill: 'aai-update', token, ...extra });
  return { status: response.status, ...(await response.json()) };
}

// TEST-001/002: discovery uses the installed drift script, a separate cache and
// bounded subprocess. Count installed drift calls without replacing its logic.
test('TEST-001/002: real equal/behind/unavailable discovery is separate, cached and read-only', { timeout: 35_000 }, async t => {
  const f = await updateFixture(t);
  const drift = join(f.checkout, '.aai/scripts/layer-drift.mjs');
  await writeFile(drift, (await readFile(drift, 'utf8')).replace('function main() {', 'function main() { fs.appendFileSync("probe-calls", "probe\\n");'));
  const checkScript = join(f.checkout, '.aai/scripts/update-check.mjs');
  await writeFile(checkScript, (await readFile(checkScript, 'utf8')).replace('function main() {', 'function main() { fs.appendFileSync("auto-check-calls", "auto\\n");'));
  const panel = await server(f);
  const id = await selected(f, panel);
  const available = await panel.get(discoveryRoute(id));
  assert.equal(available.state, 'update_available');
  assert.equal(available.pinCommit, f.old);
  assert.equal(available.upstreamCommit, f.head);
  assert.ok(Date.parse(available.checkedAt));
  assert.equal(available.source, f.upstream);
  assert.ok(available.token);
  assert.equal((await panel.get(discoveryRoute(id))).token, available.token);
  assert.equal((await readFile(join(f.checkout, 'probe-calls'), 'utf8')).trim(), 'probe');
  await assert.rejects(readFile(join(f.checkout, 'sync-calls')));
  await put(f.checkout, '.aai/system/AAI_PIN.md', `- Template commit: ${f.head}\n- Canonical repo: ${new URL('file://' + f.upstream).href}\n`);
  assert.equal((await panel.get(discoveryRoute(id))).state, 'current');
  await put(f.checkout, '.aai/system/AAI_PIN.md', `- Template commit: ${f.head}\n- Canonical repo: https://127.0.0.1:1/aai.git\n`);
  const offline = await panel.get(discoveryRoute(id));
  assert.equal(offline.state, 'unavailable');
  assert.equal(offline.reason, 'probe-unavailable');
  assert.equal((await panel.get(discoveryRoute(id))).checkedAt, offline.checkedAt);
  // Pin identity invalidates the cache; an installed offline/slow probe must
  // never turn into current or stall the independent board request.
  await put(f.checkout, '.aai/scripts/layer-drift.mjs', 'setTimeout(()=>{console.log(JSON.stringify({status:"unverifiable"}));process.exit(4)},9000);\n');
  await appendFile(join(f.checkout, '.aai/system/AAI_PIN.md'), '\n');
  await intake(f.checkout, 'active-fixture', { status: 'implementing' });
  stateItem(f.checkout, 'active-fixture', 'implementation', 'in_progress');
  const checking = panel.get(discoveryRoute(id));
  await delay(50);
  const before = Date.now();
  const board = await panel.get();
  assert.ok(board.tasks.some(item => item.ref === 'active-fixture' && item.status === 'running'));
  assert.ok(Date.now() - before < 1500, 'board poll independent of slow discovery');
  assert.equal((await checking).state, 'unavailable');
  await assert.rejects(readFile(join(f.checkout, 'sync-calls')));
  await assert.rejects(readFile(join(f.checkout, 'auto-check-calls')));
});

test('TEST-003/004: explicit HTTP click binds source/SHA, rejects stale inputs and serializes lease/auto lock', { timeout: 35_000 }, async t => {
  const f = await updateFixture(t);
  const panel = await server(f);
  const id = await selected(f, panel);
  const check = await panel.get(discoveryRoute(id));
  for (const extra of [{ command: 'ignored' }, { source: f.upstream }, { ref: 'main' }, { force: true }]) assert.equal((await start(panel, id, check.token, extra)).status, 400);
  await put(f.upstream, 'version', 'moved\n');
  f.commit();
  assert.equal((await start(panel, id, check.token)).status, 400);
  await assert.rejects(readFile(join(f.checkout, 'sync-calls')));
  // Change pin identity to expire the observed check, then check newest tip.
  await appendFile(join(f.checkout, '.aai/system/AAI_PIN.md'), '\n');
  assert.equal((await start(panel, id, check.token)).status, 400, 'changed pin invalidates the displayed token');
  const fresh = await panel.get(discoveryRoute(id));
  await put(f.checkout, '.aai/cache/update-sync.lock', JSON.stringify({ pid: process.pid, token: 'auto-fixture', started_utc: new Date().toISOString() }));
  const locked = await start(panel, id, fresh.token);
  assert.equal(locked.status, 400);
  assert.equal(locked.error, 'auto-update-running');
  await rm(join(f.checkout, '.aai/cache/update-sync.lock'));
  await appendFile(join(f.checkout, '.aai/system/AAI_PIN.md'), '\n');
  const ready = await panel.get(discoveryRoute(id));
  command('git', ['switch', '-q', '-c', 'fixture-source-branch'], f.upstream);
  const gate = await put(f.checkout, 'sync-gate', '');
  let pair;
  try {
    pair = await Promise.all([start(panel, id, ready.token), start(panel, id, ready.token)]);
    assert.equal(pair[0].status, 202);
    assert.equal(pair[1].status, 202);
    assert.equal(pair[0].id, pair[1].id);
    const running = (await panel.get(historyRoute(id))).runs.filter(row => row.id === pair[0].id);
    assert.equal(running.length, 1);
    assert.equal(running[0].state, 'running');
  } finally {
    await rm(gate, { force: true });
  }
  const row = await done(panel, id, pair[0].id, 20_000);
  assert.equal(row.state, 'done', row.output);
  assert.equal(row.code, 0);
  assert.equal(row.skill, 'aai-update');
  assert.ok(row.started && row.finished);
  assert.equal((await readFile(join(f.checkout, 'sync-calls'), 'utf8')).trim(), 'sync');
  const checked = await panel.get(discoveryRoute(id));
  assert.equal(checked.state, 'current');
  assert.equal(checked.pinCommit, ready.upstreamCommit);
  assert.equal(command('git', ['branch', '--show-current'], f.upstream).trim(), 'fixture-source-branch');
  assert.equal(command('git', ['status', '--porcelain'], f.upstream).trim(), '');
  const linked = (await panel.get()).worktrees.find(item => item.label === 'fixture-linked').id;
  assert.equal((await panel.get(discoveryRoute(linked))).reason, 'linked-worktree');
  assert.equal((await start(panel, linked, 'unknown')).status, 400);
  command('git', ['remote', 'add', 'origin', 'https://github.com/goodwind-cz/aai.git'], f.checkout);
  await put(f.checkout, '.aai/system/AAI_PIN.md', '- Template commit: <set by sync script>\n');
  assert.equal((await panel.get(discoveryRoute(id))).reason, 'canonical-checkout');
});

test('TEST-005/006: old audit receipt survives migration, panel exit preserves update and failure output is bounded', { timeout: 35_000 }, async t => {
  const f = await updateFixture(t);
  const dbPath = receiptDb(f);
  await mkdir(dirname(dbPath), { recursive: true });
  const old = new DatabaseSync(dbPath);
  old.exec("CREATE TABLE skill_runs (id TEXT PRIMARY KEY, skill TEXT NOT NULL, owner INTEGER NOT NULL, state TEXT NOT NULL, started TEXT NOT NULL, finished TEXT, code INTEGER, output TEXT NOT NULL DEFAULT '', reason TEXT); INSERT INTO skill_runs VALUES ('old-audit','aai-docs-audit',1,'done','2026-01-01T00:00:00Z','2026-01-01T00:00:01Z',0,'old audit',NULL)");
  old.close();
  let panel = await server(f);
  const id = await selected(f, panel);
  assert.equal((await panel.get(historyRoute(id))).runs[0].output, 'old audit');
  const check = await panel.get(discoveryRoute(id));
  await put(f.checkout, 'sync-delay', '1000');
  const run = await start(panel, id, check.token);
  assert.equal(run.status, 202);
  await waitFor(() => readFile(join(f.checkout, 'sync-calls'), 'utf8').catch(()=>''), value=>value === 'sync\n', 'real installed updater entered sync');
  panel.child.kill('SIGTERM');
  await panel.closed;
  panel = await server(f);
  const row = await done(panel, id, run.id);
  assert.equal(row.state, 'done', row.output);
  assert.equal(row.reason, 'restart-panel');
  assert.equal((await panel.get(historyRoute(id))).runs.filter(item=>item.id===run.id).length, 1);
  assert.equal((await panel.get(discoveryRoute(id))).state, 'current');
  assert.equal((await readFile(join(f.checkout, 'sync-calls'), 'utf8')).trim(), 'sync');
  assert.ok((await panel.get(historyRoute(id))).runs.some(item=>item.id==='old-audit'));
  await put(f.checkout, '.aai/system/AAI_PIN.md', `- Template commit: ${f.old}\n- Canonical repo: ${f.upstream}\n`);
  await put(f.checkout, 'sync-fail', 'yes');
  await rm(join(f.checkout, 'sync-delay'));
  const retryCheck = await panel.get(discoveryRoute(id));
  const failed = await start(panel, id, retryCheck.token);
  const failure = await done(panel, id, failed.id);
  assert.equal(failure.state, 'failed');
  assert.equal(failure.code, 7);
  assert.ok(failure.output.length <= 24*1024);
  assert.equal(failure.reason, 'update-failed');
  assert.equal(readReceipt(dbPath, failed.id).state, 'failed');
});

test('state-file-crlf TEST-005: reading a receipt waits while another process holds the write lock', { timeout: 15_000 }, async t => {
  const { root } = await temporary(t, 'receipt-lock');
  const file = join(root, 'decisions.sqlite');
  const holder = spawn(process.execPath, ['--input-type=module', '-e', `import { DatabaseSync } from 'node:sqlite';
    const db = new DatabaseSync(process.argv[1]);
    db.exec("CREATE TABLE skill_runs (id TEXT, state TEXT); INSERT INTO skill_runs VALUES ('run', 'running'); BEGIN EXCLUSIVE; UPDATE skill_runs SET state = 'failed'");
    process.stdout.write('locked');
    setTimeout(() => { db.exec('COMMIT'); db.close(); }, 400);`, file], { stdio: ['ignore', 'pipe', 'inherit'] });
  const closed = new Promise(resolve => holder.once('close', resolve));
  await new Promise((resolve, reject) => { holder.stdout.once('data', resolve); holder.once('close', () => reject(new Error('the writer ended before it held the lock'))); });
  assert.equal(readReceipt(file, 'run').state, 'failed', 'the read sees what the writer stored');
  assert.equal(await closed, 0);
});

test('TEST-004/006: audit lease blocks update and a surviving updater keeps its receipt after runner loss', { timeout: 35_000 }, async t => {
  const f = await updateFixture(t);
  // An installed read-only audit fixture holds the same lease as update.
  await put(f.checkout, '.aai/scripts/docs-audit.mjs', 'setTimeout(()=>console.log("audit complete"),1000);\n');
  const panel = await server(f);
  const id = await selected(f, panel);
  const check = await panel.get(discoveryRoute(id));
  const audit = await panel.post('/project/skills/start', { worktree:id, skill:'aai-docs-audit' });
  assert.equal(audit.status, 202);
  assert.equal((await start(panel, id, check.token)).error, 'checkout-busy');
  const auditRun = await audit.json();
  await done(panel, id, auditRun.id);
  const gate = await put(f.checkout, 'sync-gate', '');
  let run;
  try {
    run = await start(panel, id, check.token);
    assert.equal(run.status, 202);
    await waitFor(() => readFile(join(f.checkout, 'sync-calls'), 'utf8').catch(() => ''), value => value === 'sync\n', 'started updater');
    const owner = readReceipt(receiptDb(f), run.id);
    assert.ok(owner.child_pid > 0);
    const exited = pid => {
      try { process.kill(pid, 0); return false; }
      catch (error) { if (error.code === 'ESRCH') return true; throw error; }
    };
    assert.equal(exited(owner.child_pid), false, 'updater is alive before its runner stops');
    process.kill(owner.owner, 'SIGKILL');
    await waitFor(() => exited(owner.owner), value => value, 'original runner stopped');
    assert.equal(exited(owner.child_pid), false, 'gated updater survives its runner');
    assert.equal((await panel.get(historyRoute(id))).runs.find(row => row.id === run.id).state, 'running');
    assert.equal((await start(panel, id, check.token)).id, run.id);
  } finally {
    await rm(gate, { force: true });
  }
  const row = await done(panel,id,run.id);
  assert.equal(row.state, 'interrupted');
  assert.equal(row.reason, 'runner-lost');
  assert.equal(row.code, null);
  assert.equal((await readFile(join(f.checkout,'sync-calls'),'utf8')).trim(),'sync');
});
