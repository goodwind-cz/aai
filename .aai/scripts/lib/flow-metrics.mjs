// flow-metrics.mjs — the flow events and their fold (spec-flow-metrics-waits-stalls-ci, CHANGE-0292).
//
// Four EVENTS.jsonl types record how long a ride waited on something other
// than its own work:
//   hitl_raised       { source, trigger }  a question for the owner was parked
//   hitl_answered     { source }           it was answered (source state or aai-live)
//   ride_stalled      { source, mode }     a ride ended without a PR or a parked question
//   ride_stall_ended  { source, how }      it was resumed or closed
// appendFlowEvent is their one writer; flowOf folds a ref's events into the
// `flow` object metrics-flush.mjs writes. A boundary that was never recorded
// makes its sum the string `unknown`; nothing here guesses a duration.
// Node stdlib only.

import fs from 'node:fs';
import path from 'node:path';
import { execSync } from 'node:child_process';
import { nowIso } from './iso-time.mjs';

export const FLOW_EVENT_TYPES = Object.freeze(['hitl_raised', 'hitl_answered', 'ride_stalled', 'ride_stall_ended']);
const HITL_OPEN = 'hitl_raised';
const HITL_CLOSE = 'hitl_answered';
const STALL_OPEN = 'ride_stalled';
const STALL_END = 'ride_stall_ended';

function actorSlug() {
  try {
    const email = execSync('git config user.email', { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
    return email.toLowerCase().replace(/[^a-z0-9._-]+/g, '_') || 'unknown';
  } catch {
    return 'unknown';
  }
}

// True when the ref's latest stall event (ride_stalled or ride_stall_ended), in
// timestamp order with ties in ledger order, is a ride_stalled.
export function stallOpen(events, ref) {
  let latest = null;
  let latestMs = -Infinity;
  for (const e of Array.isArray(events) ? events : []) {
    if (e.ref !== ref || !isStallEvent(e)) continue;
    const ms = Date.parse(e.ts);
    if (ms >= latestMs) { latest = e; latestMs = ms; }
  }
  return latest !== null && latest.event === STALL_OPEN;
}

// Appends one flow event line. Returns false (and writes nothing) when the
// ledger's directory does not exist: a checkout without docs/ai keeps no ledger.
// A ride_stalled while a stall of the ref is open, and a ride_stall_ended while
// none is open, are refused the same way (one stall, one ending).
export function appendFlowEvent(eventsPath, event, ref, payload) {
  if (!FLOW_EVENT_TYPES.includes(event)) throw new Error(`unknown flow event "${event}"`);
  if (typeof ref !== 'string' || ref === '') throw new Error('a flow event needs a ref');
  if (!fs.existsSync(path.dirname(eventsPath))) return false;
  if (event === STALL_OPEN && stallOpen(readFlowEvents(eventsPath) ?? [], ref)) return false;
  if (event === STALL_END && !stallOpen(readFlowEvents(eventsPath) ?? [], ref)) return false;
  const line = { v: 1, ts: nowIso(), actor: actorSlug(), event, ref, payload };
  fs.appendFileSync(eventsPath, `${JSON.stringify(line)}\n`);
  return true;
}

// Best effort for the AAI Live modules: the run or answer they record must
// never fail because its telemetry could not be written.
export function recordFlowEvent(root, event, ref, payload) {
  try {
    return appendFlowEvent(path.join(root, 'docs', 'ai', 'EVENTS.jsonl'), event, ref, payload);
  } catch (error) {
    process.stderr.write(`aai-live: WARNING ${event} for ${ref} was not recorded (${error.message})\n`);
    return false;
  }
}

// The `[HITL-<n>]` token a parked question's blocking reason carries, else null.
export function hitlTrigger(reason) {
  const m = typeof reason === 'string' ? /\[(HITL-\d+)\]/.exec(reason) : null;
  return m ? m[1] : null;
}

// Every flow event of the ledger, a bad line skipped. No path, or a file that
// cannot be read, is null: no source was read, so nothing is known.
export function readFlowEvents(eventsPath) {
  if (typeof eventsPath !== 'string') return null;
  let text;
  try { text = fs.readFileSync(eventsPath, 'utf8'); } catch { return null; }
  const out = [];
  for (const line of text.split(/\r?\n/)) {
    if (!line.includes('"event"')) continue;
    let e;
    try { e = JSON.parse(line); } catch { continue; }
    if (e && FLOW_EVENT_TYPES.includes(e.event) && typeof e.ref === 'string' && Number.isFinite(Date.parse(e.ts))) out.push(e);
  }
  return out;
}

// Pairs each opening with the first closing after it. A closing with no open
// item (the STATE clear after a Live answer) is ignored. An item still open at
// the end, opened again before it closed, or closed before it opened has no
// known duration, and then the sum is `unknown`; the count stays a number.
function pairUp(events, openType, closeType) {
  let count = 0;
  let total = 0;
  let known = true;
  let open = null;
  for (const e of events) {
    if (e.event === openType) {
      if (open !== null) known = false;
      open = { ts: e.ts };
      count += 1;
      continue;
    }
    if (e.event !== closeType) continue;
    if (open === null) continue;
    const seconds = Math.round((Date.parse(e.ts) - Date.parse(open.ts)) / 1000);
    if (Number.isFinite(seconds) && seconds >= 0) total += seconds;
    else known = false;
    open = null;
  }
  return { count, total: known && open === null ? total : 'unknown' };
}

function isStallEvent(e) {
  if (e.event === STALL_END) return true;
  return e.event === STALL_OPEN;
}

export function flowOf(events, ref) {
  if (!Array.isArray(events)) {
    return { hitl_wait_seconds: 'unknown', hitl_questions: 'unknown', stalled_seconds: 'unknown', stalls: 'unknown' };
  }
  const mine = events
    .map((e, i) => ({ e, i }))
    .filter(({ e }) => e.ref === ref)
    .sort((a, b) => (Date.parse(a.e.ts) - Date.parse(b.e.ts)) || (a.i - b.i))
    .map(({ e }) => e);
  const hitl = pairUp(mine, HITL_OPEN, HITL_CLOSE);
  const stall = pairUp(mine.filter(isStallEvent), STALL_OPEN, STALL_END);
  return {
    hitl_wait_seconds: hitl.total,
    hitl_questions: hitl.count,
    stalled_seconds: stall.total,
    stalls: stall.count,
  };
}
