import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, readdir, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const check = fileURLToPath(new URL('../../.aai/scripts/intake-crash-check.mjs', import.meta.url));
function cases(output) {
  const completed = output.filter(line => line.event === 'pass');
  assert.deepEqual(completed.map(result => result.checkpoint), ['accepted', 'published']);
  for (const result of completed) {
    assert.notEqual(result.interruptedPid, result.resumedPid);
    assert.equal(result.publications, 1);
    assert.equal(result.effects, 1);
    assert.equal(result.planning, true);
    assert.equal(result.replayByteIdentical, true);
  }
  return completed;
}

test('TEST-001 installed crash check exercises both checkpoints without writing to the caller', { timeout: 35000 }, async t => {
  const cwd = await mkdtemp(join(tmpdir(), 'aai-crash-check-caller-'));
  t.after(() => rm(cwd, { recursive: true, force: true }));
  const env = { ...process.env, TMPDIR: cwd, NODE_USE_ENV_PROXY: '1',
    HTTP_PROXY: 'http://127.0.0.1:9', http_proxy: 'http://127.0.0.1:9', NO_PROXY: '', no_proxy: '' };
  const output = execFileSync(process.execPath, [check], { cwd, env, encoding: 'utf8', timeout: 30000 });
  assert.equal(cases(output.trim().split('\n').map(line => JSON.parse(line))).length, 2);
  assert.deepEqual(await readdir(cwd), []);
});

test('TEST-002 one live chat answer drives both crash checks', { timeout: 35000 }, async t => {
  const child = spawn(process.execPath, [check, '--interactive', '--session', 'original-test-session'], {
    stdio: ['ignore', 'pipe', 'pipe']
  });
  t.after(() => { if (child.exitCode === null && child.signalCode === null) child.kill(); });
  const finished = once(child, 'close');
  let errors = '';
  child.stderr.setEncoding('utf8').on('data', chunk => { errors += chunk; });
  const output = [];
  for await (const line of createInterface({ input: child.stdout })) {
    const event = JSON.parse(line);
    output.push(event);
    if (event.event === 'waiting' && output.filter(entry => entry.event === 'waiting').length === 1) {
      assert.equal(event.session, 'original-test-session');
      const answer = JSON.parse(execFileSync(process.execPath, [...event.chat.args, 'reject'], { cwd: event.chat.cwd, encoding: 'utf8', timeout: 5000 }));
      assert.equal(answer.accepted, true);
    }
  }
  const [code] = await finished;
  assert.equal(code, 0, errors);
  assert.equal(output.filter(event => event.event === 'waiting').length, 1);
  assert.deepEqual(cases(output).map(result => result.choice), ['reject', 'reject']);
});
