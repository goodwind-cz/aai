#!/usr/bin/env node
// ride-status.mjs - read-only status view and already-done probe of the
// current ride (spec-ride-status-and-resume, RFC-0017 section 5 phase 4).
//
//   node .aai/scripts/ride-status.mjs [--json] [--state <p>] [--root <dir>]
//   node .aai/scripts/ride-status.mjs probe [--retry-unknown] [--json] [--branch <b>] [--base <b>] [--state <p>] [--root <dir>]
//   node .aai/scripts/ride-status.mjs stop --context <path> [--state <p>] [--root <dir>]
//
// Status prints six labelled lines (or one JSON object): ride, current action,
// evidence, blocker, next decision, decisions. The current action is copied
// from orchestration-dispatch.mjs buildSnapshot() + decide(); no rule logic is
// re-implemented here. Probe reports whether four external effects of the ride
// (pushed, pr_open, closed, flushed) already happened; it performs none, and ends with one
// derived resume line for SKILL_SHIP: merge, pr_step5, pr_lookup_retry, loop, or none.
//
// This file writes nothing. Child processes are `git` and the
// platform adapter only, always with argument arrays. Exit: 0 report printed,
// 2 usage error, 1 internal error. Node stdlib only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { buildSnapshot, decide } from './orchestration-dispatch.mjs';
import { loadState, findBlock, readScalar, unquoteScalar, worktreeDecision } from './lib/state-engine.mjs';
import { parseFrontmatter } from './lib/docs-model.mjs';
import { hasPendingPrStamp, probePrOpen } from './lib/pr-resume.mjs';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { committedBytes } from './lib/git-blob.mjs';
import { loadOrDegrade, isStale } from './lib/runtime-file.mjs';

function usage(msg) {
  process.stderr.write(`${msg ? `ride-status: ${msg}\n` : ''}Usage: ride-status [probe [--retry-unknown]] [--json] [--state <path>] [--root <dir>] [--branch <b>] [--base <b>]\n       ride-status stop --context <path> [--state <path>] [--root <dir>]\n`);
  exit(2);
}

function parseArgs(argv) {
  const o = { probe: false, stop: false, context: null, json: false, state: null, root: process.cwd(), branch: null };
  for (let i = 0; i < argv.length; i += 1) {
    const t = argv[i];
    if (t === 'probe' && i === 0) o.probe = true;
    else if (t === 'stop' && i === 0) o.stop = true;
    else if (t === '--json') o.json = true;
    else if (t === '--retry-unknown' && o.probe) o.retryUnknown = true;
    else if (t === '--state' || t === '--root' || (t === '--context' && o.stop) || ((t === '--branch' || t === '--base') && o.probe)) {
      const v = argv[i + 1];
      if (!v || v.startsWith('--')) usage(`${t} requires a value`);
      o[t.slice(2)] = v;
      i += 1;
    } else usage(`unknown argument "${t}"`);
  }
  return o;
}

// --- STATE readers (read-only; the engine's own scalar reader plus two shapes it lacks) ---

function readList(lines, blockKey, field) {
  const b = findBlock(lines, blockKey);
  if (!b) return [];
  for (let i = b.start + 1; i < b.end; i += 1) {
    const m = lines[i].match(new RegExp(`^  ${field}:\\s*(.*)$`));
    if (!m) continue;
    const inline = m[1].trim();
    if (inline.startsWith('[')) return inline.slice(1, -1).split(',').map((s) => unquoteScalar(s.trim())).filter(Boolean);
    const items = [];
    for (let j = i + 1; j < b.end; j += 1) {
      const it = lines[j].match(/^ {4}-\s+(.*)$/);
      if (!it) { if (lines[j].trim() === '' || lines[j].startsWith('#')) continue; break; }
      items.push(unquoteScalar(it[1].trim()));
    }
    return items;
  }
  return [];
}

