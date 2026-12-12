// Stale STATE work items (CHANGE stale-state-work-items-warning).
//
// One function, scanStaleWorkItems, answers "which open work items in
// docs/ai/STATE.yaml have not been touched for N days, and which are parked".
// check-state.mjs --stale, the orchestration dispatch snapshot and
// check-committed-scope.mjs all read it, so the three never disagree.
//
// Last activity (D1): the newest EVENTS.jsonl line whose ref is the item's
// ref_id or a sub-ref `<ref_id>/...`, and the newest METRICS.jsonl agent run
// for the ref_id. Each file is read once per scan. STATE carries no
// per-item timestamp, so none is added.
//
// Parked (D2): status `blocked` AND the newest `work_item_stale` EVENTS line
// for the ref has action `park` (written by check-state.mjs --park-stale).
import fs from 'node:fs';
import path from 'node:path';
import { splitLines } from './state-core.mjs';
import { loadProjectConfig, PROJECT_CONFIG_REL } from './project-config.mjs';

export const DEFAULT_STALE_DAYS = 14;
export const STALE_DAYS_MIN = 1;
export const STALE_DAYS_MAX = 3650;
export const OPEN_STATUSES = Object.freeze(['planned', 'in_progress', 'blocked']);
const DAY_MS = 86400000;

// resolveStaleDays(root) -> { days, note }. A missing key is the default; an
// invalid value is the default plus exactly one NOTE (D3).
export function resolveStaleDays(root) {
  const cfg = loadProjectConfig(root);
  const s = cfg.staleWorkItemDays;
  if (!s || s.state === 'absent') return { days: DEFAULT_STALE_DAYS, note: null };
  const n = /^[0-9]+$/.test(s.raw) ? Number(s.raw) : NaN;
  if (s.state === 'ok' && Number.isInteger(n) && n >= STALE_DAYS_MIN && n <= STALE_DAYS_MAX) {
    return { days: n, note: null };
  }
  return {
    days: DEFAULT_STALE_DAYS,
    note: `NOTE: ${PROJECT_CONFIG_REL} stale_work_item_days "${s.raw}" is not a whole number of days from ${STALE_DAYS_MIN} to ${STALE_DAYS_MAX}; using ${DEFAULT_STALE_DAYS}`,
  };
}

// A missing ledger is empty; any other read failure is recorded in errors as
// { file, code } so the caller can say which input it could not see.
function readLines(file, rel, errors) {
  try { return fs.readFileSync(file, 'utf8').split('\n'); } catch (err) {
    if (!err || err.code !== 'ENOENT') errors.push({ file: rel, code: (err && err.code) || 'read error' });
    return [];
  }
}

function parseTime(v) {
  const t = typeof v === 'string' ? Date.parse(v) : NaN;
  return Number.isFinite(t) ? t : null;
}

