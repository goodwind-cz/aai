#!/usr/bin/env node
// aai-live-serve.mjs — a locally served live dashboard: what every agent does,
// what waits on the owner, and for how long. SPEC live-agent-dashboard-served-locally.
//
// Loopback only. Polling reads project state and never calls an agent. Explicit
// project actions record local assignments, run the selected harness, or record
// an answer through an existing ledger. This server never writes STATE.yaml.
//
// Sources, each REUSED through its own CLI so there is one parser per truth:
//   roles    heartbeat.mjs read --json   (slots: role, ref_id, message, updated_at, age_seconds)
//   waiting  docs/ai/STATE.yaml human_input block (required / question / blocking_reason)
//   sweep    tests/skills/results/test-<stamp>/ — the framework writes one
//            *.result per finished suite, so the longest job in the factory
//            (~30 min) already publishes its progress; the page just reads it.
//   answer   POST /answer -> docs/ai/hitl-answers.jsonl (gitignored). The page is
//            a SECOND TRANSPORT for the existing async-HITL channel: hitl-channel
//            poll surfaces the record in the same shape a GitHub reply produces,
//            so SKILL_HITL needs no change. STATE.yaml is protected L3 and is
//            NEVER written here — clearing human_input stays SKILL_HITL's job.
//   live     generate-live-status.mjs --data-only (harnesses, live_sessions, spend), cached
//   intakes  lib/live-intake-queue.mjs: stranded intakes, open codex/intake/* PRs (gh pr list,
//            read in the background once per --live-status-interval, off with
//            --no-live-status) and drafts whose scope is still `Confirmed by: pending`.
//            Display only; GET /intake-doc/<key> serves a listed document as plain text.
//
// Usage:
//   node .aai/scripts/aai-live-serve.mjs [--port 7331] [--host 127.0.0.1]
//     [--heartbeat-dir <dir>] [--state <STATE.yaml>] [--answers <path>]
//     [--results-dir <dir>] [--no-live-status]
//     [--live-status-interval <seconds, default 30>]
//   node .aai/scripts/aai-live-serve.mjs --stop <pid>
//     asks the server <pid> of this checkout to stop, as a signal does; for Windows, where no signal can
//     be caught. Exit 0 once it is gone, 1 when it did not answer or end. Never ends a process itself.
// SIGINT, SIGTERM and SIGHUP (a closed terminal) end every agent this server started, with SIGKILL
// for one that ignores SIGTERM, and then the server.
// Exit: 0 on SIGINT/SIGTERM/SIGHUP · 1 port busy · 2 usage / non-loopback host.

import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { splitLines, duplicateKeys, inlineChildConflicts } from './lib/state-core.mjs';
import { unquoteScalar, findBlock } from './lib/state-engine.mjs';
import { parseWorkItems } from './orchestration-dispatch.mjs';
import { readCheckStateLines } from './lib/check-binding.mjs';
import { sanitizeBody as sanitizeAnswer } from './hitl-channel.mjs';
import { projectRoutes } from './lib/live-project-routes.mjs';
import { shutDownRuns } from './lib/live-project-runs.mjs';
import { processAlive } from './lib/live-agent-process.mjs';
import { atomicWrite } from './lib/runtime-file.mjs';
import { readWaiting } from './lib/live-waiting.mjs';
import { createIntakeQueue } from './lib/live-intake-queue.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..', '..');
const HEARTBEAT = path.join(HERE, 'heartbeat.mjs');
const LIVE_STATUS_DEFAULT = path.join(HERE, 'generate-live-status.mjs');
const STALE_AFTER_S = 120;      // a heartbeat older than this is MARKED stale — still shown
// A heartbeat is a heartbeat: a role that is working refreshes its slot, and
// the `pid` field never identified the agent (heartbeat.mjs write records the
// pid of the short-lived node process that wrote the slot, which exits at once
// — so "is that process alive" is not a question the data can answer).
// Freshness is the only liveness signal there is.
//
// WITHHOLD, not delete, and at an hour rather than at STALE_AFTER_S. The
// reported defect was three slots from three days earlier presented as agents;
// an hour removes that without hiding a role that paused to think for ten
// minutes. Hiding is more destructive than marking, so the threshold fails open,
// and what is withheld is COUNTED under the table rather than dropped.
const HIDE_AFTER_S = 3600;
const POLL_MS = 5000;           // the page's own refresh; Spec-AC-04
const ANSWER_MAX_BYTES = 4096;  // D4: a decision is a sentence, not an upload
const DEFAULT_ANSWERS = 'docs/ai/hitl-answers.jsonl';
const SWEEP_RESULTS_DIR = 'tests/skills/results';

// OPTIONS (decision-menu-options-parser, after the CHANGE-0175 split). Buttons
// come only from the structured human_input.options list that state.mjs
// set-human-input --option writes, read by lib/live-waiting.mjs; the question
// text is never parsed for options. The free-text box always stays.

// AC-004 says the SAME predicate as the GitHub path, so `sanitizeAnswer` is
// IMPORTED (top of file) rather than re-typed: a copy is two predicates that
// can drift, and the AC would be false the day they did.

function parseArgs(argv) {
  const a = { port: 7331, host: '127.0.0.1', heartbeatDir: null, state: path.join(ROOT, 'docs/ai/STATE.yaml'), answers: path.join(ROOT, DEFAULT_ANSWERS), results: path.join(ROOT, SWEEP_RESULTS_DIR), liveScript: LIVE_STATUS_DEFAULT, liveStatus: true, liveInterval: 30 };
  // A flag that takes a value must HAVE one: `--state` as the last token used to
  // become the string "undefined" and read a file of that name.
  const need = (k, v) => { if (v === undefined || v.startsWith('--')) { process.stderr.write(`aai-live-serve: ${k} requires a value\n`); process.exit(2); } return v; };
  for (let i = 0; i < argv.length; i += 1) {
    const k = argv[i]; const raw = argv[i + 1];
    const v = ['--port', '--host', '--heartbeat-dir', '--state', '--live-status-interval', '--answers', '--results-dir', '--live-status-script'].includes(k) ? need(k, raw) : raw;
    if (k === '--port') { a.port = Number(v); i += 1; }
    else if (k === '--host') { a.host = String(v); i += 1; }
    else if (k === '--heartbeat-dir') { a.heartbeatDir = v; i += 1; }
    else if (k === '--state') { a.state = v; i += 1; }
    else if (k === '--no-live-status') { a.liveStatus = false; }
    else if (k === '--live-status-interval') { a.liveInterval = Number(v); i += 1; }
    else if (k === '--answers') { a.answers = need(k, raw); i += 1; }
    else if (k === '--results-dir') { a.results = need(k, raw); i += 1; }
    // A test seam beside --state / --answers / --heartbeat-dir / --results-dir:
    // it lets a suite drive readLive from a known payload instead of whatever
    // sessions happen to be running on the machine. Operator-supplied on the
    // command line, same trust level as the other seams.
    else if (k === '--live-status-script') { a.liveScript = need(k, raw); i += 1; }
    else if (k === '--stop') {
      if (!/^[1-9]\d*$/.test(raw ?? '')) { process.stderr.write('aai-live-serve: --stop requires the pid of the server\n'); process.exit(2); }
      a.stop = Number(raw); i += 1;
    }
    else if (k === '--help' || k === '-h') { a.help = true; }
    else { process.stderr.write(`aai-live-serve: unknown argument ${k}\n`); process.exit(2); }
  }
  if (!Number.isFinite(a.liveInterval) || a.liveInterval < 1) { process.stderr.write(`aai-live-serve: --live-status-interval must be a number of seconds >= 1\n`); process.exit(2); }
  if (!Number.isInteger(a.port) || a.port < 1 || a.port > 65535) { process.stderr.write(`aai-live-serve: --port must be 1..65535\n`); process.exit(2); }
  return a;
}

