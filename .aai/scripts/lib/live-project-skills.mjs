import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { appendFileSync, lstatSync, readFileSync, readdirSync, realpathSync } from 'node:fs';
import { isAbsolute, join, relative, sep } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import { Worker } from 'node:worker_threads';
import { localLiveDatabase } from './csv-broker.mjs';
import { parseFrontmatter } from './docs-model.mjs';
import { specPreview } from './live-spec-preview.mjs';
import { checkedProjectUpdate, updateEnvironment, updateInstalledFile } from './live-project-update.mjs';
import { acquireSyncLock, releaseSyncLock } from '../update-check.mjs';

function probe(stage, data = {}) {
  if (process.env.AAI_PROBE) appendFileSync(process.env.AAI_PROBE, JSON.stringify({ at: Date.now(), p: process.pid, stage, ...data }) + '\n');
}

const idPattern = /^aai-[a-z0-9]+(?:-[a-z0-9]+)*$/;
const installedTrees = ['.claude/skills', '.codex/skills', '.agents/skills', '.gemini/skills'];
const audit = 'aai-docs-audit';
const auditScript = '.aai/scripts/docs-audit.mjs';
const update = 'aai-update';
const updateScript = '.aai/scripts/aai-update.mjs';
const autoLock = root => join(root, '.aai/cache/update-sync.lock');
const resultCap = 24 * 1024;
const timeLimit = 120_000;
const startupLimit = 6_000;
export const skillHistoryPageSize = 50;
const canonicalPrompt = /\.aai\/SKILL_[A-Z0-9_]+\.prompt\.md\b/g;

function contained(root, path) {
  const rel = relative(realpathSync(root), realpathSync(path));
  return rel && !isAbsolute(rel) && rel !== '..' && !rel.startsWith(`..${sep}`);
}

function installedFile(root, rel, cap = 32 * 1024) {
  const path = join(root, rel);
  try {
    const entry = lstatSync(path);
    if (entry.isFile() && entry.size <= cap && contained(root, path)) return path;
  } catch { /* Missing or untrusted installed file. */ }
  return null;
}

export function projectSkills(root) {
  const result = new Map();
  for (const tree of installedTrees) {
    let entries;
    try {
      const directory = join(root, tree);
      if (!contained(root, directory)) continue;
      entries = readdirSync(directory, { withFileTypes: true });
    } catch { continue; }
    for (const entry of entries) {
      const id = entry.name;
      if (!entry.isDirectory() || !idPattern.test(id) || result.has(id)) continue;
      const path = `${tree}/${id}/SKILL.md`;
      const file = installedFile(root, path);
      if (!file) continue;
      let wrapper;
      try { wrapper = parseFrontmatter(readFileSync(file, 'utf8')); } catch { continue; }
      if (wrapper?.name !== id || typeof wrapper.description !== 'string') continue;
      const available = (id === audit || id === update) && Boolean(installedFile(root, id === audit ? auditScript : updateScript, 2 * 1024 * 1024));
      result.set(id, { id, command: `/${id}`, description: wrapper.description, path, available,
        reason: available ? null : [audit, update].includes(id) ? 'missing-script' : /^(?:DEPRECATED|RETIRED)\b/i.test(wrapper.description) ? 'retired' : 'chat' });
    }
  }
  return [...result.values()].sort((a, b) => a.id.localeCompare(b.id));
}

export function projectSkillHelp(root, id) {
  const skill = projectSkills(root).find(item => item.id === id);
  const file = skill && installedFile(root, skill.path);
  if (!file) return null;
  const text = readFileSync(file, 'utf8');
  const source = [{ path: skill.path, html: specPreview(text) }];
  for (const path of new Set(text.match(canonicalPrompt) ?? [])) {
    const prompt = installedFile(root, path, 128 * 1024);
    if (prompt) source.push({ path, html: specPreview(readFileSync(prompt, 'utf8')) });
    if (source.length >= 5) break;
  }
  return { id, source };
}

