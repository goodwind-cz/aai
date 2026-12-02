import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtempSync, writeFileSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { launch } from './claude-adapter.mjs';

// Adapter boundary regression only: this executable records the requested
// native-client argv. It cannot establish real Claude UI/session behaviour.
test('Claude launcher routes both initial and resumed requests to the bound session', async t => {
  const originalCwd = process.cwd();
  const dir = mkdtempSync(join(tmpdir(), 'aai-routing-'));
  const captured = join(dir, 'argv.json');
  const captureScript = join(dir, 'capture-client.cjs');
  writeFileSync(captureScript, `require('node:fs').writeFileSync(${JSON.stringify(captured)}, JSON.stringify(process.argv.slice(2)));\n`);
  const spawnClient = (_program, args, settings) => spawn(process.execPath, [captureScript, ...args], settings);
  t.after(() => { process.chdir(originalCwd); rmSync(dir, { recursive: true, force: true }); });
  const session = 'a1111111-2222-4333-8444-555555555555';
  const options = { db: join(dir, 'db.sqlite'), workspace: dir, events: join(dir, 'events.jsonl'),
    question: 'routing', session, claude: 'synthetic-claude-command' };
  if (process.platform !== 'darwin') {
    await assert.rejects(launch(options), /PTY launcher is qualified on macOS/);
  }
  for (const resume of [false, true]) {
    await launch({ ...options, resume }, spawnClient);
    const args = JSON.parse(readFileSync(captured, 'utf8'));
    assert.equal(args[1], 'synthetic-claude-command');
    assert.equal(args[2], resume ? '--resume' : '--session-id');
    assert.equal(args[3], session, 'native client must receive the original bound session ID');
    assert.equal(args.includes('--fork-session'), false, 'continuation must not fork a new native session');
    const events = readFileSync(options.events, 'utf8').trim().split('\n').map(line => JSON.parse(line));
    const latest = events.filter(event => event.event === 'launch').at(-1);
    assert.equal(latest.session, args[3], 'recorded routing identity matches the client argv');
  }
});
