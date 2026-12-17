import { execFile } from 'node:child_process';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { localLiveDatabase } from './csv-broker.mjs';
import { intakePath } from './intake-doc.mjs';
import { loadProjectConfig, intakeSettings, INTAKE_WAIT_MINUTES_DEFAULT } from './project-config.mjs';
import { pendingMarkers } from './stranded-intakes.mjs';

const helper = fileURLToPath(new URL('../intake-doc-submit.mjs', import.meta.url));
const area = 'project-submissions';
// The helper may wait up to intake.merge_wait_minutes for the PR's checks (spec-intake-merge-fallback);
// the margin covers the fetch, push and PR create around that wait, so Live never ends a legitimate wait.
const SUBMIT_MARGIN_MINUTES = 10;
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

export function submitTimeoutMs(root) {
  const { waitMinutes } = intakeSettings(loadProjectConfig(root));
  return ((waitMinutes || INTAKE_WAIT_MINUTES_DEFAULT) + SUBMIT_MARGIN_MINUTES) * 60_000;
}

// One helper run -> the submission row. Exit 4 is an open PR that did not merge: keep every reason it printed.
export function helperOutcome(error, stdout, stderr) {
  // spec-intake-push-to-main D6: pushed straight to main, no PR to link.
  const pushed = /^INTAKE PUSHED main [a-f0-9]+ \S+$/m.test(stdout);
  if (!error && pushed) return { state: 'pushed', url: null, error: null };
  const found = /^INTAKE PR (https:\/\/[^\s]+)$/m.exec(stdout)?.[1];
  if (!error && found) return { state: 'submitted', url: found, error: null };
  if (error?.code === 4 && found) {
    const auto = /^INTAKE AUTO-MERGE unavailable: (.+)$/m.exec(stdout)?.[1];
    const merge = /^INTAKE MERGE unavailable: (.+)$/m.exec(stdout)?.[1];
    const reasons = [auto && `Auto-merge not enabled: ${auto}`, merge && `Merge did not complete: ${merge}`].filter(Boolean);
    return { state: 'submitted', url: found, error: reasons.length ? reasons.join('; ').slice(0, 1000) : null };
  }
  const reason = /^INTAKE SUBMIT REFUSE (.+)$/m.exec(stderr)?.[1];
  return { state: 'error', url: null, error: reason?.slice(0, 1000) || 'Intake submission did not return a confirmed PR.' };
}

// --recover only finds the PR (open or already merged; it does not say which), so the pending
// marker's reason is shown as what held when the submission stopped, not as the PR's current state.
export function withPendingReason(root, ref, result) {
  if (result.state !== 'submitted' || result.error) return result;
  const reason = pendingMarkers(root).find(item => item.id === ref)?.reason;
  return reason ? { ...result, error: `When the submission stopped, the PR had not merged: ${reason}; open the PR for its current state`.slice(0, 1000) } : result;
}

// A recovery that found the PR, or the intake already pushed to main, replaces the first run's error.
export function recoveredOutcome(root, ref, initial, confirmation) {
  if (confirmation.state === 'pushed') return confirmation;
  return confirmation.state === 'submitted' ? withPendingReason(root, ref, confirmation) : initial ?? confirmation;
}

function runHelper(root, path, recover, children) {
  const env = { ...process.env, GH_PROMPT_DISABLED: '1', GIT_TERMINAL_PROMPT: '0' };
  const args = [helper, ...(recover ? ['--recover'] : []), '--path', path];
  const timeout = submitTimeoutMs(root);
  return new Promise(resolve => {
    const child = execFile(process.execPath, args, { cwd: root, env, timeout, maxBuffer: 8 * 1024 * 1024, windowsHide: true },
      (error, stdout, stderr) => {
        children.delete(child);
        resolve(helperOutcome(error, stdout, stderr));
      });
    children.add(child);
  });
}

async function finish(root, ref, path, children, recover) {
  const initial = recover ? null : await runHelper(root, path, false, children);
  let result = initial;
  if (result?.state !== 'submitted' && result?.state !== 'pushed') {
    // The host may accept a create before the command reports back, or take
    // a moment to return it in a read. Only retry the read in that interval.
    let confirmation = await runHelper(root, path, true, children);
    for (const wait of [300, 1000]) {
      if (!confirmation.error?.startsWith('PR creation outcome unconfirmed;')) break;
      await delay(wait);
      confirmation = await runHelper(root, path, true, children);
    }
    result = recoveredOutcome(root, ref, initial, confirmation);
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
