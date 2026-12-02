import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { supervise } from './claude.mjs';
import { DecisionBroker } from './broker.mjs';

test('supervisor restarts the killed adapter with the original session and an already accepted chat answer', async t => {
  const temp = mkdtempSync(join(tmpdir(), 'aai-resume-'));
  t.after(() => rmSync(temp, { recursive: true, force: true }));
  const binding = { db: join(temp, 'db'), session: 'native-session-proof', question: 'batch' };
  const phases = [];
  const brokerUrl = new URL('./broker.mjs', import.meta.url).href;
  const code = await supervise(binding, async resume => {
    phases.push(Boolean(resume));
    const child = spawn(process.execPath, ['--input-type=module', '-e', `
      import { DecisionBroker } from ${JSON.stringify(brokerUrl)};
      const store = new DecisionBroker(JSON.parse(process.argv[1]));
      if (process.argv[2] === 'resume') {
        if (store.status().effects !== 0 || !store.apply().applied) process.exitCode = 1;
        store.close();
      } else {
        store.open();
        store.answer('partial', 'chat');
        process.kill(process.pid, 'SIGKILL');
      }
    `, JSON.stringify(binding), resume ? 'resume' : 'start'], { stdio: 'ignore' });
    const [exitCode, signal] = await once(child, 'close');
    return { code: exitCode, signal };
  });
  assert.equal(code, 0);
  assert.deepEqual(phases, [false, true]);
  const store = new DecisionBroker(binding);
  try {
    assert.equal(store.status().effects, 1);
    assert.equal(store.status().via, 'chat');
    assert.equal(store.apply().applied, false);
  } finally { store.close(); }
});
