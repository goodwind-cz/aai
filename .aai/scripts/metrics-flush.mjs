#!/usr/bin/env node
// metrics-flush.mjs — deterministic METRICS_FLUSH (CHANGE-0009 D4-D6).
//
// Implements .aai/METRICS_FLUSH.prompt.md 1:1 as a STANDALONE multi-file
// transaction (deliberately NOT a state.mjs subcommand — state.mjs is a
// closed-contract single-file mutator; flush spans METRICS.jsonl + STATE +
// EVENTS + ephemeral files with its own partial-failure states):
//   - criteria gates (PASS verdict naming the ref, review pass/waived when
//     required, >=1 agent_run, not already in the ledger);
//   - human review time from LOOP_TICKS `human_resume` lines (ceil minutes;
//     a non-null STATE `reviews` value wins);
//   - cost via the SHARED PRICING lookup_rules resolver (lib/pricing.mjs):
//     strip one trailing bracket suffix -> aliases -> exact -> longest-prefix
//     -> unknown; cost only when BOTH tokens are present; null tokens keep
//     cost null and emit ONE VISIBLE WARNING line per run (never aggregated);
//   - timing fidelity: started/ended ISO-parseable, duration == delta (±1s),
//     not >300s future — else duration_seconds null, NEVER estimated;
//   - STATE cleanup is SURGICAL LINE EDITS ONLY via lib/state-engine.mjs —
//     remove the flushed metrics.work_items entry lines, remove done
//     active_work_items items, remove `metrics:` when it empties; never a
//     whole-file YAML re-serialization, so the commented schema header and all
//     untouched lines survive byte-identical by construction (mechanically
//     closes manual-flush mistake #1);
//   - ledger entries are built exclusively from strings/numbers/nulls read off
//     lines — no Date object can ever reach the ledger (closes mistake #2);
//     a guard asserts JSON.parse(JSON.stringify(entry)) deep-equals entry;
//   - truth-scoring (SPEC-0032-spec-truth-scoring / RES-0001 P3): every new entry
//     carries `strategy` (implementation_strategy.selected off STATE; null
//     when undecided/absent) and `reliability{validation_fails, review_fails,
//     remediation_runs, first_pass_clean}` derived ONLY from the recorded
//     runs (spec rules R1-R6): remediation count is structural (role contains
//     "remediation"), fail counts require the recorded "VERDICT: FAIL" marker
//     in the run note — never estimated, events are not a derivation source;
//   - ORDERING (mandatory): build + pre-validate EVERYTHING in memory first
//     (the mutated STATE must pass the check-state structural invariants),
//     then append the ledger line(s), then commit STATE via the engine's
//     atomic tmp+rename with the concurrency recheck, then ephemeral cleanup.
//     Ledger-before-reset: a crash between ledger append and STATE commit
//     leaves STATE original;
//   - IDEMPOTENT RESUME (run-level): a ref already IN the ledger whose STATE
//     metrics entry holds ONLY runs the ledger already holds (identity role,
//     model_id, started_utc, ended_utc, counted as a multiset) is an
//     interrupted flush -> cleanup-only pass (no second append, no duplicate
//     ledger line). Runs the ledger lacks (a reopened ride) are fresh: they
//     pass the same gates and land as ONE new continuation line holding just
//     those runs, marked `flush_segment: <n>`; if a gate refuses, they stay in
//     STATE untouched (SKIP names them);
//   - full reset (prompt 5d, STATE_FALLBACK.md flush-reset defaults) when NO
//     active work remains; partial-flush reset (5d2, SPEC-0013 H5) resets the
//     verdict blocks with FLUSH-provenance notes (never reset-block's
//     remediation marker) and nulls the leaked fields;
//   - ephemeral cleanup (6a-d) only on full reset; the protected set is a
//     hard constant (PROTECTED below);
//   - after the STATE commit the script runs check-state.mjs and reports its
//     verdict; a red check-state after commit is exit 1 with the pre-flush
//     STATE content saved to <state>.pre-flush-<ts> for recovery.
//
// Flags: --state/--metrics/--ticks/--pricing <path> (fixture injection),
// --events <path> (SPEC-0054/CHANGE-0038: flush never EMITS close-lifecycle
// events — close-work-item.mjs owns doc_lifecycle/work_item_closed — but
// metrics-flush-strands-completed-refs/SPEC-0068-spec-metrics-flush-sweep
// READS this path under --sweep, and --retire both READS and APPENDS to it),
// --ref <id> (restrict),
// --dry-run (print the full plan JSON, write nothing), --sweep (OPT-IN:
// additionally flush every stranded metrics.work_items entry that carries
// DURABLE completion provenance — a committed work_item_closed event for the
// EXACT ref in EVENTS.jsonl AND active_work_items[ref].status==='done';
// fail-closed otherwise, reported, never fabricated — see D1 below and the
// spec), --now <ISO> (test-only clock pin; env AAI_FLUSH_NOW equivalent).
// AAI_FLUSH_INJECT_CRASH=after-ledger is a test-only fault hook.
//
// --retire <ref> [--reason "<text>"] (SPEC-0075-spec-retire-stranded-
// nonworkitem-metric): the sanctioned exit for a metrics.work_items entry that
// is legitimately NOT a work item and would otherwise SKIP forever (satisfies
// neither flushability predicate). Structurally DISJOINT from the flush loop —
// when set, main() branches to handleRetire() and never touches the default
// path, so the no---retire behavior is byte-unchanged by construction. It is
// FAIL-CLOSED: it REFUSES (exit 1, nothing written) any ref that WOULD flush by
// EITHER existing predicate — the default (last_validation.status===pass naming
// the ref) OR the sweep (a committed work_item_closed event for the ref in
// EVENTS.jsonl, checked UNCONDITIONALLY), and any ref absent from
// metrics.work_items. On a genuinely-stranded ref it appends ONE durable
// metric_retired event (v/ts/actor/event/ref/payload{reason, discarded_runs:
// compact {role, model_id, duration_seconds} per run — telemetry preserved,
// not silently deleted}) to EVENTS.jsonl via a direct fs.appendFileSync
// (mirroring this script's own ledger-append idiom; NOT append-event.mjs),
// THEN removes the entry from STATE (ledger-before-STATE ordering). --dry-run
// --retire prints the plan and writes nothing, but STILL refuses a flushable
// ref (never a truth-gate bypass). --reason defaults to null when omitted.
//
// --release <ref> [--reason "<text>"]: the sanctioned exit for the mirror-image
// case — a work item whose close ceremony ran (committed work_item_closed event
// AND active_work_items[ref].status done) but which has NO flushable telemetry
// (no metrics.work_items row, or a row carrying zero agent_runs). Without it
// such a ref wedges rule 4b forever: the flush never lists it, the sweep skips
// it, and --retire refuses it. Structurally DISJOINT from the flush loop
// (handleRelease; the no---release behavior is byte-unchanged by construction)
// and FAIL-CLOSED: it REFUSES (exit 1, nothing written) a ref without the close
// event (or one superseded by a later re-open from done), a ref whose work item
// is not done, a ref whose row carries runs, and a ref a fail verdict names
// (last_validation or code_review.scope_ref_id: an incomplete close) — a dry
// run refuses exactly the same. A last_validation pass naming a zero-run ref
// does NOT block it: the default gate never flushes a zero-run ref. With other
// work in flight only the verdict blocks that name the released ref are reset. It builds NO ledger entry (METRICS.jsonl is never
// opened): the absence is recorded as ONE work_item_released event carrying
// telemetry "absent", never as zeroes. Events-before-STATE, like --retire.
// --ref <id> naming a ref absent from metrics.work_items is an exit 1 refusal
// (it used to be an empty exit 0), pointing at --release.
//
// --recover-archives [--archive <file-or-dir>]... [--dry-run] (recover-archived-state-runs):
// the sanctioned way to put role runs that only ARCHIVED STATE copies still hold
// (docs/ai/archive/**, reports, checkpoints) into METRICS.jsonl. Structurally
// DISJOINT from the flush loop (handleRecoverArchives, entered right after
// parseArgs); --state is READ ONLY (focus skip, live runs win), STATE, EVENTS and
// LOOP_TICKS are never written. Runs are keyed (ref, role, started_utc), the
// first-sorted copy wins; a run whose ref already holds that role and started_utc
// in the ledger is held and never written again, so a second run appends nothing.
// One line per ref goes through buildEntry, then verdict, verdict_basis, strategy
// and reliability.verdict_after_last_implementer are null (never a PASS) and a
// `reconstructed` object {source, reason, recovered_utc} closes the line. The
// current_focus ref is skipped. Exit 0 recovered / nothing / dry-run, 1 --state
// absent or round-trip guard, 2 usage.
// --include-focus (archive-ledger-check): the ride of --state has ended and its STATE
// is being archived (merge-cleanup archive-runtime, the worktree cleanup), so its
// focus ref is NOT skipped and --archive may name the --state file itself.
// --held-in <file> (repeatable, archive-ledger-check): another ledger whose runs also
// count as held (the main checkout's, when --metrics is a ride worktree's), so a run
// either ledger already holds is never written; a continuation segment counts the
// larger of the ledgers' line counts.
//
// Exit codes: 0 flushed / nothing to flush / retired / released (or dry-run plan
// printed), 1 integrity refusal / post-commit check failure / retire or release
// refused (would flush, or ref absent) / --ref not a candidate — original
// preserved or the recovery file named, 2 usage.

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

// Best-effort overview refresh after a REAL flush (PR #163 Codex P2): the
// rule-4b late-flush path lands ledger entries after close-work-item's regen,
// so token totals on the overview would stay stale until the next close.
// Mirrors close-work-item's helper: swallow everything, never affect exit 0.
function regenerateOverviewBestEffort() {
  try {
    const gen = path.join(SCRIPT_DIR, 'generate-overview.mjs');
    if (!fs.existsSync(gen)) return;
    spawnSync(process.execPath, [gen], { stdio: 'ignore' });
  } catch (err) {
    process.stderr.write(`metrics-flush: INFO overview regen skipped (best-effort, non-fatal): ${err.message}\n`);
  }
}

import { fileURLToPath } from 'node:url';
import { splitLines, duplicateKeys, inlineChildConflicts } from './lib/state-core.mjs';
import {
  setEngineFailPrefix, findBlock, editBlock, setField, scalarLine, textFieldLines,
  nullFieldIfPresent, readScalar, unquoteScalar, indentOf, writeState, bumpUpdatedAt, yq,
} from './lib/state-engine.mjs';
import { runCostUsd, blendedCostUsd } from './lib/pricing.mjs';
import { loadCostPricing } from './lib/project-config.mjs';
import { USAGE_NOTE_RE } from './lib/usage-note.mjs';
import { flowOf, readFlowEvents } from './lib/flow-metrics.mjs';
// ONE grammar, every consumer (operator-waiver-unblocks-pr, bot review
// PR #303 F-2): a validation waiver lives in STATE `last_validation.notes`,
// which THIS script overwrites on every reset — so before the reset it is
// copied into the LEDGER, the only durable home the factory report can read.
import { readValidationBlock, parseWaiver, refMatchesScope, formatWaiver, formatArchive } from './validation-waiver.mjs';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { isMetricsFlushRecord } from './lib/metrics-flush-record.mjs';
// spec-recheck-verdict-binding D6: the check_binding block follows the flush of the ref it names.
import { clearCheckBinding, removeCheckBinding } from './lib/check-binding.mjs';
import { committedBytes } from './lib/git-blob.mjs';

setEngineFailPrefix('metrics-flush');

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const ISO_RE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?Z$/;
const FUTURE_SLACK_MS = 300 * 1000;
// The ephemeral-cleanup protected set (prompt 6d) — a HARD constant. Dotfile
// keepers (`.gitkeep` and any other dot-basename) are protected as a CLASS in
// the rm guard below: they are TRACKED placeholder files the gitignore
// carve-outs depend on, never ephemeral output (ISSUE-0007 bundled nit — the
// >7d tdd sweep deleted docs/ai/tdd/.gitkeep).
const PROTECTED = new Set(['METRICS.jsonl', 'decisions.jsonl', 'STATE.yaml', 'published']);

function fail(msg, code = 2) {
  console.error(`metrics-flush: ${msg}`);
  exit(code);
}

// git user.email -> a sanitized actor slug, mirroring append-event.mjs's own
// actorSlug() fallback semantics ("unknown" on any failure). Used only by the
// --retire audit event; spawnSync is already imported (no new dependency).
function actorSlug() {
  try {
    const r = spawnSync('git', ['config', 'user.email'], { encoding: 'utf8' });
    if (r.status !== 0 || typeof r.stdout !== 'string') return 'unknown';
    return r.stdout.trim().toLowerCase().replace(/[^a-z0-9._-]+/g, '_') || 'unknown';
  } catch {
    return 'unknown';
  }
}

// --- argv -----------------------------------------------------------------------

function parseArgs(argv) {
  const opts = {
    state: 'docs/ai/STATE.yaml',
    metrics: 'docs/ai/METRICS.jsonl',
    ticks: 'docs/ai/LOOP_TICKS.jsonl',
    pricing: '.aai/system/PRICING.yaml',
    events: 'docs/ai/EVENTS.jsonl',
    ref: null,
    dryRun: false,
    sweep: false,
    retire: null,
    release: null,
    reason: null,
    recoverArchives: false,
    includeFocus: false,
    archive: [],
    heldIn: [],
    now: process.env.AAI_FLUSH_NOW ?? null,
  };
  const valueFlags = { '--state': 'state', '--metrics': 'metrics', '--ticks': 'ticks', '--pricing': 'pricing', '--events': 'events', '--ref': 'ref', '--retire': 'retire', '--release': 'release', '--reason': 'reason', '--now': 'now' };
  for (let i = 2; i < argv.length; i += 1) {
    const tok = argv[i];
    if (tok === '--dry-run') { opts.dryRun = true; continue; }
    if (tok === '--sweep') { opts.sweep = true; continue; }
    if (tok === '--recover-archives') { opts.recoverArchives = true; continue; }
    if (tok === '--include-focus') { opts.includeFocus = true; continue; }
    if (tok === '--archive' || tok === '--held-in') {
      const v = argv[i + 1];
      if (v === undefined || v.startsWith('--')) fail(`${tok} requires a value`);
      opts[tok === '--archive' ? 'archive' : 'heldIn'].push(v);
      i += 1;
      continue;
    }
    if (tok in valueFlags) {
      const v = argv[i + 1];
      if (v === undefined || v.startsWith('--')) fail(`${tok} requires a value`);
      opts[valueFlags[tok]] = v;
      i += 1;
      continue;
    }
    fail(`unknown flag "${tok}" (valid: --state --metrics --ticks --pricing --events --ref --dry-run --sweep --retire --release --reason --recover-archives --archive --include-focus --held-in --now)`);
  }
  if (opts.archive.length > 0 && !opts.recoverArchives) {
    fail('--archive is only valid with --recover-archives');
  }
  if ((opts.includeFocus || opts.heldIn.length > 0) && !opts.recoverArchives) {
    fail('--include-focus and --held-in are only valid with --recover-archives');
  }
  if (opts.recoverArchives && (opts.ref !== null || opts.sweep || opts.retire !== null || opts.release !== null)) {
    fail('--recover-archives is mutually exclusive with --ref, --sweep, --retire and --release (it selects nothing by ref)');
  }
  if (opts.release !== null && opts.retire !== null) {
    fail('--release and --retire are mutually exclusive (release: closed work item with no flushable telemetry; retire: a metrics entry that is not a work item)');
  }
  if (opts.release !== null && (opts.ref !== null || opts.sweep)) {
    fail('--release is mutually exclusive with --ref and --sweep (it acts on the one named ref only; --ref and --sweep select flush candidates)');
  }
  if (opts.now !== null && (!ISO_RE.test(opts.now) || Number.isNaN(Date.parse(opts.now)))) {
    fail(`--now "${opts.now}" is not an ISO-8601 UTC timestamp`);
  }
  return opts;
}

// --- STATE read layer (line engine, no YAML lib) -----------------------------------

function scalarOrNull(v) {
  if (v === undefined || v === null) return null;
  const s = unquoteScalar(String(v).trim());
  return s === '' || s === 'null' ? null : s;
}

function asNumber(v) {
  if (v === null) return null;
  return /^-?\d+(\.\d+)?$/.test(v) ? Number(v) : v;
}