// D1 — loopback or refuse. There is no flag that widens this.
const LOOPBACK = new Set(['127.0.0.1', 'localhost', '::1']);
function refuseUnlessLoopback(host) {
  if (LOOPBACK.has(host)) return;
  process.stderr.write(`aai-live-serve: refusing to bind ${host} — this page shows live agent state and is loopback only (127.0.0.1)\n`);
  process.exit(2);
}

// --- roles: heartbeat slots through heartbeat.mjs, never a second parser ------
function readRoles(heartbeatDir) {
  const args = [HEARTBEAT, 'read', '--json'];
  if (heartbeatDir) args.push('--dir', heartbeatDir);
  const r = spawnSync(process.execPath, args, { encoding: 'utf8', timeout: 5000 });
  if (r.status !== 0) return { roles: [], withheld: null, degraded: [`heartbeat read failed: ${(r.stderr || '').trim() || `exit ${r.status}`}`] };
  let parsed; try { parsed = JSON.parse(r.stdout); } catch { return { roles: [], withheld: null, degraded: ['heartbeat read produced no JSON'] }; }
  const all = (parsed.slots || []).map((s) => ({
    role: s.role, ref_id: s.ref_id, message: s.message, updated_at: s.updated_at,
    age_seconds: s.age_seconds, stale: Number(s.age_seconds) > STALE_AFTER_S, worktree: s.worktree,
  })).sort((x, y) => x.age_seconds - y.age_seconds);
  const roles = all.filter((x) => Number(x.age_seconds) <= HIDE_AFTER_S);
  const old_slots = all.filter((x) => Number(x.age_seconds) > HIDE_AFTER_S);
  // reduce, not `Math.min(...arr)`: the spread throws RangeError once the array
  // is large enough, and buildData's catch would turn that into a 500 that
  // takes the whole page down.
  const newestOld = old_slots.reduce((m, x) => (m === null || Number(x.age_seconds) < m ? Number(x.age_seconds) : m), null);
  return {
    roles,
    // Never a bare count: the newest age is what tells a reader whether these
    // are minutes-old work or a graveyard.
    withheld: old_slots.length ? { count: old_slots.length, newest_age_seconds: newestOld } : null,
    degraded: parsed.degraded || [],
  };
}

// --- waiting: the human_input block of STATE.yaml — lib/live-waiting.mjs --------
// readWaiting/focusRef live in the shared reader so the classic page, the
// project panel routes and the tests read one parser (decision-menu-options-parser).

// Read-only projection. Corrupt state degrades this card, never the HTTP server.
function readProgress(statePath, roles) {
  const unavailable = reason => ({ available: false, reason });
  try {
    const st = fs.statSync(statePath);
    if (!st.isFile() || st.size > SWEEP_READ_CAP) return unavailable('STATE is not a small regular file');
    const { lines } = splitLines(fs.readFileSync(statePath, 'utf8'));
    if (duplicateKeys(lines).length || inlineChildConflicts(lines).length) return unavailable('STATE is malformed or ambiguous');
    // Duplicate nested fields must not silently pick the first recorded ref.
    for (const key of ['current_focus', 'last_validation', 'code_review']) {
      const b = findBlock(lines, key); const seen = new Set();
      if (!b) continue;
      for (const line of lines.slice(b.start + 1, b.end)) {
        const field = /^  ([\w-]+):/.exec(line)?.[1];
        if (field && seen.has(field)) return unavailable('STATE has ambiguous ' + key);
        if (field) seen.add(field);
      }
    }
    const workBlock = findBlock(lines, 'active_work_items');
    let fields = new Set();
    if (workBlock) for (const line of lines.slice(workBlock.start + 1, workBlock.end)) {
      if (/^  - /.test(line)) fields = new Set();
      const field = /^(?:  - |    )([\w-]+):/.exec(line)?.[1];
      if (field && fields.has(field)) return unavailable('Work item has ambiguous fields');
      if (field) fields.add(field);
    }
    const checks = readCheckStateLines(lines);
    const scalar = value => value == null ? null : unquoteScalar(value);
    const ref = scalar(checks.focusRef);
    checks.validation.ref = scalar(checks.validation.ref);
    checks.validation.status = scalar(checks.validation.status);
    checks.review.scopeRef = scalar(checks.review.scopeRef);
    checks.review.status = scalar(checks.review.status);
    const items = (parseWorkItems(lines) || []).filter(item => item.ref_id === ref);
    if (!ref || items.length !== 1) return unavailable('Focus has no unique work item');
    const item = items[0];
    const phases = ['planning', 'preparation', 'implementation', 'validation', 'code_review', 'remediation'];
    if (!phases.includes(item.phase) || !['planned', 'in_progress', 'blocked', 'done'].includes(item.status)) return unavailable('Work item phase or status is unavailable');
    const rolesByPhase = { planning: ['Planning'], preparation: ['Implementation Preparation'], implementation: ['Implementation', 'TDD Implementation'], validation: ['Validation'], code_review: ['Code Review'], remediation: ['Remediation'] };
    // Heartbeat stores role components with non-filename characters replaced by '-'.
    const roleMatches = role => rolesByPhase[item.phase].some(expected => expected.replace(/[^A-Za-z0-9._-]/g, '-') === role);
    const sameCheckout = worktree => { try { return fs.realpathSync(worktree) === fs.realpathSync(ROOT); } catch { return false; } };
    const running = item.status === 'in_progress' && roles.some(slot => slot.ref_id === ref && roleMatches(slot.role)
      && !slot.stale && Number.isFinite(Number(slot.age_seconds)) && Number(slot.age_seconds) >= 0
      && slot.worktree && sameCheckout(slot.worktree));
    return { available: true, ref, phase: item.phase, status: item.status, running,
      activity: item.status !== 'in_progress' ? null : running ? 'running' : 'Live activity unavailable or stale',
      stages: phases.slice(0, item.phase === 'remediation' ? 0 : phases.indexOf(item.phase)).map(phase => ({ phase, status: 'reached' }))
        .concat([{ phase: item.phase, status: item.status === 'done' ? 'completed' : 'current' }]),
      validation: checks.validation.ref === ref && ['pass', 'fail'].includes(checks.validation.status) ? { ref, status: checks.validation.status } : null,
      review: checks.review.scopeRef === ref && ['pass', 'fail', 'waived'].includes(checks.review.status) ? { ref, status: checks.review.status } : null };
  } catch { return unavailable('STATE or checkout signal is unreadable'); }
}

