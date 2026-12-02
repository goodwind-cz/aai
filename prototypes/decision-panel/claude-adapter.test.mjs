import { test } from 'node:test';
import assert from 'node:assert/strict';
import { continuationFor, readyForLaunch, isDecisionMenu } from './claude-adapter.mjs';
const binding = { session: 'native-session-1', question: 'question-1' };
const accepted = { ...binding, active: true, choice: 'atomic', via: 'panel', effects: 0 };
test('panel answer continues the bound native session after menu yields', () => {
  const result = continuationFor(binding, accepted, { ready: true, delivered: false });
  assert.equal(result?.session, binding.session);
  assert.match(result?.text ?? '', /atomic/);
});
test('no delivery before ready, without answer or after already delivered', () => {
  assert.equal(continuationFor(binding, accepted, { ready: false }), null);
  assert.equal(continuationFor(binding, { ...binding }, { ready: true }), null);
  assert.equal(continuationFor(binding, accepted, { ready: true, delivered: true }), null);
});
test('chat wins and continues naturally without synthetic terminal message', () => {
  assert.equal(continuationFor(binding, { ...accepted, via: 'chat' }, { ready: true }), null);
});
test('stale or different question and session are never delivered', () => {
  for (const change of [{ active: false }, { session: 'different' }, { question: 'old' }, { choice: 'shell payload' }]) {
    assert.equal(continuationFor(binding, { ...accepted, ...change }, { ready: true }), null);
  }
});
test('already applied question is not redelivered', () => {
  assert.equal(continuationFor(binding, { ...accepted, effects: 1 }, { ready: true }), null);
});

test('native Stop readiness belongs to this launch and session', () => {
  const old = { event: 'native_stop', session: binding.session, launch: 'old', ready: true };
  assert.equal(readyForLaunch([old], binding.session, 'new'), false);
  assert.equal(readyForLaunch([{ ...old, launch: 'new', session: 'foreign' }], binding.session, 'new'), false);
  assert.equal(readyForLaunch([old, { ...old, launch: 'new' }], binding.session, 'new'), true);
});
test('Czech menu readiness needs both options and a local panel link', () => {
  assert.equal(isDecisionMenu('1. Vše atomicky (doporučeno)\n2. Povolit částečný výsledek\nhttp://127.0.0.1:1234/d/token'), true);
  for (const text of ['', 'The command failed', 'Vše atomicky', 'DECISION_READY']) assert.equal(isDecisionMenu(text), false);
});

test('PTY helper terminates its owned terminal when adapter stdin closes', async () => {
  const { spawn } = await import('node:child_process');
  const helper = new URL('./claude-pty.py', import.meta.url).pathname;
  const child = spawn('python3', [helper, process.execPath, '-e', "process.stdout.write('PTY_READY\\n'); process.stdin.resume()"], { stdio: ['pipe', 'pipe', 'pipe'] });
  let output = '';
  const closed = new Promise((resolveExit, reject) => {
    child.once('error', reject);
    child.once('close', resolveExit);
  });
  const timer = setTimeout(() => child.kill('SIGKILL'), 4000);
  try {
    await new Promise((ready, reject) => {
      child.once('error', reject);
      child.stdout.on('data', chunk => { output += chunk; if (output.includes('PTY_READY')) ready(); });
      child.once('close', () => reject(new Error('PTY exited before readiness')));
    });
    child.stdin.end();
    await closed;
    assert.match(output, /PTY_READY/);
    assert.notEqual(child.signalCode, 'SIGKILL', 'stdin EOF must terminate promptly without timeout cleanup');
  } finally { clearTimeout(timer); if (child.exitCode === null && child.signalCode === null) child.kill('SIGKILL'); }
});