function readText(lines, blockKey, field) {
  const b = findBlock(lines, blockKey);
  if (!b) return null;
  for (let i = b.start + 1; i < b.end; i += 1) {
    const m = lines[i].match(new RegExp(`^  ${field}:\\s*(.*)$`));
    if (!m) continue;
    const v = m[1].trim();
    if (/^[>|]/.test(v)) {
      const parts = [];
      for (let j = i + 1; j < b.end && (lines[j].trim() === '' || /^ {3,}/.test(lines[j])); j += 1) parts.push(lines[j].trim());
      return parts.join(' ').trim() || null;
    }
    return v === '' || v === 'null' ? null : unquoteScalar(v);
  }
  return null;
}

const asList = (v) => (Array.isArray(v) ? v.map(String) : (v == null || v === '' ? [] : [String(v)]));

function readDoc(root, rel) {
  if (!rel) return null;
  try { return parseFrontmatter(fs.readFileSync(path.resolve(root, rel), 'utf8')); } catch { return null; }
}

function countMutationRecords(root, specId) { // current ones; a rotated name has a stamp before .txt
  if (!specId) return 0;
  try {
    return fs.readdirSync(path.resolve(root, 'docs/ai/tdd', specId)).filter((n) => /^mutation-TEST-[^.]+\.txt$/.test(n)).length;
  } catch { return 0; }
}

// --- gather: one object holding everything both renderers need ---

function gather(o) {
  const root = path.resolve(o.root);
  const statePath = path.resolve(o.state ?? path.join(root, 'docs/ai/STATE.yaml'));
  const { snapshot, problems } = buildSnapshot(statePath, root);
  const lines = problems.length === 0 ? loadState(statePath).lines : [];
  let d;
  if (problems.length > 0) d = { verdict: 'needs_llm', rule: null, role: null, reasons: problems };
  else d = decide(snapshot);
  const focusRef = snapshot?.focus?.ref_id ?? null;
  const specPath = focusRef ? (snapshot.spec.path ?? null) : null;
  const fm = focusRef ? readDoc(root, specPath) : null;

  const vStatus = focusRef ? (readScalar(lines, 'last_validation', 'status') ?? 'none') : 'none';
  const vRef = focusRef ? readScalar(lines, 'last_validation', 'ref_id') : null;
  const review = focusRef
    ? { required: snapshot.review.required === true, status: snapshot.review.status ?? 'none', report_paths: readList(lines, 'code_review', 'report_paths') }
    : { required: false, status: 'none', report_paths: [] };
  const tddSpec = focusRef ? readScalar(lines, 'tdd_cycle', 'spec_path') : null;
  const tddOn = focusRef && tddSpec != null && tddSpec === specPath;
  let pr = [];
  if (focusRef) {
    pr = asList(fm?.links?.pr);
    if (pr.length === 0) pr = asList(readDoc(root, snapshot.focus.primary_path)?.links?.pr);
  }
  const stratRef = readScalar(lines, 'implementation_strategy', 'ref_id');
  const wt = worktreeDecision(lines);
  return {
    root, statePath, snapshot, problems, lines, d, focusRef,
    view: {
      ref_id: focusRef,
      focus_type: focusRef ? snapshot.focus.type : null,
      spec_path: specPath,
      ceremony_level: focusRef ? snapshot.spec.ceremony_level : null,
      current_action: {
        phase: snapshot?.work_item?.phase ?? null, status: snapshot?.work_item?.status ?? null,
        verdict: d.verdict, rule: d.rule ?? null, role: d.role ?? null, reasons: d.reasons ?? [],
      },
      evidence: {
        validation: {
          status: vStatus, ref_id: vRef, for_focus: focusRef != null && vRef === focusRef,
          evidence_paths: focusRef ? readList(lines, 'last_validation', 'evidence_paths') : [],
        },
        code_review: review,
        tdd: {
          status: tddOn ? (readScalar(lines, 'tdd_cycle', 'status') ?? 'none') : 'none',
          test_id: tddOn ? readScalar(lines, 'tdd_cycle', 'test_id') : null,
          mutation_records: focusRef ? countMutationRecords(root, fm?.id) : 0,
        },
        pr,
      },
      blocker: blocker(problems, d, lines, vStatus, review.status),
      next_decision: nextDecision(problems, d, snapshot),
      decisions: {
        strategy: {
          selected: readScalar(lines, 'implementation_strategy', 'selected'), ref_id: stratRef,
          reused: focusRef != null && stratRef === focusRef,
        },
        worktree: {
          recommendation: readScalar(lines, 'worktree', 'recommendation'),
          user_decision: wt.recorded, ref_id: wt.ref_id, ref_binding: wt.binding,
        },
        // spec-autonomy-setting-auto-picks-recommended D5: the focus ref's auto-picked decisions.
        auto_picked: focusRef ? autoPicked(root, focusRef) : [],
      },
    },
  };
}