// --- live: the existing live-status generator, cached, written only to tmpdir --
const liveCache = { at: 0, data: null, degraded: [] };
// The generator's index cache defaults to <repo>/.aai/cache/live-status-index.json.
// It is gitignored, but D4 says the server writes NOTHING under the repository,
// so the cache is redirected to os.tmpdir(); it still persists across refreshes.
// One cache per repository: a fixed name would let two checkouts (or two
// concurrent servers of different repos) clobber each other's index.
const liveCacheKey = (root) => crypto.createHash('sha1').update(root).digest('hex').slice(0, 12);
const LIVE_CACHE_FILE = path.join(os.tmpdir(), `aai-live-status-index-${liveCacheKey(ROOT)}.json`);
// The cache name holds only a hash of the checkout path, so the path itself is
// written beside it (<same name>.root). At start the server removes the caches
// whose recorded checkout is gone. Kept in any doubt: no record, a record that
// does not match the name, a link, another user's file, or a missing or empty
// parent directory (a volume that is not mounted looks the same as a deleted path).
const LIVE_CACHE_NAME = /^aai-live-status-index-([0-9a-f]{12})\.json$/;
const ownFile = (file) => { const st = fs.lstatSync(file); return st.isFile() && (!process.getuid || st.uid === process.getuid()); };
const isGone = (p) => { try { fs.lstatSync(p); return false; } catch (e) { return e.code === 'ENOENT'; } };
function sweepLiveCaches() {
  try { atomicWrite(LIVE_CACHE_FILE + '.root', ROOT); } catch { /* no record: this cache is then kept */ }
  let names = [];
  try { names = fs.readdirSync(os.tmpdir()); } catch { return; }
  for (const name of names) {
    const key = LIVE_CACHE_NAME.exec(name)?.[1];
    if (!key) continue;
    const cache = path.join(os.tmpdir(), name);
    const record = cache + '.root';
    try {
      if (!ownFile(cache) || !ownFile(record)) continue;
      const root = fs.readFileSync(record, 'utf8');
      if (!path.isAbsolute(root) || liveCacheKey(root) !== key) continue;
      if (!isGone(root) || fs.readdirSync(path.dirname(root)).length === 0) continue;
      fs.unlinkSync(cache);
      fs.unlinkSync(record);
    } catch { /* unreadable or already removed: kept */ }
  }
}
const LIVE_SPAWN_TIMEOUT_MS = 20000;
// spend.today / spend.seven_day are arrays of per-project rows in live-status
// data; rendering them raw printed "[object Object]" (validation F4). Summarise
// to counts and, where a numeric field exists, a total.
function summariseSpend(spend) {
  if (!spend || typeof spend !== 'object') return null;
  const one = (v) => {
    if (Array.isArray(v)) {
      const num = v.map((r) => (r && typeof r === 'object' ? Number(r.tokens ?? r.total ?? r.usage ?? NaN) : Number(r))).filter((n) => Number.isFinite(n));
      return { entries: v.length, total: num.length ? num.reduce((a, b) => a + b, 0) : null };
    }
    if (typeof v === 'number') return { entries: 1, total: v };
    return null;
  };
  return { today: one(spend.today), seven_day: one(spend.seven_day) };
}
function readLive(intervalS, script) {
  const now = Date.now();
  // A failed run is cached for the same interval: without that, a broken scan
  // would be re-run on every 5 s poll instead of every 30 s.
  if ((liveCache.data || liveCache.degraded.length) && now - liveCache.at < intervalS * 1000) return liveCache;
  liveCache.at = now;
  let outDir = null;
  try {
    outDir = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-live-'));
    const html = path.join(outDir, 'live-status.html');
    const r = spawnSync(process.execPath, [script || LIVE_STATUS_DEFAULT, '--data-only', '--output', html, '--cache', LIVE_CACHE_FILE],
      { encoding: 'utf8', cwd: ROOT, timeout: LIVE_SPAWN_TIMEOUT_MS });
    const d = JSON.parse(fs.readFileSync(path.join(outDir, 'live-status-data.json'), 'utf8'));
    const sessions = d.live_sessions || [];
    // One reading of each field, used by BOTH the filter and the row: the
    // filter used String(x.state) while the row used x.state ?? 'unknown', so a
    // session with no state counted as RUNNING and then rendered as 'unknown'.
    const field = (v) => (v === null || v === undefined ? 'unknown' : (typeof v === 'object' ? JSON.stringify(v) : String(v)));
    const isRunning = (x) => !/finished|idle/i.test(field(x.state));
    // The per-session detail was loaded and then thrown away: the page rendered
    // "N active of M sessions" while harness, project and state sat right here.
    // A count is not an answer to "what is happening now" — the rows are.
    // Only RUNNING sessions become rows; the rest stay a count, because a list
    // of finished work is the graveyard problem in another table.
    const rows = sessions.filter(isRunning).map((x) => ({
      harness: field(x.harness), project: field(x.project), state: field(x.state),
    }));
    liveCache.data = {
      generated_at: d.generatedAt,
      harnesses: (d.harnesses || []).map((h) => ({ id: h.id, available: h.available, sessions_total: h.sessions_total })),
      sessions_total: sessions.length,
      sessions_active: rows.length,
      sessions: rows,
      spend: summariseSpend(d.spend),
    };
    liveCache.degraded = [...(d.degraded || []), ...(r.error ? [`live-status: ${r.error.code === 'ETIMEDOUT' ? 'timed out' : r.error.message}`] : [])];
  } catch (e) {
    liveCache.data = null;
    liveCache.degraded = [`live-status unavailable: ${e && e.code ? e.code : (e && e.message) || 'unknown'}`];
  } finally {
    if (outDir) { try { fs.rmSync(outDir, { recursive: true, force: true }); } catch { /* tmp only */ } }
  }
  return liveCache;
}

// SWEEP PROGRESS. The full test sweep is the longest-running job here and the
// page could not see it: it lists heartbeat slots, and aai-run-tests.sh writes
// none. The operator asked three times in one session whether anything was
// running and had to be answered with `pgrep`. No new plumbing is needed — the
// framework already writes one `<suite>.result` per finished suite into
// tests/skills/results/test-<stamp>/, so this reads what is already there.
// A run counts as ACTIVE while its newest file is younger than the stale
// window; older than that it is reported as finished-or-abandoned, never hidden.
const SWEEP_STALE_S = 300;
// Returns { data, degraded } — the same shape every other reader on this page
// uses. An earlier version returned a bare null on four different paths, so a
// single stray FILE named `test-…` in the results directory made the panel say
// "No sweep run on disk." with nothing in `degraded` to say why. A panel added
// to end blindness must not be the one reader that goes quiet (code review,
// 2026-09-06).
// A read that cannot hang. `readFileSync` on a FIFO or a character device
// blocks forever, and this runs inside every /data.json request — round-two
// review wedged the server with a `mkfifo`'d summary.txt and with a symlink to
// /dev/zero, which also grew memory without bound. Anything that is not a
// regular file, or is larger than the cap, is refused and NAMED.
const SWEEP_READ_CAP = 1 << 20;
function readSmallFile(f, degraded, label) {
  let st;
  try { st = fs.lstatSync(f); }
  catch (e) { if (e && e.code !== 'ENOENT') degraded.push(`sweep: ${label} unreadable (${(e && e.code) || 'error'})`); return null; }
  if (!st.isFile()) { degraded.push(`sweep: ${label} is not a regular file — ignored`); return null; }
  if (st.size > SWEEP_READ_CAP) { degraded.push(`sweep: ${label} is ${st.size} B, over the ${SWEEP_READ_CAP} B cap — ignored`); return null; }
  try { return fs.readFileSync(f, 'utf8'); }
  catch (e) { degraded.push(`sweep: ${label} unreadable (${(e && e.code) || 'error'})`); return null; }
}