function openRuns(root, write) {
  const file = localLiveDatabase(root, 'project-skills', { create: write });
  if (!file) return null;
  const db = new DatabaseSync(file, { readOnly: !write });
  try {
    // History reads can overlap the runner's terminal commit on another process.
    db.exec('PRAGMA busy_timeout = 1500');
    if (write) {
      db.exec(`BEGIN IMMEDIATE;
    CREATE TABLE IF NOT EXISTS skill_runs (
      id TEXT PRIMARY KEY, skill TEXT NOT NULL, owner INTEGER NOT NULL,
      state TEXT NOT NULL, started TEXT NOT NULL, finished TEXT,
      code INTEGER, output TEXT NOT NULL DEFAULT '', reason TEXT, runner_owned INTEGER
    );
    CREATE UNIQUE INDEX IF NOT EXISTS active_skill ON skill_runs (skill) WHERE state = 'running';`);
      if (!db.prepare('PRAGMA table_info(skill_runs)').all().some(column => column.name === 'runner_owned')) {
        db.exec('ALTER TABLE skill_runs ADD COLUMN runner_owned INTEGER');
      }
      for (const [name, type] of [['context', 'TEXT'], ['child_pid', 'INTEGER']]) {
        if (!db.prepare('PRAGMA table_info(skill_runs)').all().some(column => column.name === name)) db.exec(`ALTER TABLE skill_runs ADD COLUMN ${name} ${type}`);
      }
      db.exec('COMMIT');
    }
  } catch (error) {
    db.close();
    throw error;
  }
  return db;
}

function ownerAlive(pid) {
  if (!Number.isSafeInteger(pid) || pid <= 0) return false;
  try { process.kill(pid, 0); }
  catch (error) { return error.code === 'EPERM'; }
  // Signal zero still succeeds for exited Linux processes that have not been
  // reaped. The command name may itself contain spaces or parentheses.
  if (process.platform === 'linux') {
    try {
      const stat = readFileSync(`/proc/${pid}/stat`, 'utf8');
      const state = stat[stat.lastIndexOf(') ') + 2];
      return state !== 'Z' && state !== 'X';
    } catch { /* Without procfs, retain the successful signal-zero result. */ }
  }
  return true;
}

function acquireLease(root, timeout = 0) {
  const file = localLiveDatabase(root, 'project-skill-lease', { create: true });
  const lease = new DatabaseSync(file);
  try {
    lease.exec(`PRAGMA busy_timeout = ${timeout}; BEGIN IMMEDIATE`);
    return lease;
  } catch (error) {
    lease.close();
    if (error.errcode === 5) return null;
    throw error;
  }
}

// Evaluate only while holding the lease that a running worker also holds.
function runnerLost(row, leaseHeld = false) {
  if (row.skill === audit) return leaseHeld ? row.runner_owned !== 0 || !ownerAlive(row.owner) || Date.now() - Date.parse(row.started) >= startupLimit : !ownerAlive(row.owner);
  if (row.child_pid && ownerAlive(row.child_pid)) return false;
  if (row.runner_owned === 1) return leaseHeld || !ownerAlive(row.owner);
  return row.runner_owned !== 0 || Date.now() - Date.parse(row.started) >= startupLimit;
}

function activeRun(db) {
  return db?.prepare("SELECT * FROM skill_runs WHERE state = 'running' ORDER BY started LIMIT 1").get();
}

function markRunnerLost(db, row, root) {
  if (row.skill === update && row.context) {
    try { const token = JSON.parse(row.context).lockToken;
      if (typeof token === 'string' && token) releaseSyncLock(autoLock(root), token); } catch { /* Persist interruption even if lock cleanup failed. */ }
  }
  db.prepare("UPDATE skill_runs SET state = 'interrupted', reason = 'runner-lost', finished = ? WHERE id = ? AND state = 'running' AND owner = ?")
    .run(new Date().toISOString(), row.id, row.owner);
}

export function skillReceipts(root, page = 0) {
  const db = openRuns(root, false);
  if (!db) return [];
  try {
    if (activeRun(db)) {
      const lease = acquireLease(root);
      if (lease) {
        try {
          const current = activeRun(db);
          if (current && runnerLost(current, true)) {
            const writer = openRuns(root, true);
            try { markRunnerLost(writer, current, root); }
            finally { writer.close(); }
          }
        } finally { lease.close(); }
      }
    }
    const rows = db.prepare('SELECT * FROM skill_runs ORDER BY started DESC, rowid DESC LIMIT ? OFFSET ?')
      .all(skillHistoryPageSize + 1, page * skillHistoryPageSize);
    return rows.map(({ owner, runner_owned, context, child_pid, ...receipt }) => receipt);
  }
  finally { db.close(); }
}