// parseActiveWorkItems(lines) -> [{ ref_id, status, phase }] (same item
// shape the dispatch parser reads: `  - key: v` opens an item, `    key: v`
// continues it).
export function parseActiveWorkItems(lines) {
  const start = lines.findIndex((l) => /^active_work_items:\s*$/.test(l));
  if (start < 0) return [];
  const items = [];
  let cur = null;
  for (let i = start + 1; i < lines.length; i += 1) {
    const l = lines[i];
    if (l.trim() === '' || l.trim().startsWith('#')) continue;
    if (/^\S/.test(l)) break;
    if (/^ {2}- /.test(l)) { cur = {}; items.push(cur); }
    if (!cur) continue;
    const m = l.match(/^(?: {2}- | {4})([\w-]+):\s*(.*)$/);
    if (m) {
      const v = m[2].trim().replace(/^["']|["']$/g, '');
      cur[m[1]] = v === '' || v === 'null' ? null : v;
    }
  }
  return items.filter((it) => it.ref_id);
}

// readActivity(root, refs) -> { last: Map<ref, ms>, parkAction: Map<ref, action> }
// One pass over EVENTS.jsonl and one over METRICS.jsonl.
export function readActivity(root, refs) {
  const last = new Map();
  const lastStale = new Map(); // ref -> { t, action }
  const bump = (ref, t) => { if (t !== null && (!last.has(ref) || t > last.get(ref))) last.set(ref, t); };
  const wanted = new Set(refs);
  const readErrors = [];
  for (const line of readLines(path.join(root, 'docs/ai/EVENTS.jsonl'), 'docs/ai/EVENTS.jsonl', readErrors)) {
    if (line.trim() === '') continue;
    let ev;
    try { ev = JSON.parse(line); } catch { continue; }
    const evRef = ev && typeof ev.ref === 'string' ? ev.ref : null;
    if (!evRef) continue;
    const slash = evRef.indexOf('/');
    const id = slash < 0 ? evRef : evRef.slice(0, slash);
    if (!wanted.has(id)) continue;
    const subPrefix = `${id}/`;
    if (evRef !== id && !evRef.startsWith(subPrefix)) continue;
    const t = parseTime(ev.ts);
    bump(id, t);
    if (ev.event === 'work_item_stale' && evRef === id && t !== null) {
      const payload = ev.payload || {};
      const prev = lastStale.get(id);
      if (!prev || t >= prev.t) lastStale.set(id, { t, parked: payload.action === 'park' });
    }
  }
  for (const line of readLines(path.join(root, 'docs/ai/METRICS.jsonl'), 'docs/ai/METRICS.jsonl', readErrors)) {
    if (line.trim() === '') continue;
    let row;
    try { row = JSON.parse(line); } catch { continue; }
    if (!row || !wanted.has(row.ref_id)) continue;
    let best = null;
    for (const run of Array.isArray(row.agent_runs) ? row.agent_runs : []) {
      for (const t of [parseTime(run && run.ended_utc), parseTime(run && run.started_utc)]) {
        if (t !== null && (best === null || t > best)) best = t;
      }
    }
    bump(row.ref_id, best !== null ? best : parseTime(row.date_utc));
  }
  return { last, lastStale, readErrors };
}

// scanStaleWorkItems({ root, statePath, now }) ->
//   { days, note, items, stale: [...], parked: [ref...], ages: Map, readErrors: [{ file, code }] }
export function scanStaleWorkItems({ root, statePath, now = Date.now() }) {
  const { days, note } = resolveStaleDays(root);
  let lines;
  try { lines = splitLines(fs.readFileSync(statePath, 'utf8')).lines; } catch { lines = []; }
  const items = parseActiveWorkItems(lines);
  const { last, lastStale, readErrors } = readActivity(root, items.map((it) => it.ref_id));
  const ages = new Map(); // ref -> whole days since the last activity, null when none
  const stale = [];
  const parked = [];
  for (const it of items) {
    const st = lastStale.get(it.ref_id);
    const isParked = it.status === 'blocked' && !!st && st.parked;
    if (isParked) { parked.push(it.ref_id); continue; }
    if (!OPEN_STATUSES.includes(it.status)) continue;
    const t = last.has(it.ref_id) ? last.get(it.ref_id) : null;
    const age = t === null ? null : Math.max(0, Math.floor((now - t) / DAY_MS));
    ages.set(it.ref_id, age);
    if (age !== null && !(age >= days)) continue;
    stale.push({
      ref_id: it.ref_id,
      status: it.status,
      phase: it.phase ?? null,
      age_days: age,
      recommended: it.status === 'planned' && age === null ? 'close' : 'park',
    });
  }
  return { days, note, items, stale, parked, ages, readErrors };
}

// formatStaleBlock(result) -> lines (empty when nothing is stale and no note).
export function formatStaleBlock(result) {
  const out = [];
  if (result.note) out.push(result.note);
  for (const e of result.readErrors || []) {
    out.push(`WARN: could not read ${e.file} (${e.code}); ages and parks recorded there are unknown`);
  }
  for (const s of result.stale) {
    const age = s.age_days === null ? 'unknown' : `${s.age_days} days`;
    out.push(`WARN [INV-15] stale work item ${s.ref_id} status=${s.status} phase=${s.phase ?? 'null'} age=${age} (threshold ${result.days}) recommended=${s.recommended}`);
    out.push(`    close: node .aai/scripts/check-state.mjs --repair --close-stale ${s.ref_id}`);
    out.push(`    park:  node .aai/scripts/check-state.mjs --repair --park-stale ${s.ref_id}`);
  }
  if (result.stale.length) out.push('    keep: no command; the item is listed again at the next ride start');
  return out;
}