// spec-autonomy-setting-auto-picks-recommended D5 — the autonomy_decision lines autonomy.mjs wrote
// for the ref. Read here, not imported, so ride-status keeps its import closure.
function autoPicked(root, ref) {
  let raw;
  try { raw = fs.readFileSync(path.join(root, 'docs/ai/decisions.jsonl'), 'utf8'); } catch { return []; }
  const out = [];
  for (const line of raw.split(/\r?\n/)) {
    if (!line.includes('autonomy_decision')) continue;
    try {
      const r = JSON.parse(line);
      if (r && r.type === 'autonomy_decision' && r.ref_id === ref) out.push({ stop: r.stop, picked: r.picked, ts: r.ts });
    } catch { /* not a record */ }
  }
  return out;
}

// D4: closed, first match.
function blocker(problems, d, lines, vStatus, reviewStatus) {
  if (problems.length > 0) return { kind: 'state_invalid', detail: problems.join(',') };
  if (readScalar(lines, 'human_input', 'required') === 'true') {
    return { kind: 'human_input', detail: readText(lines, 'human_input', 'question') ?? readText(lines, 'human_input', 'blocking_reason') };
  }
  if (d.verdict === 'needs_llm') return { kind: 'needs_llm', detail: (d.reasons ?? []).join(',') };
  if (vStatus === 'fail') return { kind: 'failing_gate', detail: 'validation' };
  if (reviewStatus === 'fail') return { kind: 'failing_gate', detail: 'code_review' };
  return { kind: 'none', detail: null };
}

// D3: closed table, first match. The next action itself is the dispatcher's verdict.
function nextDecision(problems, d, snapshot) {
  const row = (actor, command, why) => ({ actor, command, why });
  if (problems.length > 0) return row('loop', '/aai-loop', 'the loop repairs STATE before its first tick');
  if (d.verdict === 'no_action' && d.rule === '1') return row('owner', '/aai-loop', 'project_status is paused; unpause it first');
  if (d.verdict === 'no_action' && d.rule === '2') return row('owner', '/aai-hitl', 'the recorded human question');
  if (d.verdict === 'dispatch' && d.rule === '8'
    && (snapshot.worktree?.recommendation === 'required' || snapshot.spec?.ceremony_level === 3)) {
    return row('owner', '/aai-worktree gate', 'protected isolation keeps its human gate');
  }
  if (d.verdict === 'no_action' && d.rule === '14') return row('loop', '/aai-pr', 'validation and review satisfied, metrics flushed: open the pull request');
  if (d.verdict === 'no_action' && (d.reasons ?? []).includes('scope_complete_no_open_intake')) {
    return row('owner', '/aai-ship', 'nothing open: state the next need');
  }
  if (d.verdict === 'dispatch') return row('loop', '/aai-loop', `dispatch of ${d.role} by rule ${d.rule}`);
  return row('loop', '/aai-loop', 'the loop takes the named edge');
}