function readSweep(base) {
  const degraded = [];
  const none = (why) => { if (why) degraded.push(why); return { data: null, degraded }; };
  let entries;
  try { entries = fs.readdirSync(base); } catch (e) {
    // A missing results directory is the ordinary state of a fresh checkout,
    // not a degrade; anything else is.
    return none(e && e.code === 'ENOENT' ? null : `sweep results unreadable at ${base} (${(e && e.code) || 'error'})`);
  }
  // WHICH RUN. The newest directory is the obvious choice and it is wrong on
  // its own: running one selected suite while a full sweep is in flight creates
  // a NEWER directory that finishes in seconds and publishes its own summary,
  // and the panel would then report "finished · 1 suite done" while the
  // thirty-minute sweep it was built to show carried on unseen (round-two
  // review). A run still in flight therefore wins over a finished one; among
  // equals, the newest.
  let newest = null; let newestLive = null;
  for (const r of entries) {
    if (!r.startsWith('test-')) continue;
    // A run is a DIRECTORY. statSync succeeds on a file too, and the readdir
    // below then throws ENOTDIR — which used to blank the whole panel.
    let st; try { st = fs.statSync(path.join(base, r)); } catch { continue; }
    if (!st.isDirectory()) { degraded.push(`sweep: ${r} is not a run directory — ignored`); continue; }
    const cand = { name: r, mtimeMs: st.mtimeMs };
    if (!newest || st.mtimeMs > newest.mtimeMs) newest = cand;
    const sum = readSmallFile(path.join(base, r, 'summary.txt'), degraded, `${r}/summary.txt`);
    const done = sum !== null && /^Total:\s+\d+/m.test(sum);
    const fresh = (Date.now() - st.mtimeMs) / 1000 < SWEEP_STALE_S;
    if (!done && fresh && (!newestLive || st.mtimeMs > newestLive.mtimeMs)) newestLive = cand;
  }
  if (newestLive) newest = newestLive;
  if (!newest) return none(null);
  const dir = path.join(base, newest.name);
  let names;
  try { names = fs.readdirSync(dir); }
  catch (e) { return none(`sweep: run ${newest.name} could not be read (${(e && e.code) || 'error'})`); }
  const results = names.filter((n) => n.endsWith('.result'));
  // The framework opens `<suite>.log` when a suite STARTS and writes
  // `<suite>.result` when it ends, so started-minus-done is the number in
  // flight right now. This is measured, not the expected total, which nothing
  // on disk states — during the first minutes of a parallel sweep it is the
  // only thing that distinguishes "running hard" from "wedged".
  const started = names.filter((n) => n.endsWith('.log')).length;
  let last = null; let lastAt = 0; let failed = 0;
  for (const n of results) {
    const f = path.join(dir, n);
    let st; try { st = fs.statSync(f); } catch { continue; }
    if (st.mtimeMs > lastAt) { lastAt = st.mtimeMs; last = n.replace(/\.result$/, ''); }
    // The framework writes exactly one verdict word (PASS | SKIP | FAIL) into
    // each file, so the verdict is compared exactly: a substring match would
    // count a SKIP whose text merely mentions failure, or any future log line.
    const body = readSmallFile(f, degraded, `${newest.name}/${n}`);
    if (body !== null && (body.split('\n')[0] || '').trim() === 'FAIL') failed += 1;
  }
  const ageS = lastAt ? Math.round((Date.now() - lastAt) / 1000) : null;
  // Liveness is measured from the newest THING the run produced, and for the
  // first minutes of a sweep that is the run directory itself: no suite has
  // finished yet, so there is no .result to date it by. Found by running this
  // against a real sweep — a run 40 seconds old reported `active: false`, which
  // is the exact blindness this panel exists to remove.
  const freshestMs = Math.max(lastAt, newest.mtimeMs);
  const activeAgeS = Math.round((Date.now() - freshestMs) / 1000);
  // A FINISHED run is finished the moment it says so, not five minutes later.
  // The framework writes the full summary (with its `Total:` line) only when the
  // run ends, so this is a fact on disk rather than a guess from timing — which
  // matters because a run whose last suite finished 30 seconds ago would
  // otherwise keep reading `running` for the rest of the stale window.
  const summary = readSmallFile(path.join(dir, 'summary.txt'), degraded, `${newest.name}/summary.txt`);
  const complete = summary !== null && /^Total:\s+\d+/m.test(summary);
  // The expected total is not published anywhere WHILE a run is in flight, so
  // it is NOT invented: the page reports started, done and failed — all
  // measured — and lets the reader judge.
  return { data: { run: newest.name, started, done: results.length, failed, last, last_age_seconds: ageS, complete, active: !complete && activeAgeS < SWEEP_STALE_S }, degraded };
}

function buildData(a, queue) {
  const roles = readRoles(a.heartbeatDir);
  const waiting = readWaiting(a.state);
  const live = a.liveStatus ? readLive(a.liveInterval, a.liveScript) : { data: null, degraded: [] };
  const sweep = readSweep(a.results);
  return {
    generated_at: new Date().toISOString(),
    waiting: waiting.waiting,
    progress: readProgress(a.state, roles.roles),
    roles: roles.roles,
    roles_withheld: roles.withheld,
    live: live.data,
    sweep: sweep.data,
    intakes: queue.read(),
    stale_after_seconds: STALE_AFTER_S,
    degraded: [...roles.degraded, ...waiting.degraded, ...live.degraded, ...sweep.degraded],
  };
}