function finish(root, id, result) {
  const db = openRuns(root, true);
  try {
    db.prepare(`UPDATE skill_runs SET state = ?, finished = ?, code = ?, output = ?, reason = ?
      WHERE id = ? AND state = 'running' AND owner = ?`)
      .run(result.state, new Date().toISOString(), result.code ?? null, result.output, result.reason ?? null, id, process.pid);
  } finally { db.close(); }
}

export function startProjectSkill(root, skill, context = null) {
  if (![audit, update].includes(skill) || !projectSkills(root).some(item => item.id === skill && item.available)) return null;
  const script = installedFile(root, skill === audit ? auditScript : updateScript, 2 * 1024 * 1024);
  if (!script || (skill === update && !context)) return null;
  const lease = acquireLease(root);
  if (!lease) {
    const db = openRuns(root, false);
    try {
      const active = activeRun(db);
      return active?.skill === skill ? { id: active.id, duplicate: true } : null;
    } finally { db?.close(); }
  }
  const id = randomUUID();
  const started = new Date().toISOString();
  try {
    const db = openRuns(root, true);
    try {
      const active = activeRun(db);
      if (active && !runnerLost(active, true)) return active.skill === skill ? { id: active.id, duplicate: true } : null;
      if (active) markRunnerLost(db, active, root);
      if (skill === update) {
        context.lockToken = randomUUID();
        const now = new Date().toISOString();
        if (acquireSyncLock(autoLock(root), Date.now(), now, context.lockToken) !== 'claimed') throw new Error('auto-update-running');
      }
      db.exec('BEGIN IMMEDIATE');
      db.prepare("INSERT INTO skill_runs (id, skill, owner, state, started, runner_owned, context) VALUES (?, ?, ?, 'running', ?, 0, ?)")
        .run(id, skill, process.pid, started, context ? JSON.stringify(context) : null);
      db.exec('COMMIT');
    } catch (error) {
      if (skill === update && context?.lockToken) releaseSyncLock(autoLock(root), context.lockToken);
      throw error;
    } finally { db.close(); }
  } finally { lease.close(); }

  const entry = fileURLToPath(new URL('./live-project-skill-worker.mjs', import.meta.url));
  const runner = spawn(process.execPath, [entry, id, String(process.pid)], {
    cwd: root, windowsHide: true, stdio: 'ignore', detached: true,
  });
  runner.once('error', error => {
    try {
      finish(root, id, { state: 'failed', output: error.message, reason: 'runner-start-failed' });
      if (skill === update && context?.lockToken) releaseSyncLock(autoLock(root), context.lockToken);
    }
    catch (error) { process.stderr.write(`aai-live: could not persist skill receipt: ${error.message}\n`); }
  });
  runner.once('exit', () => {
    try { finish(root, id, { state: 'interrupted', output: '', reason: 'runner-stopped' }); }
    catch (error) { process.stderr.write(`aai-live: could not persist skill receipt: ${error.message}\n`); }
  });
  runner.unref();
  return { id, duplicate: false };
}

export async function runClaimedProjectSkill(root, id, launcher) {
  probe('worker-start', { id });
  const lease = acquireLease(root, 1_500);
  probe('worker-lease', { id, acquired: !!lease });
  if (!lease) return;
  try { await executeClaimedProjectSkill(root, id, launcher); }
  finally { lease.close(); }
}

