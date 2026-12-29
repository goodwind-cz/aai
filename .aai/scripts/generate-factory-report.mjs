#!/usr/bin/env node
// generate-factory-report.mjs — Factory Performance Report generator
// (SPEC spec-factory-performance-report / CHANGE factory-performance-report).
//
// Answers the owner ask "how efficiently is the factory running — what does it
// deliver, how fast, at what token cost, at what quality — over time" as a
// self-contained docs/ai/factory-report.html (+ factory-report-data.json),
// assembled deterministically from the existing committed ledgers:
//   - docs/ai/METRICS.jsonl   (per-ride agent_runs, reliability, verdict)
//   - docs/ai/EVENTS.jsonl    (work_item_closed timestamps)
//   - docs/releases/*.md      (links.members release grouping)
//   - docs/ai/decisions.jsonl (typed follow_up registry — CHANGE-0142)
//
// It is NOT generate-dashboard.mjs (per-operation activity telemetry, keyed on
// tokens_in/out which are null across this repo) nor generate-overview.mjs
// (stakeholder "what shipped" cards). It is the time-series efficiency layer
// none of the three provide, built by REUSING the proven pieces of
// generate-overview.mjs (inline self-contained render, the shared
// lib/usage-note.mjs token grammar, readReleaseMembers grouping, the
// work_item_closed close-date map) and mirroring metrics-report.mjs honesty:
// TOKENS ONLY, null preserved, never a fabricated USD figure, no LLM parsing
// of prose notes.
//
// Usage: node .aai/scripts/generate-factory-report.mjs
//          [--output <html path>] [--data-only]
//          [--metrics <path>] [--events <path>] [--releases <dir>]
//          [--decisions <path>] [--ci-window-days <n>]
// Read-only over inputs; writes only the two output files. Node stdlib only,
// zero network (docs/TECHNOLOGY.md). Always exits 0 on a readable/absent
// ledger; a malformed JSONL line is skipped and named, never fatal.

import fs from 'node:fs';
import path from 'node:path';
import {
  extractUsageTotal, hasUsageSentinel, CANONICAL_ROLES, normalizeRole,
} from './lib/usage-note.mjs';
// ONE fold, two consumers (SEAM-2, CHANGE-0142 D4): the follow-up registry is
// IMPORTED from the CLI that owns it, never re-implemented here. That also
// carries the `#`-comment skip this file's own readJsonl would have to repeat
// for a ledger whose first 15 lines are a comment header (SEAM-3).
import { loadRegistry } from './follow-ups.mjs';
// ONE grammar, two consumers (operator-waiver-unblocks-pr): the waiver record
// the aai-pr gate accepts is parsed by the SAME scanner here, never a second
// regex that could drift from the gate's. Report-only — nothing in this file
// blocks anything; a waived ride is SHOWN, and self-waived (agent) rides are
// counted apart from operator ones so a gate an agent cleared for itself can
// never hide inside the operator total.
import { scanWaivers, normalizeWaiverRecord } from './validation-waiver.mjs';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { resolveProjectIdentity } from './lib/project-identity.mjs';
import { isMetricsFlushRecord, foldRideSegments } from './lib/metrics-flush-record.mjs';

const ROOT = process.cwd();

// The report's project identity comes from lib/project-identity.mjs
// (configuration, hosted remote, committed page, checkout folder). A hosted
// remote keeps the report's `owner/repo` form (the slug); every other step
// publishes the plain name. Its NOTEs go to stderr in main().
let identityNotes = [];

function projectLabel() {
  const id = resolveProjectIdentity(ROOT, { committedDataRel: 'docs/ai/factory-report-data.json' });
  identityNotes = id.notes;
  return id.source === 'remote' ? (id.slug ?? id.name) : id.name;
}

// CANONICAL_ROLES + normalizeRole now live in lib/usage-note.mjs (the single
// source shared with the close-time usage-capture gate, so a new role variant
// is never silently un-gated OR mis-bucketed — spec-telemetry-completeness).

function parseArgs(argv) {
  const args = {
    outputPath: 'docs/ai/factory-report.html',
    dataOnly: false,
    metricsPath: 'docs/ai/METRICS.jsonl',
    eventsPath: 'docs/ai/EVENTS.jsonl',
    releasesDir: 'docs/releases',
    decisionsPath: 'docs/ai/decisions.jsonl',
    ciWindowDays: 30,
  };
  for (let i = 2; i < argv.length; i += 1) {
    const tok = argv[i];
    if (tok === '--output' && argv[i + 1]) { args.outputPath = argv[i + 1]; i += 1; continue; }
    if (tok === '--metrics' && argv[i + 1]) { args.metricsPath = argv[i + 1]; i += 1; continue; }
    if (tok === '--events' && argv[i + 1]) { args.eventsPath = argv[i + 1]; i += 1; continue; }
    if (tok === '--releases' && argv[i + 1]) { args.releasesDir = argv[i + 1]; i += 1; continue; }
    if (tok === '--decisions' && argv[i + 1]) { args.decisionsPath = argv[i + 1]; i += 1; continue; }
    if (tok === '--data-only') { args.dataOnly = true; continue; }
    if (tok === '--ci-window-days') {
      const v = argv[i + 1];
      if (!/^[1-9]\d{0,4}$/.test(v ?? '')) {
        console.error('generate-factory-report: --ci-window-days needs a positive whole number of days');
        exit(2);
      }
      args.ciWindowDays = Number(v);
      i += 1;
      continue;
    }
    if (tok === '-h' || tok === '--help') {
      console.log('Usage: generate-factory-report.mjs [--output <html>] [--data-only] [--metrics <path>] [--events <path>] [--releases <dir>] [--decisions <path>] [--ci-window-days <n>]');
      exit(0);
    }
  }
  return args;
}

// readJsonl(absPath) -> { rows, dropped }: parses one JSON object per line,
// skipping blank and '#'-comment lines; a JSON-invalid line is DROPPED and
// counted (degrade-with-NOTE, never fatal — Spec-AC-08). Absent file -> empty.
function readJsonl(absPath) {
  const rows = [];
  let dropped = 0;
  if (!fs.existsSync(absPath)) return { rows, dropped };
  for (const line of fs.readFileSync(absPath, 'utf8').split(/\r?\n/)) {
    const t = line.trim();
    if (t === '' || t.startsWith('#')) continue;
    try { rows.push(JSON.parse(t)); } catch { dropped += 1; }
  }
  return { rows, dropped };
}

// isoWeek(dateStr 'YYYY-MM-DD' | ISO ts) -> 'YYYY-Www' (ISO-8601), computed
// from UTC components only — no locale, no Date week helpers, deterministic.
function isoWeek(dateStr) {
  if (typeof dateStr !== 'string' || dateStr.length < 10) return null;
  const y = Number(dateStr.slice(0, 4));
  const m = Number(dateStr.slice(5, 7));
  const d = Number(dateStr.slice(8, 10));
  if (!Number.isInteger(y) || !Number.isInteger(m) || !Number.isInteger(d)) return null;
  const dt = new Date(Date.UTC(y, m - 1, d));
  if (Number.isNaN(dt.getTime())) return null;
  // ISO: Thursday of the current week decides the year; week 1 holds Jan 4th.
  const day = dt.getUTCDay() === 0 ? 7 : dt.getUTCDay();
  dt.setUTCDate(dt.getUTCDate() + 4 - day);
  const isoYear = dt.getUTCFullYear();
  const yearStart = new Date(Date.UTC(isoYear, 0, 1));
  const week = Math.ceil((((dt - yearStart) / 86400000) + 1) / 7);
  return `${isoYear}-W${String(week).padStart(2, '0')}`;
}

function median(nums) {
  const xs = nums.filter((n) => typeof n === 'number' && Number.isFinite(n)).sort((a, b) => a - b);
  if (xs.length === 0) return null;
  const mid = Math.floor(xs.length / 2);
  return xs.length % 2 ? xs[mid] : Math.round((xs[mid - 1] + xs[mid]) / 2);
}

function mean1(nums) {
  const xs = nums.filter((n) => typeof n === 'number' && Number.isFinite(n));
  if (xs.length === 0) return null;
  return Math.round((xs.reduce((a, v) => a + v, 0) / xs.length) * 10) / 10;
}