// --- the page: one file, inline CSS + JS, polls /data.json -------------------
function page(capability) {
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>AAI live</title>
<script src="/panel-preferences.js"></script>
<style>
body{font:14px/1.4 system-ui,sans-serif;margin:0;padding:16px 20px;background:var(--control-bg);color:var(--control-ink)}
h1{font-size:16px;margin:0 0 12px}h2{font-size:13px;text-transform:uppercase;letter-spacing:.04em;color:var(--control-secondary);margin:18px 0 6px}
#status{font-size:12px;color:var(--control-secondary)}#status.stale{color:var(--control-danger);font-weight:600}
.card{background:var(--control-surface);border:1px solid var(--control-border);border-radius:6px;padding:10px 12px;margin:6px 0}
.wait{border-color:var(--control-decision-border);background:var(--control-warning-tint)}.wait b{display:block;font-size:15px;margin-bottom:4px}
#opts{margin:8px 0 4px}button{font:inherit;padding:5px 10px;margin:0 6px 6px 0;border:1px solid var(--control-border);border-radius:5px;background:var(--control-surface);color:var(--control-ink);cursor:pointer}
button.rec{border-color:var(--control-accent);box-shadow:inset 0 0 0 1px var(--control-accent)}.recmark{color:var(--control-accent);font-size:11px}
#freeform input{font:inherit;padding:5px 8px;border:1px solid var(--control-border);border-radius:5px;width:min(420px,60%);background:var(--control-surface);color:var(--control-ink)}
table{border-collapse:collapse;width:100%}td,th{text-align:left;padding:5px 8px;border-bottom:1px solid var(--control-border);font-size:13px}
th{color:var(--control-secondary);font-weight:600}tr.stale td{color:var(--control-secondary)}tr.stale td.age{color:var(--control-danger)}
#progress-body{white-space:pre-line}
.muted{color:var(--control-secondary)}.small{font-size:12px}
.project-actions{display:flex;gap:8px;align-items:center;flex-wrap:wrap;margin-top:8px}
.project-actions button{margin:0}
.intake-options{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:8px;margin-top:8px}
.intake-options button{text-align:left;margin:0;padding:8px}
.intake-options small{display:block;color:var(--control-secondary);margin-top:3px}
.project-spec{margin-top:12px;padding:4px 12px;border-left:2px solid var(--control-border);overflow-wrap:anywhere}
.project-spec h3{font-size:17px}.project-spec h4{font-size:14px}
.project-spec h3,.project-spec h4,.project-spec h5,.project-spec h6{margin:12px 0 4px}
.project-spec p,.project-spec li{margin:4px 0}.project-spec ul,.project-spec ol{padding-left:22px}
.project-spec code{background:var(--control-subtle);padding:1px 3px;border-radius:3px}
.project-spec pre{padding:10px;background:var(--control-subtle);border-radius:5px;overflow:auto}
.project-spec .spec-table{overflow:auto}
#intake-body:not(:empty) + #waiting-body[data-empty]{display:none}
section#waiting:has(#intake-body + #waiting-body + #intake-queue-body:not(:empty)){display:block}
#project-status:empty{display:none}
</style><link rel="stylesheet" href="/project-panel.css"><script src="/project-panel.js" defer></script></head><body data-capability="${capability}">
<header class="control-header"><h1>AAI live</h1><div class="control-header-actions">
<span id="status" class="small" data-cs="Připojuji…">Connecting…</span>
<details class="control-settings">
<summary data-cs="Nastavení">Settings</summary>
<div class="control-settings-panel"><div class="control-preferences">
<label><span data-cs="Jazyk">Language</span><select id="panel-language"><option value="en" lang="en">EN</option><option value="cs" lang="cs">CS</option></select></label>
<label><span data-cs="Vzhled">Theme</span><select id="panel-theme"><option value="system" data-cs="Podle systému">System</option><option value="light" data-cs="Světlý">Light</option><option value="dark" data-cs="Tmavý">Dark</option></select></label>
</div><h2 data-cs="Agenti">Agents</h2><div id="panel-agents" class="control-agent-list"><span data-cs="Načítám…">Loading…</span></div></div>
</details>
</div></header>
<section id="waiting"><h2 data-cs="Čeká na tebe">Waits on you</h2><div id="intake-body"></div><div id="waiting-body" class="card muted" data-cs="Načítám…">Loading…</div><div id="intake-queue-body"></div></section>
<section id="project"><h2 data-cs="Drafty a úlohy">Drafts and tasks</h2><p id="project-status" role="status"></p><div id="draft-body"></div></section>
<details class="control-telemetry"><summary data-cs="Provozní údaje">Operational details</summary>
<section id="progress"><h2 data-cs="Průběh práce">Workflow progress</h2><div id="progress-body" class="card muted" data-cs="Načítám…">Loading…</div></section>
<section id="roles"><h2 data-cs="Agenti">Agents</h2><div id="roles-body" class="card muted" data-cs="Načítám…">Loading…</div></section>
<section id="sweep"><h2 data-cs="Běh testů">Test sweep</h2><div id="sweep-body" class="card muted small" data-cs="Načítám…">Loading…</div></section>
<section id="sessions"><h2 data-cs="Aktivní relace">Live sessions</h2><div id="sessions-body" class="card muted" data-cs="Načítám…">Loading…</div></section>
<section id="live"><h2 data-cs="Relace a spotřeba">Sessions &amp; spend</h2><div id="live-body" class="card muted small" data-cs="Načítám…">Loading…</div></section>
<section id="degraded" hidden><h2 data-cs="Omezená data">Degraded</h2><div id="degraded-body" class="card small"></div></section>
</details>
<script>
const POLL_MS=${POLL_MS};let lastOk=null,lastData=null;
const ui=window.aaiLiveUi;
const staticLabels=Array.from(document.querySelectorAll('[data-cs]'), el=>({el,en:el.textContent}));
function localizePage(){
  for(const {el,en} of staticLabels) el.textContent=ui.t(en,el.dataset.cs);
}
const lang=document.getElementById('panel-language'),theme=document.getElementById('panel-theme');
lang.value=document.documentElement.lang;
theme.value=ui.theme;
lang.onchange=()=>ui.setLanguage(lang.value);
theme.onchange=()=>ui.setTheme(theme.value);
document.addEventListener('aai-live-language',()=>{
  localizePage();
  if(lastData) render(lastData);
  if(lastOk) void poll();
});
localizePage();
const esc=s=>String(s==null?'':s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
const ago=s=>s<60?s+' s':s<3600?Math.round(s/60)+' min':Math.round(s/360)/10+' h';
function render(d){
  const t=globalThis.aaiLiveUi?.t || (en=>en);
  const w=document.getElementById('waiting-body');
  const q=d.intakes||{waiting_prs:[],stranded:[],scope_pending:[],notes:[]};
  if(d.waiting)w.removeAttribute?.('data-empty');else w.setAttribute?.('data-empty','');
  if(d.waiting){const since=Math.max(0,Math.round((Date.now()-Date.parse(d.waiting.since))/1000));
    const opts=(d.waiting.options||[]);
    const prior=w.querySelector('#answer-text')?.value;
    w.className='card wait';
    w.innerHTML='<b>'+esc(d.waiting.question)+'</b>'+(d.waiting.blocking_reason?esc(d.waiting.blocking_reason)+' · ':'')+esc(t('waiting', 'čeká'))+' '+ago(since)+' <span class="muted">('+esc(t('since', 'od'))+' '+esc(d.waiting.since_source)+')</span>'
      +(opts.length?'<div id="opts">'+opts.map((o,i)=>'<button class="opt'+(o.recommended?' rec':'')+'" data-i="'+i+'">'+esc(o.label)+(o.recommended?' <span class="recmark">'+esc(t('recommended', 'doporučeno'))+'</span>':'')+'</button>').join('')+'</div>':'')
      +'<div id="freeform"><input id="answer-text" type="text" placeholder="'+esc(t('or type an answer…', 'nebo napiš odpověď…'))+'" maxlength="4000"><button id="answer-send">'+esc(t('Send', 'Odeslat'))+'</button></div>'
      +'<div id="answer-status" class="small muted"></div>';
    const post=async(text)=>{
      const st=document.getElementById('answer-status');st.textContent=t('sending…', 'odesílám…');
      try{const r=await fetch('/answer',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({token:d.waiting.token,ref:d.waiting.ref,answer:text})});
        const j=await r.json();
        st.textContent=r.ok?(t('recorded — the loop picks it up on its next poll: ', 'uloženo · úloha odpověď převezme při další kontrole: ')+j.recorded.answer):(t('refused: ', 'odmítnuto: ')+j.error);
        st.className='small'+(r.ok?'':' stale');}
      catch(e){st.className='small stale';st.textContent=t('could not reach the server', 'server je nedostupný');}};
    opts.forEach((o,i)=>{const b=w.querySelector('button.opt[data-i="'+i+'"]');if(b)b.onclick=()=>post(o.label);});
    const send=document.getElementById('answer-send'),inp=document.getElementById('answer-text');
    if(inp && prior && w.dataset?.token===d.waiting.token) inp.value=prior;
    if(w.dataset) w.dataset.token=d.waiting.token;
    if(send)send.onclick=()=>{const v=(inp.value||'').trim();if(v)post(v);};
    if(inp)inp.onkeydown=(e)=>{if(e.key==='Enter'){const v=(inp.value||'').trim();if(v)post(v);}};}
  // The idle line only when nothing at all waits: an intake item below also waits on the owner.
  else if(q.waiting_prs.length||q.stranded.length||q.scope_pending.length){w.className='';w.textContent='';}
  else{w.className='card muted';w.textContent=t('Nothing waits on you.', 'Nic nečeká na tvoji odpověď.');}
  // Intakes that wait on the owner: links and text only, no control (spec-live-intake-panel).
  const iq=document.getElementById('intake-queue-body');
  const item=(href,label,extra)=>'<li>'+(href?'<a href="'+esc(href)+'" target="_blank" rel="noopener">'+esc(label)+'</a>':esc(label))+(extra?' <span class="muted small">'+esc(extra)+'</span>':'')+'</li>';
  const groups=[
    [t('Intake pull requests waiting to merge', 'Intake pull requesty čekající na začlenění'),q.waiting_prs.map(p=>item(p.link,'#'+p.number+' '+p.title,p.branch))],
    [t('Stranded intakes (not on main)', 'Uvízlá zadání (nejsou na main)'),q.stranded.map(s=>item(s.link,s.id,[s.source,s.where,s.reason].filter(Boolean).join(' · ')))],
    [t('Intakes waiting for scope confirmation', 'Zadání čekající na potvrzení rozsahu'),q.scope_pending.map(s=>item(s.link,s.id,s.path))],
  ].filter(g=>g[1].length);
  iq.innerHTML=groups.map(g=>'<div class="card wait"><b>'+esc(g[0])+'</b><ul>'+g[1].join('')+'</ul></div>').join('')+(q.notes.length?'<div class="small muted">'+q.notes.map(esc).join('<br>')+'</div>':'');
  const p=document.getElementById('progress-body'), progress=d.progress;
  p.className=progress&&progress.available?'card':'card muted';
  const phaseNames={planning:t('Planning', 'Plánování'),preparation:t('Preparation', 'Příprava'),implementation:t('Implementation', 'Implementace'),validation:t('Validation', 'Validace'),code_review:t('Code review', 'Kontrola kódu'),remediation:t('Remediation', 'Opravy')};
  const stateNames={in_progress:t('in progress', 'probíhá'),planned:t('planned', 'plánováno'),blocked:t('blocked', 'blokováno'),done:t('done', 'hotovo'),
    reached:t('reached', 'dosaženo'),current:t('current', 'aktuální'),completed:t('completed', 'dokončeno'),
    pass:t('pass', 'prošlo'),fail:t('fail', 'selhalo'),waived:t('waived', 'výjimka')};
  const activity=progress?.activity==='running'?t('running', 'běží'):
    progress?.activity?t('Live activity unavailable or stale', 'Živý stav je nedostupný nebo zastaralý'):null;
  const reasons={
    'STATE is not a small regular file':'Stav AAI není malý běžný soubor',
    'STATE is malformed or ambiguous':'Stav AAI je chybný nebo nejednoznačný',
    'Work item has ambiguous fields':'Úloha má nejednoznačné údaje',
    'Focus has no unique work item':'Aktivní úlohu nelze jednoznačně určit',
    'Work item phase or status is unavailable':'Fáze nebo stav úlohy jsou nedostupné',
    'STATE or checkout signal is unreadable':'Stav AAI nebo pracovní kopie jsou nečitelné',
  };
  const reason=progress?.reason;
  const missingReason=reason?.startsWith('STATE has ambiguous ')
    ? t(reason, 'Stav AAI je nejednoznačný v části '+reason.slice('STATE has ambiguous '.length))
    : reason ? t(reason, reasons[reason]||reason) : t('STATE signal unavailable', 'stav AAI není dostupný');
  p.textContent=progress&&progress.available?[progress.ref,phaseNames[progress.phase],stateNames[progress.status],activity].filter(Boolean).join(' · ')+'\\n'+progress.stages.map(x=>phaseNames[x.phase]+': '+(stateNames[x.status]||x.status)).join(' → ')+(progress.validation?'\\n'+t('Recorded validation', 'Zaznamenaná validace')+' ('+progress.validation.ref+'): '+stateNames[progress.validation.status]:'')+(progress.review?'\\n'+t('Recorded review', 'Zaznamenaná kontrola kódu')+' ('+progress.review.ref+'): '+stateNames[progress.review.status]:''):t('Workflow progress unavailable: ', 'Průběh práce je nedostupný: ')+missingReason;
  const r=document.getElementById('roles-body');
  // ONE sink, so TEST-007's rule — every innerHTML render visibly escapes —
  // still reads true of it. A precomputed fragment assigned in a second branch
  // hid its esc() from that check even though the values were escaped.
  r.className=d.roles.length?'card':'card muted';
  // ONE LINE, deliberately: TEST-007 greps each innerHTML assignment per line,
  // so an expression wrapped across lines hides its esc() from the check even
  // when every value is escaped. Keeping the sink on one line keeps the guard
  // able to see it. (Backticks are also forbidden here: this whole page is a
  // template literal, and one in a comment ends it.)
  r.innerHTML=(d.roles.length?'<table><tr><th>'+esc(t('Role', 'Role'))+'</th><th>'+esc(t('Ride', 'Úloha'))+'</th><th>'+esc(t('Last message', 'Poslední zpráva'))+'</th><th>'+esc(t('Age', 'Stáří'))+'</th></tr>'+d.roles.map(x=>'<tr class="'+(x.stale?'stale':'')+'"><td>'+esc(x.role)+'</td><td>'+esc(x.ref_id)+'</td><td>'+esc(x.message)+'</td><td class="age">'+ago(x.age_seconds)+(x.stale?t(' · stale', ' · zastaralé'):'')+'</td></tr>').join('')+'</table>':t('No agent has a live heartbeat.', 'Žádný agent nemá čerstvý signál.'))+(d.roles_withheld?'<div class="small muted">'+esc(d.roles_withheld.count)+esc(t(' older slot(s) on disk, newest ', ' starších záznamů, poslední před '))+ago(d.roles_withheld.newest_age_seconds)+esc(t(' ago — not shown as agents.', ' · bez aktivního agenta.'))+'</div>':'');
  const ss=document.getElementById('sessions-body');
  if(!d.live||!d.live.sessions){ss.className='card muted';ss.textContent=t('Live-status scan disabled or unavailable.', 'Přehled relací je vypnutý nebo nedostupný.');}
  else if(!d.live.sessions.length){ss.className='card muted';ss.textContent=t('No session is running.', 'Žádná relace neběží.')
    +(d.live.sessions_total?' ('+d.live.sessions_total+t(' finished or idle)', ' dokončených nebo neaktivních)'):'');}
  else{ss.className='card';
    ss.innerHTML='<table><tr><th>'+esc(t('Harness', 'Klient'))+'</th><th>'+esc(t('Project', 'Projekt'))+'</th><th>'+esc(t('State', 'Stav'))+'</th></tr>'+d.live.sessions.map(x=>'<tr><td>'+esc(x.harness)+'</td><td>'+esc(x.project)+'</td><td>'+esc(x.state)+'</td></tr>').join('')+'</table><div class="small muted">'+esc(d.live.sessions.length)+t(' running of ', ' běží z ')+esc(d.live.sessions_total)+t(' · scanned ', ' · kontrola ')+esc(d.live.generated_at||t('unknown', 'neznámé'))+'</div>';}
  const sw=document.getElementById('sweep-body');
  if(!d.sweep){sw.className='card muted small';sw.textContent=t('No sweep run on disk.', 'Žádný běh testů nebyl zaznamenán.');}
  else{sw.className='card small';
    const inflight=Math.max(0,(d.sweep.started||0)-d.sweep.done);
    sw.innerHTML=(d.sweep.active?'<b>'+esc(t('running','probíhá'))+'</b> · ':(d.sweep.complete?t('finished · ', 'hotovo · '):t('last run · ', 'poslední běh · ')))+esc(d.sweep.done)+t(' suite(s) done', ' dokončených sad')
      +(inflight?' · '+esc(inflight)+t(' in flight', ' běží'):'')
      +(d.sweep.failed?' · <span class="stale">'+esc(d.sweep.failed)+esc(t(' failed',' selhalo'))+'</span>':'')
      +(d.sweep.last?t(' · newest ', ' · poslední ')+esc(d.sweep.last)+' '+ago(d.sweep.last_age_seconds)+t(' ago',' zpět'):'')
      +' <span class="muted">('+esc(d.sweep.run)+')</span>';}
  const l=document.getElementById('live-body');
  if(!d.live){l.className='card muted small';l.textContent=t('Live-status scan disabled or unavailable.', 'Přehled relací je vypnutý nebo nedostupný.');}
  else{l.className='card small';l.innerHTML=esc(d.live.sessions_active)+t(' active of ', ' aktivních z ')+esc(d.live.sessions_total)+t(' sessions · harnesses: ', ' relací · klienti: ')+d.live.harnesses.map(h=>esc(h.id)+(h.available?'':t(' (absent)', ' (chybí)'))).join(', ')+(d.live.spend&&d.live.spend.today?t(' · spend today: ', ' · dnešní spotřeba: ')+esc(d.live.spend.today.entries)+t(' project(s)', ' projektů')+(d.live.spend.today.total!=null?', '+esc(d.live.spend.today.total.toLocaleString())+t(' tokens', ' tokenů'):''):'');}
  const g=document.getElementById('degraded');
  if(d.degraded&&d.degraded.length){g.hidden=false;document.getElementById('degraded-body').innerHTML=d.degraded.map(x=>esc(typeof x==='string'?x:((x&&x.source?x.source+': ':'')+((x&&x.reason)||JSON.stringify(x))))).join('<br>');}else{g.hidden=true;}
}
async function poll(){
  const st=document.getElementById('status');
  try{const res=await fetch('/data.json',{cache:'no-store'});if(!res.ok)throw new Error(res.status);
    lastData=await res.json();render(lastData);lastOk=new Date();st.className='small';st.textContent=ui.t('Last refresh', 'Poslední aktualizace')+' '+lastOk.toLocaleTimeString(document.documentElement.lang);}
  catch(e){st.className='small stale';st.textContent=lastOk?ui.t('Stale since', 'Server nedostupný od')+' '+lastOk.toLocaleTimeString(document.documentElement.lang):ui.t('Server offline', 'Server nedostupný');}
}
poll();setInterval(poll,POLL_MS);
</script></body></html>`;
}


// D4 — the one write surface. It refuses more than it accepts: loopback only
// (the server binds nowhere else), a 4 KB cap read as it streams, JSON only, a
// non-empty answer, a token/ref that matches the LIVE block, and 409 when
// nothing is pending — the page must not be able to manufacture a decision
// nobody asked for. On success it appends exactly one line to one gitignored
// file and writes nothing else, ever.
function handleAnswer(req, res, a) {
  const send = (code, obj) => { res.writeHead(code, { 'content-type': 'application/json', 'cache-control': 'no-store' }); res.end(JSON.stringify(obj)); };

  // CSRF / DNS-REBINDING GUARDS. "Loopback only" is NOT a guard against the
  // browser: any page the operator has open can POST to 127.0.0.1, and a
  // `content-type: text/plain` body (CORS-safelisted, no preflight — also a
  // plain <form enctype="text/plain">) reaches this handler cross-site. Code
  // review proved it: 200 and a recorded answer from `Origin: https://evil…`.
  // Four checks, none of which the page's own fetch can fail:
  //   1. content-type must be application/json (a safelisted type cannot be)
  //   2. Origin, when sent, must be this very server
  //   3. Sec-Fetch-Site, when sent, must be same-origin
  //   4. Host must be loopback — a rebound DNS name is not this server
  const hdr = (n) => { const v = req.headers[n]; return Array.isArray(v) ? v[0] : (v || ''); };
  const ctype = hdr('content-type').split(';')[0].trim().toLowerCase();
  if (ctype !== 'application/json') return send(415, { error: `content-type must be application/json, got ${ctype || '(none)'}` });
  const hostOk = (h) => /^(127\.0\.0\.1|localhost|\[::1\])(:\d+)?$/i.test(h);
  const host = hdr('host');
  if (!hostOk(host)) return send(403, { error: `Host ${host || '(none)'} is not loopback — refusing (DNS rebinding)` });
  const origin = hdr('origin');
  if (origin) {
    let oh = '';
    try { oh = new URL(origin).host; } catch { oh = 'x'; }
    if (!hostOk(oh)) return send(403, { error: `cross-site request from ${origin} refused` });
  }
  const sfs = hdr('sec-fetch-site').toLowerCase();
  if (sfs && sfs !== 'same-origin' && sfs !== 'none') return send(403, { error: `Sec-Fetch-Site ${sfs} refused` });

  let size = 0; const chunks = [];
  let aborted = false;
  req.on('data', (c) => {
    if (aborted) return;
    size += c.length;
    if (size > ANSWER_MAX_BYTES) { aborted = true; send(400, { error: `answer body exceeds ${ANSWER_MAX_BYTES} bytes` }); req.destroy(); return; }
    chunks.push(c);
  });
  req.on('end', () => {
    if (aborted) return;
    let body;
    try { body = JSON.parse(Buffer.concat(chunks).toString('utf8')); } catch { return send(400, { error: 'body must be JSON' }); }
    if (!body || typeof body !== 'object') return send(400, { error: 'body must be a JSON object' });
    if (typeof body.answer !== 'string') return send(400, { error: `answer must be a string, got ${Array.isArray(body.answer) ? 'array' : typeof body.answer}` });
    const answer = sanitizeAnswer(body.answer);
    if (!answer) return send(400, { error: 'answer must be a non-empty string' });
    const w = readWaiting(a.state).waiting;
    if (!w) return send(409, { error: 'nothing waits on you — the dashboard cannot record a decision nobody asked for' });
    const token = typeof body.token === 'string' ? body.token : null;
    const ref = typeof body.ref === 'string' ? body.ref : null;
    if (token && w.token && token !== w.token) return send(400, { error: `token ${token} does not match the pending decision` });
    if (ref && w.ref && ref !== w.ref) return send(400, { error: `ref ${ref} does not match the pending decision` });
    // A record with no token can never be polled back (readLocalAnswers requires
    // a string token), so accepting it would tell the operator "recorded" and
    // then lose the decision in silence. Refuse instead — validation round 2.
    const finalToken = token || w.token || null;
    if (!finalToken) return send(409, { error: 'this pending decision carries no [HITL-n] token, so an answer could not be routed back to the loop — answer it in the terminal' });
    const rec = { v: 1, ts: new Date().toISOString(), token: finalToken, ref: ref || w.ref || null, answer, source: 'local-dashboard' };
    try {
      fs.mkdirSync(path.dirname(a.answers), { recursive: true });
      fs.appendFileSync(a.answers, `${JSON.stringify(rec)}\n`);
    } catch (e) {
      return send(500, { error: `could not record the answer: ${(e && e.code) || 'write failed'}` });
    }
    send(200, { recorded: rec });
  });
  req.on('error', () => { if (!aborted) send(400, { error: 'request failed' }); });
}

