#!/usr/bin/env node
// Project-local opt-in Codex command hook. No remote effects or global setup.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { menuGuard } from './menu-guard.mjs';
import { loadOrDegrade, atomicWrite, claimExclusive, isStale, reapAsides } from './lib/runtime-file.mjs';
const dir = path.dirname(fileURLToPath(import.meta.url));
const root = fs.realpathSync(process.cwd());
const run = (script, args, input) => spawnSync(process.execPath, [path.join(dir, script), ...args], { cwd: root, input, encoding: 'utf8', env: process.env });
const ttl = 86400000;
function save(file, value) {
  atomicWrite(file, JSON.stringify(value));
}
function load(file) {
  const result = loadOrDegrade(file, { isShape: c => c && typeof c === 'object' && typeof c.enabled === 'boolean' && typeof c.ready === 'boolean' && ['ref', 'session', 'turn'].every(k => typeof c[k] === 'string' && c[k]) });
  if (result.status === 'corrupt') throw Error('corrupt Stop context');
  if (result.status !== 'ok' || isStale(result.data.created_at_ms, Date.now(), ttl)) return null;
  return result.data;
}
function location(session, turn) {
  if (typeof session !== 'string' || !session || typeof turn !== 'string' || !turn) throw Error('missing turn identity');
  const git = spawnSync('git', ['rev-parse', '--git-path', 'aai/codex-stop'], { cwd: root, encoding: 'utf8' });
  if (git.status !== 0) throw Error('not a repository');
  const key = crypto.createHash('sha256').update(session + '\0' + turn).digest('hex');
  const directory = path.resolve(root, git.stdout.trim());
  const gc = reapAsides(directory, 'turn-', Date.now(), ttl);
  if (gc.error) throw Error('Stop context cleanup failed: ' + gc.error);
  return path.join(directory, 'turn-' + key + '.json');
}
function rideContinuation(e, file, raw) {
  if (e.stop_hook_active !== false || e.permission_mode === 'plan') return null;
  // The shared create-only claim also works without hard-link support.
  const context = load(file);
  if (!context) return null;
  const claim = file + '.consumed';
  const claimed = claimExclusive(claim, JSON.stringify(context));
  if (claimed.status === 'error') throw Error('Stop claim failed: ' + claimed.code);
  if (claimed.status !== 'claimed') return null;
  const result = run('ride-status.mjs', ['stop', '--root', root, '--context', claim, '--json'], raw);
  const d = result.status === 0 ? JSON.parse(result.stdout) : null;
  if (d?.decision !== 'continue') return null;
  return { decision: 'block', reason: 'Continue the authorized AAI ship ride ' + d.ref + ': follow ' + d.next.prompt + ' for ' + d.next.role + '. Existing decisions, review, commit and merge authority remain binding.' };
}
function main() {
  try {
    const mode = process.argv[2];
    if (mode === 'ready' || mode === 'disarm') {
      const [session, turn] = process.argv.slice(3);
      const file = location(session, turn), c = load(file);
      if (!c) return;
      if (c.session !== session || c.turn !== turn || !c.enabled) throw Error('unarmed turn');
      if (mode === 'ready') {
        const status = run('ride-status.mjs', ['--json']);
        const v = status.status === 0 ? JSON.parse(status.stdout) : null;
        if (!v || v.ref_id !== c.ref || v.blocker.kind !== 'none' || v.current_action.verdict !== 'dispatch') throw Error('no matching executable ride');
      }
      c.ready = mode === 'ready';
      save(file, c);
      process.stdout.write('AAI Stop ' + mode + '\n');
    } else {
      const raw = fs.readFileSync(0, 'utf8'), e = JSON.parse(raw);
      if (fs.realpathSync(e.cwd ?? '') !== root) throw Error('cwd mismatch');
      const file = location(e.session_id, e.turn_id);
      if (e.hook_event_name === 'Interrupt') {
        if (fs.existsSync(file)) { const c = load(file); if (c) save(file, { ...c, ready: false, enabled: false }); }
      } else if (e.hook_event_name === 'UserPromptSubmit') {
        const ship = typeof e.prompt === 'string' && /^\s*(?:\$aai-ship|\/aai-ship)(?:\s|$)/.test(e.prompt);
        if (!ship || e.permission_mode === 'plan') {
          if (fs.existsSync(file)) { const c = load(file); if (c) save(file, { ...c, ready: false, enabled: false }); }
          process.exit(0);
        }
        const status = run('ride-status.mjs', ['--json']);
        const v = status.status === 0 ? JSON.parse(status.stdout) : null;
        const enabled = !!v?.ref_id && v.blocker.kind === 'none' && v.current_action.verdict === 'dispatch';
        if (!enabled) return;
        fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
        // A repeated delivery cannot reset this turn's original expiry or claim.
        if (fs.existsSync(file)) return;
        save(file, { enabled, ready: false, ref: v.ref_id, session: e.session_id, turn: e.turn_id, created_at_ms: Date.now() });
        process.stdout.write(JSON.stringify({ hookSpecificOutput: { hookEventName: 'UserPromptSubmit', additionalContext: 'AAI Stop turn: session=' + JSON.stringify(e.session_id) + ' turn=' + JSON.stringify(e.turn_id) + '. Before any dispatch, wait, question or checkpoint run codex-hook.mjs disarm with those two arguments. Only after all dispatches return and an executable ship step remains run codex-hook.mjs ready with those same arguments.' } }) + '\n');
      } else if (e.hook_event_name === 'Stop') {
        // An authorized ride continuation goes first; the menu guard may then send this turn back once.
        const answer = rideContinuation(e, file, raw) ?? menuGuard(e, { host: 'codex', root });
        if (answer) process.stdout.write(JSON.stringify(answer) + '\n');
      }
    }
  } catch (error) {
    // Refuse continuation on damaged context or I/O errors, with a diagnosis.
    process.stderr.write('codex-hook: ' + error.message + '; yielding\n');
  }
}
main();