async function executeClaimedProjectSkill(root, id, launcher) {
  const db = openRuns(root, true);
  let acquired;
  try {
    acquired = db.prepare("UPDATE skill_runs SET owner = ?, runner_owned = 1 WHERE id = ? AND state = 'running' AND owner = ? AND runner_owned = 0")
      .run(process.pid, id, launcher).changes;
  } finally { db.close(); }
  if (!acquired) return;
  const reader = openRuns(root, false);
  let row;
  try { row = reader.prepare('SELECT * FROM skill_runs WHERE id = ?').get(id); } finally { reader.close(); }
  if (row.skill === update) {
    await executeUpdate(root, id, JSON.parse(row.context));
    return;
  }

  const script = installedFile(root, auditScript, 2 * 1024 * 1024);
  if (!script) {
    finish(root, id, { state: 'failed', output: '', reason: 'missing-script' });
    return;
  }
  // The audit thread shares its durable owner's lifetime. Killing either the
  // panel or the runner cannot leave an untracked audit running in parallel.
  let output = '';
  let timedOut = false;
  const collect = chunk => { output = (output + chunk).slice(-resultCap); };
  try {
    const worker = new Worker(script, { argv: ['--check', '--no-event'], stdout: true, stderr: true });
    for (const stream of [worker.stdout, worker.stderr]) stream.setEncoding('utf8').on('data', collect);
    worker.on('error', error => collect(error.message));
    const timer = setTimeout(() => {
      timedOut = true;
      void worker.terminate();
    }, timeLimit);
    const code = await new Promise(resolve => worker.once('exit', resolve));
    clearTimeout(timer);
    finish(root, id, { state: code === 0 && !timedOut ? 'done' : 'failed', code, output,
      reason: timedOut ? 'timeout' : null });
  } catch (error) {
    finish(root, id, { state: 'failed', output: error.message, reason: 'runner-start-failed' });
  }
}

// A second valid click returns the existing receipt. Execution inputs come only
// from the server's discovery snapshot, never browser-supplied argv.
const updateStarts = new Map();
export async function startProjectUpdate(root, token) {
  if (updateStarts.has(root)) return updateStarts.get(root);
  const promise = startCheckedUpdate(root, token);
  updateStarts.set(root, promise);
  try { return await promise; } finally { updateStarts.delete(root); }
}

async function startCheckedUpdate(root, token) {
  const db = openRuns(root, false);
  try {
    const active = activeRun(db);
    if (active && !runnerLost(active)) {
      if (active.skill === update) return { id: active.id, duplicate: true };
      throw new Error('checkout-busy');
    }
  } finally { db?.close(); }
  const binding = await checkedProjectUpdate(root, token);
  return startProjectSkill(root, update, binding);
}

async function executeUpdate(root, id, context) {
  let output = '';
  const collect = chunk => { output = (output + chunk).slice(-resultCap); };
  try {
    const script = updateInstalledFile(root, updateScript);
    if (!script) throw new Error('missing-script');
    // On Windows, libuv ends non-detached children when their parent's job
    // closes. Keep the updater alive long enough to finish the current write.
    const child = spawn(process.execPath, [script, '--repo', context.source, '--ref', context.ref,
      '--expected-source-sha', context.sha], { cwd: root, env: updateEnvironment(), windowsHide: true,
      detached: process.platform === 'win32', stdio: ['ignore', 'pipe', 'pipe'] });
    // Persist the subprocess before yielding. If this owner is killed, history
    // retains running while the actual updater survives and refuses a new run.
    probe('updater-spawn', { id, updater: child.pid });
    child.once('exit', (code, signal) => probe('updater-exit', { id, code, signal }));
    const writer = openRuns(root, true);
    try { writer.prepare('UPDATE skill_runs SET child_pid = ? WHERE id = ?').run(child.pid ?? null, id); }
    finally { writer.close(); }
    for (const stream of [child.stdout, child.stderr]) stream.setEncoding('utf8').on('data', collect);
    child.once('error', error => collect(error.message));
    const code = await new Promise(resolve => child.once('close', resolve));
    probe('updater-close', { id, code });
    finish(root, id, { state: code === 0 ? 'done' : code === null ? 'interrupted' : 'failed', code, output,
      reason: code === 0 ? 'restart-panel' : code === null ? 'updater-interrupted' : 'update-failed' });
  } catch (error) {
    finish(root, id, { state: 'failed', output: error.message, reason: 'runner-start-failed' });
  } finally { releaseSyncLock(autoLock(root), context.lockToken); }
}