// readReleaseMembers(body) — release doc `links.members` list (inline or
// block form). Byte-for-byte the same contract as generate-overview.mjs so
// the two group deliveries identically (Spec-AC-06 SEAM 2).
function readReleaseMembers(body) {
  const norm = body.replace(/\r\n?/g, '\n');
  const fm = norm.match(/^---\n([\s\S]*?)\n---/);
  if (!fm) return [];
  const lines = fm[1].split('\n');
  const linksIdx = lines.findIndex((l) => /^links:\s*$/.test(l));
  if (linksIdx === -1) return [];
  let membersIdx = -1;
  for (let i = linksIdx + 1; i < lines.length; i += 1) {
    if (/^\S/.test(lines[i])) break;
    if (/^ {2}members:/.test(lines[i])) { membersIdx = i; break; }
  }
  if (membersIdx === -1) return [];
  const inline = lines[membersIdx].match(/^ {2}members:\s*\[(.*)\]\s*$/);
  if (inline) {
    return inline[1].split(',').map((s) => s.trim().replace(/^["']|["']$/g, '')).filter(Boolean);
  }
  const members = [];
  for (let i = membersIdx + 1; i < lines.length; i += 1) {
    const mm = lines[i].match(/^ {4}-\s*(.+?)\s*$/);
    if (!mm) break;
    members.push(mm[1].replace(/^["']|["']$/g, ''));
  }
  return members;
}

function readFrontmatterField(body, key) {
  const fm = body.replace(/\r\n?/g, '\n').match(/^---\n([\s\S]*?)\n---/);
  if (!fm) return null;
  const m = fm[1].match(new RegExp(`^${key}:\\s*(.+?)\\s*$`, 'm'));
  return m ? m[1].replace(/^["']|["']$/g, '') : null;
}

// releaseMembership(releasesDir) -> Map<ref, {id, title}> (first release that
// names a ref wins) — same precedence as generate-overview.mjs.
function releaseMembership(releasesDir) {
  const abs = path.join(ROOT, releasesDir);
  const map = new Map();
  let files = [];
  try { files = fs.readdirSync(abs).filter((f) => f.endsWith('.md') && f !== 'INDEX.md').sort(); } catch { return map; }
  for (const f of files) {
    let body;
    try { body = fs.readFileSync(path.join(abs, f), 'utf8'); } catch { continue; }
    const id = readFrontmatterField(body, 'id') || f.replace(/\.md$/, '');
    const title = readFrontmatterField(body, 'title') || id;
    for (const member of readReleaseMembers(body)) {
      if (!map.has(member)) map.set(member, { id, title });
    }
  }
  return map;
}

// spec-flow-metrics-waits-stalls-ci D6: owner waits and stalls off the folded
// ride records' `flow` field, CI wall time and reruns off the `pr_ci` records
// of the window. An `unknown` value is counted apart, never as 0.
const isNum = (v) => typeof v === 'number' && Number.isFinite(v);
function flowModel(rides, metrics, windowDays) {
  const withFlow = rides.filter((r) => r.flow && typeof r.flow === 'object');
  const sum = (vals) => vals.filter(isNum).reduce((a, b) => a + b, 0);
  const hitlKnown = withFlow.map((r) => r.flow.hitl_wait_seconds).filter(isNum);
  const stallRides = withFlow.filter((r) => isNum(r.flow.stalls) && r.flow.stalls > 0);
  const latest = new Map();
  metrics.forEach((r, i) => {
    if (!r || r.type !== 'pr_ci' || !isNum(r.pr) || !Number.isFinite(Date.parse(r.timestamp ?? ''))) return;
    const prev = latest.get(r.pr);
    if (!prev || Date.parse(r.timestamp) >= Date.parse(prev.r.timestamp)) latest.set(r.pr, { r, i });
  });
  const ciRecords = [...latest.values()].sort((a, b) => a.i - b.i).map((x) => x.r);
  const windowEndMs = ciRecords.length ? Math.max(...ciRecords.map((r) => Date.parse(r.timestamp))) : null;
  const windowStartMs = windowEndMs === null ? null : windowEndMs - windowDays * 86400000;
  const inWindow = ciRecords.filter((r) => Date.parse(r.timestamp) > windowStartMs && Date.parse(r.timestamp) <= windowEndMs);
  const jobs = new Map();
  for (const r of inWindow) {
    if (!Array.isArray(r.rerun_jobs)) continue;
    for (const j of r.rerun_jobs) {
      if (!j || typeof j.name !== 'string' || !isNum(j.reruns)) continue;
      const cur = jobs.get(j.name) ?? { name: j.name, reruns: 0, prs: 0 };
      cur.reruns += j.reruns;
      cur.prs += 1;
      jobs.set(j.name, cur);
    }
  }
  const top = [...jobs.values()].sort((a, b) => (b.reruns - a.reruns) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0)).slice(0, 10);
  return {
    hitl: {
      rides: withFlow.length,
      rides_unknown: withFlow.length - hitlKnown.length,
      questions: sum(withFlow.map((r) => r.flow.hitl_questions)),
      total_seconds: sum(hitlKnown),
      median_seconds: median(hitlKnown),
    },
    stalls: {
      rides_with_stall: stallRides.length,
      stalls: sum(withFlow.map((r) => r.flow.stalls)),
      rides_unknown: withFlow.filter((r) => !isNum(r.flow.stalled_seconds)).length,
      total_seconds: sum(withFlow.map((r) => r.flow.stalled_seconds)),
    },
    ci: {
      window: {
        days: windowDays,
        from: windowStartMs === null ? null : new Date(windowStartMs).toISOString(),
        to: windowEndMs === null ? null : new Date(windowEndMs).toISOString(),
      },
      prs: inWindow.length,
      prs_unknown_wall: inWindow.filter((r) => !isNum(r.ci_wall_seconds)).length,
      median_wall_seconds: median(inWindow.map((r) => r.ci_wall_seconds)),
      total_reruns: sum(inWindow.map((r) => r.ci_reruns)),
      top_rerun_jobs: top,
      per_pr: inWindow.map((r) => ({ pr: r.pr, ref: r.task ?? null, ci_wall_seconds: r.ci_wall_seconds, ci_reruns: r.ci_reruns })),
    },
    note: 'owner wait and stall time come from the flow events of each ride (questions parked in STATE, AAI Live ship runs); CI figures from the pr_ci records ci-metrics.mjs writes after a merge, the latest per PR, over the window ending at the newest record. An unknown value is counted apart, never as 0.',
  };
}

function buildModel(args) {
  const metricsAbs = path.resolve(ROOT, args.metricsPath);
  const eventsAbs = path.resolve(ROOT, args.eventsPath);
  const { rows: metrics, dropped: droppedMetrics } = readJsonl(metricsAbs);
  const { rows: events, dropped: droppedEvents } = readJsonl(eventsAbs);
  const membership = releaseMembership(args.releasesDir);

  const notes = [];
  // Spec-AC-07 (SPEC-0291): a reopened ride leaves several summary lines for one
  // ref (flush_segment continuation / reconstructed lines); every per-ride row,
  // count and rate below is per ref, so fold them into one ride first.
  const rides = foldRideSegments(metrics.filter(isMetricsFlushRecord));
  const empty = rides.length === 0;

  // --- deliveries + close dates (EVENTS). "Delivered" is the honest
  // work_item_closed signal only — a work item the factory actually closed.
  // doc_lifecycle->done status flips are NOT counted as separate deliveries
  // (many fire per work item; counting them would inflate throughput).
  // A ref may be closed MORE THAN ONCE (reopened, then re-delivered). Decision:
  // delivered_total stays DISTINCT refs (a re-close is not a second delivery),
  // and the delivery moment is the LATEST close — a re-delivery after reopen
  // supersedes the earlier close. So keep the max timestamp (NOT last-write-wins
  // by ledger order, which would silently honor whichever line came last), and
  // count re-closed refs for an honesty note below (Codex P2 :208).
  const closedAt = new Map();
  const closeCounts = new Map();
  let reviewEvents = 0;
  for (const e of events) {
    if (!e) continue;
    if (e.event === 'code_review_completed') { reviewEvents += 1; continue; }
    if (e.event === 'work_item_closed' && e.ref && e.ts) {
      closeCounts.set(e.ref, (closeCounts.get(e.ref) ?? 0) + 1);
      const prev = closedAt.get(e.ref);
      // ISO-8601 timestamps compare lexicographically -> latest close wins.
      if (prev === undefined || e.ts > prev) closedAt.set(e.ref, e.ts);
    }
  }
  const reClosedRefs = [...closeCounts.values()].filter((n) => n > 1).length;

  // --- earliest agent-run start per ref (for lead time).
  const earliestStart = new Map();
  for (const m of rides) {
    for (const r of m.agent_runs ?? []) {
      const s = typeof r.started_utc === 'string' ? Date.parse(r.started_utc) : NaN;
      if (Number.isNaN(s)) continue;
      if (!earliestStart.has(m.ref_id) || s < earliestStart.get(m.ref_id)) earliestStart.set(m.ref_id, s);
    }
  }

  // ============================ THROUGHPUT ============================
  // Delivered = refs with a close event. Per ISO week and per release.
  const deliveredRefs = [...closedAt.keys()];
  const deliveredByWeek = new Map();
  for (const ref of deliveredRefs) {
    const wk = isoWeek(closedAt.get(ref));
    if (!wk) continue;
    deliveredByWeek.set(wk, (deliveredByWeek.get(wk) ?? 0) + 1);
  }
  // Per-release / close-month grouping (mirrors generate-overview.mjs).
  const groups = new Map();
  for (const ref of deliveredRefs) {
    const rel = membership.get(ref);
    if (rel) {
      const key = `release:${rel.id}`;
      if (!groups.has(key)) groups.set(key, { key, kind: 'release', label: rel.title, ref: rel.id, count: 0, refs: [] });
      const g = groups.get(key); g.count += 1; g.refs.push(ref);
    } else {
      const ts = closedAt.get(ref);
      const month = ts && ts.length >= 7 ? ts.slice(0, 7) : 'undated';
      const key = `month:${month}`;
      if (!groups.has(key)) groups.set(key, { key, kind: 'month', label: month === 'undated' ? 'Undated' : month, count: 0, refs: [] });
      const g = groups.get(key); g.count += 1; g.refs.push(ref);
    }
  }
  const deliveredGroups = [...groups.values()].sort((a, b) => {
    if (a.kind !== b.kind) return a.kind === 'release' ? -1 : 1;
    return a.label.localeCompare(b.label);
  });
  // Lead time per delivered ref (null when either endpoint is absent).
  const leadTimes = [];
  for (const ref of deliveredRefs) {
    const closeMs = Date.parse(closedAt.get(ref));
    const startMs = earliestStart.has(ref) ? earliestStart.get(ref) : null;
    const lead = (startMs !== null && !Number.isNaN(closeMs) && closeMs >= startMs)
      ? Math.round((closeMs - startMs) / 1000) : null;
    leadTimes.push({ ref, lead_time_seconds: lead });
  }
  const leadVals = leadTimes.map((x) => x.lead_time_seconds).filter((v) => v !== null);

  // ============================ SPEED ============================
  const perRide = [];
  const roleDurations = new Map();     // canonical role -> total seconds
  const roleTokens = new Map();        // canonical role -> total tokens (null-safe)
  let unnormalizedRoleRuns = 0;
  // ride-cost-readout BLOCKING-1: Agent time (summed) is a partial fold over
  // duration_seconds, same as Tokens is a partial fold over the usage marker
  // (D4) — so a run missing duration_seconds must degrade-and-report the same
  // way, never disappear silently (Constitution Article 4, spec Edge cases:
  // "notes names the count").
  let runsMissingDuration = 0;
  // Run-level usage-capture coverage (spec-telemetry-completeness B): the
  // first-class KPI the close-time gate exists to drive upward — runs carrying
  // a valid usage_total_tokens marker / ALL agent runs, overall + per ISO week
  // (keyed on the ride's date_utc, the same week bucket the trend series uses).
  let totalRuns = 0;
  let runsWithMarker = 0;
  const coverageByWeek = new Map();    // week -> { total, with }
  // Per-role token-consumption accumulators (CHANGE-0130, D1/D8): one extra
  // pass over data already in hand inside the SAME loop — no second read, no
  // second parse. roleConsumption: roleKey -> { total, marked, sentinel,
  // unmarked, tokens: number[] (marker values only) }. weeklyRoleTokens:
  // "week|roleKey" -> { marked, tokens: number[] } — the per-(week,role)
  // marker-only token lists the weekly medians (Spec-AC-03) are built from.
  const roleConsumption = new Map();
  const weeklyRoleTokens = new Map();
  // ride-cost-readout (D6): a named note per ride whose reliability.remediation_runs
  // disagrees with the structural (Remediation-role-run) count. Tagged
  // "(scope_cost)" so TEST-026's byte-stability arm — an unrelated pre-existing
  // fixture that happens to also trip this — can filter these out the same way
  // it deletes the new keys, never by silently suppressing the check itself.
  const scopeCostNotes = [];
  // Validation waivers, surfaced (operator-waiver-unblocks-pr). A waiver is
  // recorded in STATE `last_validation.notes`, which the flush overwrites — so
  // metrics-flush.mjs copies it into the ride's own DURABLE `validation_waiver`
  // ledger field before resetting (bot review PR #303 F-2; before that fix
  // nothing carried it and this section was structurally always zero). Run
  // notes are still scanned, because a waiver may also be narrated there.
  // Rejected sentinels are counted, not dropped: a half-typed record — or one
  // naming a DIFFERENT scope than the ride it sits in — is a visible hole,
  // not an absent one.
  const waiverRides = [];
  let waiverRejected = 0;
  for (const m of rides) {
    const rideWaivers = [];
    // Dedupe by identity, not by object: the same waiver may arrive both as
    // the durable field and as a narration in a run note.
    const addWaiver = (rec) => {
      if (rec.ref !== m.ref_id) { waiverRejected += 1; return; }
      const key = `${rec.by}\u0000${rec.at}\u0000${rec.reason}`;
      if (rideWaivers.some((x) => `${x.by}\u0000${x.at}\u0000${x.reason}` === key)) return;
      rideWaivers.push(rec);
    };
    // The durable field FIRST, re-checked through the one grammar so a
    // hand-edited ledger cannot smuggle in a record the gate would refuse.
    if (m.validation_waiver !== undefined && m.validation_waiver !== null) {
      const dur = normalizeWaiverRecord(m.validation_waiver);
      if (dur === null) waiverRejected += 1;
      else addWaiver(dur);
    }
    let busy = 0; let hasBusy = false;
    let tok = 0; let hasTok = false;
    const rideWeek = isoWeek(m.date_utc);
    // ride-cost-readout (D9): one extra accumulator pass alongside the
    // existing busy/tok/roleConsumption folds — no second read, no second
    // parse. minStartMs/maxEndMs feed elapsed_wall_seconds (D1); scopeRoleCounts
    // feeds the per-scope roles array (D12, only roles that ran); remediation*
    // feed the structural rework figure (D6).
    let minStartMs = null; let maxEndMs = null;
    let scopeRunsTotal = 0; let scopeRunsMarked = 0;
    const scopeRoleCounts = new Map();
    let remediationStructural = 0;
    let remediationTok = 0; let hasRemediationTok = false;
    for (const r of m.agent_runs ?? []) {
      if (typeof r.duration_seconds === 'number') { busy += r.duration_seconds; hasBusy = true; } else { runsMissingDuration += 1; }
      const role = normalizeRole(r.role);
      if (role === null) unnormalizedRoleRuns += 1;
      const roleKey = role ?? 'Other';
      if (typeof r.duration_seconds === 'number') roleDurations.set(roleKey, (roleDurations.get(roleKey) ?? 0) + r.duration_seconds);
      const t = extractUsageTotal(r.note);
      const rw = scanWaivers(r.note);
      for (const rec of rw.records) addWaiver(rec);
      waiverRejected += rw.rejected;
      totalRuns += 1;
      if (t !== null) {
        tok += t; hasTok = true;
        roleTokens.set(roleKey, (roleTokens.get(roleKey) ?? 0) + t);
        runsWithMarker += 1;
      }
      if (rideWeek) {
        const c = coverageByWeek.get(rideWeek) ?? { total: 0, with: 0 };
        c.total += 1;
        if (t !== null) c.with += 1;
        coverageByWeek.set(rideWeek, c);
      }
      // D1: every run lands in EXACTLY ONE bucket. Marker WINS over sentinel
      // (a run with a real total is a measured run, even if it also carries
      // the honest-gap sentinel by mistake).
      const rc = roleConsumption.get(roleKey) ?? { total: 0, marked: 0, sentinel: 0, unmarked: 0, tokens: [] };
      rc.total += 1;
      if (t !== null) { rc.marked += 1; rc.tokens.push(t); } else if (hasUsageSentinel(r.note)) { rc.sentinel += 1; } else { rc.unmarked += 1; }
      roleConsumption.set(roleKey, rc);
      if (rideWeek) {
        const wkey = `${rideWeek}|${roleKey}`;
        const wrt = weeklyRoleTokens.get(wkey) ?? { marked: 0, tokens: [] };
        if (t !== null) { wrt.marked += 1; wrt.tokens.push(t); }
        weeklyRoleTokens.set(wkey, wrt);
      }
      // ride-cost-readout: reuses role/roleKey/t computed above.
      scopeRunsTotal += 1;
      scopeRoleCounts.set(roleKey, (scopeRoleCounts.get(roleKey) ?? 0) + 1);
      if (t !== null) scopeRunsMarked += 1;
      if (typeof r.started_utc === 'string') {
        const s = Date.parse(r.started_utc);
        if (!Number.isNaN(s) && (minStartMs === null || s < minStartMs)) minStartMs = s;
      }
      if (typeof r.ended_utc === 'string') {
        const e = Date.parse(r.ended_utc);
        if (!Number.isNaN(e) && (maxEndMs === null || e > maxEndMs)) maxEndMs = e;
      }
      if (roleKey === 'Remediation') {
        remediationStructural += 1;
        if (t !== null) { remediationTok += t; hasRemediationTok = true; }
      }
    }
    // elapsed_wall_seconds: max parseable ended_utc minus min parseable
    // started_utc; null when either endpoint is unmeasurable or the span would
    // be negative (unusable timestamps), mirroring the existing lead-time guard.
    const elapsedWallSeconds = (minStartMs !== null && maxEndMs !== null && maxEndMs >= minStartMs)
      ? Math.round((maxEndMs - minStartMs) / 1000) : null;
    // D12: only roles that ran, in CANONICAL_ROLES order with Other last.
    const scopeRoles = CANONICAL_ROLES.concat(['Other'])
      .filter((role) => scopeRoleCounts.has(role))
      .map((role) => ({ role, runs: scopeRoleCounts.get(role) }));
    const rel = m.reliability && typeof m.reliability === 'object' && !Array.isArray(m.reliability) ? m.reliability : null;
    // Remediation count is reliability-only (Spec-AC-05): a ride predating the
    // reliability block is null, NOT a role-prefix guess — so pre-field rides
    // land in the explicit n/a bucket below and never inflate a numeric one.
    const remediation = rel && typeof rel.remediation_runs === 'number' ? rel.remediation_runs : null;
    if (remediation !== null && remediation !== remediationStructural) {
      scopeCostNotes.push(`NOTE scope ${m.ref_id} remediation runs disagree: structural ${remediationStructural} vs reliability.remediation_runs ${remediation} (scope_cost)`);
    }
    if (rideWaivers.length > 0) {
      // A ride carrying BOTH kinds is reported as OPERATOR — the human record
      // is the accountable one — but `self_waived` still records that an agent
      // also cleared it, so the agent's act never disappears from the row.
      const op = rideWaivers.find((w) => w.by === 'operator') ?? null;
      const chosen = op ?? rideWaivers[0];
      waiverRides.push({
        ref: m.ref_id,
        date_utc: m.date_utc ?? null,
        by: chosen.by,
        // The two facts are recorded INDEPENDENTLY, and every count and every
        // rendered cell below derives from THESE, never from `by` (bot review
        // PR #303 F-3: a ride carrying both records chose `by: operator`, so
        // the agent's gate-clearing act vanished from the self-waived KPI —
        // in exactly the mixed case the code above explicitly handles).
        // A mixed ride is therefore counted in BOTH buckets, on purpose:
        // operator + agent can exceed `total`, because they answer two
        // different questions about the same ride.
        operator_waived: rideWaivers.some((w) => w.by === 'operator'),
        self_waived: rideWaivers.some((w) => w.by === 'agent'),
        at: chosen.at,
        reason: chosen.reason,
      });
    }
    // telemetry-fields-not-prose Spec-AC-12: the per-ride verdict-source
    // (which basis produced the reliability counts — field | note | mixed |
    // none) and cost-basis (decomposed | total-blended | mixed | none),
    // straight off the flush's own additive keys; a pre-scope ledger line
    // that never carried them renders null, never a fabricated guess.
    const reliabilityBasis = rel && typeof rel.basis === 'string' ? rel.basis : null;
    const costBasis = m.totals && typeof m.totals.cost_basis === 'string' ? m.totals.cost_basis : null;
    perRide.push({
      ref: m.ref_id,
      date_utc: m.date_utc ?? null,
      week: isoWeek(m.date_utc),
      busy_seconds: hasBusy ? busy : null,
      tokens: hasTok ? tok : null,
      remediation_runs: remediation,
      first_pass_clean: rel && typeof rel.first_pass_clean === 'boolean' ? rel.first_pass_clean : null,
      validation_fails: rel && typeof rel.validation_fails === 'number' ? rel.validation_fails : null,
      review_fails: rel && typeof rel.review_fails === 'number' ? rel.review_fails : null,
      verdict: typeof m.verdict === 'string' ? m.verdict : null,
      verdict_source: reliabilityBasis,
      cost_basis: costBasis,
      elapsed_wall_seconds: elapsedWallSeconds,
      runs_total: scopeRunsTotal,
      runs_marked: scopeRunsMarked,
      roles: scopeRoles,
      remediation_runs_structural: remediationStructural,
      remediation_tokens: hasRemediationTok ? remediationTok : null,
    });
  }
  // ride-cost-readout BLOCKING-1: same shape Tokens already uses for a
  // partial-coverage degradation (line ~532 below) — a NOTE naming the count,
  // never a silent short sum.
  if (runsMissingDuration) scopeCostNotes.push(`NOTE ${runsMissingDuration} agent_run(s) carry no duration_seconds — Agent time (summed) is a partial sum on those scopes (scope_cost)`);
  const roleSplit = CANONICAL_ROLES
    .concat(['Other'])
    .map((role) => ({
      role,
      duration_seconds: roleDurations.has(role) ? roleDurations.get(role) : null,
      tokens: roleTokens.has(role) ? roleTokens.get(role) : null,
    }))
    .filter((x) => x.duration_seconds !== null || x.tokens !== null);

  // ============================ QUALITY ============================
  const flagged = perRide.filter((r) => r.first_pass_clean !== null);
  const clean = flagged.filter((r) => r.first_pass_clean === true).length;
  const naReliability = perRide.length - flagged.length;
  // Distribution over reliability-flagged rides only; pre-field rides go to an
  // explicit 'n/a' bucket (mirrors first_pass_clean's treatment, Spec-AC-05).
  const remediationDist = {};
  for (const r of perRide) {
    const k = r.remediation_runs === null ? 'n/a' : String(r.remediation_runs);
    remediationDist[k] = (remediationDist[k] ?? 0) + 1;
  }
  const verdictMix = {};
  for (const r of perRide) {
    const k = r.verdict ?? 'null';
    verdictMix[k] = (verdictMix[k] ?? 0) + 1;
  }

  // ============================ WEEKLY TREND SERIES ============================
  // Union of delivery weeks and ride weeks, chronologically; zero-delivery
  // weeks are PRESENT with 0 (Spec-AC-07), never omitted.
  const weekSet = new Set([...deliveredByWeek.keys()]);
  for (const r of perRide) if (r.week) weekSet.add(r.week);
  const weeks = [...weekSet].sort();
  // active_weeks = the UNION of delivery weeks and ride weeks, so the headline
  // count matches the rendered trend series exactly (Copilot :262). A ride-only
  // week (activity but no close that week) still counts as an active week.
  const activeWeeks = weeks.length;
  const trend = weeks.map((wk) => {
    const wkRides = perRide.filter((r) => r.week === wk);
    const wkLead = leadTimes
      .filter((x) => x.lead_time_seconds !== null && isoWeek(closedAt.get(x.ref)) === wk)
      .map((x) => x.lead_time_seconds);
    const wkFlagged = wkRides.filter((r) => r.first_pass_clean !== null);
    const wkClean = wkFlagged.filter((r) => r.first_pass_clean === true).length;
    const busyVals = wkRides.map((r) => r.busy_seconds).filter((v) => v !== null);
    const tokVals = wkRides.map((r) => r.tokens).filter((v) => v !== null);
    return {
      week: wk,
      delivered: deliveredByWeek.get(wk) ?? 0,
      median_lead_time_seconds: median(wkLead),
      busy_seconds: busyVals.length ? busyVals.reduce((a, v) => a + v, 0) : null,
      tokens: tokVals.length ? tokVals.reduce((a, v) => a + v, 0) : null,
      first_pass_rate: wkFlagged.length ? Math.round((100 * wkClean) / wkFlagged.length) : null,
    };
  });

  // ==================== SCOPE COST (ride-cost-readout) ====================
  // Projects the elapsed/agent-time/role-count/token/remediation accumulators
  // collected inside the ride/run loop above (D9 — no second read, no second
  // parse) into the top-level scope_cost block.
  const scopeCostRaw = perRide.map((r) => {
    // D7: share of MEASURED tokens only; null unless both inputs are measured
    // and the denominator is non-zero (never a division result over nothing).
    const remediationSharePct = (r.remediation_tokens !== null && r.tokens)
      ? Math.round((100 * r.remediation_tokens) / r.tokens) : null;
    return {
      ref: r.ref,
      date_utc: r.date_utc,
      runs_total: r.runs_total,
      elapsed_wall_seconds: r.elapsed_wall_seconds,
      agent_seconds: r.busy_seconds,
      roles: r.roles,
      runs_marked: r.runs_marked,
      tokens_total: r.tokens,
      remediation_runs: r.remediation_runs_structural,
      remediation_tokens: r.remediation_tokens,
      remediation_share_pct: remediationSharePct,
    };
  });
  // D10: one ordering, defined in the model — elapsed_wall_seconds DESCENDING,
  // null last, ties broken by ref ascending.
  const scopeCostScopes = scopeCostRaw.slice().sort((a, b) => {
    if (a.elapsed_wall_seconds === null && b.elapsed_wall_seconds === null) return String(a.ref).localeCompare(String(b.ref));
    if (a.elapsed_wall_seconds === null) return 1;
    if (b.elapsed_wall_seconds === null) return -1;
    if (a.elapsed_wall_seconds !== b.elapsed_wall_seconds) return b.elapsed_wall_seconds - a.elapsed_wall_seconds;
    return String(a.ref).localeCompare(String(b.ref));
  });
  // D1: the count of scopes whose agent time exceeds their elapsed span is
  // COMPUTED into notes, never written as prose that would rot as the ledger
  // grows.
  const scopeOverlapCount = scopeCostScopes.filter((s) => s.agent_seconds !== null && s.elapsed_wall_seconds !== null && s.agent_seconds > s.elapsed_wall_seconds).length;
  if (scopeOverlapCount) scopeCostNotes.push(`NOTE ${scopeOverlapCount} scope(s) have Agent time (summed) exceeding Elapsed (wall clock) — roles ran concurrently (scope_cost)`);

  // ============================ NOTES (degrade-with-NOTE) ============================
  if (reClosedRefs) notes.push(`NOTE ${reClosedRefs} ref(s) closed more than once; latest close counted (re-delivery after reopen supersedes the earlier close; delivered_total stays distinct refs)`);
  if (droppedMetrics) notes.push(`EXCLUDED ${droppedMetrics} malformed METRICS.jsonl line(s) (unparseable JSON, skipped)`);
  if (droppedEvents) notes.push(`EXCLUDED ${droppedEvents} malformed EVENTS.jsonl line(s) (unparseable JSON, skipped)`);
  if (unnormalizedRoleRuns) notes.push(`NOTE ${unnormalizedRoleRuns} agent_run(s) had a role that matched no canonical role — bucketed as Other`);
  if (naReliability) notes.push(`NOTE ${naReliability} ride(s) predate the reliability block — excluded from quality rates (shown as n/a, never zero)`);
  const noMarkerRides = perRide.filter((r) => r.tokens === null).length;
  if (noMarkerRides) notes.push(`NOTE ${noMarkerRides} ride(s) carry no usage_total_tokens marker — token cost shown as n/a (never imputed, never USD)`);
  for (const n of scopeCostNotes) notes.push(n);

  const rideTokenVals = perRide.map((r) => r.tokens).filter((v) => v !== null);
  const rideBusyVals = perRide.map((r) => r.busy_seconds).filter((v) => v !== null);

  // Run-level capture-coverage KPI (spec-telemetry-completeness B): overall +
  // per-week series, an explicit percentage — pct is null (never a fabricated
  // zero) only when there are NO runs at all; a real 0% (runs present, none
  // marked) is reported honestly.
  const captureByWeek = [...coverageByWeek.keys()].sort().map((wk) => {
    const c = coverageByWeek.get(wk);
    return { week: wk, runs_with_marker: c.with, total_runs: c.total, pct: c.total ? Math.round((100 * c.with) / c.total) : null };
  });
  const captureCoverage = {
    runs_with_marker: runsWithMarker,
    total_runs: totalRuns,
    pct: totalRuns ? Math.round((100 * runsWithMarker) / totalRuns) : null,
    by_week: captureByWeek,
  };

  // ==================== ROLE CONSUMPTION (CHANGE-0130) ====================
  // Projects the roleConsumption/weeklyRoleTokens accumulators (built inside
  // the ride/run loop above — no second read, no second parse, D8) into
  // cost.role_consumption. D2: only runs_marked feeds a number —
  // tokens_total, median_tokens_per_run and share_pct are null (never 0) for
  // a role with no marked run. D5: six canonical roles always, in the same
  // CANONICAL_ROLES order roleSplit/by_role use, Other appended only when at
  // least one run normalized to it.
  const tokensTotal = rideTokenVals.length ? rideTokenVals.reduce((a, v) => a + v, 0) : null;
  const roleConsumptionRoleKeys = CANONICAL_ROLES.slice();
  if ((roleConsumption.get('Other') ?? { total: 0 }).total > 0) roleConsumptionRoleKeys.push('Other');
  const roleConsumptionRoles = roleConsumptionRoleKeys.map((role) => {
    const rc = roleConsumption.get(role) ?? { total: 0, marked: 0, sentinel: 0, unmarked: 0, tokens: [] };
    const roleTokensTotal = rc.marked > 0 ? rc.tokens.reduce((a, v) => a + v, 0) : null;
    return {
      role,
      runs_total: rc.total,
      runs_marked: rc.marked,
      runs_sentinel: rc.sentinel,
      runs_unmarked: rc.unmarked,
      tokens_total: roleTokensTotal,
      median_tokens_per_run: rc.marked > 0 ? median(rc.tokens) : null,
      // Guard: null (never a division result) when there is nothing to share
      // of (Edge cases) — a role's own null tokens_total already guards the
      // numerator; `tokensTotal` guards a null/zero denominator.
      share_pct: (roleTokensTotal !== null && tokensTotal) ? Math.round((100 * roleTokensTotal) / tokensTotal) : null,
    };
  });
  // D3: by_week BORROWS the existing `weeks` array verbatim (never
  // recomputed) — the union of delivery weeks and ride weeks built above —
  // so this chart's x-axis stays synchronized with the report's other four.
  const roleConsumptionByWeek = weeks.map((wk) => ({
    week: wk,
    roles: roleConsumptionRoleKeys.map((role) => {
      const wrt = weeklyRoleTokens.get(`${wk}|${role}`) ?? { marked: 0, tokens: [] };
      return { role, runs_marked: wrt.marked, median_tokens: wrt.marked > 0 ? median(wrt.tokens) : null };
    }),
  }));
  const roleConsumptionModel = { roles: roleConsumptionRoles, by_week: roleConsumptionByWeek };

  // ==================== FOLLOW-UPS (CHANGE-0142, D4) ====================
  // Ageing deferred work is a QUALITY-DEBT metric, which is why it lands on
  // this page and not on the stakeholder overview. REPORT-ONLY: every ledger
  // shape (absent, empty, comment-only, malformed line, non-empty) exits 0
  // with the degradation named in `notes` — no gate, no new exit code.
  const decisionsAbs = path.resolve(ROOT, args.decisionsPath);
  const registry = loadRegistry(decisionsAbs);
  const openFollowUps = registry.items.filter((i) => !i.closed);
  const followUpAges = openFollowUps.map((i) => i.age_days).filter((v) => typeof v === 'number');
  const followUps = {
    // The ledger actually read (PR #257 Copilot): --decisions can point
    // elsewhere, and a report naming a path it did not read is a lie.
    source: args.decisionsPath,
    // spec-close-ceremony-sweep Spec-AC-24 (TEST-557): a registry the reader
    // could not even OPEN (registry.unreadable — a directory, EACCES, EIO)
    // must never report 0 open follow-ups, which reads as good news. null,
    // the SAME "never 0" convention oldest_age_days already draws below.
    open_count: registry.unreadable ? null : openFollowUps.length,
    // null (never 0) for an empty backlog — an empty registry and a
    // brand-new one must not look like a same-day deferral.
    oldest_age_days: followUpAges.length ? Math.max(...followUpAges) : null,
    items: openFollowUps.map((i) => ({
      id: i.id,
      ref: i.ref_id,
      severity: i.severity,
      age_days: i.age_days,
      what: resolveDraftMentions(i.finding),
      status: i.status,
    })),
  };
  for (const n of registry.notes) notes.push(n);

  return {
    generatedAt: new Date().toISOString(),
    project: projectLabel(),
    empty,
    empty_reason: empty ? 'no metrics recorded yet' : null,
    counts: {
      rides: rides.length,
      delivered: deliveredRefs.length,
      active_weeks: activeWeeks,
      releases: deliveredGroups.filter((g) => g.kind === 'release').length,
      review_events: reviewEvents,
    },
    throughput: {
      note: `"delivered" counts every work_item_closed event (${deliveredRefs.length} closes vs ${rides.length} recorded metric rides) — this includes administrative and non-feature doc closes, not only full agent rides`,
      delivered_total: deliveredRefs.length,
      delivered_per_week_avg: activeWeeks ? Math.round((deliveredRefs.length / activeWeeks) * 10) / 10 : null,
      delivered_by_week: Object.fromEntries(deliveredByWeek),
      delivered_groups: deliveredGroups,
      lead_time: {
        per_item: leadTimes,
        median_seconds: median(leadVals),
        mean_seconds: mean1(leadVals),
        measured: leadVals.length,
        unmeasurable: leadTimes.length - leadVals.length,
      },
    },
    speed: {
      ride_busy_seconds: { median: median(rideBusyVals), mean: mean1(rideBusyVals), measured: rideBusyVals.length },
      role_split: roleSplit,
      per_ride: perRide.map((r) => ({ ref: r.ref, busy_seconds: r.busy_seconds, remediation_runs: r.remediation_runs })),
      note: 'busy_seconds is summed agent duration (agent busy time), NOT calendar wall-clock',
    },
    cost: {
      tokens_only: true,
      usd: null,
      usd_note: 'no USD figure is derivable — tokens_in/out are null across the ledger and the usage marker is an undecomposed total with no in/out split to price',
      tokens_per_ride: { median: median(rideTokenVals), mean: mean1(rideTokenVals), measured: rideTokenVals.length },
      tokens_total: tokensTotal,
      by_role: roleSplit.map((x) => ({ role: x.role, tokens: x.tokens })),
      capture_coverage: captureCoverage,
      role_consumption: roleConsumptionModel,
    },
    quality: {
      first_pass_clean: flagged.length ? { clean, flagged: flagged.length, rate_pct: Math.round((100 * clean) / flagged.length) } : { clean: 0, flagged: 0, rate_pct: null },
      na_reliability: naReliability,
      remediation_distribution: remediationDist,
      avg_validation_fails: mean1(perRide.map((r) => r.validation_fails)),
      avg_review_fails: mean1(perRide.map((r) => r.review_fails)),
      verdict_mix: verdictMix,
      review_events: reviewEvents,
      review_verdict_note: 'per-review pass/fail lives only in prose run notes and is not mechanically derived; only ride verdict + code_review_completed count are shown',
    },
    // ADDITIVE, top-level (operator-waiver-unblocks-pr): its own key and its
    // own rendered section, so the backcompat byte-stability pin excises it
    // whole the way it already excises role_consumption / follow_ups /
    // scope_cost — a new field buried inside `quality` would have rewritten a
    // pinned block instead of adding to it.
    validation_waivers: {
      total: waiverRides.length,
      operator: waiverRides.filter((w) => w.operator_waived).length,
      agent: waiverRides.filter((w) => w.self_waived).length,
      rejected_records: waiverRejected,
      rides: waiverRides,
      note: 'a waived ride went on without a current validation pass, on the decision of a named actor who took the risk; a validation may still have run for it, and may have failed; self-waived (agent) rides are counted apart because a gate an agent clears for itself is not a gate. A ride carrying BOTH an agent and an operator record counts in BOTH buckets, so operator + agent may exceed total',
    },
    // telemetry-fields-not-prose Spec-AC-12: ADDITIVE, top-level, its own
    // section (same excision discipline as validation_waivers/scope_cost
    // above) — the per-ride verdict-source (which basis produced the
    // reliability counts) and cost-basis, plus the field-derived-vs-
    // marker-derived KPI the intake asks for by name.
    verdict_provenance: {
      field_derived: perRide.filter((r) => r.verdict_source === 'field').length,
      marker_derived: perRide.filter((r) => r.verdict_source === 'note').length,
      mixed: perRide.filter((r) => r.verdict_source === 'mixed').length,
      no_basis: perRide.filter((r) => r.verdict_source === null || r.verdict_source === 'none').length,
      rides: perRide.map((r) => ({ ref: r.ref, verdict_source: r.verdict_source, cost_basis: r.cost_basis })),
      note: 'verdict_source names which basis (field|note|mixed) produced this ride\'s reliability counts; a ride predating this scope carries no_basis. cost_basis names which basis produced total_cost_usd (decomposed|total-blended|mixed); never fabricated for a ride with neither.',
    },
    trend,
    // spec-flow-metrics-waits-stalls-ci D6: ADDITIVE, top-level, its own section.
    flow: flowModel(rides, metrics, args.ciWindowDays),
    follow_ups: followUps,
    // D11: every ride in METRICS.jsonl gets a row; none are filtered by close
    // state.
    scope_cost: { scopes: scopeCostScopes },
    notes,
  };
}

// ============================ RENDER ============================

// A follow-up's finding text is written when the item is filed and the ledger
// is append-only, so prose filed against `SPEC-DRAFT-<slug>` still says DRAFT
// long after the allocator gave that document a number. Rendering it verbatim
// puts a stale draft path on a generated page, which the repo's own drift check
// correctly refuses — it cannot tell a historical quote from a live reference.
// The ledger line is never rewritten; only what this page DISPLAYS is changed.
//
// The prefix is DROPPED rather than resolved to the allocated name. Resolving
// would mean reading the specs directory to learn the number, and this
// generator is on the D2 exclusion survey precisely BECAUSE it builds no
// document paths at all — the pinned TEST-023 caught the first attempt, and it
// counts the literal path string, comments included, which caught the second.
// The slug alone still tells a reader
// which document the finding was about, and it names no path at all.
// (Found by the sweep on 2026-09-06, after the close ceremony regenerated this
// page and it began quoting a two-day-old follow-up.)
const DRAFT_MENTION = /\b([A-Z]{2,10})-DRAFT-([a-z0-9][a-z0-9-]*)(\.md)?\b/g;
function resolveDraftMentions(text) {
  if (typeof text !== 'string' || !text.includes('-DRAFT-')) return text;
  return text.replace(DRAFT_MENTION, (_whole, _type, slug) => slug);
}

function esc(s) {
  return String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}
const na = (v) => (v === null || v === undefined ? 'n/a' : String(v));
function fmtDur(sec) {
  if (sec === null || sec === undefined) return 'n/a';
  if (sec < 90) return `${sec}s`;
  if (sec < 5400) return `${Math.round(sec / 60)}m`;
  return `${Math.round((sec / 3600) * 10) / 10}h`;
}

// barSeries(values) -> inline SVG bar chart (self-contained, no external refs).
function barSeries(series, key, labelFn) {
  const vals = series.map((p) => (typeof p[key] === 'number' ? p[key] : 0));
  const max = Math.max(1, ...vals);
  const bw = 30; const gap = 8; const h = 90; const pad = 18;
  const w = series.length * (bw + gap) + pad;
  const bars = series.map((p, i) => {
    const v = typeof p[key] === 'number' ? p[key] : 0;
    const bh = Math.round((v / max) * (h - pad));
    const x = pad + i * (bw + gap);
    const y = h - bh - pad + 4;
    const isNull = p[key] === null || p[key] === undefined;
    return `<rect x="${x}" y="${y}" width="${bw}" height="${Math.max(1, bh)}" class="${isNull ? 'bar bar-null' : 'bar'}"><title>${esc(p.week)}: ${isNull ? 'n/a' : labelFn(p[key])}</title></rect>`
      + `<text x="${x + bw / 2}" y="${h - 4}" class="xlab">${esc(p.week.slice(-3))}</text>`;
  }).join('');
  return `<svg viewBox="0 0 ${w} ${h}" class="spark" role="img" preserveAspectRatio="xMinYMid meet">${bars}</svg>`;
}

// The rendered actor cell, derived from the two INDEPENDENT booleans rather
// than from `by` — a mixed ride names both actors instead of hiding the agent
// behind the operator record (bot review PR #303 F-3).
function waiverActorLabel(w) {
  if (w.operator_waived && w.self_waived) return 'operator + agent (self-waived)';
  if (w.self_waived) return 'agent (self-waived)';
  return 'operator';
}

// spec-flow-metrics-waits-stalls-ci D6: the Flow section; `unknown` stays visible.
const flowDur = (v) => (typeof v === 'number' ? fmtDur(v) : v === null || v === undefined ? 'n/a' : esc(String(v)));
function renderFlowSection(f) {
  const c = f.ci;
  const jobRows = c.top_rerun_jobs.map((j) => `<tr><td>${esc(j.name)}</td><td>${j.reruns}</td><td>${j.prs}</td></tr>`).join('')
    || '<tr><td colspan="3">no rerun job in the window</td></tr>';
  const prRows = c.per_pr.map((p) => `<tr><td>#${p.pr}</td><td>${esc(p.ref ?? 'n/a')}</td><td>${flowDur(p.ci_wall_seconds)}</td><td>${esc(String(p.ci_reruns))}</td></tr>`).join('')
    || '<tr><td colspan="4">no pr_ci record</td></tr>';
  const window = c.window.to === null ? `${c.window.days} days (no pr_ci record yet)` : `${c.window.days} days, ${esc(c.window.from.slice(0, 10))} to ${esc(c.window.to.slice(0, 10))}`;
  return `<section id="flow">
<h2>Flow — owner waits, stalls, CI</h2>
<div class="kpis">
  <div class="kpi"><b>${flowDur(f.hitl.median_seconds)}</b><span>median owner wait per ride (${f.hitl.questions} questions, ${f.hitl.rides_unknown} rides unknown)</span></div>
  <div class="kpi"><b>${f.stalls.stalls}</b><span>stalls, ${flowDur(f.stalls.total_seconds)} stalled (${f.stalls.rides_unknown} rides unknown)</span></div>
  <div class="kpi"><b>${flowDur(c.median_wall_seconds)}</b><span>median CI wall time (${c.prs} PRs, ${c.prs_unknown_wall} unknown)</span></div>
  <div class="kpi"><b>${c.total_reruns}</b><span>CI reruns</span></div>
</div>
<p class="meta">Window: ${window}. ${esc(f.note)}</p>
<h3>Most-rerun jobs</h3>
<div class="scroll"><table><thead><tr><th>Job</th><th>Reruns</th><th>PRs</th></tr></thead><tbody>${jobRows}</tbody></table></div>
<h3>PRs in the window</h3>
<div class="scroll"><table><thead><tr><th>PR</th><th>Ride</th><th>CI wall time</th><th>Reruns</th></tr></thead><tbody>${prRows}</tbody></table></div>
</section>
`;
}

function renderHtml(m) {
  if (m.empty) {
    // A repo with no rides can still carry open follow-ups (a fresh downstream
    // is exactly that shape). Suppressing them here would hide the whole
    // registry behind an unrelated emptiness — PR #257 Codex P2.
    const fuLine = m.follow_ups && m.follow_ups.open_count > 0
      ? `<p><b>${m.follow_ups.open_count}</b> open follow-up(s) recorded in <code>${esc(m.follow_ups.source ?? 'docs/ai/decisions.jsonl')}</code>${m.follow_ups.oldest_age_days === null ? '' : `, oldest ${m.follow_ups.oldest_age_days}d`}.</p>`
      : '';
    const flowPart = m.flow && m.flow.ci.prs > 0 ? renderFlowSection(m.flow) : '';
    return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>${esc(m.project)} — Factory Performance Report</title></head><body><h1>${esc(m.project)} — Factory Performance Report</h1><p>No metrics recorded yet.</p>${fuLine}${flowPart}</body></html>\n`;
  }
  const lead = m.throughput.lead_time;
  const notesHtml = m.notes.length
    ? `<section><h2>Data honesty notes</h2><ul class="notes">${m.notes.map((n) => `<li>${esc(n)}</li>`).join('')}</ul></section>`
    : '';
  const groupRows = m.throughput.delivered_groups
    .map((g) => `<tr><td>${esc(g.label)}</td><td>${esc(g.kind)}</td><td>${g.count}</td></tr>`).join('');
  const roleRows = m.speed.role_split
    .map((r) => `<tr><td>${esc(r.role)}</td><td>${fmtDur(r.duration_seconds)}</td><td>${na(r.tokens)}</td></tr>`).join('');
  // Role consumption (CHANGE-0130): per-role table + weekly median table +
  // one sparkline per role with at least one marked run. Reuses esc/na/
  // barSeries — barSeries takes {week, median_tokens} points directly and
  // already renders a null point as a grey bar with an n/a title.
  const rcModel = m.cost.role_consumption;
  const roleConsumptionRows = rcModel.roles
    .map((r) => `<tr><td>${esc(r.role)}</td><td>${r.runs_total}</td><td>${r.runs_marked}</td><td>${r.runs_sentinel}</td><td>${r.runs_unmarked}</td><td>${na(r.tokens_total)}</td><td>${na(r.median_tokens_per_run)}</td><td>${r.share_pct === null ? 'n/a' : `${r.share_pct}%`}</td></tr>`)
    .join('');
  const roleConsumptionWeekHeader = rcModel.roles.map((r) => `<th>${esc(r.role)}</th>`).join('');
  const roleConsumptionWeekRows = rcModel.by_week
    .map((wk) => `<tr><td>${esc(wk.week)}</td>${wk.roles.map((r) => `<td>${na(r.median_tokens)}</td>`).join('')}</tr>`)
    .join('');
  const roleConsumptionSparks = rcModel.roles
    .filter((r) => r.runs_marked > 0)
    .map((r) => {
      const points = rcModel.by_week.map((wk) => ({ week: wk.week, median_tokens: wk.roles.find((x) => x.role === r.role)?.median_tokens ?? null }));
      return `<p class="meta">${esc(r.role)}</p>${barSeries(points, 'median_tokens', (v) => `${v} tokens`)}`;
    })
    .join('');
  // Deterministic order: numeric remediation-count buckets ascending, then the
  // non-numeric 'n/a' bucket LAST explicitly (Number('n/a') is NaN, whose
  // comparisons are undefined — never let it decide the order — Copilot :462).
  // Scope cost (ride-cost-readout): one row per scope_cost.scopes[] entry, in
  // array order (D10 sort already applied in the model). Token cell follows
  // D4/D5 — the runs_marked/runs_total denominator travels WITH the total,
  // and a zero-marked scope renders the named no-marker line, never a zero.
  const scopeCostRows = m.scope_cost.scopes
    .map((s) => {
      // NB-4: a zero-run ride (2 exist live, ISSUE-0004/0005) must render a
      // named line, never a blank <td> — the same never-blank-cell rule D5
      // already applies to the token cell.
      const rolesStr = s.roles.length ? s.roles.map((r) => `${esc(r.role)} ${r.runs}`).join(', ') : 'no runs recorded';
      const tokenCell = s.runs_marked === 0
        ? `no usage marker (0/${s.runs_total} runs)`
        : `${s.tokens_total} (${s.runs_marked}/${s.runs_total} runs)`;
      const shareCell = s.remediation_share_pct === null ? 'n/a' : `${s.remediation_share_pct}%`;
      return `<tr><td>${esc(s.ref)}</td><td>${fmtDur(s.elapsed_wall_seconds)}</td><td>${fmtDur(s.agent_seconds)}</td><td>${rolesStr}</td><td>${tokenCell}</td><td>${s.remediation_runs}</td><td>${shareCell}</td></tr>`;
    })
    .join('');
  const remRows = Object.keys(m.quality.remediation_distribution)
    .sort((a, b) => {
      const na = Number(a); const nb = Number(b);
      const aNum = Number.isFinite(na); const bNum = Number.isFinite(nb);
      if (aNum && bNum) return na - nb;
      if (aNum) return -1;
      if (bNum) return 1;
      return a.localeCompare(b);
    })
    .map((k) => `<tr><td>${esc(k)}</td><td>${m.quality.remediation_distribution[k]}</td></tr>`).join('');
  const verdictRows = Object.keys(m.quality.verdict_mix).sort()
    .map((k) => `<tr><td>${esc(k)}</td><td>${m.quality.verdict_mix[k]}</td></tr>`).join('');
  const fpc = m.quality.first_pass_clean;
  const waiverRows = m.validation_waivers.rides
    .map((w) => `<tr><td><code>${esc(w.ref)}</code></td><td>${esc(waiverActorLabel(w))}</td><td>${esc(w.at)}</td><td>${esc(w.reason)}</td></tr>`)
    .join('');
  // Follow-ups (CHANGE-0142): ordered by AGE, never by severity, so a
  // mis-assigned P-level cannot hide an item (residual risk R4).
  const followUpRows = m.follow_ups.items
    .map((f) => `<tr><td><code>${esc(f.id)}</code></td><td>${esc(f.severity ?? 'n/a')}</td><td>${esc(f.ref ?? 'n/a')}</td><td>${f.age_days === null ? 'n/a' : `${f.age_days}d`}</td><td>${esc(f.what)}</td></tr>`)
    .join('');
  // telemetry-fields-not-prose Spec-AC-12: per-ride verdict-source / cost-basis.
  const verdictProvenanceRows = m.verdict_provenance.rides
    .map((r) => `<tr><td><code>${esc(r.ref)}</code></td><td>${esc(r.verdict_source ?? 'n/a')}</td><td>${esc(r.cost_basis ?? 'n/a')}</td></tr>`)
    .join('');

  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(m.project)} — Factory Performance Report</title>
<style>
  :root { color-scheme: light dark; --fg:#1c1c1c; --bg:#fff; --muted:#6b6b6b; --line:#e3e3e3; --accent:#0b62d6; --bar:#0b62d6; --barnull:#c9c9c9; --card:#f7f7f8; }
  @media (prefers-color-scheme: dark) { :root { --fg:#e8e8e8; --bg:#161616; --muted:#9a9a9a; --line:#333; --accent:#6fb0ff; --bar:#6fb0ff; --barnull:#444; --card:#1f1f1f; } }
  :root[data-theme="dark"] { --fg:#e8e8e8; --bg:#161616; --muted:#9a9a9a; --line:#333; --accent:#6fb0ff; --bar:#6fb0ff; --barnull:#444; --card:#1f1f1f; }
  :root[data-theme="light"] { --fg:#1c1c1c; --bg:#fff; --muted:#6b6b6b; --line:#e3e3e3; --accent:#0b62d6; --bar:#0b62d6; --barnull:#c9c9c9; --card:#f7f7f8; }
  body { margin:0 auto; max-width:64rem; padding:2rem 1.25rem 4rem; font:16px/1.55 system-ui, sans-serif; color:var(--fg); background:var(--bg); }
  h1 { font-size:1.6rem; margin-bottom:.25rem; }
  h2 { font-size:1.15rem; border-bottom:1px solid var(--line); padding-bottom:.3rem; margin-top:2.2rem; }
  .meta { color:var(--muted); font-size:.85rem; }
  .kpis { display:flex; gap:1rem; flex-wrap:wrap; margin:1rem 0; }
  .kpi { background:var(--card); border:1px solid var(--line); border-radius:.6rem; padding:.7rem 1.1rem; min-width:8rem; }
  .kpi b { font-size:1.5rem; display:block; }
  .kpi span { color:var(--muted); font-size:.8rem; }
  table { border-collapse:collapse; width:100%; font-size:.9rem; margin:.4rem 0; }
  th, td { border-bottom:1px solid var(--line); padding:.35rem .5rem; text-align:left; }
  .scroll { overflow-x:auto; }
  .spark { max-width:100%; height:auto; display:block; margin:.5rem 0; }
  .bar { fill:var(--bar); }
  .bar-null { fill:var(--barnull); }
  .xlab { fill:var(--muted); font-size:9px; text-anchor:middle; }
  .notes li { color:var(--muted); font-size:.85rem; }
</style>
</head>
<body>
<h1>${esc(m.project)} — Factory Performance Report</h1>
<p class="meta">Generated ${esc(m.generatedAt)} · ${m.counts.rides} rides · ${m.counts.delivered} delivered · ${m.counts.active_weeks} active weeks · regenerate with <code>node .aai/scripts/generate-factory-report.mjs</code></p>

<section>
<h2>Throughput — what the factory delivers</h2>
<div class="kpis">
  <div class="kpi"><b>${m.throughput.delivered_total}</b><span>delivered (total)</span></div>
  <div class="kpi"><b>${na(m.throughput.delivered_per_week_avg)}</b><span>delivered / week (avg)</span></div>
  <div class="kpi"><b>${fmtDur(lead.median_seconds)}</b><span>median lead time</span></div>
  <div class="kpi"><b>${lead.measured}/${lead.measured + lead.unmeasurable}</b><span>lead time measurable</span></div>
</div>
<div class="scroll">${barSeries(m.trend, 'delivered', (v) => `${v} delivered`)}</div>
<p class="meta">Delivered per ISO week (zero-delivery weeks shown as empty bars).</p>
<p class="meta">${esc(m.throughput.note)}.</p>
<div class="scroll"><table><thead><tr><th>Release / month</th><th>Kind</th><th>Delivered</th></tr></thead><tbody>${groupRows}</tbody></table></div>
</section>

<section>
<h2>Speed — how fast</h2>
<div class="kpis">
  <div class="kpi"><b>${fmtDur(m.speed.ride_busy_seconds.median)}</b><span>median ride busy time</span></div>
  <div class="kpi"><b>${fmtDur(m.speed.ride_busy_seconds.mean)}</b><span>mean ride busy time</span></div>
</div>
<div class="scroll">${barSeries(m.trend, 'busy_seconds', (v) => fmtDur(v))}</div>
<p class="meta">${esc(m.speed.note)}.</p>
<div class="scroll"><table><thead><tr><th>Role</th><th>Total busy time</th><th>Tokens (undecomposed)</th></tr></thead><tbody>${roleRows}</tbody></table></div>
</section>

<section>
<h2>Cost — at what token price</h2>
<div class="kpis">
  <div class="kpi"><b>${na(m.cost.tokens_total)}</b><span>tokens total (undecomposed)</span></div>
  <div class="kpi"><b>${na(m.cost.tokens_per_ride.median)}</b><span>median tokens / ride</span></div>
  <div class="kpi"><b>${m.cost.tokens_per_ride.measured}/${m.counts.rides}</b><span>rides with token data</span></div>
  <div class="kpi"><b>${m.cost.capture_coverage.pct === null ? 'n/a' : `${m.cost.capture_coverage.pct}%`}</b><span>usage capture coverage (${m.cost.capture_coverage.runs_with_marker}/${m.cost.capture_coverage.total_runs} runs)</span></div>
</div>
<div class="scroll">${barSeries(m.trend, 'tokens', (v) => `${v} tokens`)}</div>
<p class="meta">Tokens only — ${esc(m.cost.usd_note)}.</p>
<div class="scroll">${barSeries(m.cost.capture_coverage.by_week, 'pct', (v) => `${v}%`)}</div>
<p class="meta">Run-level usage-capture coverage per ISO week — runs carrying a usage_total_tokens marker / total runs (${m.cost.capture_coverage.runs_with_marker}/${m.cost.capture_coverage.total_runs} overall). A close-time gate (usage_capture_gate) drives this upward.</p>
</section>

<section id="role-consumption">
<h2>Role consumption</h2>
<p class="meta">Per-role token consumption — computed ONLY from runs carrying a usage_total_tokens marker; runs_sentinel counts the honest usage_capture=none gap, runs_unmarked counts neither. A role or week with no marked run renders n/a and is never imputed. Overall and weekly run counts may honestly disagree when a ride's date is absent or unparseable — it still counts overall but belongs to no week.</p>
<div class="scroll"><table><thead><tr><th>Role</th><th>Runs</th><th>Marked</th><th>Sentinel</th><th>Unmarked</th><th>Tokens total</th><th>Median tokens/run</th><th>Share</th></tr></thead><tbody>${roleConsumptionRows}</tbody></table></div>
<div class="scroll"><table><thead><tr><th>Week</th>${roleConsumptionWeekHeader}</tr></thead><tbody>${roleConsumptionWeekRows}</tbody></table></div>
<div class="scroll">${roleConsumptionSparks}</div>
</section>

<section id="scope-cost">
<h2>Scope cost — what one scope cost</h2>
<p class="meta">Elapsed (wall clock) is the span from this scope's first run start to its last run end; Agent time (summed) is the total of each run's own duration — they are different numbers and neither bounds the other: agent time falls below elapsed when a ride idles between roles, and above it when roles ran concurrently (see the data honesty notes below for today's count). Roles are listed in a fixed canonical order, not the order in which they ran. Remediation counts every Remediation run only; the round whose finding it addressed is not included, so this is rework, not a failure rate — on a ride with several remediation rounds, every one of those preceding Validation/Code Review rounds is excluded too, so the true rework share runs higher than this figure alone. One row per ride recorded in <code>docs/ai/METRICS.jsonl</code>, in the order below — none are filtered by close state.</p>
<div class="scroll"><table><thead><tr><th>Ref</th><th>Elapsed (wall clock)</th><th>Agent time (summed)</th><th>Roles</th><th>Tokens</th><th>Remediation runs</th><th>Remediation share (of measured tokens)</th></tr></thead><tbody>${scopeCostRows}</tbody></table></div>
</section>

<section>
<h2>Quality — at what quality</h2>
<div class="kpis">
  <div class="kpi"><b>${fpc.rate_pct === null ? 'n/a' : `${fpc.rate_pct}%`}</b><span>first-pass clean (${fpc.clean}/${fpc.flagged})</span></div>
  <div class="kpi"><b>${na(m.quality.avg_validation_fails)}</b><span>avg validation fails</span></div>
  <div class="kpi"><b>${na(m.quality.avg_review_fails)}</b><span>avg review fails</span></div>
  <div class="kpi"><b>${m.quality.review_events}</b><span>code reviews recorded</span></div>
</div>
<div class="scroll">${barSeries(m.trend, 'first_pass_rate', (v) => `${v}%`)}</div>
<p class="meta">First-pass-clean rate per ISO week (weeks with no reliability data show empty bars). ${esc(m.quality.review_verdict_note)}.</p>
<div class="scroll"><table><thead><tr><th>Remediation runs</th><th>Rides</th></tr></thead><tbody>${remRows}</tbody></table></div>
<div class="scroll"><table><thead><tr><th>Ride verdict</th><th>Rides</th></tr></thead><tbody>${verdictRows}</tbody></table></div>
</section>

<section id="validation-waivers">
<h2>Validation waivers — admitted holes</h2>
<div class="kpis">
  <div class="kpi"><b>${m.validation_waivers.operator}</b><span>operator-waived rides</span></div>
  <div class="kpi"><b>${m.validation_waivers.agent}</b><span>self-waived (agent) rides</span></div>
  <div class="kpi"><b>${m.validation_waivers.rejected_records}</b><span>malformed waiver records</span></div>
</div>
<p class="meta">${esc(m.validation_waivers.note)}. Read from the waiver records carried in ride run notes; a record whose grammar does not parse is counted as malformed, never as an absent waiver.</p>
<div class="scroll"><table><thead><tr><th>Ref</th><th>Waived by</th><th>At</th><th>Reason</th></tr></thead><tbody>${waiverRows}</tbody></table></div>
</section>

<section id="verdict-provenance">
<h2>Verdict provenance — field or note</h2>
<div class="kpis">
  <div class="kpi"><b>${m.verdict_provenance.field_derived}</b><span>field-derived rides</span></div>
  <div class="kpi"><b>${m.verdict_provenance.marker_derived}</b><span>marker-derived rides</span></div>
  <div class="kpi"><b>${m.verdict_provenance.mixed}</b><span>mixed-basis rides</span></div>
</div>
<p class="meta">${esc(m.verdict_provenance.note)}</p>
<div class="scroll"><table><thead><tr><th>Ref</th><th>Verdict source</th><th>Cost basis</th></tr></thead><tbody>${verdictProvenanceRows}</tbody></table></div>
</section>

${renderFlowSection(m.flow)}
<section id="follow-ups">
<h2>Open follow-ups — deferred work, ageing</h2>
<div class="kpis">
  <div class="kpi"><b>${m.follow_ups.open_count === null ? 'n/a' : m.follow_ups.open_count}</b><span>open follow-ups</span></div>
  <div class="kpi"><b>${m.follow_ups.oldest_age_days === null ? 'n/a' : `${m.follow_ups.oldest_age_days}d`}</b><span>oldest open item</span></div>
</div>
<p class="meta">Typed <code>follow_up</code> entries folded out of <code>${esc(m.follow_ups.source ?? 'docs/ai/decisions.jsonl')}</code>, oldest first. Report-only — nothing here blocks anything. Close one with <code>node .aai/scripts/follow-ups.mjs close --id &lt;id&gt; --resolved-by &lt;ref&gt;</code>.</p>
<div class="scroll"><table><thead><tr><th>Id</th><th>Severity</th><th>Raised by</th><th>Age</th><th>What</th></tr></thead><tbody>${followUpRows}</tbody></table></div>
</section>

${notesHtml}
</body>
</html>
`;
}

function main() {
  const args = parseArgs(process.argv);
  const model = buildModel(args);
  for (const note of identityNotes) console.error(`generate-factory-report: ${note}`);
  const dataPath = path.resolve(ROOT, path.join(path.dirname(args.outputPath), 'factory-report-data.json'));
  fs.mkdirSync(path.dirname(dataPath), { recursive: true });
  fs.writeFileSync(dataPath, `${JSON.stringify(model, null, 2)}\n`);
  if (!args.dataOnly) {
    const htmlPath = path.resolve(ROOT, args.outputPath);
    fs.mkdirSync(path.dirname(htmlPath), { recursive: true });
    fs.writeFileSync(htmlPath, renderHtml(model));
    console.log(`factory-report: ${model.counts.rides} rides, ${model.counts.delivered} delivered, ${model.counts.active_weeks} active weeks`);
    console.log(`- ${path.relative(ROOT, htmlPath)}`);
  }
  console.log(`- ${path.relative(ROOT, dataPath)}`);
}

runMain(() => main());

export { buildModel, normalizeRole, isoWeek, readReleaseMembers, median };