// --- renderers ---

const orNone = (v) => (v == null || v === '' ? 'none' : v);

function renderStatus(v) {
  const a = v.current_action;
  const e = v.evidence;
  const reasons = a.reasons.length > 0 ? ` reasons=${a.reasons.join(',')}` : '';
  const val = e.validation;
  const valPart = `validation=${val.status}${val.ref_id && v.ref_id ? ` for ${val.ref_id}` : ''}${val.evidence_paths.length > 0 ? ` ${val.evidence_paths.join(',')}` : ''}`;
  const rev = e.code_review;
  const revPart = `review=${rev.status} required=${rev.required}${rev.report_paths.length > 0 ? ` ${rev.report_paths.join(',')}` : ''}`;
  const b = v.blocker;
  const n = v.next_decision;
  const s = v.decisions.strategy;
  const w = v.decisions.worktree;
  const lines = [
    v.ref_id ? `ride: ${v.ref_id} (${orNone(v.focus_type)}) spec=${orNone(v.spec_path)} ceremony=${orNone(v.ceremony_level)}` : 'ride: none (no current focus)',
    `current action: phase=${orNone(a.phase)} status=${orNone(a.status)}; dispatcher: ${a.verdict} rule ${orNone(a.rule)} -> ${orNone(a.role)}${reasons}`,
    `evidence: ${valPart}; ${revPart}; tdd=${e.tdd.status} mutation_records=${e.tdd.mutation_records}; pr=${e.pr.length > 0 ? e.pr.join(',') : 'none'}`,
    `blocker: ${b.kind}${b.detail ? `: ${b.detail}` : ''}`,
    `next decision: ${n.actor}: ${n.command} - ${n.why}`,
    `decisions: strategy=${orNone(s.selected)} ref=${orNone(s.ref_id)} reused=${s.reused}; worktree=${orNone(w.recommendation)}/${orNone(w.user_decision)} ref_binding=${w.ref_binding}`,
  ];
  if (v.decisions.auto_picked.length > 0) {
    lines.push(`auto-picked: ${v.decisions.auto_picked.map((a) => `${a.stop} -> ${a.picked}`).join('; ')}`);
  }
  return lines.join('\n');
}

// --- probe (D7) ---

function gitOut(root, args) {
  return execFileSync('git', args, { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], timeout: 20000, env: { ...process.env, GIT_TERMINAL_PROMPT: '0' } }).trim();
}

function probePushed(root, branch) {
  if (!branch) return { state: 'unknown', detail: 'no branch (detached HEAD)' };
  try { gitOut(root, ['remote', 'get-url', 'origin']); } catch { return { state: 'unknown', detail: 'no origin remote' }; }
  let remote;
  try { remote = gitOut(root, ['ls-remote', 'origin', `refs/heads/${branch}`]); } catch { return { state: 'unknown', detail: 'git ls-remote origin failed' }; }
  if (remote === '') return { state: 'not_done', detail: `remote branch ${branch} absent` };
  const remoteSha = remote.split(/\s+/)[0];
  let localSha;
  try { localSha = gitOut(root, ['rev-parse', '--verify', `refs/heads/${branch}`]); } catch { return { state: 'unknown', detail: `local branch ${branch} does not resolve` }; }
  if (remoteSha === localSha) return { state: 'done', detail: remoteSha };
  return { state: 'not_done', detail: `remote ${remoteSha} local ${localSha}` };
}

