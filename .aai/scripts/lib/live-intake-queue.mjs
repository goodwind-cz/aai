// live-intake-queue.mjs — the intakes that wait on the owner, for the "Waits on you" section of
// aai-live-serve.mjs (spec-live-intake-panel). Display only: it reads, it never writes.
//
//   stranded       intakes not on main, from lib/stranded-intakes.mjs scanStranded (reused as is)
//   waiting_prs    open pull requests on codex/intake/* branches (intake-doc-submit.mjs's branch)
//   scope_pending  intake documents in the served working tree whose Confirmed Scope section
//                  still reads `Confirmed by: pending` (SPEC-0378)
//
// The pull-request list comes from the same two read-only `gh pr list` queries
// intake-stranded.mjs --prs makes. They run in the background, at most one read in flight, and a
// read starts only when the previous one started at least one interval ago, so a page polling
// every few seconds costs one read per interval and a page nobody polls costs none. `read()`
// never waits for gh. Without gh, or when it fails or times out, no pull-request item is shown
// and the snapshot carries a note naming the reason.
//
// scanStranded runs `git diff` per remote intake branch, so it runs in a worker thread, one at a time,
// and `read()` serves the last finished scan (spec-live-reliability D7). A new pull-request list is
// shown together with the scan that used it.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFile, spawnSync } from 'node:child_process';
import { Worker, parentPort, workerData } from 'node:worker_threads';
import { scanStranded, intakeShape } from './stranded-intakes.mjs';
import { intakeTypes } from './intake-doc.mjs';

const INTAKE_BRANCH = 'codex/intake/';
const PR_LIMIT = 100;
const GH_TIMEOUT_MS = 20000;
const DOC_READ_CAP = 1 << 20;
const OPEN_QUERY = ['pr', 'list', '--state', 'open', '--limit', String(PR_LIMIT), '--json', 'number,state,title,headRefName,url,files'];
const CLOSED_QUERY = ['pr', 'list', '--state', 'closed', '--search', 'is:unmerged', '--limit', String(PR_LIMIT), '--json', 'number,state,headRefName,url,files'];