// Parse the metrics.work_items entries: [{ ref, start, end, intake, reviews, runs }]
// where runs = [{ fields..., _order }] read verbatim off the lines.
function parseMetricsEntries(lines) {
  const b = findBlock(lines, 'metrics');
  if (!b) return { block: null, entries: [] };
  const entries = [];
  let i = b.start + 1;
  while (i < b.end) {
    const m = lines[i].match(/^ {4}(\S.*?):\s*$/);
    if (!m) { i += 1; continue; }
    const ref = m[1];
    let end = b.end;
    for (let j = i + 1; j < b.end; j += 1) {
      const l = lines[j];
      if (l.trim() === '' || l.trim().startsWith('#')) continue;
      if (indentOf(l) < 6) { end = j; break; }
    }
    // Trim trailing blank lines out of the removable span (keep separators).
    let trimmed = end;
    while (trimmed > i + 1 && lines[trimmed - 1].trim() === '') trimmed -= 1;
    const entry = { ref, start: i, end: trimmed, intake: null, reviews: null, validation: null, runs: [] };
    let run = null;
    // telemetry-fields-not-prose D7/D6 source 1: `validation:` is a SIBLING
    // block of `human_time_minutes:`/`agent_runs:` (indent 6) carrying
    // `status`/`at` scalars (indent 8) — tracked the same way run-boundary
    // detection already scopes `- role:` fields, so a ref's own status/at
    // pair can never be confused with another ref's or with intake/reviews.
    let inValidation = false;
    for (let j = i + 1; j < trimmed; j += 1) {
      const l = lines[j];
      if (indentOf(l) === 6) inValidation = /^ {6}validation:\s*$/.test(l);
      let mm = l.match(/^ {8}intake:\s*(.*)$/);
      if (mm) { entry.intake = asNumber(scalarOrNull(mm[1])); continue; }
      mm = l.match(/^ {8}reviews:\s*(.*)$/);
      if (mm) { entry.reviews = asNumber(scalarOrNull(mm[1])); continue; }
      if (inValidation) {
        mm = l.match(/^ {8}status:\s*(.*)$/);
        if (mm) { entry.validation = entry.validation || {}; entry.validation.status = scalarOrNull(mm[1]); continue; }
        mm = l.match(/^ {8}at:\s*(.*)$/);
        if (mm) { entry.validation = entry.validation || {}; entry.validation.at = scalarOrNull(mm[1]); continue; }
      }
      mm = l.match(/^ {8}- role:\s*(.*)$/);
      if (mm) { run = { role: scalarOrNull(mm[1]) }; entry.runs.push(run); continue; }
      if (!run) continue;
      mm = l.match(/^ {10}([\w-]+):\s*(.*)$/);
      if (!mm) {
        // `>-` note continuation lines (folded scalar: join with a space).
        if (/^ {12}\S/.test(l) && typeof run.note === 'string') {
          run.note = run.note === '' ? l.trim() : `${run.note} ${l.trim()}`;
        }
        continue;
      }
      const key = mm[1];
      const rawV = mm[2].trim();
      if (key === 'note' && /^[|>]/.test(rawV)) { run.note = ''; continue; }
      const v = scalarOrNull(rawV);
      run[key] = ['duration_seconds', 'tokens_in', 'tokens_out', 'cost_usd', 'tdd_tests', 'tokens_total', 'cache_read_tokens', 'cache_creation_tokens'].includes(key) ? asNumber(v) : v;
    }
    entries.push(entry);
    i = end;
  }
  return { block: b, entries };
}

// Parse active_work_items into [{ ref_id, status, start, end }] with spans.
function parseWorkItems(lines) {
  const b = findBlock(lines, 'active_work_items');
  if (!b) return { block: null, items: [] };
  const items = [];
  let cur = null;
  for (let i = b.start + 1; i < b.end; i += 1) {
    const l = lines[i];
    if (/^ {2}- /.test(l)) {
      if (cur) cur.end = i;
      cur = { start: i, end: b.end, ref_id: null, status: null };
      items.push(cur);
    }
    if (!cur) continue;
    const m = l.match(/^(?: {2}- | {4})([\w-]+):\s*(.*)$/);
    if (m && indentOf(l) <= 4) {
      if (m[1] === 'ref_id') cur.ref_id = scalarOrNull(m[2]);
      if (m[1] === 'status') cur.status = scalarOrNull(m[2]);
    }
  }
  if (cur) {
    let e = b.end;
    while (e > cur.start + 1 && lines[e - 1].trim() === '') e -= 1;
    cur.end = e;
  }
  return { block: b, items };
}

function refMatches(vref, ref) {
  if (vref == null || ref == null) return false;
  return vref === ref || String(vref).split('/').includes(ref);
}

// --- ledger / ticks / doc probes ----------------------------------------------------

function ledgerRefs(metricsPath) {
  return new Set(ledgerRunCounts(metricsPath).keys());
}

// Run identity (flush-drops-reopened-runs D1): the tuple buildEntry writes for a
// run, projected the same way for a STATE run and for the ledger run written
// from it, so the two always compare equal.
function runIdentity(r) {
  return JSON.stringify([
    r?.role,
    r?.model_id ?? 'unknown',
    typeof r?.started_utc === 'string' ? r.started_utc : null,
    typeof r?.ended_utc === 'string' ? r.ended_utc : null,
  ]);
}

// Per ref with a summary line: how many summary lines it has and a multiset of
// the run identities those lines hold. Keyed on the exact ref_id.
function ledgerRunCounts(metricsPath) {
  const byRef = new Map();
  if (!fs.existsSync(metricsPath)) return byRef;
  for (const line of fs.readFileSync(metricsPath, 'utf8').split(/\r?\n/)) {
    const t = line.trim();
    if (t === '' || t.startsWith('#')) continue;
    try {
      const o = JSON.parse(t);
      if (!isMetricsFlushRecord(o)) continue;
      let rec = byRef.get(o.ref_id);
      if (!rec) { rec = { lines: 0, counts: new Map() }; byRef.set(o.ref_id, rec); }
      rec.lines += 1;
      for (const r of Array.isArray(o.agent_runs) ? o.agent_runs : []) {
        const k = runIdentity(r);
        rec.counts.set(k, (rec.counts.get(k) ?? 0) + 1);
      }
    } catch { /* best-effort matching probe */ }
  }
  return byRef;
}

// The STATE runs the ledger does not hold yet: each run uses up one count of
// its identity (a copy of the multiset), every other run is fresh. Order kept.
function freshRuns(runs, counts) {
  const left = new Map(counts);
  const fresh = [];
  for (const r of runs) {
    const k = runIdentity(r);
    const n = left.get(k) ?? 0;
    if (n > 0) left.set(k, n - 1); else fresh.push(r);
  }
  return fresh;
}

// metrics-flush-strands-completed-refs (--sweep, D1/D2): the set of refs with
// a committed `work_item_closed` event in EVENTS.jsonl — the SAME predicate
// close-work-item.mjs:hasWorkItemClosed uses (exact ref match). READ-ONLY:
// called only when opts.sweep; never creates the file; empty Set when absent
// (fail-closed, not a crash).
function closedRefs(eventsPath) {
  const refs = new Set();
  if (!fs.existsSync(eventsPath)) return refs;
  for (const line of fs.readFileSync(eventsPath, 'utf8').split(/\r?\n/)) {
    const t = line.trim();
    if (t === '' || t.startsWith('#')) continue;
    try {
      const o = JSON.parse(t);
      if (o && o.event === 'work_item_closed' && typeof o.ref === 'string') refs.add(o.ref);
    } catch { /* best-effort matching probe */ }
  }
  return refs;
}

// The close/re-open scan --release uses for ALL its provenance checks, with the
// dispatcher's exact-or-path-component ref semantics (refMatches, identical to
// orchestration-dispatch.mjs:refMatches): a close event the dispatcher accepted
// for the focus ref ("docs/issues/CHANGE-0001" for "CHANGE-0001") is therefore
// one --release accepts too, so the remedy dispatch prints can never refuse.
// closedRefs() above stays exact on purpose: it is the --sweep / --retire
// predicate and must match close-work-item.mjs:hasWorkItemClosed.
function scanCloseEvents(eventsPath, ref) {
  let lastClose = -1;
  let lastReopen = -1;
  let lastRelease = -1;
  if (!fs.existsSync(eventsPath)) return { lastClose, lastReopen, lastRelease };
  const evLines = fs.readFileSync(eventsPath, 'utf8').split(/\r?\n/);
  for (let i = 0; i < evLines.length; i += 1) {
    const t = evLines[i].trim();
    if (t === '' || t.startsWith('#')) continue;
    try {
      const o = JSON.parse(t);
      if (!refMatches(o.ref, ref)) continue;
      if (o.event === 'work_item_closed') lastClose = i;
      else if (o.event === 'doc_lifecycle' && o.payload && o.payload.from === 'done') lastReopen = i;
      else if (o.event === RELEASED_EVENT) lastRelease = i;
    } catch { /* best-effort matching probe */ }
  }
  return { lastClose, lastReopen, lastRelease };
}

// True when a work_item_released event for `ref` follows its last close: the
// release the close allowed has already been recorded.
function releasedSinceLastClose(eventsPath, ref) {
  const { lastClose, lastRelease } = scanCloseEvents(eventsPath, ref);
  return lastClose !== -1 && lastRelease > lastClose;
}

// True when a work_item_closed event matching `ref` (dispatcher semantics) exists.
function hasCloseEventFor(eventsPath, ref) {
  return scanCloseEvents(eventsPath, ref).lastClose !== -1;
}

// True when the LAST work_item_closed event for `ref` is followed by a later
// doc_lifecycle event whose payload.from is "done" (a re-open) — the same
// notion orchestration-dispatch.mjs calls close_event_superseded_by_reopen. A
// superseded close is not a close: the ceremony has to run again.
function closeSupersededByReopen(eventsPath, ref) {
  const { lastClose, lastReopen } = scanCloseEvents(eventsPath, ref);
  return lastClose !== -1 && lastReopen > lastClose;
}

// telemetry-fields-not-prose D6 source 3 / Spec-AC-08: the LATEST
// `validation_verdict` event for `ref` in EVENTS.jsonl — { status, ts } off
// `payload.status` and the event's own `ts`, or null when none exists.
// READ-ONLY and existence-guarded (never creates the file — the default-gate
// invariant TEST-012 pins) and tolerant of a missing or malformed line
// (skipped with one NOTE pushed to `warnings`, never a crash — M16 removes
// the try/catch to prove this arm is exercised). `ts` feeds BLOCKING-1's
// corroboration check below (eventContradictedByNewerFail) — it is NOT an
// admission signal by itself.
function latestValidationEvent(eventsPath, ref, warnings) {
  // --recover-archives builds its lines with no EVENTS source (eventsPath null);
  // Node 24 warns DEP0187 on fs.existsSync(null), so a non-string is no source.
  if (typeof eventsPath !== 'string' || !fs.existsSync(eventsPath)) return null;
  let latest = null;
  for (const line of fs.readFileSync(eventsPath, 'utf8').split(/\r?\n/)) {
    const t = line.trim();
    if (t === '' || t.startsWith('#')) continue;
    let o;
    try {
      o = JSON.parse(t);
    } catch {
      warnings.push(`NOTE malformed EVENTS.jsonl line skipped while resolving validation_verdict for ${ref}`);
      continue;
    }
    if (o && o.event === 'validation_verdict' && o.ref === ref
      && o.payload && typeof o.payload.status === 'string') {
      // last matching line in file order = latest (append-only).
      latest = { status: o.payload.status, ts: typeof o.ts === 'string' ? o.ts : null };
    }
  }
  return latest;
}

// telemetry-fields-not-prose BLOCKING-1 (post-review-2026-09-13T105322Z fix
// at cause): a `validation_verdict` event is a SNAPSHOT of what
// `last_validation.status` WAS at stamp time — it never changes after the
// fact (this is the N-4 lesson orchestration-dispatch.mjs:351-362 already
// states and withStaleAdvisory() already honours). D6 source 3 must not
// admit an event on its own say-so: it is corroborated ONLY when no NEWER
// fail for the same ref is recorded anywhere durable —
//   (i)   the D7 per-ref field (entry.validation.status === 'fail')
//   (ii)  last_validation, when it names this ref (vStatus === 'fail')
//   (iii) any agent_runs entry with role Validation carrying verdict: fail
//         (the field), falling back to the note marker whenever the field
//         does NOT decide it — absent, OR the explicit non-answer `none`
//         (review NON-BLOCKING-4 / finding 4, 20260913T114019Z: reliabilityOf's
//         field-first rule is right for reliability COUNTS, where `verdict:
//         none` legitimately means "not counted"; it is the wrong default
//         here, where `none` must never SILENCE a `VERDICT: FAIL` note and
//         manufacture corroboration for a stale pass). `verdict: fail` and
//         `verdict: pass` still win outright, exactly as reliabilityOf does.
// "Newer" means timestamped after the event's own `ts`, compared at
// whole-SECOND precision with a tie counting as newer (review NON-BLOCKING-3
// / finding 3: `state.mjs`'s `nowIso()` truncates to the second while
// `append-event.mjs` keeps milliseconds, so a STATE-stamped fail inside the
// event's own second must not read as older merely because its sub-second
// part was truncated away). A fail signal whose timestamp is missing or
// unparseable is treated as newer (fail-closed): ambiguity must never
// manufacture a PASS in the append-only ledger. The positive control — a
// genuinely stranded ref with a pass event and no fail anywhere — carries no
// fail signal at all, so this check is a no-op for it.
function eventContradictedByNewerFail(entry, ref, eventTs, vStatus, vRef, vRunAt) {
  const eventMs = typeof eventTs === 'string' && ISO_RE.test(eventTs) ? Date.parse(eventTs) : null;
  const eventSecMs = eventMs === null ? null : Math.floor(eventMs / 1000) * 1000;
  const isNewer = (tsRaw) => {
    if (eventSecMs === null) return true;
    if (typeof tsRaw !== 'string' || !ISO_RE.test(tsRaw)) return true;
    const ms = Date.parse(tsRaw);
    if (Number.isNaN(ms)) return true;
    const secMs = Math.floor(ms / 1000) * 1000;
    return secMs >= eventSecMs;
  };
  if (entry.validation && entry.validation.status === 'fail' && isNewer(entry.validation.at)) {
    return true;
  }
  if (vStatus === 'fail' && refMatches(vRef, ref) && isNewer(vRunAt)) {
    return true;
  }
  for (const r of entry.runs) {
    const roleRaw = typeof r.role === 'string' ? r.role : '';
    if (!roleRaw.toLowerCase().includes('validation')) continue;
    const fieldDecides = r.verdict === 'fail' || r.verdict === 'pass';
    const isFail = fieldDecides ? r.verdict === 'fail' : (typeof r.note === 'string' && FAIL_MARKER_RE.test(r.note));
    if (isFail && isNewer(r.ended_utc)) return true;
  }
  return false;
}

// telemetry-fields-not-prose D6 Round-7 fix at cause (reviewer bot P1,
// PR #378): source 1 (D7 per-ref field) used to be admitted the instant it
// read `pass`, without ever comparing it against source 2 (the global
// `last_validation` block). A legal same-ref sequence — `set-validation --ref
// R --status pass` (stamps BOTH the per-ref field and the global block to
// pass), then a LATER `set-validation --status fail` with NO `--ref` (a
// legal call: `--ref` restricts which per-ref stamp gets refreshed, it does
// not gate whether the global block itself may change) — leaves the global
// block `fail` for the same ref while the per-ref stamp stays the stale
// `pass`, and the old source-1 branch flushed PASS off that stale stamp
// without ever looking at the newer global fail. This mirrors source 3's
// existing eventContradictedByNewerFail veto: source 1 is admitted only when
// no NEWER same-ref global fail outranks it. "Newer" is the per-ref stamp's
// own `at` vs `last_validation.run_at_utc` (both `state.mjs` `nowIso()`
// self-stamps, i.e. directly comparable — unlike source 3's comparison
// against an EVENTS.jsonl millisecond `ts`), at whole-SECOND precision with
// a tie counting as newer, same convention as eventContradictedByNewerFail's
// Round-4 refinement. A missing/unparseable timestamp on EITHER side is
// fail-closed as a veto: ambiguity must never manufacture a PASS in the
// append-only ledger.
//
// Rejected: refreshing the per-ref stamp inside `set-validation` when
// `--ref` is omitted but `last_validation.ref_id` already names a ref (i.e.
// fixing this at the write site instead of the read site). D7's own
// contract is "set-validation stamps the ref it NAMES" — a `--ref`-less call
// is legal precisely because the caller is not naming any one ref (e.g. a
// blanket reset before re-validating several), and silently reinterpreting
// "no --ref given" as "the ref last_validation happens to still remember"
// would let a STALE, unrelated ref_id (left over from an earlier call)
// receive a write the caller never asked for. The veto below needs no
// change to what `set-validation` writes or to D7's contract; it only makes
// the flush gate compare the two self-stamped timestamps it already reads.
function perRefPassVetoedByNewerGlobalFail(entry, ref, vStatus, vRef, vRunAt) {
  if (!(vStatus === 'fail' && refMatches(vRef, ref))) return false;
  const baseAt = entry.validation && typeof entry.validation.at === 'string' ? entry.validation.at : null;
  const baseMs = baseAt !== null && ISO_RE.test(baseAt) ? Date.parse(baseAt) : null;
  if (baseMs === null) return true; // fail-closed: an unstamped/unparseable per-ref pass cannot outrank a same-ref global fail
  const vMs = typeof vRunAt === 'string' && ISO_RE.test(vRunAt) ? Date.parse(vRunAt) : null;
  if (vMs === null) return true; // fail-closed: an unparseable global fail timestamp still vetoes
  const baseSecMs = Math.floor(baseMs / 1000) * 1000;
  const vSecMs = Math.floor(vMs / 1000) * 1000;
  return vSecMs >= baseSecMs; // tie counts as newer (same whole-second convention as source 3)
}