// Read-only link target of the intake items: the text of a document the current intake snapshot
// lists, nothing else. Loopback Host only (the same DNS-rebinding guard as /answer).
function handleIntakeDoc(req, res, queue, key) {
  const send = (code, text) => { res.writeHead(code, { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff', 'content-security-policy': "default-src 'none'" }); res.end(text); };
  if ((req.method || 'GET').toUpperCase() !== 'GET') return send(405, 'GET only\n');
  const host = String(req.headers.host || '');
  if (!/^(127\.0\.0\.1|localhost|\[::1\])(:\d+)?$/i.test(host)) return send(403, `Host ${host || '(none)'} is not loopback\n`);
  const doc = queue.doc(key);
  if (!doc) return send(404, 'not a listed intake document\n');
  send(200, doc.text);
}

// --- stop request ---------------------------------------------------------------
// A file in this checkout, not an HTTP request: a web page cannot write it, nor can another user who only
// reaches the loopback port. Whoever can write here can normally change this script too, and gains no more
// than a stop. The server accepts a request by removing the file.
const stopRequest = pid => path.join(ROOT, 'docs/ai/live', `stop-${pid}`);
const takeStopRequest = () => { try { fs.unlinkSync(stopRequest(process.pid)); return true; } catch { return false; } };
const STOP_POLL_MS = 500;
const STOP_TAKE_MS = 30_000;    // the live-status scan can block the server for LIVE_SPAWN_TIMEOUT_MS
const STOP_EXIT_MS = 15_000;    // the server gives its agents 8 s

async function requestStop(pid) {
  const file = stopRequest(pid);
  const fail = text => { process.stderr.write(`aai-live-serve: ${text}\n`); return 1; };
  if (!processAlive(pid)) return fail(`no process ${pid} is running`);
  const until = async (met, ms) => {
    const end = Date.now() + ms;
    while (!met() && Date.now() < end) await new Promise(done => setTimeout(done, 100));
    return met();
  };
  let mine = false;
  try {
    fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
    try { fs.writeFileSync(file, '', { flag: 'wx', mode: 0o600 }); mine = true; }
    catch (e) { if (e.code !== 'EEXIST') throw e; } // the request of another caller serves this one too
    const taken = () => !fs.existsSync(file);
    await until(() => taken() || !processAlive(pid), STOP_TAKE_MS);
    if (!taken()) return fail(`process ${pid} ${processAlive(pid) ? 'did not take' : 'ended without taking'} the stop request; agents it started may still run`);
    if (!await until(() => !processAlive(pid), STOP_EXIT_MS)) return fail(`the server ${pid} took the stop request but did not exit`);
    process.stdout.write(`the server ${pid} has stopped\n`);
    return 0;
  } catch (e) {
    return fail(`could not ask process ${pid} to stop: ${(e && e.code) || e}`);
  } finally {
    if (mine) try { fs.rmSync(file, { force: true }); } catch { /* the server removes it at its next start with this pid */ }
  }
}

async function main() {
  const a = parseArgs(process.argv.slice(2));
  if (a.help) { process.stdout.write('usage: node .aai/scripts/aai-live-serve.mjs [--port 7331] [--host 127.0.0.1] [--heartbeat-dir <dir>] [--state <STATE.yaml>] [--answers <path>] [--results-dir <dir>] [--live-status-script <p>] [--no-live-status] [--live-status-interval <s>]\n       node .aai/scripts/aai-live-serve.mjs --stop <pid>\n'); process.exit(0); }
  if (a.stop) process.exit(await requestStop(a.stop));
  refuseUnlessLoopback(a.host);
  const capability = crypto.randomBytes(32).toString('hex');
  const panelScripts = new Map([
    ['/project-panel.js', 'live-project-panel.js'],
    ['/panel-preferences.js', 'live-panel-preferences.js'],
  ].map(([route, file]) => [route, fs.readFileSync(new URL('./lib/' + file, import.meta.url))]));
  if (a.liveStatus) sweepLiveCaches();
  const children = new Set();
  const queue = createIntakeQueue({ root: ROOT, intervalSeconds: a.liveInterval, readPrs: a.liveStatus });
  const handleProject = projectRoutes({ root: fs.realpathSync(ROOT), port: a.port, capability, children,
    getWaiting: target => readWaiting(target === ROOT ? a.state : path.join(target, 'docs/ai/STATE.yaml')).waiting });

  const srv = http.createServer((req, res) => {
    const url = (req.url || '/').split('?')[0];
    if (url === '/data.json') {
      let body; try { body = JSON.stringify(buildData(a, queue)); } catch (e) { res.writeHead(500, { 'content-type': 'application/json' }); res.end(JSON.stringify({ error: String(e && e.message) })); return; }
      res.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'no-store' }); res.end(body); return;
    }
    if (url === '/answer' && (req.method || 'GET').toUpperCase() === 'POST') { return handleAnswer(req, res, a); }
    if (url === '/project' || url.startsWith('/project/')) {
      void handleProject(req, res, url); return;
    }
    if (url === '/project-panel.css') {
      const file = new URL('./lib/live-control.css', import.meta.url);
      if (!fs.existsSync(file)) { res.writeHead(404); res.end(); return; }
      res.writeHead(200, { 'content-type': 'text/css; charset=utf-8', 'cache-control': 'no-store' });
      res.end(fs.readFileSync(file)); return;
    }
    if (panelScripts.has(url)) {
      res.writeHead(200, { 'content-type': 'text/javascript; charset=utf-8', 'cache-control': 'no-store' });
      res.end(panelScripts.get(url)); return;
    }
    const intakeDoc = /^\/intake-doc\/([0-9a-f]{16})$/.exec(url);
    if (intakeDoc) { handleIntakeDoc(req, res, queue, intakeDoc[1]); return; }
    if (url === '/') {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store',
        'content-security-policy': "frame-ancestors 'none'" });
      res.end(page(capability)); return;
    }
    res.writeHead(404, { 'content-type': 'text/plain' }); res.end('not found\n');
  });
  srv.on('error', (e) => {
    if (e && e.code === 'EADDRINUSE') { process.stderr.write(`aai-live-serve: port ${a.port} is busy — pick another with --port\n`); process.exit(1); }
    process.stderr.write(`aai-live-serve: ${e && e.message}\n`); process.exit(1);
  });
  let stopping = false;
  const stop = async () => {
    if (stopping) return;
    stopping = true;
    const limit = ms => new Promise(done => setTimeout(done, ms));
    const closed = Promise.race([new Promise(done => srv.close(done)), limit(1500)]);
    await Promise.race([shutDownRuns(children), limit(8000)]);
    await closed;
    process.exit(0);
  };
  for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.on(signal, () => { void stop(); });
  // A closed terminal or log pipe fails every later write; that must not end the server before its agents.
  for (const stream of [process.stdout, process.stderr]) stream.on('error', () => {});
  takeStopRequest(); // one left for an earlier process with this pid
  setInterval(() => { if (takeStopRequest()) void stop(); }, STOP_POLL_MS).unref();
  srv.listen(a.port, a.host, () => { const shown = a.host === '::1' ? '[::1]' : a.host; process.stdout.write(`http://${shown}:${a.port}/\n`); });
}

await main();
