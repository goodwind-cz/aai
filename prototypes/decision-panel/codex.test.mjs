import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';

const cli = fileURLToPath(new URL('./codex.mjs', import.meta.url));
const broker = fileURLToPath(new URL('./broker.mjs', import.meta.url));

test('resuming a saved chat decision uses the native thread and skips asking again', t => {
  const dir = mkdtempSync(join(tmpdir(), 'aai-desktop-test-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const db = join(dir, 'test.sqlite');
  const env = { ...process.env, AAI_DECISION_DB: db, CODEX_THREAD_ID: 'desktop-test-a' };
  const exec = (script, args, current = env) => spawnSync(process.execPath, [script, ...args],
    { cwd: dir, env: current, encoding: 'utf8', timeout: 5000 });
  assert.equal(exec(cli, ['apply', 'q'], { ...env, CODEX_THREAD_ID: '' }).status, 1);
  assert.equal(exec(broker, ['open', '--db', db, '--session', env.CODEX_THREAD_ID, '--question', 'q']).status, 0);
  const answer = exec(cli, ['answer', 'q', 'partial']);
  assert.equal(answer.status, 0, answer.stderr);
  assert.equal(JSON.parse(answer.stdout).via, 'chat');
  const recovered = exec(cli, ['ask', 'q']);
  assert.equal(recovered.status, 0, recovered.stderr);
  const data = JSON.parse(recovered.stdout);
  assert.equal(data.session, env.CODEX_THREAD_ID);
  assert.equal(data.choice, 'partial');
  assert.equal(data.effects, 0);
  assert.equal('url' in data, false);
  assert.equal('token' in data, false);
  assert.equal(JSON.parse(exec(cli, ['apply', 'q']).stdout).applied, true);
  assert.equal(JSON.parse(exec(cli, ['apply', 'q']).stdout).applied, false);
  assert.equal(exec(cli, ['apply', 'q'], { ...env, CODEX_THREAD_ID: 'desktop-test-b' }).status, 1);
});