// D9: the one resume verdict SKILL_SHIP INPUT keys on. Derived read-only from the probe's own
// effects plus the close ledger; the base is origin's default branch, else STATE worktree.base_ref, else main.
function baseBranch(root, lines) {
  try { return gitOut(root, ['symbolic-ref', '--short', 'refs/remotes/origin/HEAD']).replace(/^origin\//, ''); } catch { /* origin/HEAD unset */ }
  return readScalar(lines, 'worktree', 'base_ref') || 'main';
}

// The close ledger a local branch commits, or null when there is no such branch or ledger. A ledger
// git cannot read throws: "not closed" would send a finished ride through the loop again.
function committedEvents(root, branch) {
  const rev = `refs/heads/${branch}`;
  try { gitOut(root, ['rev-parse', '--verify', '--quiet', rev]); } catch { return null; }
  try { return committedBytes(root, rev, 'docs/ai/EVENTS.jsonl')?.toString('utf8') ?? null; } catch (e) {
    throw new Error(`cannot read docs/ai/EVENTS.jsonl of branch ${branch}: ${String(e.stderr || e.message).trim().split('\n')[0]}`);
  }
}

// A cleared focus leaves only the close ledger: feat/<slug> (or <slug>) names the ref, closed unless a later reopen supersedes.
function closedRefForBranch(root, branch, readCommitted) {
  const ref = branch.includes('/') ? branch.slice(branch.indexOf('/') + 1) : branch;
  let closeAt = -1;
  let reopenAt = -1;
  const live = path.join(root, 'docs/ai/EVENTS.jsonl');
  const text = readCommitted ? committedEvents(root, branch) : fs.existsSync(live) && fs.readFileSync(live, 'utf8');
  if (!text) return null;
  text.split(/\r?\n/).forEach((l, i) => {
    try {
      const e = JSON.parse(l);
      if (e.ref !== ref) return;
      if (e.event === 'work_item_closed') closeAt = i;
      else if (e.event === 'doc_lifecycle' && e.payload && e.payload.from === 'done') reopenAt = i;
    } catch { /* unparseable ledger line */ }
  });
  return closeAt !== -1 && reopenAt < closeAt ? ref : null;
}

function resumeVerdict(g, branch, effects, ref, focusRef) {
  if (g.problems.length > 0) return 'none';
  if (focusRef && effects.closed.state !== 'done') return 'loop';
  if (!branch || !ref || branch === baseBranch(g.root, g.lines)) return 'none';
  const { pushed, pr_open: pr } = effects;
  if (pr.state === 'unknown') return `pr_lookup_retry ref=${ref}`;
  if (pr.state === 'done' && pushed.state === 'done' && !hasPendingPrStamp(g.root, branch, ref)) {
    return `merge pr=${pr.prs[0]}`;
  }
  return `pr_step5 ref=${ref}`;
}

function probe(o) {
  const g = gather(o);
  let checkoutBranch = null;
  try { checkoutBranch = gitOut(g.root, ['branch', '--show-current']) || null; } catch { /* detached or unreadable */ }
  const branch = o.branch ?? checkoutBranch;
  const namedOtherBranch = branch !== checkoutBranch;
  const focusRef = namedOtherBranch ? null : g.focusRef;
  const lines = namedOtherBranch ? [] : g.lines;
  const snap = g.snapshot;
  let closed;
  let flushed;
  if (g.problems.length > 0) {
    closed = { state: 'unknown', detail: 'STATE invalid' };
    flushed = { state: 'unknown', detail: 'STATE invalid' };
  } else if (!focusRef) {
    closed = { state: 'not_applicable', detail: 'no focus' };
    flushed = { state: 'not_applicable', detail: 'no focus' };
  } else {
    closed = { state: snap.close_event_present && !snap.close_event_superseded_by_reopen ? 'done' : 'not_done', detail: null };
    flushed = { state: snap.flushed ? 'done' : 'not_done', detail: null };
  }
  const base = o.base ?? (readScalar(lines, 'worktree', 'base_ref') || baseBranch(g.root, lines))
    .replace(/^(?:refs\/remotes\/)?origin\//, '');
  const ref = focusRef ?? (branch ? closedRefForBranch(g.root, branch, namedOtherBranch) : null);
  const effects = { pushed: probePushed(g.root, branch), pr_open: probePrOpen(g.root, branch, base, ref), closed, flushed };
  // Callers opt in to one extra lookup only for an unresolved closed ride. Keep
  // this snapshot and branch fixed; a second unknown never becomes a new ride.
  if (o.retryUnknown && effects.pr_open.state === 'unknown' && resumeVerdict(g, branch, effects, ref, focusRef).startsWith('pr_lookup_retry ')) {
    effects.pr_open = probePrOpen(g.root, branch, base, ref);
  }
  return { ref_id: focusRef, branch, effects, resume: resumeVerdict(g, branch, effects, ref, focusRef) };
}

function renderProbe(p) {
  const out = [`probe: ${orNone(p.ref_id)} branch=${orNone(p.branch)}`];
  for (const [name, e] of Object.entries(p.effects)) out.push(`${name}: ${e.state}${e.detail ? ` ${e.detail}` : ''}`);
  out.push(`resume: ${p.resume}`);
  return out.join('\n');
}

// Read-only eligibility; codex-hook.mjs claims the actual hook turn atomically.
function stopDecision(o) {
  const yieldTo = (reason) => ({ decision: 'yield', reason });
  let context, event;
  const loaded = loadOrDegrade(o.context, { isShape: c => c && typeof c === 'object' && typeof c.enabled === 'boolean' && typeof c.ready === 'boolean' && ['ref', 'session', 'turn'].every(k => typeof c[k] === 'string' && c[k]) });
  if (loaded.status === 'corrupt') process.stderr.write('ride-status: corrupt Stop context; yielding\n');
  if (loaded.status !== 'ok') return yieldTo('context_missing');
  context = loaded.data;
  if (!context || typeof context !== 'object' || isStale(context.created_at_ms, Date.now(), 86400000)) return yieldTo('context_stale');
  try {
    event = JSON.parse(fs.readFileSync(0, 'utf8'));
  } catch { return yieldTo('context_missing'); }
  if (event.hook_event_name !== 'Stop' || event.stop_hook_active !== false || event.permission_mode === 'plan') return yieldTo('not_first_executable_stop');
  // Compare physical directories: a client may report the root through a symlink.
  const real = (p) => { try { return fs.realpathSync(p); } catch { return null; } };
  const cwd = real(event.cwd ?? '');
  if (!cwd || cwd !== real(o.root)) return yieldTo('cwd_mismatch');
  if (!context.enabled || !context.ready || context.session !== event.session_id || context.turn !== event.turn_id) return yieldTo('invocation_mismatch');
  const g = gather(o);
  if (g.problems.length || !g.focusRef || g.focusRef !== context.ref) return yieldTo('state_or_ref_invalid');
  if (g.snapshot.project_status !== 'active' || g.snapshot.human_input_required || g.view.blocker.kind !== 'none') return yieldTo('parked_or_blocked');
  if (g.snapshot.close_event_present && !g.snapshot.close_event_superseded_by_reopen) return yieldTo('completed_checkpoint');
  if (g.d.verdict !== 'dispatch' || !g.d.system_prompt) return yieldTo('no_executable_dispatch');
  return { decision: 'continue', ref: g.focusRef, turn: context.turn, next: { role: g.d.role, prompt: g.d.system_prompt } };
}

function main() {
  const o = parseArgs(process.argv.slice(2));
  if (o.stop) {
    const p = stopDecision(o);
    process.stdout.write(`${JSON.stringify(p)}\n`);
  } else if (o.probe) {
    const p = probe(o);
    process.stdout.write(`${o.json ? JSON.stringify(p) : renderProbe(p)}\n`);
  } else {
    const { view } = gather(o);
    process.stdout.write(`${o.json ? JSON.stringify(view) : renderStatus(view)}\n`);
  }
  exit(0);
}

runMain(() => main(), { onError(err) { process.stderr.write(`ride-status: ${err.stack}\n`); process.exitCode = 1; } });