const webLink = url => (typeof url === 'string' && /^https?:\/\//.test(url) ? url : null);

// True when the document's `## Confirmed Scope` section has a first `Confirmed by:` line reading
// exactly `pending`. Fenced code blocks are skipped; no section (grandfathered) is false.
export function confirmationPending(text) {
  let fence = false;
  let inSection = false;
  for (const line of String(text).replace(/\r\n?/g, '\n').split('\n')) {
    if (/^\s*(```|~~~)/.test(line)) { fence = !fence; continue; }
    if (fence) continue;
    if (/^## /.test(line)) {
      if (inSection) return false;
      inSection = /^## Confirmed Scope\s*$/.test(line);
      continue;
    }
    if (!inSection) continue;
    const by = /^Confirmed by:\s*(.*?)\s*$/.exec(line);
    if (by) return by[1] === 'pending';
  }
  return false;
}

// A regular file under the size cap: { text }, else { reason }. Never follows a symlink out of the checkout.
function readCapped(root, rel) {
  const file = path.join(root, rel);
  try {
    const st = fs.lstatSync(file);
    if (!st.isFile()) return { reason: 'not a regular file' };
    if (st.size > DOC_READ_CAP) return { reason: 'larger than 1 MiB' };
    if (!fs.realpathSync(file).startsWith(fs.realpathSync(root) + path.sep)) return { reason: 'outside the checkout' };
    return { text: fs.readFileSync(file, 'utf8') };
  } catch (error) {
    return { reason: `unreadable (${error?.code || 'error'})` };
  }
}
const readSmall = (root, rel) => { const r = readCapped(root, rel); return r.reason ? null : r.text; };

// Intake documents of the served working tree that wait for scope confirmation.
// A document the reader refuses is never read; it is pushed to `skipped` so the page can name it.
export function scopePending(root, skipped = []) {
  const dirs = [...new Set(Object.values(intakeTypes()).map(([dir]) => `docs/${dir}`))].sort();
  const items = [];
  for (const dir of dirs) {
    let names;
    try { names = fs.readdirSync(path.join(root, dir)).sort(); } catch { continue; }
    for (const name of names) {
      const rel = `${dir}/${name}`;
      const shape = intakeShape(rel);
      if (!shape) continue;
      const read = readCapped(root, rel);
      if (read.reason) skipped.push({ path: rel, reason: read.reason });
      else if (confirmationPending(read.text)) items.push({ id: shape.id, path: rel });
    }
  }
  return items;
}

function ghQuery(root, gh, args, timeout) {
  return new Promise(resolve => {
    execFile(gh, args, { cwd: root, encoding: 'utf8', timeout, killSignal: 'SIGKILL', maxBuffer: 32 * 1024 * 1024,
      env: { ...process.env, GH_PROMPT_DISABLED: '1' } }, (error, stdout, stderr) => {
      if (error) {
        if (error.code === 'ENOENT') return resolve({ unavailable: 'gh not found' });
        if (error.killed) return resolve({ unavailable: 'gh pr list timed out' });
        const said = String(stderr || error.message || '').trim().split(/\r?\n/).filter(Boolean).pop();
        return resolve({ unavailable: `gh pr list failed (${said || `exit ${error.code ?? 'unavailable'}`})` });
      }
      let list;
      try { list = JSON.parse(stdout); } catch { list = null; }
      resolve(Array.isArray(list) ? { list } : { unavailable: 'gh pr list returned unreadable JSON' });
    });
  });
}

// -> { list, truncated } or { unavailable: '<reason>' }
export async function readIntakePrs(root, { gh = 'gh', ghTimeoutMs = GH_TIMEOUT_MS } = {}) {
  const list = [];
  let truncated = 0;
  for (const args of [OPEN_QUERY, CLOSED_QUERY]) {
    const part = await ghQuery(root, gh, args, ghTimeoutMs);
    if (part.unavailable) return part;
    if (part.list.length >= PR_LIMIT) truncated = PR_LIMIT;
    list.push(...part.list);
  }
  return { list, truncated };
}

// This module is its own worker.
if (workerData?.strandedScan) parentPort.postMessage(scanStranded(workerData.strandedScan));

function scanInWorker(options) {
  return new Promise((done, reject) => {
    const worker = new Worker(new URL(import.meta.url), { workerData: { strandedScan: options } });
    worker.unref();
    worker.once('message', done);
    worker.once('error', reject);
    worker.once('exit', code => reject(new Error(`the scan ended with ${code}`)));
  });
}

const docKey = (ref, rel) => crypto.createHash('sha256').update(`${ref || ''}\0${rel}`).digest('hex').slice(0, 16);

export function createIntakeQueue({ root, intervalSeconds = 30, readPrs = true, gh = 'gh', ghTimeoutMs = GH_TIMEOUT_MS,
  scan = async prs => await scanInWorker({ root, prs }) } = {}) {
  const intervalMs = intervalSeconds * 1000;
  let prs = readPrs ? { status: 'pending', reason: null, checked_at: null } : { status: 'off', reason: 'the live-status scan is off (--no-live-status)', checked_at: null };
  let prList = null;
  let prStartedAt = 0;
  let inflight = false;
  // What the page shows: the last finished scan and the pull-request list it was given.
  let shown = { prs, prList, stranded: null, error: null };
  let scanning = false;
  let scanDueAt = 0;
  let snapshot = null;
  let builtAt = 0;
  let docs = new Map();

  function refreshPrs() {
    if (!readPrs || inflight) return;
    if (Date.now() - prStartedAt < intervalMs) return;
    inflight = true;
    prStartedAt = Date.now();
    readIntakePrs(root, { gh, ghTimeoutMs }).then(result => {
      const checked = new Date().toISOString();
      if (result.unavailable) { prList = null; prs = { status: 'unavailable', reason: result.unavailable, checked_at: checked }; }
      else { prList = result; prs = { status: 'ok', reason: null, checked_at: checked }; }
    }).catch(error => {
      prList = null;
      prs = { status: 'unavailable', reason: `gh pr list failed (${error?.message || 'error'})`, checked_at: new Date().toISOString() };
    }).finally(() => { inflight = false; scanDueAt = 0; refreshScan(); });
  }

  function refreshScan() {
    if (scanning || Date.now() < scanDueAt) return;
    scanning = true;
    scanDueAt = Date.now() + intervalMs;
    const used = { prs, prList };
    scan(prList ? { list: prList.list, truncated: prList.truncated } : null)
      .then(stranded => { shown = { ...used, stranded, error: null }; },
        error => { shown = { ...used, stranded: null, error: error?.message || 'error' }; })
      .finally(() => {
        scanning = false;
        builtAt = 0;
        // A list that arrived in the meantime needs its own scan.
        if (prList !== used.prList || prs !== used.prs) { scanDueAt = 0; refreshScan(); }
      });
  }

  function build() {
    const { prs, prList, stranded: found, error: scanError } = shown;
    const next = new Map();
    const link = (ref, rel) => {
      const key = docKey(ref, rel);
      next.set(key, { ref, path: rel });
      return '/intake-doc/' + key;
    };
    const notes = [];
    const waiting = (prList?.list || [])
      .filter(pr => pr.state === 'OPEN' && String(pr.headRefName || '').startsWith(INTAKE_BRANCH))
      .map(pr => ({
        number: pr.number, title: String(pr.title ?? ''), url: String(pr.url ?? ''), link: webLink(pr.url), branch: String(pr.headRefName),
        ids: [...new Set((Array.isArray(pr.files) ? pr.files : []).map(file => intakeShape(file?.path)?.id).filter(Boolean))],
      }));
    const waitingIds = new Set(waiting.flatMap(pr => pr.ids));
    // scanStranded's own notes (no main ref, a branch without a merge base) reach the page too.
    if (scanError) notes.push('Stranded intakes not scanned: ' + scanError);
    else if (!found) notes.push('Checking stranded intakes…');
    else notes.push(...found.notes);
    const stranded = (found?.items ?? []).filter(item => !waitingIds.has(item.id));
    const strandedRows = stranded.map(item => {
      let target = null;
      if (item.source === 'pr') target = webLink(item.url);
      else if (item.source === 'branch' && item.path) target = link(`refs/remotes/origin/${item.where}`, item.path);
      else if (item.path && readSmall(root, item.path) !== null) target = link(null, item.path);
      return { id: item.id, source: item.source, where: item.where, path: item.path, reason: item.reason ?? null, link: target };
    });
    let pending = [];
    const skipped = [];
    try { pending = scopePending(root, skipped).map(item => ({ ...item, link: link(null, item.path) })); }
    catch (error) { notes.push(`intakes waiting for scope confirmation not scanned (${error?.code || error?.message || 'error'})`); }
    for (const doc of skipped) notes.push(`Intake document not scanned for scope confirmation: ${doc.path} (${doc.reason})`);
    if (prs.status === 'pending') notes.push('Checking intake pull requests…');
    else if (prs.status === 'off') notes.push('Intake pull requests not read: ' + prs.reason);
    else if (prs.status === 'unavailable') notes.push('Intake pull requests not shown: ' + prs.reason);
    docs = next;
    builtAt = Date.now();
    snapshot = { checked_at: new Date(builtAt).toISOString(), pull_requests: { ...prs }, waiting_prs: waiting, stranded: strandedRows, scope_pending: pending, notes };
  }

  return {
    read() {
      refreshPrs();
      refreshScan();
      if (!snapshot || Date.now() - builtAt >= intervalMs) build();
      return snapshot;
    },
    // The text of a document listed in the current snapshot, or null.
    doc(key) {
      const entry = docs.get(key);
      if (!entry) return null;
      if (entry.ref) {
        const r = spawnSync('git', ['-C', root, 'show', `${entry.ref}:${entry.path}`], { encoding: 'utf8', timeout: 10000, maxBuffer: DOC_READ_CAP + 1 });
        if (r.error || r.status !== 0 || r.stdout.length > DOC_READ_CAP) return null;
        return { path: entry.path, text: r.stdout };
      }
      const text = readSmall(root, entry.path);
      return text === null ? null : { path: entry.path, text };
    },
  };
}
