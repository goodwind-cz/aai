import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtemp, rm, stat } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { once } from 'node:events';
import { get as httpGet } from 'node:http';

const broker = fileURLToPath(new URL('./broker.mjs', import.meta.url));
const root = dirname(dirname(dirname(broker)));
async function fixture(t) {
  const dir = await mkdtemp(join(tmpdir(), 'decision-broker-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  return { dir, db: join(dir, 'decisions.sqlite'), session: 'native-session-1', question: 'choice-1' };
}
function start(f, command, options = [], cwd = root) {
  return spawn(process.execPath, [broker, command, '--db', f.db, '--session', f.session,
    '--question', f.question, ...options], { cwd, stdio: ['ignore', 'pipe', 'pipe'] });
}
async function result(child) {
  let out = '', err = '';
  child.stdout.on('data', data => { out += data; });
  child.stderr.on('data', data => { err += data; });
  const [code, signal] = await once(child, 'close');
  return { code, signal, out, err, value: out.trim() ? JSON.parse(out) : null };
}
async function cli(f, command, options = [], expected = 0, cwd = root) {
  const r = await result(start(f, command, options, cwd));
  assert.equal(r.code, expected, `${command}: ${r.err || r.out}`);
  return r.value;
}
async function open(f) {
  const value = await cli(f, 'open');
  assert.equal(value.session, f.session, 'open binds the native session');
  assert.equal(value.question, f.question, 'open binds the question');
  assert.match(value.token, /^[a-f0-9]{64}$/, 'open generates a capability token');
  assert.equal(value.choice, null);
  assert.equal(value.effects, 0);
  return value;
}
async function server(t, f) {
  const child = start(f, 'serve', ['--port', '0']);
  t.after(() => { if (child.exitCode === null) child.kill('SIGKILL'); });
  let stderr = '';
  child.stderr.on('data', data => { stderr += data; });
  const ready = await new Promise((resolve, reject) => {
    let buffer = '';
    const timer = setTimeout(() => { child.kill('SIGKILL'); reject(new Error('server readiness timeout')); }, 5000);
    child.stdout.on('data', data => {
      buffer += data;
      if (buffer.includes('\n')) { clearTimeout(timer); resolve(JSON.parse(buffer.split('\n')[0])); }
    });
    child.once('error', error => { clearTimeout(timer); reject(error); });
    child.once('exit', code => { clearTimeout(timer); reject(new Error(`server exited: ${code}: ${stderr}`)); });
  });
  assert.match(ready.url, /^http:\/\/127\.0\.0\.1:[0-9]+\/d\/[a-f0-9]{64}$/);
  return { child, url: ready.url, origin: new URL(ready.url).origin };
}
function navigate(url) {
  return new Promise((resolve, reject) => {
    const request = httpGet(url, { headers: {
      'Sec-Fetch-Site': 'cross-site', 'Sec-Fetch-Mode': 'navigate', 'Sec-Fetch-Dest': 'document'
    } }, response => { response.resume(); response.on('end', () => resolve(response.statusCode)); });
    request.on('error', reject);
  });
}
function post(url, origin, choice) {
  return fetch(`${url}/answer`, { method: 'POST', headers: {
    Origin: origin, 'Content-Type': 'application/json' }, body: JSON.stringify({ choice }) });
}

test('TEST-001: concurrent writers preserve one winner, replay, binding and stale refusal', async t => {
  const f = await fixture(t);
  await cli(f, 'status', [], 1);
  const first = await open(f);
  const repeated = await cli(f, 'open');
  assert.equal(repeated.token, first.token);
  const answers = await Promise.all(Array.from({ length: 12 }, (_, i) =>
    cli(f, 'answer', ['--choice', i % 2 ? 'atomic' : 'partial', '--via', 'chat'])));
  assert.equal(new Set(answers.map(answer => answer.choice)).size, 1, 'all competitors return the same durable winner');
  assert.equal(answers.filter(answer => answer.accepted).length, 1, 'exactly one acceptance transition');
  const winner = answers[0];
  const opposite = winner.choice === 'atomic' ? 'partial' : 'atomic';
  assert.equal((await cli(f, 'answer', ['--choice', opposite, '--via', 'chat'])).choice, winner.choice);
  assert.equal((await cli(f, 'wait')).choice, winner.choice);
  assert.equal((await cli(f, 'status')).effects, 0, 'acceptance is distinct from application');
  const stranger = { ...f, session: 'another-native-session' };
  await cli(stranger, 'status', [], 1);
  await cli(stranger, 'answer', ['--choice', 'atomic', '--via', 'chat'], 1);
  await cli(f, 'status', [], 1, f.dir);
  const old = { ...f, question: 'old-pending' };
  await open(old);
  const newer = { ...f, question: 'new-pending' };
  await open(newer);
  await cli(old, 'answer', ['--choice', 'atomic', '--via', 'chat'], 1);
  assert.equal((await cli(old, 'status')).choice, null);
  assert.equal((await cli(f, 'status')).choice, winner.choice);
  assert.equal((await stat(f.db)).mode & 0o077, 0, 'runtime file is private');
});

test('TEST-004: SIGKILL after HTTP acceptance, restart and duplicate application leave one effect', async t => {
  const f = await fixture(t);
  const opened = await open(f);
  const serving = await server(t, f);
  const acceptedResponse = await post(serving.url, serving.origin, 'partial');
  assert.equal(acceptedResponse.status, 200);
  const accepted = await acceptedResponse.json();
  assert.equal(accepted.choice, 'partial');
  assert.equal(accepted.via, 'panel');
  assert.equal(accepted.effects, 0);
  assert.equal('token' in accepted, false, 'public response never discloses a capability');
  const terminated = once(serving.child, 'close');
  serving.child.kill('SIGKILL');
  const [code, signal] = await terminated;
  assert.equal(code, null);
  assert.equal(signal, 'SIGKILL', 'the accepting process was really killed');
  const recovered = await cli(f, 'wait');
  assert.equal(recovered.session, f.session);
  assert.equal(recovered.question, f.question);
  assert.equal(recovered.token, opened.token);
  assert.equal(recovered.choice, 'partial');
  assert.equal(recovered.effects, 0, 'crash happened before the effect');
  const applied = await Promise.all(Array.from({ length: 8 }, () => cli(f, 'apply')));
  assert.deepEqual(applied.map(value => value.effects), Array(8).fill(1));
  assert.equal(applied.filter(value => value.applied).length, 1);
  assert.equal((await cli(f, 'apply')).effects, 1);
  const restarted = await server(t, f);
  const status = await (await fetch(`${restarted.url}/status`)).json();
  assert.equal(status.effects, 1);
  assert.equal(status.choice, 'partial');
  assert.equal(status.session, f.session);
  assert.equal('token' in status, false);
});

test('HTTP panel and waiting CLI share the winner; hostile requests never select an option', async t => {
  const f = await fixture(t);
  const opened = await open(f);
  await cli(f, 'apply', [], 1);
  const serving = await server(t, f);
  assert.equal(await navigate(serving.url), 200, 'a chat link may navigate to the capability page');
  assert.equal((await fetch(`${serving.url}/status`, { headers: { 'Sec-Fetch-Site': 'cross-site' } })).status, 403);
  const page = await fetch(serving.url);
  assert.equal(page.status, 200);
  assert.match(await page.text(), /Vše atomicky/);
  assert.match(page.headers.get('content-security-policy'), /frame-ancestors 'none'/);
  assert.equal((await fetch(`${serving.origin}/d/${'0'.repeat(64)}/status`)).status, 404);
  assert.equal((await post(serving.url, 'https://evil.example', 'atomic')).status, 403);
  assert.equal((await post(serving.url, 'null', 'atomic')).status, 403);
  assert.equal((await fetch(`${serving.url}/answer`, { method: 'POST', headers: {
    'Content-Type': 'application/json' }, body: '{"choice":"atomic"}' })).status, 403);
  assert.equal((await post(serving.url, serving.origin, 'rm -rf /')).status, 400);
  assert.equal((await fetch(`${serving.url}/answer`, { method: 'POST', headers: {
    Origin: serving.origin, 'Content-Type': 'application/json' },
    body: JSON.stringify({ choice: 'atomic', session: 'another-native-session' }) })).status, 400);
  assert.equal((await cli(f, 'status')).choice, null);
  const waitingChild = start(f, 'wait');
  t.after(() => { if (waitingChild.exitCode === null) waitingChild.kill('SIGKILL'); });
  const waiting = result(waitingChild);
  const [panelResponse, chat] = await Promise.all([
    post(serving.url, serving.origin, 'atomic'),
    cli(f, 'answer', ['--choice', 'partial', '--via', 'chat'])
  ]);
  const panel = await panelResponse.json();
  assert.equal(panel.choice, chat.choice);
  assert.equal(Number(panel.accepted) + Number(chat.accepted), 1);
  const delivered = await waiting;
  assert.equal(delivered.code, 0);
  assert.equal(delivered.value.choice, chat.choice);
  assert.equal(delivered.value.token, opened.token);
  assert.equal((await cli(f, 'apply')).effects, 1);
  await cli(f, 'answer', ['--choice', 'arbitrary-code', '--via', 'chat'], 1);
  await cli(f, 'answer', ['--choice', 'atomic', '--via', 'panel'], 1);
  await cli(f, 'status', ['--command', 'echo unsafe'], 1);
  await cli(f, 'serve', ['--port', '9000suffix'], 1);
  await cli(f, 'status', ['--session', 'duplicate'], 1);
});
