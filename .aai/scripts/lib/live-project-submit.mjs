import { execFile } from 'node:child_process';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { localLiveDatabase } from './csv-broker.mjs';
import { intakePath } from './intake-doc.mjs';

const helper = fileURLToPath(new URL('../intake-doc-submit.mjs', import.meta.url));
const area = 'project-submissions';
const timeout = 10 * 60_000;
const running = new Set();
const keyOf = (root, ref) => JSON.stringify([root, ref]);

function withSubmissions(root, write, use) {
  const file = localLiveDatabase(root, area, { create: write });
  if (!file) return [];
  const db = new DatabaseSync(file, { readOnly: !write });
  try {
    db.exec('PRAGMA busy_timeout = 1500');
    if (write) db.exec(`CREATE TABLE IF NOT EXISTS submissions (
      ref TEXT PRIMARY KEY, path TEXT NOT NULL, owner INTEGER NOT NULL,
      state TEXT NOT NULL, url TEXT, error TEXT
    )`);
    // The first reader may arrive between file creation and schema creation.
    if (!db.prepare("SELECT name FROM sqlite_master WHERE name = 'submissions'").get()) return [];
    return use(db);
  } finally { db.close(); }
}

function ownerAlive(pid) {
  try { process.kill(pid, 0); return true; }
  catch (error) { return error.code === 'EPERM'; }
}

function runHelper(root, path, recover, children) {
  const env = { ...process.env, GH_PROMPT_DISABLED: '1', GIT_TERMINAL_PROMPT: '0' };
  const args = [helper, ...(recover ? ['--recover'] : []), '--path', path];
  return new Promise(resolve => {
    const child = execFile(process.execPath, args, { cwd: root, env, timeout, maxBuffer: 8 * 1024 * 1024, windowsHide: true },
      (error, stdout, stderr) => {
        children.delete(child);
        const found = /^INTAKE PR (https:\/\/[^\s]+)$/m.exec(stdout)?.[1];
        if (!error && found) return resolve({ state: 'submitted', url: found, error: null });
        // spec-intake-lands-on-main D3: exit 4 is an open PR whose auto-merge was not enabled; keep the reason.
        const unmerged = /^INTAKE AUTO-MERGE unavailable: (.+)$/m.exec(stdout)?.[1];
        if (error?.code === 4 && found) return resolve({ state: 'submitted', url: found, error: unmerged ? `Auto-merge not enabled: ${unmerged.slice(0, 900)}` : null });
        const reason = /^INTAKE SUBMIT REFUSE (.+)$/m.exec(stderr)?.[1];
        resolve({ state: 'error', url: null, error: reason?.slice(0, 1000) || 'Intake submission did not return a confirmed PR.' });
      });
    children.add(child);
  });
}

async function finish(root, ref, path, children, recover) {
  const initial = recover ? null : await runHelper(root, path, false, children);
  let result = initial;
  if (result?.state !== 'submitted') {
    // The host may accept a create before the command reports back, or take
    // a moment to return it in a read. Only retry the read in that interval.
    let confirmation = await runHelper(root, path, true, children);
    for (const wait of [300, 1000]) {
      if (!confirmation.error?.startsWith('PR creation outcome unconfirmed;')) break;
      await delay(wait);
      confirmation = await runHelper(root, path, true, children);
    }
    result = confirmation.state === 'submitted' ? confirmation : initial ?? confirmation;
  }
  withSubmissions(root, true, db => db.prepare(`UPDATE submissions SET state = ?, url = ?, error = ?
    WHERE ref = ? AND state = 'running' AND owner = ?`)
    .run(result.state, result.url, result.error, ref, process.pid));
}

function launch(root, ref, path, children, recover) {
  const key = keyOf(root, ref);
  running.add(key);
  void finish(root, ref, path, children, recover)
    .catch(error => process.stderr.write(`aai-live: ${error.message}\n`))
    .finally(() => running.delete(key));
}

export function canSubmitIntake(task) {
  if (task.documentStatus !== 'local-draft' || task.statusOrigin === 'index-unavailable-document') return false;
  try { return intakePath(task.path, true).id === task.ref; }
  catch { return false; }
}

export function submitProjectIntake(root, task, children) {
  if (!canSubmitIntake(task)) return false;
  const { ref, path } = task;
  const claimed = withSubmissions(root, true, db => db.prepare(`INSERT INTO submissions (ref, path, owner, state)
    VALUES (?, ?, ?, 'running') ON CONFLICT(ref) DO UPDATE SET owner = excluded.owner, state = 'running', error = NULL
    WHERE submissions.state = 'error' AND submissions.path = excluded.path`).run(ref, path, process.pid).changes);
  if (claimed) launch(root, ref, path, children, false);
  return true;
}

export function readProjectSubmissions(root, children) {
  const rows = withSubmissions(root, false, db => db.prepare('SELECT * FROM submissions').all());
  for (const row of rows) {
    if (row.state !== 'running') continue;
    const busy = row.owner === process.pid ? running.has(keyOf(root, row.ref)) : ownerAlive(row.owner);
    if (busy) continue;
    const claimed = withSubmissions(root, true, db => db.prepare(`UPDATE submissions SET owner = ?
      WHERE ref = ? AND state = 'running' AND owner = ?`).run(process.pid, row.ref, row.owner).changes);
    if (claimed) launch(root, row.ref, row.path, children, true);
  }
  return rows.map(({ ref, state, url, error }) => ({ ref, state, url, error }));
}