// Sum of human_resume review_duration_seconds -> minutes rounded UP; null when
// the ticks file is absent or carries no resume lines.
function ticksReviewMinutes(ticksPath) {
  if (!fs.existsSync(ticksPath)) return null;
  let sum = 0;
  let seen = false;
  for (const line of fs.readFileSync(ticksPath, 'utf8').split(/\r?\n/)) {
    const t = line.trim();
    if (t === '') continue;
    try {
      const o = JSON.parse(t);
      if (o && o.type === 'human_resume' && typeof o.review_duration_seconds === 'number') {
        sum += o.review_duration_seconds;
        seen = true;
      }
    } catch { /* ignore unparseable tick lines */ }
  }
  return seen ? Math.ceil(sum / 60) : null;
}

// Repo root: <stateDir>/../.. when the STATE lives in the canonical docs/ai/.
function repoRootOf(statePath) {
  const stateDir = path.dirname(statePath);
  const parts = stateDir.split(path.sep);
  if (parts.length >= 2 && parts[parts.length - 2] === 'docs' && parts[parts.length - 1] === 'ai') {
    return path.dirname(path.dirname(stateDir));
  }
  return stateDir;
}

// Title: the first `# ` heading of the item's primary doc, else null.
function titleFor(root, docPath) {
  if (!docPath) return null;
  const abs = path.resolve(root, docPath);
  if (!fs.existsSync(abs)) return null;
  for (const line of fs.readFileSync(abs, 'utf8').split(/\r?\n/)) {
    const m = line.match(/^#\s+(.*\S)\s*$/);
    if (m) return m[1];
  }
  return null;
}

// The item's primary_path (else spec_path) — parseWorkItems keeps spans lean,
// so the doc-path fields are read in a dedicated scan here.
function workItemDocPath(lines, ref) {
  const b = findBlock(lines, 'active_work_items');
  if (!b) return null;
  let inItem = false;
  let primary = null;
  let specp = null;
  for (let i = b.start + 1; i < b.end; i += 1) {
    const l = lines[i];
    if (/^ {2}- /.test(l)) {
      if (inItem) break;
      inItem = false;
      primary = null;
      specp = null;
    }
    const m = l.match(/^(?: {2}- | {4})([\w-]+):\s*(.*)$/);
    if (!m || indentOf(l) > 4) continue;
    if (m[1] === 'ref_id' && scalarOrNull(m[2]) === ref) inItem = true;
    if (m[1] === 'primary_path') primary = scalarOrNull(m[2]);
    if (m[1] === 'spec_path') specp = scalarOrNull(m[2]);
  }
  if (inItem) return primary ?? specp;
  return null;
}

// --- entry construction (strings/numbers/nulls ONLY) ---------------------------------

function trustedDuration(run, nowMs) {
  const st = run.started_utc;
  const en = run.ended_utc;
  if (typeof st !== 'string' || typeof en !== 'string') return null;
  if (!ISO_RE.test(st) || !ISO_RE.test(en)) return null;
  const sMs = Date.parse(st);
  const eMs = Date.parse(en);
  if (Number.isNaN(sMs) || Number.isNaN(eMs)) return null;
  if (sMs - nowMs > FUTURE_SLACK_MS || eMs - nowMs > FUTURE_SLACK_MS) return null;
  if (typeof run.duration_seconds !== 'number') return null;
  const delta = Math.round((eMs - sMs) / 1000);
  if (Math.abs(delta - run.duration_seconds) > 1) return null;
  return run.duration_seconds;
}

// Truth-scoring reliability (SPEC-0032-spec-truth-scoring rules R1-R6): counts of
// what was RECORDED, never a reconstruction. A fail cycle whose run note is
// null or lacks the verdict marker is invisible to the fail counters —
// remediation_runs stays the structural witness (a Remediation run is only
// dispatched after a recorded FAIL), so first_pass_clean requires ALL THREE
// counts to be zero rather than trusting the marker-gated counts alone.
const FAIL_MARKER_RE = /\bVERDICT:\s*FAIL\b/i;
// dispatch-state-sweep D17 (Spec-AC-19): the roles counted as "implementer"
// work for the verdict_after_last_implementer field — the roles that CHANGE
// the tree, as distinct from Validation/Code Review, which JUDGE it.
const IMPLEMENTER_ROLES = new Set(['Implementation', 'TDD Implementation', 'Remediation']);

// dispatch-state-sweep D17: the instant of the LAST recorded verdict for
// `ref` — the newest `validation_verdict` EVENTS line (any status; the
// existing latestValidationEvent already resolves "last matching line in
// file order = latest" for an append-only ledger), or `last_validation`'s
// own `run_at_utc` when EVENTS carries no such event AND the global block
// names this ref. Null when neither is available — never a guess.
function lastVerdictInstant(ref, eventsPath, vRef, vRunAt, warnings) {
  const ev = latestValidationEvent(eventsPath, ref, warnings);
  if (ev && typeof ev.ts === 'string') return ev.ts;
  if (refMatches(vRef, ref) && typeof vRunAt === 'string') return vRunAt;
  return null;
}

// dispatch-state-sweep D17: true when the last recorded verdict for `ref`
// is later than (or the same instant as) the started_utc of the LAST
// agent_runs entry whose role is an implementer role (append order, so the
// last matching entry is the most recent); false when that implementer run
// started AFTER the verdict; null when there is no implementer run, or
// either instant is missing/unparseable — ambiguity must never render as
// `true` (fail-closed, M37).
function verdictAfterLastImplementer(entry, ref, eventsPath, vRef, vRunAt, warnings) {
  const verdictTs = lastVerdictInstant(ref, eventsPath, vRef, vRunAt, warnings);
  const verdictMs = typeof verdictTs === 'string' && ISO_RE.test(verdictTs) ? Date.parse(verdictTs) : null;
  if (verdictMs === null || Number.isNaN(verdictMs)) return null;
  const implRuns = entry.runs.filter(r => IMPLEMENTER_ROLES.has(typeof r.role === 'string' ? r.role : ''));
  if (implRuns.length === 0) return null;
  const lastImpl = implRuns[implRuns.length - 1];
  const startedTs = typeof lastImpl.started_utc === 'string' ? lastImpl.started_utc : null;
  const startedMs = startedTs !== null && ISO_RE.test(startedTs) ? Date.parse(startedTs) : null;
  if (startedMs === null || Number.isNaN(startedMs)) return null;
  return verdictMs >= startedMs;
}

// telemetry-fields-not-prose D3/D4: FIELD-FIRST. A Validation/Code Review run
// carrying the `verdict` field (D1) is counted from that field; the note
// marker is a FALLBACK used ONLY when the field is absent (never both, never
// note-overrides-field). `reliability.basis` names which one produced the
// counts across every validation/review run in the entry: field | note |
// mixed | none (no such run at all). Every run that fell back pushes ONE
// NOTE line naming the run and the basis (D3's degrade-and-report rule) —
// regardless of whether the note text ends up matching the fail marker, so a
// test asserting only the resulting counts (which may legitimately stay at
// their pre-scope value, per measurement 5's colon-less markers) cannot miss
// the fallback happening (M10).
function reliabilityOf(runs, ref, warnings) {
  let validationFails = 0;
  let reviewFails = 0;
  let remediationRuns = 0;
  const bases = new Set();
  for (const r of runs) {
    const roleRaw = typeof r.role === 'string' ? r.role : '';
    const role = roleRaw.toLowerCase();
    if (role.includes('remediation')) remediationRuns += 1;
    const isValidation = role.includes('validation');
    const isReview = role.includes('review');
    if (!isValidation && !isReview) continue;
    const hasField = typeof r.verdict === 'string' && r.verdict !== '';
    let isFail;
    let basis;
    if (hasField) {
      basis = 'field';
      isFail = r.verdict === 'fail';
      // NON-BLOCKING-B (review-telemetry-fields-not-prose-20260913T105322Z) /
      // spec Implementation-plan edge case: the FIELD wins ALWAYS (never
      // note-overrides-field), but a run whose note marker DISAGREES with the
      // field is not silently dropped — it prints the one NOTE line the spec
      // promised so a reader can see the field overrode contradicting prose.
      if (typeof r.note === 'string' && r.note !== '') {
        const noteIsFail = FAIL_MARKER_RE.test(r.note);
        if (noteIsFail !== isFail) {
          warnings.push(`NOTE ${ref} run ${roleRaw}: field/note disagreement — verdict field is "${r.verdict}" but the note ${noteIsFail ? 'carries' : 'does not carry'} the VERDICT: FAIL marker; the FIELD wins (basis field)`);
        }
      }
    } else {
      basis = 'note';
      isFail = typeof r.note === 'string' && FAIL_MARKER_RE.test(r.note);
      warnings.push(`NOTE ${ref} run ${roleRaw}: no verdict field recorded — reliability falls back to the note marker (basis note)`);
    }
    bases.add(basis);
    if (isValidation && isFail) validationFails += 1;
    if (isReview && isFail) reviewFails += 1;
  }
  let basis;
  if (bases.size === 0) basis = 'none';
  else if (bases.size > 1) basis = 'mixed';
  else basis = [...bases][0];
  return {
    validation_fails: validationFails,
    review_fails: reviewFails,
    remediation_runs: remediationRuns,
    first_pass_clean: validationFails === 0 && reviewFails === 0 && remediationRuns === 0,
    basis,
  };
}

// spec-open-work-age D6: lead time from recorded timestamps only. created_utc
// is the ref's earliest doc_lifecycle none -> draft event (EVENTS is only read,
// as for the verdict corroboration above); planning_started_utc the earliest
// started_utc of a flushed Planning run. The flush runs before the PR
// (orchestration rule 14) and no ledger records the PR open or merge, so those
// boundaries are null and their phases `unknown` — never guessed.
function creationInstant(ref, eventsPath) {
  if (!eventsPath || !fs.existsSync(eventsPath)) return null;
  let text;
  try { text = fs.readFileSync(eventsPath, 'utf8'); } catch { return null; }
  let best = null;
  for (const line of text.split(/\r?\n/)) {
    if (!line.trim()) continue;
    let e;
    try { e = JSON.parse(line); } catch { continue; }
    if (e?.event !== 'doc_lifecycle' || e.ref !== ref || e.payload?.from !== 'none' || e.payload?.to !== 'draft') continue;
    if (typeof e.ts !== 'string' || !ISO_RE.test(e.ts)) continue;
    if (best === null || Date.parse(e.ts) < Date.parse(best)) best = e.ts;
  }
  return best;
}
function span(from, to) {
  if (from === null || to === null) return 'unknown';
  const seconds = Math.round((Date.parse(to) - Date.parse(from)) / 1000);
  return Number.isFinite(seconds) && seconds >= 0 ? seconds : 'unknown';
}
function leadTime(entry, eventsPath) {
  const createdUtc = creationInstant(entry.ref, eventsPath);
  const starts = entry.runs
    .filter(r => typeof r.role === 'string' && r.role.toLowerCase() === 'planning' && typeof r.started_utc === 'string' && ISO_RE.test(r.started_utc))
    .map(r => r.started_utc)
    .sort((a, b) => Date.parse(a) - Date.parse(b));
  const planningUtc = starts.length ? starts[0] : null;
  const prOpenedUtc = null;
  const mergedUtc = null;
  return {
    created_utc: createdUtc,
    planning_started_utc: planningUtc,
    pr_opened_utc: prOpenedUtc,
    merged_utc: mergedUtc,
    waiting: span(createdUtc, planningUtc),
    work: span(planningUtc, prOpenedUtc),
    merge_wait: span(prOpenedUtc, mergedUtc),
  };
}

function buildEntry(entry, ctx) {
  const {
    pricing, nowMs, dateUtc, reviewsFromTicks, title, strategy, waiver = null, verdictBasis = null,
    eventsPath = null, vRef = null, vRunAt = null,
  } = ctx;
  const warnings = [];
  const runs = entry.runs.map(r => {
    const tokensIn = typeof r.tokens_in === 'number' ? r.tokens_in : null;
    const tokensOut = typeof r.tokens_out === 'number' ? r.tokens_out : null;
    let cost = typeof r.cost_usd === 'number' ? r.cost_usd : null;
    let costBasis = 'none';
    let costBounds = null;
    if (cost === null) cost = runCostUsd(pricing, r.model_id, tokensIn, tokensOut);
    if (cost !== null) costBasis = 'decomposed';
    // Token-capture-canary 3-way classification (Spec-AC-01): numeric
    // tokens_in AND tokens_out -> decomposed (no line, handled above); else a
    // note matching the canonical usage_total_tokens=<digits> grammar ->
    // undecomposed-note (one INFO line, naming what actually happened to the
    // cost); else -> capture-missing (one WARNING line — the harness observed
    // a total and it was silently dropped). The marker must be the COMPLETE
    // canonical token, delimited on both sides: a malformed value
    // (usage_total_tokens=123oops) or a prefixed key (not_usage_total_tokens=456)
    // falls through to capture-missing on purpose — a malformed note is not an
    // honest total (PR #158 bot review). Spec-AC-01 (token-economics-end-to-end):
    // USAGE_NOTE_RE now lives in lib/usage-note.mjs (single source) — imported
    // here, not re-declared. Match semantics unchanged: same regex object,
    // same `.match()` call, same first-capture-group read.
    const noteMatch = typeof r.note === 'string' ? r.note.match(USAGE_NOTE_RE) : null;
    // telemetry-fields-not-prose D5: when no decomposed cost exists, blend an
    // ESTIMATE out of a token TOTAL — the `tokens_total` FIELD first, falling
    // back to the note's usage_total_tokens=<N> marker (the same 400-of-628
    // runs the INFO line below already recognizes). Never relabels an unpriced
    // model's null into a fabricated number (M13). `total` is resolved BEFORE
    // the INFO/WARNING line below and is now the SAME value both the cost
    // derivation and the line's own gate read (round-5 remediation, review
    // NON-BLOCKING-1 / finding 5, 20260913T114019Z): the
    // gate used to test `noteMatch` alone, so a run carrying `tokens_total`
    // as a FIELD with no usage note fell to the capture-missing WARNING
    // ("tokens not recorded") beside a ledger line this SAME function had
    // just priced from that field — an operator reading the flush output and
    // an operator reading the ledger reached opposite conclusions about the
    // same run. The line now says what happened: unattributable stays
    // reserved for a run with no tokens signal AT ALL (the WARNING branch) or
    // one whose model PRICING cannot resolve (blend genuinely fails); a run
    // whose total DID price — from either source — states the basis instead.
    let blended = null;
    const tokensTotalField = typeof r.tokens_total === 'number' ? r.tokens_total : null;
    const total = tokensTotalField !== null ? tokensTotalField
      : (noteMatch ? Number(noteMatch[1]) : null);
    if (cost === null && total !== null) {
      blended = blendedCostUsd(pricing, r.model_id, total);
      if (blended !== null) {
        cost = blended.cost;
        costBounds = blended.bounds;
        costBasis = 'total-blended';
      }
    }
    if (tokensIn === null || tokensOut === null) {
      if (total !== null) {
        if (blended !== null) {
          warnings.push(`INFO ${entry.ref} run ${r.role} (${r.model_id ?? 'unknown'}): undecomposed total ${total} observed; cost estimated from the total (cost_basis total-blended)`);
        } else {
          warnings.push(`INFO ${entry.ref} run ${r.role} (${r.model_id ?? 'unknown'}): undecomposed total ${total} observed; cost unattributable by design`);
        }
      } else {
        warnings.push(`WARNING ${entry.ref} run ${r.role} (${r.model_id ?? 'unknown'}): cost unattributable — tokens not recorded`);
      }
    }
    const out = { role: r.role, model_id: r.model_id ?? 'unknown' };
    if (typeof r.note === 'string' && r.note !== '') out.note = r.note;
    out.started_utc = typeof r.started_utc === 'string' ? r.started_utc : null;
    out.ended_utc = typeof r.ended_utc === 'string' ? r.ended_utc : null;
    out.duration_seconds = trustedDuration(r, nowMs);
    out.tokens_in = tokensIn;
    out.tokens_out = tokensOut;
    out.cost_usd = cost;
    out.cost_basis = costBasis;
    if (costBounds !== null) out.cost_bounds_usd = costBounds;
    if (typeof r.tdd_tests === 'number') out.tdd_tests = r.tdd_tests;
    if (typeof r.prompt_hash === 'string') out.prompt_hash = r.prompt_hash;
    // telemetry-fields-not-prose D1/D3: per-run harness/verdict/verdict_basis
    // and the raw recorded tokens_total (the FIELD value only — never the
    // note-derived guess used above for costing).
    out.harness = typeof r.harness === 'string' ? r.harness : null;
    out.tokens_total = typeof r.tokens_total === 'number' ? r.tokens_total : null;
    // Round-7 (PR #378 P1): `requested_model`/`actual_model` are ALREADY
    // captured into `r` by parseMetricsEntries' generic `run[key]` reader
    // (measurement 10) — this projection just never copied them onward, so
    // the STATE cleanup (which deletes the flushed work_items entry) erased
    // the only place they lived. D1 emits them ONLY when the flag was
    // passed (unlike harness/verdict, which always default), so the ledger
    // mirrors that same "absent stays absent" shape `prompt_hash` already
    // uses above, rather than harness/tokens_total's null-default shape.
    if (typeof r.requested_model === 'string') out.requested_model = r.requested_model;
    if (typeof r.actual_model === 'string') out.actual_model = r.actual_model;
    // spec-model-effort-routing D-RECORD: the four effort/cache fields, absent stays absent.
    if (typeof r.requested_effort === 'string') out.requested_effort = r.requested_effort;
    if (typeof r.effort_applied === 'string') out.effort_applied = r.effort_applied;
    if (typeof r.cache_read_tokens === 'number') out.cache_read_tokens = r.cache_read_tokens;
    if (typeof r.cache_creation_tokens === 'number') out.cache_creation_tokens = r.cache_creation_tokens;
    const roleLower = typeof r.role === 'string' ? r.role.toLowerCase() : '';
    const relevantForVerdict = roleLower.includes('validation') || roleLower.includes('review');
    out.verdict = typeof r.verdict === 'string' && r.verdict !== '' ? r.verdict : null;
    out.verdict_basis = out.verdict !== null ? 'field' : (relevantForVerdict ? 'note' : 'none');
    return out;
  });
  const reviews = entry.reviews !== null && typeof entry.reviews === 'number'
    ? entry.reviews          // STATE non-null value wins (human override)
    : reviewsFromTicks;      // else the LOOP_TICKS auto-measure (may be null)
  const intake = typeof entry.intake === 'number' ? entry.intake : null;
  const human = (intake ?? 0) + (reviews ?? 0);
  const agentSeconds = runs.reduce((a, r) => a + (r.duration_seconds ?? 0), 0);
  const anyNullCost = runs.some(r => r.cost_usd === null);
  const totalCost = anyNullCost ? null : runs.reduce((a, r) => a + r.cost_usd, 0);
  // telemetry-fields-not-prose D3: the entry-level cost basis across every
  // run — decomposed | total-blended | mixed | none.
  const costBasisSet = new Set(runs.map(r => r.cost_basis));
  const totalsCostBasis = costBasisSet.size === 0 ? 'none'
    : (costBasisSet.size > 1 ? 'mixed' : [...costBasisSet][0]);
  // dispatch-state-sweep D17 (Spec-AC-19): additive to `reliability` — never
  // read from the tree at flush time (the tree has moved on by then), only
  // from data the flush already reads (EVENTS + STATE).
  const reliability = reliabilityOf(entry.runs, entry.ref, warnings);
  reliability.verdict_after_last_implementer =
    verdictAfterLastImplementer(entry, entry.ref, eventsPath, vRef, vRunAt, warnings);
  const ledgerEntry = {
    date_utc: dateUtc,
    ref_id: entry.ref,
    title,
    human_time_minutes: { intake, reviews },
    agent_runs: runs,
    totals: {
      human_time_minutes: human,
      agent_duration_seconds: agentSeconds,
      total_cost_usd: totalCost,
      cost_basis: totalsCostBasis,
    },
    strategy,
    reliability,
    lead_time: leadTime(entry, eventsPath),
    // D6: which of the three default-gate sources admitted this ref — null
    // for a ref that flushed by a route other than the default gate (e.g.
    // --sweep) or that was never gated (a resumed/interrupted flush).
    verdict_basis: verdictBasis,
    verdict: 'PASS',
  };
  // flush-drops-reopened-runs D3: only a continuation line carries the marker,
  // so every first-flush line stays byte-identical.
  if (entry.segment !== undefined) ledgerEntry.flush_segment = entry.segment;
  // The waiver this ride was closed under, made DURABLE (bot review PR #303
  // F-2). Attached only when the record NAMES this ref, so a waiver issued for
  // another scope can never be attributed here — the same scope binding the
  // gate applies. Absent by construction when there is no waiver, which is
  // what keeps every pre-existing ledger line and every golden byte-identical.
  if (waiver !== null) {
    ledgerEntry.validation_waiver = {
      by: waiver.by, ref_id: waiver.ref, at: waiver.at, reason: waiver.reason,
    };
  }
  // spec-flow-metrics-waits-stalls-ci D4: owner waits and stalls, folded from
  // the ref's flow events (cumulative over the ride; `unknown` when a boundary
  // was never recorded). Last, so flush_segment keeps its place after verdict.
  ledgerEntry.flow = flowOf(readFlowEvents(eventsPath), entry.ref);
  // No-Date/JSON-safety guard (manual-flush mistake #2, mechanically closed):
  // the entry must deep-equal its own JSON round-trip.
  const roundTrip = JSON.parse(JSON.stringify(ledgerEntry));
  if (JSON.stringify(roundTrip) !== JSON.stringify(ledgerEntry)) {
    fail(`internal guard: ledger entry for ${entry.ref} is not JSON-round-trip stable — refusing to append`, 1);
  }
  return { ledgerEntry, warnings };
}

// --- STATE mutation (in memory; surgical line edits only) ------------------------------

function removeMetricsEntries(lines, refs) {
  // Remove bottom-up so spans stay valid.
  const { entries } = parseMetricsEntries(lines);
  const doomed = entries.filter(e => refs.includes(e.ref)).sort((a, b) => b.start - a.start);
  for (const e of doomed) lines.splice(e.start, e.end - e.start);
  // Drop the whole metrics block when work_items has no entries left.
  const after = parseMetricsEntries(lines);
  if (after.block && after.entries.length === 0) {
    lines.splice(after.block.start, after.block.end - after.block.start);
  }
}

function removeDoneWorkItems(lines, refs) {
  const { block, items } = parseWorkItems(lines);
  if (!block) return;
  const doomed = items
    .filter(it => refs.includes(it.ref_id) && it.status === 'done')
    .sort((a, b) => b.start - a.start);
  for (const it of doomed) lines.splice(it.start, it.end - it.start);
  const after = parseWorkItems(lines);
  if (after.block && after.items.length === 0) {
    lines.splice(after.block.start, after.block.end - after.block.start, 'active_work_items: []');
  }
}

function applyPartialReset(lines, flushedRefs, nowIso, carryWaiver, archiveRefs, focusRef = null, existingScopeRef = null) {
  // D6: both roles' verdict and pending fields go; ref_id, checkout, spec_path and security_sticky stay.
  clearCheckBinding(lines, flushedRefs);
  // A waiver that reached no ledger entry is PRESERVED verbatim in the reset
  // note instead of being overwritten (bot review PR #303 F-2: losing a waiver
  // must be loud, never rendered as "no waivers"). It stays scope-bound by its
  // own `ref=`, so preserving it can never open a gate it did not name.
  const prose = carryWaiver === null
    ? `reset after flush of ${flushedRefs.join(', ')}`
    : `reset after flush of ${flushedRefs.join(', ')} — PRESERVED unflushed validation waiver: ${carryWaiver}`;
  // The proof this reset is throwing away is not gone — it just moved to the
  // ledger appended in this same transaction. One ARCHIVE RECORD per
  // ARCHIVE-ELIGIBLE ref says so, in a grammar the PR gate can read back
  // (spec-metrics-flush-invalidates-pr-precondition). `nowIso` is the SAME
  // instant stamped into `run_at_utc` below and sliced into the ledger's
  // `date_utc`; that three-way agreement is the whole recency binding, and it
  // is free because there is only ever one instant here.
  //
  // `archiveRefs` is a SUBSET of `flushedRefs`, never the same question: the
  // reset covers every ref this flush completed, while a record CLAIMS a
  // validation PASS existed and merely moved. The caller decides which refs
  // earned that claim; this writer never assumes a reset ref did.
  //
  // Rendered through validation-waiver.mjs's own `formatArchive`, which
  // returns null rather than emit a record its parser would refuse — so this
  // writer can never produce a shape that reader rejects. The prose above
  // stays FIRST and unchanged; the records are an addition, not a rewrite.
  const archives = archiveRefs
    .map(ref => formatArchive({ ref, at: nowIso }))
    .filter(rec => rec !== null);
  const note = archives.length === 0 ? prose : `${prose} ${archives.join(' ')}`;
  editBlock(lines, 'last_validation', bl => {
    setField(bl, 2, 'status', [scalarLine(2, 'status', 'not_run')]);
    setField(bl, 2, 'run_at_utc', [scalarLine(2, 'run_at_utc', nowIso)]);
    setField(bl, 2, 'ref_id', [scalarLine(2, 'ref_id', 'null')]);
    setField(bl, 2, 'evidence_paths', [scalarLine(2, 'evidence_paths', '[]')]);
    setField(bl, 2, 'notes', textFieldLines(2, 'notes', note));
    return bl;
  });
  editBlock(lines, 'code_review', bl => {
    // spec-dispatch-state-sweep D4: `required` is INPUT recorded by Planning
    // (`set-code-review --required`), never a verdict — a partial flush must
    // not decide what the PR gate enforces. Pre-D4 this line wrote `false`
    // here, which zeroed the SAME field `applyFullReset` legitimately zeroes
    // (no scope in flight at all there); doing it on a PARTIAL reset let BOTH
    // SKILL_PR preconditions read satisfied for a ride that satisfied
    // neither (the file's own pre-existing hazard comment, now closed).
    // `applyFullReset`'s own `required: false` write is UNCHANGED (D4).
    setField(bl, 2, 'status', [scalarLine(2, 'status', 'not_run')]);
    // D8: `scope`/`base_ref`/`head_ref` are an INPUT to a later step (SKILL_PR
    // step 4a), not verdict state — a partial reset leaves them UNCHANGED
    // (M18 restores the old null-out to prove this arm is exercised) and
    // instead stamps `scope_ref_id` so a later reader knows WHOSE scope this
    // is (M19 deletes the stamp independently of the preservation).
    setField(bl, 2, 'scope_ref_id', [scalarLine(2, 'scope_ref_id', yqRef(flushedRefs, focusRef, existingScopeRef))]);
    setField(bl, 2, 'report_paths', [scalarLine(2, 'report_paths', '[]')]);
    setField(bl, 2, 'notes', textFieldLines(2, 'notes', note));
    return bl;
  });
}

// D8: `scope_ref_id` names the flushed ref. A partial flush can complete more
// than one ref in the same reset (multiple completed refs sharing one
// STATE); the field names the ref check-committed-scope.mjs compares against
// `current_focus.ref_id`, which is itself always singular — so ownership,
// not array position, decides which one.
//
// Round-7 (PR #378 P2): `flushedRefs` is ordered by `metrics.work_items`
// insertion order, which has no relationship to which flushed ref belongs to
// the CURRENT ride. Picking `flushedRefs[0]` therefore bound the preserved
// scope to whichever completed ref happened to be inserted first, not to the
// ride check-committed-scope.mjs is about to check. Preference order:
//   1. the current-focus ref, when it is among the flushed refs — this IS
//      the current ride's scope.
//   2. the PRE-flush `scope_ref_id` (read by the caller off the untouched
//      original STATE), when it already names one of the flushed refs — an
//      existing binding that still resolves is preserved rather than
//      reassigned by array order.
//   3. `flushedRefs[0]` — the old fallback, kept only for the case neither 1
//      nor 2 resolves (e.g. a --sweep-only flush with no live focus).
function yqRef(flushedRefs, focusRef = null, existingScopeRef = null) {
  if (focusRef !== null && flushedRefs.includes(focusRef)) return yq(focusRef);
  if (existingScopeRef !== null && flushedRefs.includes(existingScopeRef)) return yq(existingScopeRef);
  return flushedRefs.length > 0 ? yq(flushedRefs[0]) : 'null';
}

// Full reset — the STATE_FALLBACK.md flush-reset defaults, via engine edits.
function applyFullReset(lines, carryWaiver = null) {
  // D6: a full reset leaves no scope in flight, so the binding block goes with it.
  removeCheckBinding(lines);
  editBlock(lines, 'last_validation', bl => {
    setField(bl, 2, 'status', [scalarLine(2, 'status', 'not_run')]);
    setField(bl, 2, 'run_at_utc', [scalarLine(2, 'run_at_utc', 'null')]);
    setField(bl, 2, 'ref_id', [scalarLine(2, 'ref_id', 'null')]);
    setField(bl, 2, 'evidence_paths', [scalarLine(2, 'evidence_paths', '[]')]);
    // Same preservation rule as applyPartialReset: an unflushed waiver is
    // never silently overwritten. ref_id going null leaves it scope-unbound,
    // so the gate refuses it (waiver_scope_unknown) — kept, not honoured.
    setField(bl, 2, 'notes', carryWaiver === null
      ? [scalarLine(2, 'notes', 'null')]
      : textFieldLines(2, 'notes', `PRESERVED unflushed validation waiver: ${carryWaiver}`));
    return bl;
  });
  editBlock(lines, 'implementation_strategy', bl => {
    setField(bl, 2, 'selected', [scalarLine(2, 'selected', 'undecided')]);
    setField(bl, 2, 'source', [scalarLine(2, 'source', 'null')]);
    setField(bl, 2, 'rationale', [scalarLine(2, 'rationale', 'null')]);
    return bl;
  });
  editBlock(lines, 'worktree', bl => {
    setField(bl, 2, 'recommendation', [scalarLine(2, 'recommendation', 'not_needed')]);
    setField(bl, 2, 'user_decision', [scalarLine(2, 'user_decision', 'undecided')]);
    nullFieldIfPresent(bl, 2, 'ref_id');
    for (const f of ['base_ref', 'branch', 'path', 'inline_review_scope', 'rationale']) {
      setField(bl, 2, f, [scalarLine(2, f, 'null')]);
    }
    return bl;
  });
  editBlock(lines, 'code_review', bl => {
    setField(bl, 2, 'required', [scalarLine(2, 'required', 'false')]);
    setField(bl, 2, 'status', [scalarLine(2, 'status', 'not_run')]);
    for (const f of ['scope', 'base_ref', 'head_ref']) {
      setField(bl, 2, f, [scalarLine(2, f, 'null')]);
    }
    setField(bl, 2, 'report_paths', [scalarLine(2, 'report_paths', '[]')]);
    setField(bl, 2, 'notes', [scalarLine(2, 'notes', 'null')]);
    // NON-BLOCKING-A (review-telemetry-fields-not-prose-20260913T105322Z): a
    // full reset nulls scope/base_ref/head_ref above but previously left
    // applyPartialReset's scope_ref_id stamp behind — clear it only when
    // present, same idiom as current_focus.spec_path below.
    nullFieldIfPresent(bl, 2, 'scope_ref_id');
    return bl;
  });
  editBlock(lines, 'current_focus', bl => {
    setField(bl, 2, 'type', [scalarLine(2, 'type', 'none')]);
    setField(bl, 2, 'ref_id', [scalarLine(2, 'ref_id', 'null')]);
    setField(bl, 2, 'primary_path', [scalarLine(2, 'primary_path', 'null')]);
    nullFieldIfPresent(bl, 2, 'spec_path');
    return bl;
  });
  editBlock(lines, 'locks', bl => {
    setField(bl, 2, 'implementation', [scalarLine(2, 'implementation', 'true')]);
    return bl;
  });
}

// --- ephemeral cleanup (full reset only) ------------------------------------------------

function ageDays(nowMs, mtimeMs) {
  return Math.floor((nowMs - mtimeMs) / 86400000);
}

function cleanupEphemeral(stateDir, ticksPath, nowMs, report) {
  const rm = (p, why) => {
    const base = path.basename(p);
    if (PROTECTED.has(base)) return;   // hard constant, belt & braces
    if (base.startsWith('.')) return;  // dotfile keepers (.gitkeep) are tracked placeholders, never ephemeral
    fs.rmSync(p, { recursive: true, force: true });
    report.push(`Cleaned: ${p} (${why})`);
  };
  if (fs.existsSync(ticksPath) && !PROTECTED.has(path.basename(ticksPath))) {
    rm(ticksPath, 'runtime tick log, consumed by this flush');
  }
  const tddDir = path.join(stateDir, 'tdd');
  if (fs.existsSync(tddDir)) {
    for (const name of fs.readdirSync(tddDir)) {
      const p = path.join(tddDir, name);
      const st = fs.statSync(p);
      if (st.isFile() && ageDays(nowMs, st.mtimeMs) > 7) rm(p, `tdd evidence, age ${ageDays(nowMs, st.mtimeMs)}d > 7d`);
    }
  }
  const reportsDir = path.join(stateDir, 'reports');
  if (fs.existsSync(reportsDir)) {
    for (const name of fs.readdirSync(reportsDir)) {
      if (name === 'LATEST.md') continue;   // always kept
      const p = path.join(reportsDir, name);
      const st = fs.statSync(p);
      if (st.isFile() && /^validation-.*\.md$/.test(name) && ageDays(nowMs, st.mtimeMs) > 30) {
        rm(p, `validation report, age ${ageDays(nowMs, st.mtimeMs)}d > 30d`);
      }
    }
    const shots = path.join(reportsDir, 'screenshots');
    if (fs.existsSync(shots)) {
      for (const name of fs.readdirSync(shots)) {
        const p = path.join(shots, name);
        const st = fs.statSync(p);
        if (st.isDirectory() && ageDays(nowMs, st.mtimeMs) > 30) {
          rm(p, `screenshots, age ${ageDays(nowMs, st.mtimeMs)}d > 30d`);
        }
      }
    }
  }
}

// --- release (done-work-item-stays-in-current-focus) -------------------------------------
// The sanctioned exit for a CLOSED work item with no flushable telemetry. A
// FAIL-CLOSED branch reached ONLY when opts.release is set (structurally
// disjoint from the flush loop, exactly as handleRetire is). Every guard runs
// BEFORE the --dry-run branch, so a dry run is never a preview of a bypass.
// It builds no ledger entry — absence is RECORDED (one work_item_released
// event, telemetry "absent"), never fabricated as a zero-token METRICS line.
const RELEASED_EVENT = 'work_item_released';

// The default flush gate's per-ref predicate (last_validation passes naming the
// ref) — ONE copy, shared by --retire and --release so neither can drift into a
// looser check than the flush itself.
function releaseWouldFlushByDefaultGate(vStatus, vRef, ref) {
  return vStatus === 'pass' && refMatches(vRef, ref);
}

// Partial reset for --release: a block is reset only when it names the released
// ref; a block naming another ride (or nothing) is left byte-identical. The
// note says "release", never "flush" — nothing was flushed.
function applyReleaseReset(lines, ref, nowIso, carryWaiver, vRefNow, crScopeRef) {
  // A waiver lives in last_validation.notes: carry it only when that block is rewritten.
  const waiver = refMatches(vRefNow, ref) ? carryWaiver : null;
  const prose = waiver === null
    ? `reset after release of ${ref}`
    : `reset after release of ${ref} — PRESERVED unflushed validation waiver: ${waiver}`;
  if (refMatches(vRefNow, ref)) {
    editBlock(lines, 'last_validation', bl => {
      setField(bl, 2, 'status', [scalarLine(2, 'status', 'not_run')]);
      setField(bl, 2, 'run_at_utc', [scalarLine(2, 'run_at_utc', nowIso)]);
      setField(bl, 2, 'ref_id', [scalarLine(2, 'ref_id', 'null')]);
      setField(bl, 2, 'evidence_paths', [scalarLine(2, 'evidence_paths', '[]')]);
      setField(bl, 2, 'notes', textFieldLines(2, 'notes', prose));
      return bl;
    });
  }
  if (refMatches(crScopeRef, ref)) {
    editBlock(lines, 'code_review', bl => {
      setField(bl, 2, 'status', [scalarLine(2, 'status', 'not_run')]);
      setField(bl, 2, 'report_paths', [scalarLine(2, 'report_paths', '[]')]);
      setField(bl, 2, 'notes', textFieldLines(2, 'notes', prose));
      return bl;
    });
  }
}

// Release is STATE-first (a crash must never leave EVENTS claiming a release
// that did not happen). The one window that remains is "STATE committed, event
// not yet appended"; a pending record next to STATE proves that window was a
// release in flight, so a retry appends ONLY the missing event (never a
// duplicate, never a second STATE mutation). Written before the STATE commit,
// removed after the event is durable.
function releasePendingPath(statePath) { return `${statePath}.release-pending`; }

function readReleasePending(statePath) {
  try {
    const o = JSON.parse(fs.readFileSync(releasePendingPath(statePath), 'utf8'));
    return o && typeof o.ref === 'string' && o.event && o.event.event === RELEASED_EVENT && o.event.ref === o.ref ? o : null;
  } catch { return null; }
}

function pidAlive(pid) {
  try { process.kill(pid, 0); return true; } catch (e) { return e.code === 'EPERM'; }
}

// A crash between the temp write and the rename leaves
// `<state>.release-pending.tmp-<pid>`; remove those whose writer is dead
// (a live pid may be another session mid-write).
function sweepStaleReleaseTmp(statePath) {
  const dir = path.dirname(statePath);
  const prefix = `${path.basename(releasePendingPath(statePath))}.tmp-`;
  let names = [];
  try { names = fs.readdirSync(dir); } catch { return; }
  for (const n of names) {
    if (!n.startsWith(prefix)) continue;
    const tail = n.slice(prefix.length);
    if (!/^[1-9][0-9]*$/.test(tail) || pidAlive(Number(tail))) continue;
    // only a regular file is ever ours; anything else is left alone, never fatal
    try { if (fs.lstatSync(path.join(dir, n)).isFile()) fs.rmSync(path.join(dir, n), { force: true }); } catch { /* best effort */ }
  }
}

function dropReleasePending(statePath) { fs.rmSync(releasePendingPath(statePath), { force: true }); }

function appendReleaseEvent(eventsPath, event) {
  fs.mkdirSync(path.dirname(eventsPath), { recursive: true });
  fs.appendFileSync(eventsPath, `${JSON.stringify(event)}\n`);
}

function handleRelease(ctx) {
  const {
    ref, reason, entries, vStatus, vRef, focusRef, statusByRef, existingScopeRef,
    eventsPath, metricsPath, statePath, origLines, trailingNewline, raw, nowIsoStr, opts,
  } = ctx;
  const rStatusNow = readScalar(origLines, 'code_review', 'status');
  // A fail verdict naming the ref is an incomplete close (guard 4 below); the
  // resume path honours it too, so a record can never yield an event the
  // normal path would refuse.
  const failNamesRef = (vStatus === 'fail' && refMatches(vRef, ref))
    || (rStatusNow === 'fail' && refMatches(scalarOrNull(readScalar(origLines, 'code_review', 'scope_ref_id')), ref));
  if (!opts.dryRun) sweepStaleReleaseTmp(statePath);

  // 0) An interrupted earlier release. Pending record + item still in STATE =
  // the STATE commit never happened (crash or concurrent-modification
  // rejection): the record is stale, drop it and release afresh. Pending record
  // + item gone from STATE and from the ledger = the commit happened and only
  // the event is missing: append exactly that event (resume), nothing else —
  // but only if EVENTS holds no release for the ref after its last close (else
  // the release is already recorded, by this record or another session: the
  // spent record is dropped) and no fail verdict names the ref.
  const pending = readReleasePending(statePath);
  if (pending !== null && statusByRef.has(pending.ref)) {
    if (!opts.dryRun) fs.rmSync(releasePendingPath(statePath), { force: true });
  } else if (pending !== null && pending.ref === ref && !statusByRef.has(ref) && focusRef !== ref
      && !entries.some(e => e.ref === ref) && !ledgerRefs(metricsPath).has(ref)
      && hasCloseEventFor(eventsPath, ref) && !closeSupersededByReopen(eventsPath, ref)
      && releasedSinceLastClose(eventsPath, ref)) {
    if (opts.dryRun !== true) dropReleasePending(statePath);
  } else if (pending !== null && pending.ref === ref && !statusByRef.has(ref) && focusRef !== ref
      && !entries.some(e => e.ref === ref) && !ledgerRefs(metricsPath).has(ref)
      && hasCloseEventFor(eventsPath, ref) && !closeSupersededByReopen(eventsPath, ref)
      && !failNamesRef) {
    if (opts.dryRun === true) {
      console.log(JSON.stringify({ dry_run: true, release: ref, resume: true, event: pending.event }, null, 2));
      exit(0);
    }
    appendReleaseEvent(eventsPath, pending.event);
    dropReleasePending(statePath);
    console.log(`Released: ${ref} -> ${path.relative(process.cwd(), eventsPath)} (${RELEASED_EVENT}; resumed an interrupted release, STATE was already released, telemetry absent, no METRICS entry written)`);
    exit(0);
  }

  // 1) Durable close provenance — the dispatcher's own ref matching (see scanCloseEvents).
  if (!hasCloseEventFor(eventsPath, ref)) {
    fail(`release refused: no committed work_item_closed event for "${ref}" in EVENTS.jsonl — `
      + 'the close ceremony has not run, so there is nothing to release', 1);
  }
  // 1b) A close that a later re-open from done supersedes is not a close.
  if (closeSupersededByReopen(eventsPath, ref)) {
    fail(`release refused: the work_item_closed event for "${ref}" is superseded by a later re-open (doc_lifecycle from done) — `
      + 'the close ceremony must run again before the ref can be released', 1);
  }
  // 2) The work item must be done — never release an in-flight item.
  if (statusByRef.get(ref) !== 'done') {
    const seen = statusByRef.has(ref) ? `"${statusByRef.get(ref)}"` : 'absent from active_work_items';
    fail(`release refused: active_work_items status for "${ref}" is ${seen} (needs done) — `
      + 'an in-flight or unknown work item is never released', 1);
  }
  // 3) A row carrying runs is flushable telemetry — flush it, do not release it.
  const releaseEntry = entries.find(e => e.ref === ref) ?? null;
  if (releaseEntry && releaseEntry.runs.length > 0) {
    fail(`release refused: "${ref}" would flush (metrics.work_items carries ${releaseEntry.runs.length} agent_run(s)) `
      + '— flush it, do not release it (fail-closed truth-gate)', 1);
  }
  // 4) A fail verdict naming the ref is an incomplete close, never erased by a
  // release. (A last_validation PASS naming a zero-run ref is NOT a refusal:
  // the default gate skips a ref with no agent_runs, so nothing would flush it.)
  if (vStatus === 'fail' && refMatches(vRef, ref)) { // see failNamesRef
    fail(`release refused: last_validation.status is fail and names "${ref}" — an incomplete close; `
      + 'remediate and re-validate it, a release never erases a fail verdict', 1);
  }
  if (rStatusNow === 'fail' && refMatches(scalarOrNull(readScalar(origLines, 'code_review', 'scope_ref_id')), ref)) {
    fail(`release refused: code_review.status is fail and its scope_ref_id names "${ref}" — an incomplete close; `
      + 'remediate and re-review it, a release never erases a fail verdict', 1);
  }

  const event = {
    v: 1,
    ts: nowIsoStr,
    actor: actorSlug(),
    event: RELEASED_EVENT,
    ref,
    payload: {
      reason: reason ?? null,
      telemetry: 'absent',
      metrics_row: releaseEntry ? 'present_without_runs' : 'absent',
    },
  };
  const roundTrip = JSON.parse(JSON.stringify(event));
  if (JSON.stringify(roundTrip) !== JSON.stringify(event)) {
    fail(`internal guard: ${RELEASED_EVENT} event for ${ref} is not JSON-round-trip stable — refusing to append`, 1);
  }
  // A release builds NO ledger entry: this stays empty by construction.
  const releaseLedgerEntries = [];

  const releasingFocus = focusRef === ref;
  // 4b) The full-reset branch (no other non-done work) zeroes BOTH verdict
  // blocks. A fail verdict that does not name the ref is not this release's to
  // erase (Spec-AC-19): refuse before any write, dry-run included.
  if (releasingFocus) {
    const remainingNow = parseWorkItems(origLines).items.filter(it => it.ref_id !== ref);
    if (remainingNow.every(it => it.status === 'done')) {
      if (vStatus === 'fail') {
        fail(`release refused: last_validation.status is fail (ref_id ${vRef === null ? 'null' : `"${vRef}"`}) and a release of "${ref}" would reset it — `
          + 'a release never erases a fail verdict it does not own; remediate and re-validate it first', 1);
      }
      if (rStatusNow === 'fail') {
        fail(`release refused: code_review.status is fail (scope_ref_id ${scalarOrNull(readScalar(origLines, 'code_review', 'scope_ref_id')) ?? 'null'}) and a release of "${ref}" would reset it — `
          + 'a release never erases a fail verdict it does not own; remediate and re-review it first', 1);
      }
    }
  }
  if (opts.dryRun) {
    console.log(JSON.stringify({
      dry_run: true,
      release: ref,
      reason: reason ?? null,
      would_remove_from_state: true,
      would_null_focus: releasingFocus,
      event,
    }, null, 2));
    exit(0);
  }

  const lines = [...origLines];
  removeMetricsEntries(lines, [ref]);
  removeDoneWorkItems(lines, [ref]);
  // Only a focus the call is IN is ever cleared — nulling another session's
  // focus is the shared-worktree hazard clear-focus already refuses.
  if (focusRef === ref) {
    const vWaiverParse = parseWaiver((readValidationBlock(raw) ?? {}).notes ?? '');
    const carryWaiver = vWaiverParse.present && vWaiverParse.ok ? formatWaiver(vWaiverParse) : null;
    const { items: remaining } = parseWorkItems(lines);
    if (remaining.length === 0 || remaining.every(it => it.status === 'done')) {
      applyFullReset(lines, carryWaiver);
    } else {
      // Other work is in flight: reset ONLY the verdict blocks that name the
      // released ref — another ride's verdicts are never touched.
      applyReleaseReset(lines, ref, nowIsoStr, carryWaiver, vRef, scalarOrNull(readScalar(origLines, 'code_review', 'scope_ref_id')));
      editBlock(lines, 'current_focus', bl => {
        setField(bl, 2, 'type', [scalarLine(2, 'type', 'none')]);
        setField(bl, 2, 'ref_id', [scalarLine(2, 'ref_id', 'null')]);
        setField(bl, 2, 'primary_path', [scalarLine(2, 'primary_path', 'null')]);
        nullFieldIfPresent(bl, 2, 'spec_path');
        return bl;
      });
    }
  }
  bumpUpdatedAt(lines, nowIsoStr);

  const mDups = duplicateKeys(lines);
  const mConf = inlineChildConflicts(lines);
  if (mDups.length > 0 || mConf.length > 0) {
    fail('integrity refusal: the planned STATE cleanup would violate structural invariants '
      + `(duplicates: [${mDups.map(d => d.key).join(', ')}], inline conflicts: [${mConf.map(c => c.key).join(', ')}]) `
      + '— nothing written, original preserved', 1);
  }

  // STATE-before-EVENTS: the event claims a release, so it is appended only
  // after the STATE commit (with its concurrent-modification recheck) landed.
  // The pending record is what lets a retry recognise a commit that landed
  // without its event (see readReleasePending).
  const pendingTmp = `${releasePendingPath(statePath)}.tmp-${process.pid}`;
  fs.writeFileSync(pendingTmp, JSON.stringify({ ref, event }));
  fs.renameSync(pendingTmp, releasePendingPath(statePath));
  if (releaseLedgerEntries.length > 0) {
    fs.appendFileSync(metricsPath, releaseLedgerEntries.map(e => JSON.stringify(e) + '\n').join(''));
  }
  writeState(statePath, lines, trailingNewline, raw);
  if (process.env.AAI_FLUSH_INJECT_CRASH === 'after-state') {
    // Test-only fault hook: die between the STATE commit and the event append —
    // EVENTS must stay free of the claim; a re-run resumes event-only.
    process.kill(process.pid, 'SIGKILL');
  }
  appendReleaseEvent(eventsPath, event);
  if (process.env.AAI_FLUSH_INJECT_CRASH === 'after-event') {
    // Test-only fault hook: die between the event append and the record's removal.
    process.kill(process.pid, 'SIGKILL');
  }
  dropReleasePending(statePath);

  const check = spawnSync(process.execPath, [path.join(SCRIPT_DIR, 'check-state.mjs'), statePath], { encoding: 'utf8' });
  if (check.status !== 0) {
    const recovery = `${statePath}.pre-flush-${nowIsoStr.replace(/[-:]/g, '')}`;
    fs.writeFileSync(recovery, raw);
    fail(`post-commit check-state FAILED — pre-flush STATE saved to ${recovery} for recovery:\n${check.stdout}${check.stderr}`, 1);
  }

  console.log(`Released: ${ref} -> ${path.relative(process.cwd(), eventsPath)} (${RELEASED_EVENT}; telemetry absent, no METRICS entry written)`);
  console.log(`check-state: OK (${path.relative(process.cwd(), statePath)})`);
  exit(0);
}

// --- retire (SPEC-0075-spec-retire-stranded-nonworkitem-metric) --------------------------
// The sanctioned exit for a stranded, legitimately-not-a-work-item entry. A
// FAIL-CLOSED branch reached ONLY when opts.retire is set (structurally
// disjoint from the flush loop). It REUSES the two existing flushability
// predicates verbatim — never a new/looser check — so it can never be a
// truth-gate bypass. Ledger(EVENTS)-before-STATE ordering mirrors the default
// flush's D-invariant.
function handleRetire(ctx) {
  const {
    ref, reason, entries, vStatus, vRef, eventsPath, statePath,
    origLines, trailingNewline, raw, nowIsoStr, opts,
  } = ctx;

  // 1) Existence guard — exact match (metrics.work_items keys are literal).
  const entry = entries.find(e => e.ref === ref);
  if (!entry) {
    fail(`retire refused: "${ref}" is not present in metrics.work_items — nothing to retire`, 1);
  }

  // 2) FAIL-CLOSED flushability guards (BOTH before the --dry-run branch, so a
  // dry-run on a flushable ref is STILL refused — never a preview of a bypass).
  //   (a) the DEFAULT predicate, verbatim from the flush loop.
  const retireWouldFlushDefault = releaseWouldFlushByDefaultGate(vStatus, vRef, ref);
  if (retireWouldFlushDefault) {
    fail(`retire refused: "${ref}" would flush (last_validation.status is pass and names ${ref}) `
      + '— flush it, do not retire (fail-closed truth-gate)', 1);
  }
  //   (b) the SWEEP predicate — closedRefs() called UNCONDITIONALLY for retire
  //   (regardless of whether --sweep was also passed).
  if (closedRefs(eventsPath).has(ref)) {
    const noRuns = entry.runs.length === 0;
    fail(`retire refused: "${ref}" would flush (a committed work_item_closed event exists for ${ref} in EVENTS.jsonl) `
      + (noRuns
        ? `— but it carries no agent_runs, so the flush skips it: use --release ${ref} (the exit for a closed work item with no flushable telemetry), not --retire`
        : '— flush it, do not retire (fail-closed truth-gate)'), 1);
  }

  // 3) Build the audit record — compact discarded_runs read VERBATIM off the
  // entry's own parsed runs (no re-derivation, no re-scoring).
  const discardedRuns = entry.runs.map(r => ({
    role: r.role ?? null,
    model_id: r.model_id ?? null,
    duration_seconds: typeof r.duration_seconds === 'number' ? r.duration_seconds : (r.duration_seconds ?? null),
  }));
  const event = {
    v: 1,
    ts: nowIsoStr,
    actor: actorSlug(),
    event: 'metric_retired',
    ref,
    payload: { reason: reason ?? null, discarded_runs: discardedRuns },
  };
  // Same JSON-round-trip safety guard buildEntry applies to ledger entries.
  const roundTrip = JSON.parse(JSON.stringify(event));
  if (JSON.stringify(roundTrip) !== JSON.stringify(event)) {
    fail(`internal guard: metric_retired event for ${ref} is not JSON-round-trip stable — refusing to append`, 1);
  }

  // 4) --dry-run: report the plan, write nothing (guards already passed above).
  if (opts.dryRun) {
    console.log(JSON.stringify({
      dry_run: true,
      retire: ref,
      reason: reason ?? null,
      would_remove_from_state: true,
      event,
    }, null, 2));
    exit(0);
  }

  // 5) Mutate a COPY of origLines via the EXISTING surgical helper (drops the
  // whole metrics: block when it empties). Retire never touches the verdict
  // blocks — a stranded non-work-item was never wired into them.
  const lines = [...origLines];
  removeMetricsEntries(lines, [ref]);
  bumpUpdatedAt(lines, nowIsoStr);

  // 6) In-memory pre-validation (same structural invariants as the flush path).
  const mDups = duplicateKeys(lines);
  const mConf = inlineChildConflicts(lines);
  if (mDups.length > 0 || mConf.length > 0) {
    fail('integrity refusal: the planned STATE cleanup would violate structural invariants '
      + `(duplicates: [${mDups.map(d => d.key).join(', ')}], inline conflicts: [${mConf.map(c => c.key).join(', ')}]) `
      + '— nothing written, original preserved', 1);
  }

  // 7) LEDGER(EVENTS)-BEFORE-STATE: the audit record is durable before STATE
  // changes at all. Direct append-only fs.appendFileSync (never a rewrite).
  fs.mkdirSync(path.dirname(eventsPath), { recursive: true });
  fs.appendFileSync(eventsPath, `${JSON.stringify(event)}\n`);

  // 8) STATE commit via the engine's atomic tmp + concurrency recheck + rename.
  writeState(statePath, lines, trailingNewline, raw);

  // 9) Post-commit check-state; red => exit 1 with a recovery file.
  const check = spawnSync(process.execPath, [path.join(SCRIPT_DIR, 'check-state.mjs'), statePath], { encoding: 'utf8' });
  if (check.status !== 0) {
    const recovery = `${statePath}.pre-flush-${nowIsoStr.replace(/[-:]/g, '')}`;
    fs.writeFileSync(recovery, raw);
    fail(`post-commit check-state FAILED — pre-flush STATE saved to ${recovery} for recovery:\n${check.stdout}${check.stderr}`, 1);
  }

  console.log(`Retired: ${ref} -> ${path.relative(process.cwd(), eventsPath)} (metric_retired)`);
  console.log(`check-state: OK (${path.relative(process.cwd(), statePath)})`);
  exit(0);
}

// --- R-GUARD flush-time forensic backstop (S2/3, SPEC-0113) ----------------------------
//
// WARN-only, never blocks (mirrors the token-capture warn-don't-block posture).
// HONEST SCOPE (verbatim from SPEC-0113 RR-2, MUST NOT be softened):
// docs/ai/STATE.yaml is GITIGNORED, so there is NO git history of STATE writes —
// the intake's original design-option (d) sketch ("git log --follow on STATE,
// cross each mutation timestamp against the recorded agent_runs windows") is NOT
// honestly implementable: a per-field STATE write leaves no durable, independent
// timestamp to place inside or outside a subagent window. Rather than fake a
// timeline, this implements the honestly-detectable subset:
//   S2  — strategy PROVENANCE: the sanctioned writers always stamp a
//              recognizable source (SKILL_INTAKE -> `intake`; PLANNING -> a
//              `docs/**.md` spec path). A flushed ride whose recorded strategy
//              has any other / absent source is flagged.
//   S3a — the same check narrowed to a rigor-DOWNGRADE lane (untested |
//              direct), the exact class SPEC-0109 RR-3 asked R-GUARD to watch.
//   S3b — EVENTS.jsonl append-only predicate: EVENTS *is* committed, so a
//              working-tree line count below the committed one = a truncation/
//              rewrite (append-only violation). Degrades silently outside git.
// None of this makes a rogue subagent write impossible; it is a forensic
// detector for the case S1's env-marker guard (state.mjs) cannot stop
// (an agent that unset the marker). Not proof — a signal.

function nlCount(s) {
  let c = 0;
  for (let i = 0; i < s.length; i += 1) if (s[i] === '\n') c += 1;
  return c;
}

// EVENTS.jsonl append-only predicate: working-tree line count vs HEAD. Returns a
// WARNING string on a shrink, else null. Outside a repository, before the first
// commit and for an untracked file it is null; a committed file that git cannot
// read gives a NOT CHECKED warning (spec-large-ledger-loses-committed-lines).
function eventsAppendOnlyWarning(eventsPath) {
  try {
    if (!fs.existsSync(eventsPath)) return null;
    const dir = path.dirname(eventsPath);
    const root = spawnSync('git', ['-C', dir, 'rev-parse', '--show-toplevel'], { encoding: 'utf8' });
    if (root.status !== 0 || !root.stdout) return null;
    const top = root.stdout.trim();
    // git returns the canonical (realpath) toplevel; resolve eventsPath the same
    // way so path.relative is not defeated by a symlinked tmp dir (macOS
    // /tmp -> /private/tmp, /var -> /private/var).
    const rel = path.relative(top, fs.realpathSync(eventsPath));
    if (rel.startsWith('..') || path.isAbsolute(rel)) return null;   // outside this repo
    if (spawnSync('git', ['-C', top, 'rev-parse', '--verify', '--quiet', 'HEAD']).status !== 0) return null;   // no commit yet
    let headBytes;
    try {
      headBytes = committedBytes(top, 'HEAD', rel);
    } catch (e) {
      return `WARNING R-GUARD EVENTS append-only — NOT CHECKED: git cannot read HEAD:${rel} `
        + `(${String(e.stderr || e.message).trim().split('\n')[0]})`;
    }
    if (headBytes === null) return null;   // not in this tree
    const headLines = nlCount(headBytes.toString('utf8'));
    const workLines = nlCount(fs.readFileSync(eventsPath, 'utf8'));
    if (workLines < headLines) {
      // dispatch-state-sweep D18 (Spec-AC-20): EVENTS.jsonl is append-only
      // (RFC-0001) — discarding the working tree back onto HEAD is exactly
      // the operation the rule forbids, so the remedy for a detected shrink
      // can never name that command. The honest remedy is to re-append the
      // missing lines.
      const missing = headLines - workLines;
      return `WARNING R-GUARD EVENTS append-only — docs/ai/EVENTS.jsonl has ${workLines} line(s) but HEAD has `
        + `${headLines} (a shrink = truncation/rewrite; EVENTS is append-only per RFC-0001 — re-append the `
        + `missing ${missing} line(s); SPEC-0113 S3, forensic not proof)`;
    }
    return null;
  } catch {
    return null;
  }
}

// Assemble the forensic WARNs for the refs actually flushed under the recorded
// strategy. `strategySel`/`strategySrc` are the singleton STATE values.
function rGuardForensicWarnings(flushedRefs, strategySel, strategySrc, eventsPath) {
  const warnings = [];
  if (flushedRefs.length > 0 && strategySel !== null && strategySel !== 'undecided') {
    const src = strategySrc;
    const sanctioned = src === 'intake' || (typeof src === 'string' && /\.md$/i.test(src));
    if (!sanctioned) {
      const refs = flushedRefs.join(', ');
      const srcShown = src === null ? 'null' : `"${src}"`;
      if (strategySel === 'untested' || strategySel === 'direct') {
        warnings.push(`WARNING ${refs}: R-GUARD rigor-downgrade risk — implementation_strategy "${strategySel}" `
          + `(a no/low-test lane) recorded with a non-sanctioned source ${srcShown} (SPEC-0109 RR-3): a subagent `
          + 'strategy-flip can silently downgrade rigor — verify provenance (forensic not proof; SPEC-0113 S3)');
      } else {
        warnings.push(`WARNING ${refs}: R-GUARD strategy provenance — implementation_strategy.source ${srcShown} `
          + 'is neither "intake" nor a spec-path (docs/**.md); a sanctioned set-strategy always stamps one, so this '
          + 'may be an out-of-contract STATE write (forensic not proof; SPEC-0113 S2)');
      }
    }
  }
  const evWarn = eventsAppendOnlyWarning(eventsPath);
  if (evWarn) warnings.push(evWarn);
  return warnings;
}

// --- main -----------------------------------------------------------------------------------

// --- --recover-archives (recover-archived-state-runs D2-D5) --------------------------
// Role runs that only an ARCHIVED STATE copy still holds are appended to METRICS.jsonl
// as one historical line per ref, built by the unchanged buildEntry and marked
// `reconstructed`. The verdict fields are null: a recovered line is never a PASS.

const RECOVERY_VERDICT = null;
const RECOVERY_REASON = 'role runs held only by archived STATE copies; recovered by metrics-flush --recover-archives (recover-archived-state-runs); verdict unknown';
const RECOVER_FIELDS = ['model_id', 'ended_utc', 'duration_seconds', 'tokens_in', 'tokens_out', 'tokens_total', 'cost_usd', 'note', 'verdict', 'prompt_hash', 'harness', 'requested_model', 'actual_model', 'requested_effort', 'effort_applied', 'cache_read_tokens', 'cache_creation_tokens', 'tdd_tests'];

const roleStartKey = (ref, run) => JSON.stringify([ref, run.role ?? null, run.started_utc]);

// Every STATE copy under the named paths, sorted by absolute path, each read once.
// Directories are walked without following symbolic links.
function archiveCopies(paths, stateReal, includeFocus) {
  const found = new Set();
  const excluded = [];
  const walk = (dir) => {
    for (const d of fs.readdirSync(dir, { withFileTypes: true })) {
      const p = path.join(dir, d.name);
      if (d.isDirectory()) walk(p);
      else if (d.isFile() && d.name.startsWith('STATE') && d.name.includes('.yaml')) found.add(p);
    }
  };
  for (const p of paths) {
    if (fs.statSync(p).isDirectory()) walk(p); else found.add(p);
  }
  const kept = [];
  for (const p of [...found].sort()) {
    let real = p;
    try { real = fs.realpathSync(p); } catch { /* unreadable: the read step notes it */ }
    if (real === stateReal && !includeFocus) excluded.push(p); else kept.push(p);
  }
  return { copies: kept, excluded };
}

// Exact ref_id summary lines of the ledger: the (ref, role, started_utc) keys
// they hold (deliberately weaker than runIdentity) and how many lines each ref has.
function ledgerRoleStarts(metricsPath) {
  const held = new Set();
  const lines = new Map();
  if (!fs.existsSync(metricsPath)) return { held, lines };
  for (const line of fs.readFileSync(metricsPath, 'utf8').split(/\r?\n/)) {
    const t = line.trim();
    if (t === '' || t.startsWith('#')) continue;
    try {
      const o = JSON.parse(t);
      if (!isMetricsFlushRecord(o)) continue;
      lines.set(o.ref_id, (lines.get(o.ref_id) ?? 0) + 1);
      for (const r of Array.isArray(o.agent_runs) ? o.agent_runs : []) {
        if (typeof r?.started_utc === 'string') held.add(roleStartKey(o.ref_id, r));
      }
    } catch { /* best-effort matching probe */ }
  }
  return { held, lines };
}

function sourceLabel(p) {
  const posix = p.split(path.sep).join('/');
  const idx = ['/docs/ai/', '/.git/aai/'].map((m) => posix.indexOf(m)).filter((i) => i >= 0);
  if (idx.length > 0) return posix.slice(Math.min(...idx) + 1);
  return path.relative(process.cwd(), p).split(path.sep).join('/');
}

function liveRun(live, ref, run) {
  const e = live.find((x) => x.ref === ref);
  return e ? e.runs.find((r) => r.role === run.role && r.started_utc === run.started_utc) : undefined;
}

function printRecoveryPlan(plan) {
  console.log(JSON.stringify(plan, null, 2));
}

function handleRecoverArchives(opts) {
  const cwd = process.cwd();
  const statePath = path.resolve(cwd, opts.state);
  const metricsPath = path.resolve(cwd, opts.metrics);
  const pricingPath = path.resolve(cwd, opts.pricing);
  const named = opts.archive.length > 0 ? opts.archive : ['docs/ai/archive'];
  const roots = [];
  for (const a of named) {
    const abs = path.resolve(cwd, a);
    if (!fs.existsSync(abs)) {
      if (opts.archive.length === 0) continue; // absent default directory: no copies
      fail(`--archive path not found: ${abs}`);
    }
    roots.push(abs);
  }
  if (!fs.existsSync(statePath)) fail(`STATE file not found: ${statePath} (needed read-only to tell which ride is in flight)`, 1);
  const stateLines = splitLines(fs.readFileSync(statePath, 'utf8')).lines;
  const focusRef = scalarOrNull(readScalar(stateLines, 'current_focus', 'ref_id'));
  const live = parseMetricsEntries(stateLines).entries;

  const nowMs = opts.now ? Date.parse(opts.now) : Date.now();
  const nowIso = new Date(nowMs).toISOString().replace(/\.\d+Z$/, 'Z');
  const pricing = loadCostPricing(cwd, pricingPath);
  const notes = [];
  let stateReal = statePath;
  try { stateReal = fs.realpathSync(statePath); } catch { /* checked above */ }
  const { copies, excluded } = archiveCopies(roots, stateReal, opts.includeFocus);
  for (const p of excluded) notes.push(`NOTE ${p}: is the --state file, not an archived copy; excluded`);

  // D2 archive side: one run per (ref, role, started_utc), the first-sorted copy wins.
  const byKey = new Map();
  const readCopies = [];
  for (const file of copies) {
    let lines;
    try { lines = splitLines(fs.readFileSync(file, 'utf8')).lines; } catch (err) {
      notes.push(`NOTE ${file}: copy could not be read (${err.code ?? err.message}); skipped`);
      continue;
    }
    const { entries } = parseMetricsEntries(lines);
    readCopies.push({ file, lines, entries });
    for (const e of entries) {
      for (const run of e.runs) {
        if (typeof run.started_utc !== 'string') {
          notes.push(`NOTE ${e.ref} ${run.role ?? 'null'}: run without started_utc in ${file} not recovered`);
          continue;
        }
        const key = roleStartKey(e.ref, run);
        const cand = { ref: e.ref, run, file };
        if (byKey.has(key)) { noteConflict(byKey.get(key), cand); continue; }
        byKey.set(key, { ...cand, diff: new Set(), files: new Set([file]) });
      }
    }
  }
  for (const w of byKey.values()) {
    if (w.diff.size > 0) {
      notes.push(`NOTE ${w.ref} ${w.run.role} ${w.run.started_utc}: archive copies disagree on ${RECOVER_FIELDS.filter((f) => w.diff.has(f)).join(', ')}; kept ${w.file}`);
    }
  }

  // D2 ledger side: a run is held when the ref's summary lines hold its role and started_utc.
  const { held, lines: lineCount } = ledgerRoleStarts(metricsPath);
  for (const extra of opts.heldIn) {
    const more = ledgerRoleStarts(path.resolve(cwd, extra));
    for (const k of more.held) held.add(k);
    for (const [ref, n] of more.lines) lineCount.set(ref, Math.max(lineCount.get(ref) ?? 0, n));
  }
  const perRef = new Map();
  let notHeld = 0;
  for (const w of byKey.values()) {
    const { ref, run } = w;
    if (held.has(roleStartKey(ref, run))) continue;
    notHeld += 1;
    if (!perRef.has(ref)) perRef.set(ref, []);
    perRef.get(ref).push(w);
  }
  const runsHeld = byKey.size - notHeld;

  const SKIP_FOCUS = `current focus of ${opts.state} (in flight; its runs reach the ledger through its own flush)`;
  const skipped = {};
  const built = [];
  const liveLines = [];
  let runsRecovered = 0;
  let tokensTotal = 0;
  for (const ref of [...perRef.keys()].sort()) {
    if (ref === focusRef && !opts.includeFocus) { skipped[ref] = SKIP_FOCUS; continue; }
    const items = perRef.get(ref);
    const runs = items.map((w) => {
      const { run } = w;
      const src = liveRun(live, ref, run) ?? run;
      return src;
    });
    const order = runs.map((r, i) => ({ r, i })).sort((a, b) => (a.r.started_utc < b.r.started_utc ? -1 : a.r.started_utc > b.r.started_utc ? 1
      : (String(a.r.role) < String(b.r.role) ? -1 : String(a.r.role) > String(b.r.role) ? 1 : a.i - b.i))).map((x) => x.r);
    const numOf = (field) => {
      for (const c of readCopies) {
        const e = c.entries.find((x) => x.ref === ref);
        if (e && typeof e[field] === 'number') return e[field];
      }
      return null;
    };
    let title = null;
    for (const c of readCopies) {
      const doc = workItemDocPath(c.lines, ref);
      const t = doc ? titleFor(cwd, doc) : null;
      if (t !== null) { title = t; break; }
    }
    const instants = order.map((r) => (typeof r.ended_utc === 'string' ? r.ended_utc : r.started_utc)).sort();
    const prior = { lines: lineCount.get(ref) ?? 0 };
    const sources = [...new Set(items.flatMap((w) => [...w.files]).map(sourceLabel))].sort();
    const { ledgerEntry } = buildEntry({
      ref, runs: order, intake: numOf('intake'), reviews: numOf('reviews'),
      segment: prior.lines > 0 ? prior.lines + 1 : undefined,
    }, {
      pricing, nowMs, dateUtc: instants[instants.length - 1].slice(0, 10), reviewsFromTicks: null,
      title, strategy: null, waiver: null, verdictBasis: null, eventsPath: null, vRef: null, vRunAt: null,
    });
    ledgerEntry.strategy = null;
    ledgerEntry.verdict_basis = null;
    ledgerEntry.verdict = RECOVERY_VERDICT;
    ledgerEntry.reliability.verdict_after_last_implementer = null;
    ledgerEntry.reconstructed = { source: sources.join(';'), reason: RECOVERY_REASON, recovered_utc: nowIso };
    const roundTrip = JSON.stringify(JSON.parse(JSON.stringify(ledgerEntry)));
    if (roundTrip !== JSON.stringify(ledgerEntry)) fail(`internal guard: recovery entry for ${ref} is not JSON-round-trip stable — refusing to append`, 1);
    built.push(ledgerEntry);
    runsRecovered += order.length;
    for (const r of ledgerEntry.agent_runs) if (typeof r.tokens_total === 'number') tokensTotal += r.tokens_total;
    const liveHeld = live.find((x) => x.ref === ref);
    const liveCount = liveHeld ? order.filter((r) => liveHeld.runs.includes(r)).length : 0;
    if (liveCount > 0) liveLines.push(`  live: ${ref} ${liveCount} runs also in ${opts.state}; a later flush treats them as held`);
  }
  built.sort((a, b) => (a.date_utc < b.date_utc ? -1 : a.date_utc > b.date_utc ? 1 : (a.ref_id < b.ref_id ? -1 : a.ref_id > b.ref_id ? 1 : 0)));
  const skipLines = Object.entries(skipped).map(([r, why]) => `SKIP ${r}: ${why}`);
  const continuation = built.filter((e) => e.flush_segment !== undefined).length;
  const summary = {
    copies: copies.length, runs_distinct: byKey.size, runs_held: runsHeld, runs_recovered: runsRecovered,
    refs: built.length, continuation, tokens_total: tokensTotal, skipped: skipLines.length,
  };
  const plan = { mode: 'recover-archives', ...summary, notes: [...notes, ...skipLines], entries: built };
  if (opts.dryRun) { printRecoveryPlan(plan); exit(0); }

  if (built.length > 0) {
    fs.mkdirSync(path.dirname(metricsPath), { recursive: true });
    let lead = '';
    if (fs.existsSync(metricsPath)) {
      const buf = fs.readFileSync(metricsPath);
      if (buf.length > 0 && buf[buf.length - 1] !== 0x0a) lead = '\n';
    }
    fs.appendFileSync(metricsPath, lead + built.map((e) => JSON.stringify(e) + '\n').join(''));
  }
  for (const n of notes) console.log(n);
  for (const s of skipLines) console.log(s);
  for (const e of built) {
    const live1 = liveLines.find((l) => l.startsWith(`  live: ${e.ref_id} `));
    console.log(`Recovered: ${e.ref_id} -> ${path.relative(cwd, metricsPath)} (${e.agent_runs.length} runs${e.flush_segment !== undefined ? `, flush_segment ${e.flush_segment}` : ''})`);
    if (live1) console.log(live1);
  }
  console.log(`RECOVER SUMMARY copies=${summary.copies} runs=${summary.runs_distinct} held=${summary.runs_held} recovered=${summary.runs_recovered} refs=${summary.refs} continuation=${summary.continuation} skipped=${summary.skipped} tokens_total=${summary.tokens_total}`);
  exit(0);
}

function noteConflict(winner, cand) {
  for (const f of RECOVER_FIELDS) {
    if (JSON.stringify(winner.run[f]) !== JSON.stringify(cand.run[f])) winner.diff.add(f);
  }
  winner.files.add(cand.file);
}

function main() {
  const opts = parseArgs(process.argv);
  // --recover-archives: structurally disjoint, entered before the STATE read of
  // the flush path (like --retire/--release), so no-flag behavior is unchanged.
  if (opts.recoverArchives) {
    handleRecoverArchives(opts);
    return; // unreached — handleRecoverArchives always exit()s.
  }
  const statePath = path.resolve(process.cwd(), opts.state);
  const metricsPath = path.resolve(process.cwd(), opts.metrics);
  const ticksPath = path.resolve(process.cwd(), opts.ticks);
  const pricingPath = path.resolve(process.cwd(), opts.pricing);
  // opts.events resolves to a path but is only ever READ, and only under
  // --sweep (D1/D2, metrics-flush-strands-completed-refs); the default
  // (no-flag) path never opens it — flush still never WRITES/creates
  // EVENTS.jsonl (SPEC-0054/CHANGE-0038: close-work-item.mjs owns the close
  // lifecycle).
  const eventsPath = path.resolve(process.cwd(), opts.events);
  if (!fs.existsSync(statePath)) fail(`STATE file not found: ${statePath}`);

  const raw = fs.readFileSync(statePath, 'utf8');
  const { lines: origLines, trailingNewline } = splitLines(raw);
  const dups = duplicateKeys(origLines);
  if (dups.length > 0) {
    fail(`refusing to flush: STATE has duplicate top-level key(s) [${dups.map(d => d.key).join(', ')}] `
      + `— repair first with: node .aai/scripts/check-state.mjs --repair ${statePath}`, 1);
  }

  const nowMs = opts.now ? Date.parse(opts.now) : Date.now();
  const nowIsoStr = new Date(nowMs).toISOString().replace(/\.\d+Z$/, 'Z');
  const dateUtc = nowIsoStr.slice(0, 10);
  const root = repoRootOf(statePath);
  const stateDir = path.dirname(statePath);
  const pricing = loadCostPricing(root, pricingPath);
  const inLedger = ledgerRunCounts(metricsPath);
  const reviewsFromTicks = ticksReviewMinutes(ticksPath);
  // D1/D2: the closed-event set is read ONLY under --sweep (never opened on
  // the default path, keeping the "flush never touches EVENTS" invariant
  // intact for TEST-012/019 et al.). The done-status lookup is a pure
  // in-memory re-read of origLines (already loaded) — cheap either way.
  const closed = opts.sweep ? closedRefs(eventsPath) : new Set();
  const { items: workItemsList } = parseWorkItems(origLines);
  const statusByRef = new Map(workItemsList.map(it => [it.ref_id, it.status]));

  const { entries } = parseMetricsEntries(origLines);
  const vStatus = readScalar(origLines, 'last_validation', 'status');
  const vRef = scalarOrNull(readScalar(origLines, 'last_validation', 'ref_id'));
  // BLOCKING-1 corroboration source (ii): read alongside vStatus/vRef so the
  // gate below can tell whether last_validation's own fail postdates a stale
  // pass event, never re-read per-ref inside the loop.
  const vRunAt = scalarOrNull(readScalar(origLines, 'last_validation', 'run_at_utc'));
  // The waiver recorded against this validation, read BEFORE any reset (F-2).
  // Only a record the gate itself would accept is durable-worthy; a broken one
  // is left where it is, which is what the gate already refuses on.
  const vWaiverParse = parseWaiver((readValidationBlock(raw) ?? {}).notes ?? '');
  const vWaiver = vWaiverParse.present && vWaiverParse.ok ? vWaiverParse : null;
  const rRequired = readScalar(origLines, 'code_review', 'required') === 'true';
  const rStatus = readScalar(origLines, 'code_review', 'status');
  const focusRef = scalarOrNull(readScalar(origLines, 'current_focus', 'ref_id'));
  // Round-7 (PR #378 P2): the PRE-flush `code_review.scope_ref_id`, read once
  // off the untouched original STATE — applyPartialReset's scope binding
  // below falls back to this when the current-focus ref is not among the
  // refs this reset flushed, so an existing scope binding that already names
  // one of them survives instead of being overwritten by array order.
  const existingScopeRef = scalarOrNull(readScalar(origLines, 'code_review', 'scope_ref_id'));
  // Truth-scoring R5: the strategy singleton is scoped to the refs the PASS
  // verdict names (every flushed ref, by the gate above) — 'undecided' or an
  // absent block records null, never a guess.
  const stratSel = scalarOrNull(readScalar(origLines, 'implementation_strategy', 'selected'));
  const strategy = stratSel !== null && stratSel !== 'undecided' ? stratSel : null;
  // R-GUARD S2/3 (SPEC-0113): the strategy's recorded provenance — read for
  // the flush-time forensic backstop below (never affects the ledger entry).
  const stratSrc = scalarOrNull(readScalar(origLines, 'implementation_strategy', 'source'));

  // --retire (SPEC-0075-spec-retire-stranded-nonworkitem-metric): a
  // structurally-disjoint branch that NEVER reaches the default flush loop —
  // this is what keeps the no---retire behavior byte-unchanged by construction.
  if (opts.retire !== null) {
    handleRetire({
      ref: opts.retire, reason: opts.reason, entries, vStatus, vRef,
      eventsPath, statePath, origLines, trailingNewline, raw, nowIsoStr, opts,
    });
    return; // unreached — handleRetire always exit()s.
  }

  // --release (done-work-item-stays-in-current-focus): the closed-work-item
  // exit, branched to before the flush loop like --retire above.
  if (opts.release !== null) {
    handleRelease({
      ref: opts.release, reason: opts.reason, entries, vStatus, vRef, focusRef, statusByRef, existingScopeRef,
      eventsPath, metricsPath, statePath, origLines, trailingNewline, raw, nowIsoStr, opts,
    });
    return; // unreached — handleRelease always exit()s.
  }

  // An explicitly named --ref that is not a candidate at all is not an empty
  // success: it used to print an empty plan and exit 0, which let a caller read
  // "flushed" off a ref that was never even considered.
  if (opts.ref !== null && !entries.some(e => e.ref === opts.ref)) {
    fail(`--ref "${opts.ref}" is not a flush candidate: it is not present in metrics.work_items. `
      + `If it is a closed work item with no recorded telemetry, release it with --release ${opts.ref}; `
      + 'if it is a metrics entry that is not a work item, retire it with --retire', 1);
  }

  const skipped = {};
  const toFlush = [];
  const toResume = [];
  const sweptRefs = [];
  // ARCHIVE ELIGIBILITY IS A POSITIVE PROPERTY, CARRIED FROM THE DEFAULT GATE.
  // An archive record CLAIMS that a validation PASS existed and merely MOVED
  // to the ledger, and only the DEFAULT predicate below establishes that. It
  // is collected here as an ALLOWLIST rather than derived downstream by
  // subtracting `sweptRefs`, because subtraction only ever covers the lanes
  // somebody remembered to subtract: the RESUME branch never enters
  // `sweptRefs` at all, so `partialRefs.filter(r => !sweptRefs.includes(r))`
  // was a no-op for every resumed ref and minted the record anyway.
  const defaultOkRefs = new Set();
  // telemetry-fields-not-prose D6: which of the three sources admitted a ref
  // via the default gate — read back by buildEntry (ledgerEntry.verdict_basis)
  // and the plan/skip lines below, so the answer is never re-derived twice.
  const verdictBasisByRef = {};
  const eventWarningsByRef = {};
  for (const entry of entries) {
    const ref = entry.ref;
    if (opts.ref && ref !== opts.ref) { skipped[ref] = 'not selected (--ref restriction)'; continue; }

    // DEFAULT gate verdict admission (D6): the flush window closes at CAUSE —
    // three sources, in this FIXED order, first match wins (never reordered:
    // M14 proves a reorder still flushes the ref but mislabels the basis):
    //   1. metrics.work_items[ref].validation.status === 'pass' (D7's per-ref
    //      stamp)                                    -> basis per-ref-field
    //   2. last_validation.status === pass naming ref (byte-unchanged D2
    //      predicate)                                -> basis global-block
    //   3. the LATEST validation_verdict event for ref in EVENTS.jsonl is pass
    //      (read UNCONDITIONALLY here for the first time — Spec-AC-08 keeps
    //      it existence-guarded and read-only) AND that pass is CORROBORATED
    //      — no newer fail recorded anywhere durable for ref (BLOCKING-1,
    //      eventContradictedByNewerFail)               -> basis event
    let verdictBasis = null;
    // BLOCKING-1: set only when source 3 (event) is admitted but CANNOT be
    // corroborated — names the reason the default gate below must use
    // instead of the generic "validation verdict is ..." message, so the
    // skip is legible as a corroboration refusal rather than a plain miss.
    let eventRejectionReason = null;
    // Round-7 (PR #378 P1): set only when source 1 (per-ref field) reads
    // `pass` but a NEWER same-ref global fail vetoes it
    // (perRefPassVetoedByNewerGlobalFail) — a vetoed source 1 is NOT
    // admitted, so evaluation falls through to sources 2 and 3 exactly as if
    // source 1 had not matched at all.
    let perRefRejectionReason = null;
    if (entry.validation && entry.validation.status === 'pass'
      && !perRefPassVetoedByNewerGlobalFail(entry, ref, vStatus, vRef, vRunAt)) {
      verdictBasis = 'per-ref-field';
    } else {
      if (entry.validation && entry.validation.status === 'pass') {
        perRefRejectionReason = `a per-ref validation pass is recorded for ${ref} (metrics.work_items.${ref}.validation) but is not admitted — a newer last_validation fail is recorded for the same ref (run_at_utc ${vRunAt ?? 'unknown'})`;
      }
      if (vStatus === 'pass' && refMatches(vRef, ref)) {
        verdictBasis = 'global-block';
      } else {
        const eventWarnings = [];
        const ev = latestValidationEvent(eventsPath, ref, eventWarnings);
        if (eventWarnings.length > 0) eventWarningsByRef[ref] = eventWarnings;
        if (ev && ev.status === 'pass') {
          if (eventContradictedByNewerFail(entry, ref, ev.ts, vStatus, vRef, vRunAt)) {
            eventRejectionReason = `a validation_verdict pass event exists for ${ref} but is not admitted — a newer fail is recorded (per-ref field, last_validation, or a Validation run) after the event (ts ${ev.ts ?? 'unknown'})`;
          } else {
            verdictBasis = 'event';
          }
        }
      }
    }

    // Evaluated for EVERY selected entry, the resumed ones included. It is a
    // PURE read of the un-committed STATE (no writes, no `skipped` entry, no
    // ordering effect), so hoisting it above the resume short-circuit changes
    // nothing about which refs flush, resume or skip — it only makes the
    // predicate's ANSWER available for refs the short-circuit used to skip
    // asking about.
    let defaultReason = null;
    if (verdictBasis === null) {
      defaultReason = perRefRejectionReason ?? eventRejectionReason ?? (vStatus === 'pass'
        ? `validation verdict does not name ${ref} (last_validation.ref_id: ${vRef ?? 'null'}) — needs PASS for this ref`
        : `validation verdict is "${vStatus ?? 'null'}" (needs PASS or CANCELLED)`);
    } else if (rRequired && !['pass', 'waived'].includes(rStatus ?? '')) {
      defaultReason = `code_review required but status "${rStatus ?? 'null'}" (needs pass or waived)`;
    } else if (entry.runs.length === 0) {
      defaultReason = 'no agent_runs recorded in STATE metrics';
    }
    if (defaultReason === null) {
      defaultOkRefs.add(ref);
      verdictBasisByRef[ref] = verdictBasis;
    }

    // A ref with a ledger line is an interrupted flush only when the ledger
    // holds every STATE run; runs it lacks (a reopened ride) flush as a
    // continuation line holding just those runs (flush-drops-reopened-runs D1/D2).
    const prior = inLedger.get(ref) ?? null;
    let work = entry;
    let keptNote = '';
    if (prior !== null) {
      const fresh = freshRuns(entry.runs, prior.counts);
      if (fresh.length === 0) { toResume.push(entry); continue; }   // interrupted flush
      work = { ...entry, runs: fresh, segment: prior.lines + 1 };
      keptNote = `${fresh.length} agent_runs not in METRICS.jsonl kept in STATE (continuation of an earlier flush) — `;
    }

    if (defaultReason === null) { toFlush.push(work); continue; }

    // D1 sweep gate (STRICT / fail-closed) — an ADDITIONAL OR path, only when
    // --sweep is set; never removes/weakens what the default gate would flush.
    if (opts.sweep) {
      if (entry.runs.length === 0) {
        skipped[ref] = keptNote + 'no agent_runs recorded in STATE metrics';
        continue;
      }
      if (!closed.has(ref)) {
        skipped[ref] = keptNote + 'no durable work_item_closed event in EVENTS.jsonl — fail-closed';
        continue;
      }
      const status = statusByRef.get(ref);
      if (status !== 'done') {
        skipped[ref] = `${keptNote}active_work_items status is "${status ?? 'null'}" (needs done for --sweep; in-flight items are never swept) — fail-closed`;
        continue;
      }
      toFlush.push(work);
      sweptRefs.push(ref);
      continue;
    }

    skipped[ref] = keptNote + defaultReason;
  }

  // Build ledger entries + warnings in memory FIRST.
  const built = toFlush.map(entry => buildEntry(entry, {
    pricing,
    nowMs,
    dateUtc,
    reviewsFromTicks,
    title: titleFor(root, workItemDocPath(origLines, entry.ref)),
    strategy,
    // Scope-bound exactly as the gate binds it: the record must NAME this ref.
    waiver: vWaiver !== null && refMatchesScope(vWaiver.ref, entry.ref) ? vWaiver : null,
    verdictBasis: verdictBasisByRef[entry.ref] ?? null,
    // D17 (Spec-AC-19): read-only inputs for verdict_after_last_implementer —
    // the same EVENTS path and last_validation fields the gate above reads.
    eventsPath, vRef, vRunAt,
  }));
  // Malformed EVENTS.jsonl lines encountered while resolving source 3 (D6) —
  // surfaced exactly like every other degrade-and-report NOTE, never a crash.
  const eventNoteWarnings = toFlush.concat(toResume)
    .flatMap(e => eventWarningsByRef[e.ref] ?? []);

  const completedRefs = [...toFlush.map(e => e.ref), ...toResume.map(e => e.ref)];

  // Mutate a COPY of the lines in memory (surgical edits only).
  const lines = [...origLines];
  let fullReset = false;
  let partialRefs = [];
  // Did the waiver reach the ledger? If not, the reset below would be the last
  // moment it existed anywhere, so it is carried into the reset note AND
  // reported as a WARNING. A waiver is never lost quietly (F-2).
  const waiverPersistedRefs = built
    .filter(b => b.ledgerEntry.validation_waiver !== undefined)
    .map(b => b.ledgerEntry.ref_id);
  const carryWaiver = vWaiver !== null && waiverPersistedRefs.length === 0
    ? formatWaiver(vWaiver)
    : null;
  const waiverWarnings = [];
  if (vWaiver !== null && waiverPersistedRefs.length === 0 && completedRefs.length > 0) {
    waiverWarnings.push(`WARNING validation waiver for ${vWaiver.ref} (by=${vWaiver.by} at=${vWaiver.at}) reached NO flushed ledger entry `
      + `(flushed: ${completedRefs.join(', ') || 'none'}) — it is PRESERVED verbatim in last_validation.notes rather than dropped, `
      + 'but no ride in METRICS.jsonl records it and the factory report will not show it');
  }
  if (completedRefs.length > 0) {
    removeMetricsEntries(lines, completedRefs);
    removeDoneWorkItems(lines, completedRefs);
    const { items: remaining } = parseWorkItems(lines);
    fullReset = remaining.length === 0 || remaining.every(it => it.status === 'done');
    if (fullReset) {
      applyFullReset(lines, carryWaiver);
    } else {
      partialRefs = completedRefs.filter(r => r === focusRef || refMatches(vRef, r));
      // ARCHIVE ELIGIBILITY IS NOT RESET ELIGIBILITY. An archive record is a
      // claim that a validation PASS existed and merely MOVED to the ledger,
      // and only the DEFAULT gate establishes that (it demands
      // `last_validation.status: pass` NAMING the ref, plus a pass-or-waived
      // `code_review` where required). Every OTHER route into this reset
      // substitutes something weaker: `--sweep` takes a durable
      // `work_item_closed` event plus `status: done` in place of the PASS, and
      // the RESUME branch takes the ledger already holding every STATE run — which can
      // be a swept line, or a line from any earlier same-day flush. Both are
      // sound for RETIRING stranded metrics and neither is a basis for opening
      // the PR gate: minting a record there hands a ride that never validated
      // an opening it never had. (Pre-spec-dispatch-state-sweep-D4, this same
      // reset ALSO zeroed `code_review.required`, so a false archive plus that
      // zeroing together made BOTH SKILL_PR preconditions read satisfied for a
      // ride that satisfied neither — D4 closed the `required` half; the
      // archive-eligibility allowlist below closes the other.)
      //
      // So eligibility is taken from the ALLOWLIST the gate loop built, never
      // by subtracting a lane. A subtraction has to enumerate the ways in
      // (and `sweptRefs` alone missed the resume branch entirely); the
      // allowlist enumerates the one way that EARNS the claim, and every lane
      // that does not satisfy the default predicate resets BYTE-UNCHANGED and
      // archives nothing. A ref that DOES satisfy it still archives, whether
      // it flushed here or is being resumed after an interrupted flush.
      const archiveRefs = partialRefs.filter(r => defaultOkRefs.has(r));
      if (partialRefs.length > 0) applyPartialReset(lines, partialRefs, nowIsoStr, carryWaiver, archiveRefs, focusRef, existingScopeRef);
    }
    bumpUpdatedAt(lines, nowIsoStr);
  }

  // In-memory pre-validation: the mutated STATE must pass the structural
  // invariants BEFORE anything is written (integrity refusal otherwise).
  const mDups = duplicateKeys(lines);
  const mConf = inlineChildConflicts(lines);
  if (mDups.length > 0 || mConf.length > 0) {
    fail(`integrity refusal: the planned STATE cleanup would violate structural invariants `
      + `(duplicates: [${mDups.map(d => d.key).join(', ')}], inline conflicts: [${mConf.map(c => c.key).join(', ')}]) `
      + '— nothing written, original preserved', 1);
  }

  // R-GUARD S2/3 forensic backstop (SPEC-0113): computed off the refs
  // actually flushed under the recorded strategy + the committed EVENTS history.
  // Include RESUMED refs (bot review P2): a flush that crashed after appending
  // the ledger but before reporting resumes those refs on the next run — they
  // were flushed under the same recorded strategy and deserve the same
  // provenance check (skipping them would let a crash window mask a WARN).
  const forensicWarnings = rGuardForensicWarnings(
    [...toFlush.map(e => e.ref), ...toResume.map(e => e.ref)], strategy, stratSrc, eventsPath);

  const report = [];
  if (opts.dryRun) {
    const plan = {
      dry_run: true,
      flush: toFlush.map(e => e.ref),
      swept: sweptRefs,
      resume: toResume.map(e => e.ref),
      skipped,
      // D6: which source admitted each default-gate-eligible ref — named
      // here so the plan itself says which of the three decided it, not just
      // that the ref flushed.
      verdict_basis: verdictBasisByRef,
      entries: built.map(b => b.ledgerEntry),
      warnings: [...built.flatMap(b => b.warnings), ...eventNoteWarnings, ...waiverWarnings],
      forensic_warnings: forensicWarnings,
      validation_waiver_persisted: waiverPersistedRefs,
      partial_reset: partialRefs,
      full_reset: fullReset,
      cleanup_planned: fullReset,
    };
    console.log(JSON.stringify(plan, null, 2));
    exit(0);
  }

  if (completedRefs.length === 0) {
    for (const [ref, why] of Object.entries(skipped)) console.log(`SKIP ${ref}: ${why}`);
    console.log('Nothing to flush.');
    exit(0);
  }

  // 1) LEDGER FIRST (durable history lives in the ledger, never in STATE).
  if (built.length > 0) {
    fs.mkdirSync(path.dirname(metricsPath), { recursive: true });
    fs.appendFileSync(metricsPath, built.map(b => JSON.stringify(b.ledgerEntry) + '\n').join(''));
  }
  if (process.env.AAI_FLUSH_INJECT_CRASH === 'after-ledger') {
    // Test-only fault hook: die between the ledger append and the STATE
    // commit — STATE must stay original; a re-run resumes cleanup-only.
    process.kill(process.pid, 'SIGKILL');
  }

  // 2) STATE commit via the engine's atomic tmp + concurrency recheck + rename.
  writeState(statePath, lines, trailingNewline, raw);

  // 3) Post-commit check-state; red => exit 1 with a recovery file.
  const check = spawnSync(process.execPath, [path.join(SCRIPT_DIR, 'check-state.mjs'), statePath], { encoding: 'utf8' });
  if (check.status !== 0) {
    const recovery = `${statePath}.pre-flush-${nowIsoStr.replace(/[-:]/g, '')}`;
    fs.writeFileSync(recovery, raw);
    fail(`post-commit check-state FAILED — pre-flush STATE saved to ${recovery} for recovery:\n${check.stdout}${check.stderr}`, 1);
  }

  // 4) Ephemeral cleanup ONLY on full reset.
  if (fullReset) cleanupEphemeral(stateDir, ticksPath, nowMs, report);

  // Report.
  for (const b of built) console.log(`Flushed: ${b.ledgerEntry.ref_id} -> ${path.relative(process.cwd(), metricsPath)}`);
  // D6: name which of the three sources admitted each ref (a swept ref, whose
  // eligibility never went through the default gate, has no basis to name).
  for (const b of built) {
    const basis = b.ledgerEntry.verdict_basis;
    if (basis !== null) console.log(`  verdict_basis: ${b.ledgerEntry.ref_id} -> ${basis}`);
  }
  for (const b of built) {
    if (b.ledgerEntry.flush_segment !== undefined) console.log(`  continuation: ${b.ledgerEntry.ref_id} flush_segment ${b.ledgerEntry.flush_segment} (${b.ledgerEntry.agent_runs.length} runs not in the ledger before this flush)`);
  }
  for (const w of eventNoteWarnings) console.log(w);
  for (const b of built) for (const w of b.warnings) console.log(w);
  // R-GUARD forensic WARNs (S2/3, SPEC-0113): visible, never blocking.
  for (const w of forensicWarnings) console.log(w);
  // The waiver's fate, always stated (F-2): named where it landed, WARNed
  // where it did not. Silence about a waiver is the failure mode this closes.
  for (const r of waiverPersistedRefs) console.log(`Validation waiver persisted to ledger entry ${r} (by=${vWaiver.by} ref=${vWaiver.ref} at=${vWaiver.at})`);
  for (const w of waiverWarnings) console.log(w);
  for (const e of toResume) console.log(`RESUME ${e.ref}: already in ledger — cleanup-only pass (interrupted flush resume, no duplicate line)`);
  for (const [ref, why] of Object.entries(skipped)) console.log(`SKIP ${ref}: ${why}`);
  if (partialRefs.length > 0) console.log(`Partial-flush reset applied (SPEC-0013 H5) for: ${partialRefs.join(', ')} — verdict blocks reset with flush provenance`);
  if (fullReset) console.log('Full reset applied: no active work remains (flush-reset defaults per .aai/STATE_FALLBACK.md)');
  for (const l of report) console.log(l);
  console.log(`check-state: OK (${path.relative(process.cwd(), statePath)})`);
  regenerateOverviewBestEffort();
  exit(0);
}

runMain(() => main());
