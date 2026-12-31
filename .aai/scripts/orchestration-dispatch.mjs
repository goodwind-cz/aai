#!/usr/bin/env node
// orchestration-dispatch.mjs — the deterministic single-agent orchestration
// tick (CHANGE-0009 / spec-mechanize-deterministic-ticks D1-D3).
//
// Same architecture as orchestration-mode.mjs (RFC-0005 / SPEC-0005): a PURE,
// exported decide(snapshot) implements the ORCHESTRATION 14-rule first-match
// decision table (including the SPEC-0012 G3 post-remediation reset routing
// and the rule-14 metrics-flush arm) — no clock, no filesystem, no writes.
// A CLI layer builds the snapshot by READING (never writing) the repo:
// STATE.yaml via the shared line engine (lib/state-engine.mjs) plus mechanical
// probes (TECHNOLOGY.md / WORKFLOW.md presence, focus spec file + SPEC-FROZEN
// marker + frontmatter status, METRICS.jsonl ref presence, LOCKS.md presence).
//
// The script never mutates STATE itself, with one exception: a --confirm tick runs
// `state.mjs bind-check` as a child process (the check_binding block, spec-recheck-verdict-binding
// D2) and swallows its failure. Auto-init/auto-repair stays with the LLM
// wrapper (.aai/ORCHESTRATION.prompt.md via check-state.mjs --repair); those
// states are flagged as needs_llm edges with named, machine-greppable reasons.
//
// ONE opt-in write exists (CHANGE-0120 confirm-by-script, rule 9x): with
// --confirm, a tick that proves the frozen spec's AC/test contract is green
// and UNCHANGED since the last recorded confirmation appends a phase_confirmed
// line to docs/ai/EVENTS.jsonl instead of dispatching an implementer agent.
// That line is also the comparison snapshot the NEXT tick reads back — which
// is why the storage is the append-only committed ledger and not a new STATE
// field (STATE is gitignored runtime state, and state.mjs is a protected L3
// surface this arm deliberately does not touch). Without --confirm the arm
// still fires but writes nothing. Any delta, a non-green AC table, or no proof
// of prior green falls through to the normal 9a/9b/9c dispatch: fail-closed to
// dispatching, always.
//
// With --confirm a Planning dispatch also records, once per ride and outside the
// work tree, which files were dirty before the ride (lib/ride-start.mjs).
//
// Mechanical proxies vs judgment residues (D2): anything not mechanically
// decidable is FLAGGED, never guessed —
//   - validation_staleness_unknown: last_validation.status is `pass` but its
//     ref_id does not name the focus ref (a leaked/stale pass must not drive
//     rules 13/14 mechanically);
//   - review_staleness_unknown: both verdicts pass/waived but the LAST
//     agent_run for the focus ref is an implementer role (Implementation /
//     TDD Implementation / Remediation) — code changed after the verdicts;
//   - possible_missing_remediation_reset (SPEC-0012 G3 forensic): a `fail`
//     verdict while the LAST agent_run is already a Remediation — the
//     post-remediation reset-block is what is missing.
//
// Output (D3): stdout carries EXACTLY ONE JSON object; `--human` adds the
// DISPATCH FORMAT text block on stderr (stdout stays parseable either way);
// `--rules` prints the rule table derived from the SAME rule objects.
//
// Exit codes (closed contract):
//   0 — dispatch emitted (verdict `dispatch`)
//   3 — no action required (verdict `no_action`: paused, human gate, flushed)
//   4 — LLM must take over (verdict `needs_llm`): missing/invalid/unrepaired
//       STATE or a flagged judgment edge; the JSON still prints with reasons
//   2 — usage error (unknown flag, missing flag value)
//   1 — internal error (unexpected exception; nothing was written)

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { specContentHash, acTableGreen, SHARED_GENERATED_PAGES } from './lib/docs-model.mjs';
import { splitLines, duplicateKeys, inlineChildConflicts } from './lib/state-core.mjs';
import { findBlock, readScalar, indentOf, unquoteScalar, agentRunsFor, lastImplementerModel, worktreeDecision } from './lib/state-engine.mjs';
import { computeEffectivePromptHash, componentHashes, shortHash } from './lib/prompt-hash.mjs';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { detectHarness, HARNESS_VALUES } from './lib/harness.mjs';
import { isMetricsFlushRecord, isRecoveryRecord } from './lib/metrics-flush-record.mjs';
import { roundsUsed, roundCap, standingAExtensions, roundMenu, configuredBase, ROUND_CAP_BASE } from './round-budget.mjs';
import { loadProjectConfig, overrideFor, projectConfigNotes, describeOverride, isPricedModel, loadCostPricing, overrideVendor, PROJECT_CONFIG_REL } from './lib/project-config.mjs';
import { scanStaleWorkItems, formatStaleBlock } from './lib/stale-work-items.mjs';
import { recordRideStart } from './lib/ride-start.mjs';
import { recheckMode, planCheckStamps, tokenOfRole, RECHECK_ROLES, RECHECK_PROMPT } from './lib/recheck.mjs';

// --- closed sets (mirror state.mjs / check-state semantics) --------------------

const PROJECT_STATUSES = ['active', 'paused'];
const VALIDATION_STATUSES = ['pass', 'fail', 'not_run'];
const REVIEW_STATUSES = ['not_run', 'pass', 'fail', 'waived'];
// spec-dispatch-state-sweep D3: `closed` is the seventh, TERMINAL phase (see
// state.mjs's own PHASES). No rule arm below lists it, so a work item in
// phase `closed` is never re-offered.
const PHASES = ['planning', 'preparation', 'implementation', 'validation', 'code_review', 'remediation', 'closed'];
const ITEM_STATUSES = ['planned', 'in_progress', 'blocked', 'done'];
// implementation-mode-choice: `direct` and `untested` are cheap non-TDD lanes.
// They are NOT undecided (so rule 7 never re-plans them) and NOT tdd/hybrid (so
// rule 9c dispatches the regular Implementation agent, which honors the lane).
const STRATEGIES = ['loop', 'tdd', 'hybrid', 'direct', 'untested', 'undecided'];
const RECOMMENDATIONS = ['not_needed', 'optional', 'recommended', 'required'];
const USER_DECISIONS = ['undecided', 'worktree', 'inline', 'waived'];
const BOOLS = ['true', 'false'];
const IMPLEMENTER_ROLES = ['Implementation', 'TDD Implementation', 'Remediation'];

// Closed effort vocabulary (spec-model-effort-routing D-VOCAB). `default` (the
// legacy shipped value) is accepted separately and resolves null.
const EFFORT_LEVELS = ['low', 'medium', 'high'];
function isEffortLevel(v) { return EFFORT_LEVELS.includes(v); }

// Tier suggestion mapping (ORCHESTRATION MODEL SELECTION, D3).
const TIERS = {
  'Planning': 'premium',
  'Code Review': 'premium',
  'Implementation': 'standard',
  'TDD Implementation': 'standard',
  'Remediation': 'standard',
  'Validation': 'standard',
  'Technology extraction': 'mechanical',
  'Bootstrap': 'mechanical',
  'Implementation Preparation / Worktree decision': 'mechanical',
  'Metrics Flush': 'mechanical',
};

// --- rule table (single source: decide() AND --rules print from these) ---------

const RULES = [
  { id: '1', when: 'project_status == paused', then: 'no action required (STOP)' },
  { id: '2', when: 'human_input.required == true', then: 'no action required (waiting for human decision)' },
  { id: '3', when: 'docs/TECHNOLOGY.md missing', then: 'dispatch Technology extraction (.aai/TECH_EXTRACT.prompt.md)' },
  { id: '4', when: '.aai/workflow/WORKFLOW.md missing', then: 'dispatch Bootstrap (.aai/BOOTSTRAP.prompt.md)' },
  { id: '4a', when: 'focus work item done/absent AND focus ref flushed to METRICS.jsonl (spec-dispatch-new-intake-after-completed-scope D1) AND no recorded fail verdict (validation.status !== fail AND review.status !== fail; CHANGE-0036 fail-verdict precedence guard — abstains so decide() falls through to rule 10/12 Remediation instead of burying the failure); exactly one open mappable docs/issues intake (draft/implementing, no done work item) -> retarget; zero -> no_action scope_complete_no_open_intake; 2+/unmappable/scan-failure -> needs_llm named reasons', then: 'dispatch Planning retarget (.aai/PLANNING.prompt.md) to the open intake, or no_action/needs_llm per candidate count' },
  { id: '4b', when: 'focus work item done/absent AND focus ref NOT flushed to METRICS.jsonl AND a committed work_item_closed event for the focus ref exists in docs/ai/EVENTS.jsonl (close ceremony ran — possibly in another session/clone whose local STATE verdicts never traveled) AND no recorded fail verdict AND no unsatisfied required review; closes the close->flush->retarget autonomy gap: without this arm a closed-but-unflushed focus falls to rule 5 and re-offers Planning for a finished scope; a focus with ZERO recorded agent_runs (absent metrics row or agent_runs: []) is not flushable by any arm, so it reports needs_llm closed_focus_unflushable_no_flushable_metrics naming metrics-flush.mjs --release instead of dispatching; with the work item absent it names state.mjs clear-focus, also when runs are recorded and the flush refuses them', then: 'dispatch Metrics Flush (.aai/METRICS_FLUSH.prompt.md); after the flush lands, rule 4a retargets or reports scope_complete_no_open_intake' },
  { id: '4p', when: 'focus work item parked (status blocked AND its newest work_item_stale EVENTS line is a park, written by check-state.mjs --repair --park-stale; spec-stale-state-work-items-warning D6)', then: 'no action required (focus_work_item_parked): resume with state.mjs set-phase --status in_progress, or retarget the focus' },
  { id: '5', when: 'focus spec_path null or spec file missing; spec-close-leaves-state-stale D7 — a CLOSED focus (close_event_present AND NOT close_event_superseded_by_reopen) never gets Planning here: needs_llm closed_focus_stale_state instead (STATE stayed stale after a close, D8 re-open lane excepted)', then: 'dispatch Planning, or needs_llm closed_focus_stale_state on a closed focus' },
  { id: '6', when: 'spec not frozen (no SPEC-FROZEN: true) or frontmatter status not draft/implementing; ceremony L0 (RFC-0009) prunes the status arm (tech-note doc), never the marker arm; spec-close-leaves-state-stale D7 — same closed-focus guard as rule 5', then: 'dispatch Planning, or needs_llm closed_focus_stale_state on a closed focus' },
  { id: '7', when: 'implementation_strategy.selected missing or undecided', then: 'dispatch Planning' },
  { id: '8', when: 'worktree.recommendation in {recommended, required} AND user_decision == undecided (a decision counts only when worktree.ref_id is the focus ref; one of another ride or without a ride is undecided, named in reasons); ceremony L3 (RFC-0009): undecided gates for ANY recommendation (worktree mandatory)', then: 'dispatch Implementation Preparation / Worktree decision (.aai/SKILL_WORKTREE.prompt.md)' },
  { id: '9x', when: 'phase in {planning done, preparation} AND the frozen spec\'s AC table is fully green AND its AC/test content hash matches the last recorded phase_confirmed event for the ref (or, with no prior confirmation, an implementer agent_run for the ref exists); CHANGE-0120 confirm-by-script', then: 'no action required (phase confirmed by script — NO agent dispatched); with --confirm the tick records a phase_confirmed EVENTS line carrying the hash the next tick compares against. ANY delta, a non-green AC table, or missing prior green falls through to 9a/9b/9c' },
  { id: '9a', when: 'phase in {planning done, preparation} AND strategy == tdd', then: 'dispatch TDD Implementation (.aai/SKILL_TDD.prompt.md)' },
  { id: '9b', when: 'phase in {planning done, preparation} AND strategy == hybrid', then: 'dispatch TDD Implementation (the role reads the spec TEST-xxx ordering)' },
  { id: '9c', when: 'phase in {planning done, preparation} AND strategy in {loop, direct, untested} (direct/untested: spec-implementation-mode-choice non-TDD lanes)', then: 'dispatch Implementation (.aai/IMPLEMENTATION.prompt.md)' },
  { id: '10', when: 'last_validation.status == fail', then: 'dispatch Remediation (.aai/REMEDIATION.prompt.md), or at the round cap (round-budget.mjs roundsUsed >= roundCap) no_action review_round_cap with one set-human-input command; fail + last run already Remediation -> needs_llm possible_missing_remediation_reset' },
  { id: '11', when: 'last_validation.status == not_run AND phase in {implementation, validation, remediation, code_review}; ceremony L0/L1 (spec-loop-ceremony-aware-dispatch): lightweight lane adds reason lightweight_lane_declared_scope (lane.validation_depth == declared_scope)', then: 'dispatch Validation (.aai/VALIDATION.prompt.md) with validator_independence' },
  { id: '12', when: 'code_review.status == fail', then: 'dispatch Remediation (.aai/REMEDIATION.prompt.md), or at the round cap no_action review_round_cap (as rule 10)' },
  { id: '11s', when: 'validation pass AND isVerdictStale(snapshot) — a standing focus-ref-scoped pass verdict whose stamped tree hash (the last validation_verdict EVENTS line) differs from the CURRENT tree hash; spec-dispatch-state-sweep D2 — placed before rule 13 (else a stale pass reaches Code Review) and before rule 14 (else it reaches the flush)', then: 'dispatch Validation (.aai/VALIDATION.prompt.md) with reason validation_verdict_stale; --confirm absent also adds restamp_requires_confirm (the stamp cannot refresh without it, so the rule keeps re-firing — named, not silent)' },
  { id: '13', when: 'validation pass AND code_review.required AND status not in {pass, waived}; ceremony L3 (RFC-0009): required coerced true, waived -> needs_llm l3_review_waived_requires_operator_checkpoint', then: 'dispatch Code Review (.aai/SKILL_CODE_REVIEW.prompt.md)' },
  { id: '14', when: 'validation pass AND focus ref absent from METRICS.jsonl', then: 'dispatch Metrics Flush (.aai/METRICS_FLUSH.prompt.md); ref present -> no action required' },
];

// SPEC-0012 G3 reset routing is EMERGENT from the proxies: a completed
// remediation already reset the failed block to not_run, so rule 10/12 no
// longer match and the state falls through to rule 11 (fresh, independent
// Validation) / rule 13 (fresh Code Review). A recorded `pass` with only
// code_review reset routes to rule 13 — rule 11 requires status not_run, so a
// pass can never re-fire it.

// --- pure decision core (D1) ----------------------------------------------------

function refMatches(vref, ref) {
  if (vref == null || ref == null) return false;
  return vref === ref || String(vref).split('/').includes(ref);
}

// D1 (spec-loop-ceremony-aware-dispatch) — derived ceremony-aware dispatch
// lane. FAIL-CLOSED identically to the effective-level guard in decide():
// absent, garbage, out-of-range, or null resolves to level 2 (full). A pure
// function of the snapshot's spec object, so every dispatchFor() call
// (including the pre-spec rules 3/4/5, where no ceremony_level is knowable
// yet) carries a consistent lane without threading an extra parameter
// through every call site. Never a new rule: rule predicates/order/verdicts
// are untouched by this pair of helpers.
function deriveLevel(spec) {
  const raw = spec && spec.ceremony_level;
  return [0, 1, 2, 3].includes(raw) ? raw : 2;
}
function deriveLane(spec) {
  const lvl = deriveLevel(spec);
  return {
    selected: lvl <= 1 ? 'lightweight' : 'full',
    ceremony_level: lvl,
    validation_depth: lvl <= 1 ? 'declared_scope' : 'full',
  };
}

function dispatchFor(role, snapshot, rule, extra = {}) {
  const ref = snapshot.focus ? snapshot.focus.ref_id : null;
  const specPath = snapshot.spec && snapshot.spec.path ? snapshot.spec.path : null;
  const base = {
    'Technology extraction': {
      system_prompt: '.aai/TECH_EXTRACT.prompt.md',
      inputs: ['<repository sources>'],
      expected_outputs: ['docs/TECHNOLOGY.md'],
      stop_condition: 'docs/TECHNOLOGY.md written with the authoritative technology contract',
    },
    'Bootstrap': {
      system_prompt: '.aai/BOOTSTRAP.prompt.md',
      inputs: ['docs/TECHNOLOGY.md'],
      expected_outputs: ['.aai/workflow/WORKFLOW.md'],
      stop_condition: '.aai/workflow/WORKFLOW.md present with normalized roles',
    },
    'Planning': {
      system_prompt: '.aai/PLANNING.prompt.md',
      inputs: [snapshot.focus && snapshot.focus.primary_path, 'docs/TECHNOLOGY.md', specPath].filter(Boolean),
      expected_outputs: ['frozen spec (SPEC-FROZEN: true) with measurable AC + Test Plan + implementation strategy'],
      stop_condition: 'spec frozen with a Test Plan and implementation_strategy recorded in STATE',
    },
    'Implementation Preparation / Worktree decision': {
      system_prompt: '.aai/SKILL_WORKTREE.prompt.md',
      inputs: ['docs/ai/STATE.yaml', specPath].filter(Boolean),
      expected_outputs: ['worktree.user_decision recorded (worktree | inline | waived)'],
      stop_condition: 'the user answered the worktree recommendation gate',
    },
    'TDD Implementation': {
      system_prompt: '.aai/SKILL_TDD.prompt.md',
      inputs: [specPath, 'docs/TECHNOLOGY.md'].filter(Boolean),
      expected_outputs: ['RED-GREEN-REFACTOR evidence in docs/ai/tdd/', 'spec Test Plan statuses updated'],
      stop_condition: 'all selected TEST-xxx green with evidence recorded',
    },
    'Implementation': {
      system_prompt: '.aai/IMPLEMENTATION.prompt.md',
      inputs: [specPath, 'docs/TECHNOLOGY.md'].filter(Boolean),
      expected_outputs: ['implementation covering the spec Test Plan'],
      stop_condition: 'all spec TEST-xxx entries covered and passing',
    },
    'Remediation': {
      system_prompt: '.aai/REMEDIATION.prompt.md',
      inputs: [specPath, 'docs/ai/STATE.yaml'].filter(Boolean),
      expected_outputs: ['defects fixed', 'failed block reset via state.mjs reset-block'],
      stop_condition: 'failures remediated and the failed verdict block reset to not_run',
    },
    'Validation': {
      system_prompt: '.aai/VALIDATION.prompt.md',
      inputs: [specPath, 'docs/ai/STATE.yaml'].filter(Boolean),
      expected_outputs: ['independent verdict via state.mjs set-validation with evidence paths'],
      stop_condition: 'validation verdict recorded with executable evidence',
    },
    'Code Review': {
      system_prompt: '.aai/SKILL_CODE_REVIEW.prompt.md',
      inputs: [specPath, 'docs/ai/STATE.yaml'].filter(Boolean),
      expected_outputs: ['review report under docs/ai/reviews/', 'verdict via state.mjs set-code-review'],
      stop_condition: 'review verdict recorded (BLOCKING findings block readiness)',
    },
    'Metrics Flush': {
      system_prompt: '.aai/METRICS_FLUSH.prompt.md',
      inputs: ['docs/ai/STATE.yaml', 'docs/ai/METRICS.jsonl', '.aai/system/PRICING.yaml'],
      expected_outputs: ['ledger entry appended', 'STATE cleaned via line-surgical flush'],
      stop_condition: 'focus ref present in METRICS.jsonl and STATE cleanup committed',
    },
  }[role];
  const inputs = [...base.inputs];
  if (snapshot.locks_present) inputs.push('.aai/system/LOCKS.md');
  return {
    verdict: 'dispatch',
    rule,
    role,
    ref_id: ref,
    system_prompt: base.system_prompt,
    inputs,
    expected_outputs: base.expected_outputs,
    stop_condition: base.stop_condition,
    suggested_tier: TIERS[role],
    validator_independence: role === 'Validation'
      ? { implementer_model: snapshot.implementer_model ?? null, must_differ: true }
      : null,
    lane: deriveLane(snapshot.spec),
    reasons: extra.reasons ?? [],
    retarget: null,
  };
}

function noAction(rule, snapshot, reasons) {
  return {
    verdict: 'no_action',
    rule,
    role: null,
    ref_id: snapshot.focus ? snapshot.focus.ref_id : null,
    system_prompt: null,
    inputs: [],
    expected_outputs: [],
    stop_condition: 'no action required',
    suggested_tier: null,
    validator_independence: null,
    lane: null,
    reasons,
    retarget: null,
  };
}

// factory-round-cap D-CAP — at the cap a Remediation dispatch becomes an owner stop.
function roundCapState(snapshot) {
  const rb = snapshot.round_budget;
  return { reached: !!rb && rb.used >= rb.cap, rb };
}

// spec-autonomy-setting-auto-picks-recommended D3 — has autonomy.mjs already logged the split of
// this ref at this round? One cap yields at most one auto-split.
function autoSplitLogged(root, ref, round) {
  let raw;
  try { raw = fs.readFileSync(path.resolve(root, 'docs/ai/decisions.jsonl'), 'utf8'); } catch { return false; }
  for (const line of raw.split(/\r?\n/)) {
    if (!line.includes('autonomy_decision')) continue;
    try {
      const r = JSON.parse(line);
      if (r.type === 'autonomy_decision' && r.stop === 'review_round_cap' && r.ref_id === ref && r.round === round) return true;
    } catch { /* not a record */ }
  }
  return false;
}

const SPLIT_SAFE_REF = /^(?:[A-Z]+-\d+|[a-z0-9]+(?:-[a-z0-9]+)*)$/;

function roundCapStop(rule, snapshot, rb) {
  const ref = snapshot.focus.ref_id;
  const base = rb.standing_a ? ['review_round_cap'] : ['review_round_cap', 'standing_a_available'];
  // The ref is interpolated into a shell command line: only a ref of the
  // shape state.mjs writes (ID-NNNN or a lowercase kebab slug) gets the
  // auto-split; any other ref falls back to the human stop below.
  if (rb.autonomy === 'high' && !rb.auto_split_logged && SPLIT_SAFE_REF.test(String(ref))) {
    const auto = noAction(rule, snapshot, [...base, 'autonomy_high_split']);
    auto.state_update_commands = [
      `node .aai/scripts/autonomy.mjs decide --stop review_round_cap --ref ${ref} --round ${rb.used}/${rb.cap}`,
    ];
    return auto;
  }
  const out = noAction(rule, snapshot, base);
  const reason = `review-round-cap: ${rb.used}/${rb.cap} rounds used for ${ref}`;
  out.state_update_commands = [
    `node .aai/scripts/state.mjs set-human-input --required true --reason "${reason}" --question "${roundMenu(ref)}"`,
  ];
  return out;
}

const UNFLUSHABLE_REASON = 'closed_focus_unflushable_no_flushable_metrics';
const ITEM_ABSENT_REASON = 'closed_focus_item_absent_no_flushable_metrics';

function needsLlm(snapshot, reasons, rule = null) {
  return {
    verdict: 'needs_llm',
    rule,
    role: null,
    ref_id: snapshot && snapshot.focus ? snapshot.focus.ref_id : null,
    system_prompt: null,
    inputs: [],
    expected_outputs: [],
    stop_condition: 'LLM wrapper must take over the flagged edge (fail-closed)',
    suggested_tier: null,
    validator_independence: null,
    lane: null,
    reasons,
    retarget: null,
  };
}

// Doc-type -> current_focus.type enum mapping (spec-dispatch-new-intake-after-
// completed-scope D2): only the three docs/issues intake classes are mappable;
// techdebt/rfc/prd/release have no matching enum member (or their own
// pipeline) and stay unmappable (fail-closed, never guessed).
const OPEN_INTAKE_DOC_TYPES = { change: 'intake_change', issue: 'intake_issue', hotfix: 'intake_hotfix' };

// Rule 4a dispatch constructor (D3/D4) — separate from dispatchFor() because
// its ref_id/inputs/lane target the NEW open intake, not the (closed) snapshot
// focus: inputs carry the candidate's own primary_path (never the closed
// scope's spec path) and lane is deriveLane(null) (full/2/full) since the new
// scope has no spec yet — composing cleanly instead of leaking the old
// scope's ceremony onto the new one.
function dispatchRetarget(candidate, snapshot, fromRef) {
  const inputs = [candidate.primary_path, 'docs/TECHNOLOGY.md'];
  if (snapshot.locks_present) inputs.push('.aai/system/LOCKS.md');
  return {
    verdict: 'dispatch',
    rule: '4a',
    role: 'Planning',
    ref_id: candidate.ref_id,
    system_prompt: '.aai/PLANNING.prompt.md',
    inputs,
    expected_outputs: ['frozen spec (SPEC-FROZEN: true) with measurable AC + Test Plan + implementation strategy'],
    stop_condition: 'spec frozen with a Test Plan and implementation_strategy recorded in STATE',
    suggested_tier: TIERS.Planning,
    validator_independence: null,
    lane: deriveLane(null),
    reasons: ['focus_completed_retarget_to_open_intake'],
    retarget: {
      from_ref: fromRef,
      to_ref: candidate.ref_id,
      to_type: OPEN_INTAKE_DOC_TYPES[candidate.doc_type],
      to_primary_path: candidate.primary_path,
    },
  };
}

// decide(snapshot, opts) — PURE first-match evaluation of the rule table. The
// snapshot shape is documented by buildSnapshot() below; decide never touches
// a clock, the filesystem, or its input.
// `opts.skipConfirm` disables the rule-9x confirm arm so the caller can ask
// "what would this tick do if confirming were not an option?" — used ONLY by
// the --confirm fail-closed fallback, when the confirmation could not be
// recorded and therefore does not exist as far as the next tick is concerned.
//
// role-verification-guards G2 (D2) — decide() is a thin wrapper: the rule
// table itself lives in decideRuleTable() below, UNCHANGED; this function
// only adds the pure, additive staleness comparison on the way out, so every
// existing return point keeps its exact verdict/rule/role/reasons/exit-code
// behavior and only gains an `advisories` key in the one case that trips it.
export function decide(snapshot, opts = {}) {
  return withStaleAdvisory(decideRuleTable(snapshot, opts), snapshot);
}

// withStaleAdvisory(out, snapshot) — pure comparison of the two G2 snapshot
// fields (tree_hash, last_validation_verdict), computed once in
// buildSnapshot() and never recomputed here. Sets an ADDITIVE `advisories`
// key ONLY when: a validation_verdict event exists for the focus ref, its
// recorded status is still 'pass', STATE's OWN `validation.status` is ALSO
// still 'pass' for the same ref (corrected at remediation, N-4,
// validation-20260816T203700Z — see below), and its hash differs from the
// current tree_hash — with BOTH hashes non-null. A snapshot missing either
// new field (undefined — every pre-existing snapshot fixture) or carrying a
// null hash on either side yields the input unchanged: decide()'s own return
// value is byte-identical in that case. The CLI's stdout is NOT byte-identical
// to the pre-G2 tree even then — buildSnapshot unconditionally adds
// `tree_hash` and `last_validation_verdict` to `state_summary` regardless of
// staleness — it is additive-only modulo those two named keys (Spec-AC-05;
// test_042's `cmp` against the pinned pre-change blob, corrected at
// validation-20260816T131500Z B3/N2b — this comment previously repeated the
// retracted byte-identity claim and a `test_033` citation the spec removed
// as a non-sequitur; test_033 pins `prompt_hash`/`inherits` stability across
// two ticks, a different, narrower thing).
//
// N-4 fix: the STALE-EVENT status check alone is not enough. The event
// payload's `status` is a snapshot of what `last_validation.status` WAS at
// stamp time — it never changes after the fact. If STATE's own
// `last_validation.status` later moves off 'pass' (a genuine new fail/not_run
// verdict, or an operator's `reset-block`), the OLD stamped event still says
// `status: "pass"` forever, and without this corroborating check a live tick
// would keep asserting "the recorded pass verdict's tree hash no longer
// matches" about a pass verdict STATE no longer holds — a true statement
// about the stale EVENT, but a false one about STATE, which is what the
// advisory text actually claims. Requiring `snapshot.validation.status ===
// 'pass'` too means the advisory only fires while STATE and the last stamp
// AGREE that a pass verdict is standing.
//
// Corrected at remediation (external review, PR #261 F2 — Copilot and Codex
// both independently found this; internal code review round 2 raised the
// same gap as NB-2 and it went unfiled): "the same ref" above was aspirational
// prose the code never enforced. `last_validation_verdict` (the stamped
// EVENT) is always focus-ref-scoped — buildSnapshot's EVENTS scan already
// filters by `refMatches(e.ref, focusRef)` — but `currentlyPass` corroborated
// only `snapshot.validation.status`, which can be 'pass' for ANY ref STATE
// currently holds, not necessarily the focus ref the stamped event names.
// decideRuleTable's own rule-11-adjacent `vmatch` (~line 494) and the
// recordValidationVerdict stamp call in main() (~line 1273) both already
// require `refMatches(validation.ref_id, focus.ref_id)`; this function now
// applies the identical guard so a same-status, wrong-ref STATE verdict can
// no longer be misread as corroborating the focus ref's stamped event.
// isVerdictStale(snapshot) — the pure predicate (spec-dispatch-state-sweep
// D2), HOISTED out of withStaleAdvisory so decideRuleTable's rule 11s can
// call the SAME function withStaleAdvisory keeps calling — one definition,
// two consumers, byte-identical advisory line.
export function isVerdictStale(snapshot) {
  const s = snapshot;
  const verdict = s && s.last_validation_verdict;
  const treeHash = s ? s.tree_hash : undefined;
  const focusRef = s && s.focus ? s.focus.ref_id : null;
  const currentlyPass = !!(s && s.validation && s.validation.status === 'pass'
    && refMatches(s.validation.ref_id, focusRef));
  return !!(verdict && verdict.status === 'pass' && currentlyPass
    && verdict.hash != null && treeHash != null
    && verdict.hash !== treeHash);
}

function withStaleAdvisory(out, snapshot) {
  if (isVerdictStale(snapshot)) {
    return { ...out, advisories: ['validation_verdict_stale'] };
  }
  return out;
}

function decideRuleTable(snapshot, opts = {}) {
  const s = snapshot;
  // Rule 1 — paused.
  if (s.project_status === 'paused') return noAction('1', s, ['project_status_paused']);
  // Rule 2 — human gate.
  if (s.human_input_required === true) return noAction('2', s, ['human_input_required']);
  // Rule 3 — technology contract missing ("outdated" stays a role judgment).
  if (!s.technology_present) return dispatchFor('Technology extraction', s, '3');
  // Rule 4 — workflow missing (deeper "roles not normalized" is not mechanical).
  if (!s.workflow_present) return dispatchFor('Bootstrap', s, '4');
  // Ref-consuming rules need a focus ref; inferring one is LLM work (auto-init).
  if (!s.focus || s.focus.ref_id == null) return needsLlm(s, ['no_focus_ref']);
  // Rule 4p (spec-stale-state-work-items-warning D6) — a parked focus is
  // never routed to a role until it is resumed or the focus moves.
  if (s.work_item && s.work_item.parked === true) return noAction('4p', s, ['focus_work_item_parked']);
  // Rule 4a (spec-dispatch-new-intake-after-completed-scope D1) — retarget off
  // a terminally complete focus, evaluated before any spec/strategy/worktree
  // rule can re-offer the CLOSED scope. Fires only when the focus work item is
  // terminal (status done, or absent because flush already removed it) AND
  // the focus ref is flushed to METRICS.jsonl (the rule-14 probe, reused as
  // the terminal marker) — a done-but-not-yet-flushed item still walks the
  // normal close pipeline (rules 13/14) untouched; requiring `flushed` keeps
  // that pipeline from being hijacked.
  // A recorded FAIL verdict (validation OR code review) on the completed focus
  // is NOT retargetable: 4a must abstain so decide() falls through to rules
  // 10/12 (Remediation) — a buried failure is worse than a delayed retarget
  // (CHANGE-0036 / reconciles SPEC-0042 D5 for the done+flushed corner).
  const focusHasFailVerdict = (s.validation && s.validation.status === 'fail')
    || (s.review && s.review.status === 'fail');
  if ((s.work_item == null || s.work_item.status === 'done')
      && !focusHasFailVerdict) {
    if (s.flushed === true) {
      const fromRef = s.focus.ref_id;
      const allCandidates = s.open_intakes;
      // Probe failure: fail-closed, never guess.
      if (allCandidates === null) return needsLlm(s, ['open_intake_scan_failed'], '4a');
      if (allCandidates.length === 0) return noAction('4a', s, ['scope_complete_no_open_intake']);
      // Roadmap gate: a refused candidate is not a candidate. When the gate
      // refused everything, say so per ref — the remedy is in each reason.
      const refused = allCandidates.filter(c => c.gate && c.gate.admitted === false);
      const candidates = allCandidates.filter(c => !(c.gate && c.gate.admitted === false));
      if (candidates.length === 0) {
        return noAction('4a', s, refused.map(c => `roadmap_gate_refused:${c.ref_id ?? c.primary_path}:${c.gate.reason}`));
      }
      if (candidates.length >= 2) {
        const names = candidates.map(c => c.ref_id ?? c.primary_path);
        return needsLlm(s, [`multiple_open_intakes:${names.join(',')}`], '4a');
      }
      const only = candidates[0];
      if (only.unmappable) return needsLlm(s, [`open_intake_unmappable:${only.primary_path}`], '4a');
      return dispatchRetarget(only, s, fromRef);
    }
    // Rule 4b — closed but not yet flushed. A committed work_item_closed
    // event in docs/ai/EVENTS.jsonl proves the close ceremony ran even when
    // this session's LOCAL STATE carries no pass verdict (fresh clone, new
    // session after a merged PR): without this arm the state falls through
    // to rule 5 and re-offers Planning for a finished scope. Guards: a fail
    // verdict already abstained above; a required-but-unsatisfied review
    // still routes to rule 13 (never prune the review gate mechanically).
    if (s.close_event_present === true
        && s.close_event_superseded_by_reopen !== true
        && !(s.review && s.review.required === true
             && !['pass', 'waived'].includes(s.review.status))) {
      // done-work-item-stays-in-current-focus: Metrics Flush can only act on a
      // focus that has recorded agent_runs. A closed focus with an absent
      // metrics row, or a row carrying `agent_runs: []`, is not flushable by
      // ANY arm of the flush (default gate, --sweep, --retire all skip or
      // refuse it), so dispatching that role re-fires this rule on every tick
      // and the done item keeps current_focus forever. Report the sanctioned
      // exit instead of dispatching a role that cannot act. A legacy snapshot
      // without the field (undefined) never takes this arm.
      const clearFocus = `node .aai/scripts/state.mjs clear-focus --ref ${s.focus.ref_id}`;
      if (s.work_item == null && s.focus_flush_refusal) {
        // Runs are recorded, but the flush refuses them, and --release, --retire
        // and --sweep all refuse an absent item (fu-4b-item-absent-with-runs-wedge).
        return needsLlm(s, [
          ITEM_ABSENT_REASON,
          `the flush skips ${s.focus.ref_id} (${s.focus_flush_refusal}); its recorded runs stay in STATE`,
          `clear the closed focus (its work item is already gone from active_work_items): ${clearFocus}`,
        ], '4b');
      }
      if (s.focus_flushable_runs < 1) {
        if (s.focus_flushable_runs < 1 && s.work_item == null) {
          // The focus has NO active_work_items entry, so `--release` (which
          // refuses an item absent from active_work_items) cannot act. The
          // committed close event already is the durable record; the only
          // sanctioned exit is to null the focus. A detector and its printed
          // remedy must agree (Spec-AC-18).
          return needsLlm(s, [
            ITEM_ABSENT_REASON,
            `clear the closed focus (its work item is already gone from active_work_items; the committed close event is the durable record): ${clearFocus}`,
          ], '4b');
        }
        return needsLlm(s, [
          UNFLUSHABLE_REASON,
          `release the closed focus (no flushable telemetry; fail-closed on the close event): node .aai/scripts/metrics-flush.mjs --release ${s.focus.ref_id} --reason "<why>"`,
        ], '4b');
      }
      return dispatchFor('Metrics Flush', s, '4b', { reasons: ['closed_but_unflushed_focus'] });
    }
  }
  // spec-close-leaves-state-stale D7 — a closed focus (the close ceremony ran
  // and no LATER re-open doc_lifecycle event supersedes it, D8) must never be
  // handed back to Planning by rules 5/6: STATE simply never caught up with
  // the close. Rules 4a/4b above are evaluated first and unaffected — a focus
  // that IS genuinely retargetable/flushable still takes those arms.
  const closedFocus = s.close_event_present === true && s.close_event_superseded_by_reopen !== true;
  // Rules 5+6 — spec mapping / freeze proxies.
  if (!s.spec || s.spec.path == null || !s.spec.present) {
    if (closedFocus) return needsLlm(s, ['closed_focus_stale_state'], '5');
    return dispatchFor('Planning', s, '5');
  }
  // Ceremony level (RFC-0009 / spec-scale-adaptive-ceremony): FAIL-CLOSED to 2
  // (full ceremony). Anything outside the declared integer enum — absent field,
  // legacy snapshot, garbage frontmatter token — can only ever ADD ceremony,
  // never prune a gate. The snapshot builder applies the same guard; this one
  // re-guards pure-call inputs (old/hand-built snapshots).
  const lvl = deriveLevel(s.spec);
  // Ceremony-aware dispatch lane (spec-loop-ceremony-aware-dispatch D1): a
  // DERIVED OUTPUT FIELD, never a new rule — computed once, immediately
  // after the lvl guard above, from the SAME already-guarded value. Used
  // below only to annotate the rule-11 Validation dispatch with its
  // lightweight-lane reason; dispatchFor() independently derives the same
  // value for every other dispatch verdict (see deriveLane()).
  const lane = deriveLane(s.spec);
  // Rule 6 — freeze proxy. L0 prunes ONLY the frontmatter-status arm (the
  // tech-note lives in the intake CHANGE doc, whose status lifecycle is not
  // the spec enum); the SPEC-FROZEN marker arm is never pruned.
  if (!s.spec.frozen || (lvl !== 0 && !['draft', 'implementing'].includes(s.spec.frontmatter_status))) {
    if (closedFocus) return needsLlm(s, ['closed_focus_stale_state'], '6');
    return dispatchFor('Planning', s, '6');
  }
  // Rule 7 — strategy undecided.
  if (s.strategy_selected == null || s.strategy_selected === 'undecided') {
    return dispatchFor('Planning', s, '7');
  }
  // Rule 8 — worktree recommendation gate. L3 tightens: the recommendation is
  // coerced to `required` (worktree decision mandatory for protected surfaces).
  if (s.worktree && s.worktree.user_decision === 'undecided') {
    const uncounted = s.worktree.uncounted_decision;
    const why = !uncounted ? [] : [uncounted.ref_id == null
      ? 'worktree_decision_without_ride' : `worktree_decision_of_other_ride:${uncounted.ref_id}`];
    const legacyArm = ['recommended', 'required'].includes(s.worktree.recommendation);
    if (legacyArm) return dispatchFor('Implementation Preparation / Worktree decision', s, '8', { reasons: why });
    if (lvl === 3) {
      return dispatchFor('Implementation Preparation / Worktree decision', s, '8',
        { reasons: ['l3_worktree_mandatory', ...why] });
    }
  }
  // The remaining rules read the focus work item.
  if (!s.work_item) return needsLlm(s, ['focus_ref_not_in_active_work_items']);
  const phase = s.work_item.phase;
  // Rule 9 — implementation/tests missing: planning done or preparation phase.
  if ((phase === 'planning' && s.work_item.status === 'done') || phase === 'preparation') {
    // Rule 9x (CHANGE-0120 confirm-by-script) — a re-plan that moved NOTHING in
    // the spec's AC/test contract must not respawn a full implementer just to
    // re-confirm an already-green phase (the live Codex log's tick 1). The
    // comparison is against the FROZEN SPEC's own content, never against the
    // re-plan's self-report: `content_hash` is computed from the parsed AC ids
    // + statuses and Test Plan ids + AC mapping (docs-model specContentHash),
    // so whitespace and prose edits are invisible while any real contract move
    // is not. FAIL-CLOSED to dispatching on every unknown: a null hash, a
    // non-green AC table, a snapshot predating these fields (undefined), or no
    // proof of prior green all fall through to 9a/9b/9c unchanged.
    const hash = s.spec.content_hash ?? null;
    const prior = s.last_phase_confirm ?? null;
    if (!opts.skipConfirm && s.spec.ac_green === true && hash !== null
      && (prior ? prior.hash === hash : s.prior_implementer_run === true)) {
      const out = noAction('9x', s, ['phase_confirmed_no_delta', 'advance_phase_to_implementation']);
      out.confirm_event = { event: 'phase_confirmed', ref: s.focus.ref_id, phase, hash };
      return out;
    }
    if (s.strategy_selected === 'tdd') return dispatchFor('TDD Implementation', s, '9a');
    if (s.strategy_selected === 'hybrid') return dispatchFor('TDD Implementation', s, '9b');
    // loop | direct | untested all run the regular Implementation agent (9c),
    // which reads implementation_strategy.selected and honors the chosen lane.
    return dispatchFor('Implementation', s, '9c');
  }
  const vstatus = s.validation ? s.validation.status : null;
  const vmatch = refMatches(s.validation ? s.validation.ref_id : null, s.focus.ref_id);
  // Rule 10 — validation FAIL -> Remediation; the G3 "missing reset" forensic
  // case (fail + a Remediation already ran last) is not mechanically provable.
  if (vstatus === 'fail') {
    const cap = roundCapState(s);
    if (cap.reached) return roundCapStop('10', s, cap.rb);
    if (s.last_run_role === 'Remediation') return needsLlm(s, ['possible_missing_remediation_reset'], '10');
    return dispatchFor('Remediation', s, '10');
  }
  // Rule 11 — implementation exists but validation not run. A recorded `pass`
  // counts as run (G3: never re-fire 11 on a pass + review-only reset). The
  // status !== 'done' clause (spec-dispatch-new-intake-after-completed-scope
  // D5) is an explicit skip: a done work item is terminal and must never be
  // re-offered to Validation — the flushed variant is resolved by the 4a arm
  // above; the not-yet-flushed variant degrades to needs_llm no_rule_matched
  // (structurally ambiguous, recorded edge case, not a gap).
  if (vstatus === 'not_run'
    && s.work_item.status !== 'done'
    && ['implementation', 'validation', 'remediation', 'code_review'].includes(phase)) {
    return dispatchFor('Validation', s, '11',
      lane.selected === 'lightweight' ? { reasons: ['lightweight_lane_declared_scope'] } : {});
  }
  // Rule 12 — review FAIL -> Remediation (same forensic residue as rule 10).
  if (s.review && s.review.status === 'fail') {
    const cap = roundCapState(s);
    if (cap.reached) return roundCapStop('12', s, cap.rb);
    if (s.last_run_role === 'Remediation') return needsLlm(s, ['possible_missing_remediation_reset'], '12');
    return dispatchFor('Remediation', s, '12');
  }
  // Rule 11s (spec-dispatch-state-sweep D2) — a standing focus-ref-scoped
  // pass verdict whose stamped tree hash no longer matches the tracked tree
  // is MECHANICALLY provable stale (isVerdictStale reuses the exact same
  // corroboration guards withStaleAdvisory already applied to the advisory),
  // so it routes to a fresh Validation instead of falling through to Code
  // Review (rule 13, the measured incident: a review of bytes a later
  // remediation rewrote) or the flush (rule 14). Placed BEFORE both. Without
  // --confirm the EVENTS stamp cannot refresh, so this re-fires every tick —
  // fail-closed, same polarity as rule 10 — and the reason names why instead
  // of looping silently.
  if (vstatus === 'pass' && isVerdictStale(s)) {
    const reasons = ['validation_verdict_stale'];
    if (!opts.confirm) reasons.push('restamp_requires_confirm');
    return dispatchFor('Validation', s, '11s', { reasons });
  }
  // Judgment residue — a `pass` that does not name the focus ref may be a
  // stale/leaked verdict; "not run recently" is not mechanically decidable.
  if (vstatus === 'pass' && !vmatch) return needsLlm(s, ['validation_staleness_unknown']);
  // L3 (RFC-0009): review is MANDATORY on protected surfaces — a recorded
  // waiver is not mechanically acceptable at L3; flag it for the operator
  // checkpoint instead of proceeding to the flush arm (fail-closed).
  if (vstatus === 'pass' && lvl === 3 && s.review && s.review.status === 'waived') {
    return needsLlm(s, ['l3_review_waived_requires_operator_checkpoint'], '13');
  }
  // Rule 13 — validation pass, review required and missing. L3 coerces
  // `required` to true (L0's review OPTIONALITY is input-side policy — a
  // recorded required:false / waiver — which this rule already honors).
  if (vstatus === 'pass' && s.review && (s.review.required === true || lvl === 3)
    && !['pass', 'waived'].includes(s.review.status)) {
    return dispatchFor('Code Review', s, '13',
      lvl === 3 && s.review.required !== true ? { reasons: ['l3_review_mandatory'] } : {});
  }
  // Judgment residue — verdicts satisfied but code changed after them
  // ("review outdated relative to diff" is not mechanically provable).
  if (vstatus === 'pass' && IMPLEMENTER_ROLES.includes(s.last_run_role)) {
    return needsLlm(s, ['review_staleness_unknown']);
  }
  // Rule 14 — metrics-flush arm.
  if (vstatus === 'pass') {
    if (s.flushed) return noAction('14', s, ['already_flushed']);
    return dispatchFor('Metrics Flush', s, '14');
  }
  // Exhausted table: fail closed to the LLM, never guess.
  return needsLlm(s, ['no_rule_matched']);
}

// --- snapshot builder (CLI layer; READ-ONLY) --------------------------------------

function topScalar(lines, key) {
  const re = new RegExp(`^${key}:(.*)$`);
  for (const l of lines) {
    const m = l.match(re);
    if (m) {
      const v = m[1].trim();
      return v === '' || v === 'null' ? null : unquoteScalar(v);
    }
  }
  return null;
}

// Parse active_work_items into [{ ref_id, status, phase, spec_path, primary_path }].
export function parseWorkItems(lines) {
  const b = findBlock(lines, 'active_work_items');
  if (!b) return null;
  const items = [];
  let cur = null;
  for (let i = b.start + 1; i < b.end; i += 1) {
    const l = lines[i];
    if (l.trim() === '' || l.trim().startsWith('#')) continue;
    if (/^ {2}- /.test(l)) { cur = {}; items.push(cur); }
    if (!cur) continue;
    const m = l.match(/^(?: {2}- | {4})([\w-]+):\s*(.*)$/);
    if (m && indentOf(l) <= 4) {
      const v = m[2].trim();
      cur[m[1]] = v === '' || v === 'null' ? null : unquoteScalar(v);
    }
  }
  return items;
}

function parseBool(v) {
  return v === 'true' ? true : v === 'false' ? false : v;
}

function parseIntakeFrontmatter(rawBody) {
  const body = rawBody.replace(/\r\n?/g, '\n'); // CRLF tolerance, mirrors the spec parser (review-20260717T125756Z NB-2)
  const fm = body.match(/^---\n([\s\S]*?)\n---/);
  if (!fm) return { id: null, type: null, status: null };
  const idM = fm[1].match(/^id:\s*(\S+)\s*$/m);
  const typeM = fm[1].match(/^type:\s*(\S+)\s*$/m);
  const statusM = fm[1].match(/^status:\s*(\S+)\s*$/m);
  return { id: idM ? idM[1] : null, type: typeM ? typeM[1] : null, status: statusM ? statusM[1] : null };
}

// open_intakes probe (spec-dispatch-new-intake-after-completed-scope D2):
// top-level docs/issues/*.md, sorted by filename for determinism. A doc is a
// CANDIDATE when its frontmatter status is draft/implementing, OR when its
// frontmatter cannot be parsed (missing id or status) — an unparseable doc is
// kept as a fail-closed UNMAPPABLE candidate, never silently skipped (it can
// still block the deterministic path). Two exclusions apply only to
// draft/implementing docs: the doc matching the current focus (frontmatter
// id, matched work-item ref, or `TYPE-NNNN` filename prefix), and a candidate
// whose matched work item is already `done` (false-open, not a plannable
// scope). Work-item matching is primary_path first, then frontmatter id —
// this bridges mixed ref conventions (number-based CHANGE-0027 vs slug ids).
// Returns null on a directory scan failure (fail-closed: the CLI degrades to
// needs_llm open_intake_scan_failed).
function buildOpenIntakes(root, focusRef, workItems, parkedRefs = new Set()) {
  const dir = path.resolve(root, 'docs/issues');
  let files;
  try {
    files = fs.readdirSync(dir).filter(f => f.endsWith('.md')).sort();
  } catch {
    return null;
  }
  const candidates = [];
  for (const fname of files) {
    const relPath = `docs/issues/${fname}`;
    let body;
    try {
      body = fs.readFileSync(path.join(dir, fname), 'utf8');
    } catch {
      candidates.push({ ref_id: null, primary_path: relPath, doc_type: null, item_status: null, unmappable: true });
      continue;
    }
    const { id, type, status } = parseIntakeFrontmatter(body);
    if (id == null || status == null) {
      candidates.push({ ref_id: id, primary_path: relPath, doc_type: type, item_status: status, unmappable: true });
      continue;
    }
    if (!['draft', 'implementing'].includes(status)) continue; // closed doc: not a candidate

    const filenamePrefix = (fname.match(/^([A-Z]+-\d+)-/) || [])[1] || null;
    const matchedItem = workItems.find(it => it.primary_path === relPath)
      ?? workItems.find(it => it.ref_id === id)
      ?? null;
    const isFocusDoc = id === focusRef
      || (matchedItem && matchedItem.ref_id === focusRef)
      || filenamePrefix === focusRef;
    if (isFocusDoc) continue;
    if (matchedItem && matchedItem.status === 'done') continue; // false-open, not plannable
    if (matchedItem && parkedRefs.has(matchedItem.ref_id)) continue; // parked (D6), not plannable until resumed

    const refId = matchedItem ? matchedItem.ref_id : id;
    const focusType = OPEN_INTAKE_DOC_TYPES[type] ?? null;
    candidates.push({ ref_id: refId, primary_path: relPath, doc_type: type, item_status: status, unmappable: focusType == null, gate: roadmapGate(root, refId, relPath) });
  }
  return candidates;
}

// ROADMAP GATE (spec-roadmap-driven-ride-selection-with-budget D3, owner
// decisions capability-roadmap-drives-rides + maintenance-budget-one-to-one).
// The autonomous path chooses the next ride HERE, so this is where the gate
// must sit — the LOOP/SHIP prompt wiring alone gated ride 1 and never rides
// 2..n (validation round 1, F-01). Semantics:
//   · docs/ai/roadmap.yaml ABSENT  -> roadmap discipline not adopted in this
//     project; the gate is NOT consulted and the candidate carries
//     { admitted: true, consulted: false }. A downstream project that never
//     wrote a roadmap keeps its autonomous path.
//   · roadmap PRESENT             -> ride-select.mjs decides; a refusal (exit
//     1) or an invalid roadmap (exit 1/2) marks the candidate NOT admitted with
//     the gate's own one-line reason. Fail-closed: the gate crashing or missing
//     is a refusal, never an admission.
// Pure decide() reads only `candidate.gate`; the spawn lives here in the
// snapshot builder like every other filesystem probe.
// Twin of ride-select.mjs roadmapAbsent (Codex P1, PR #416): existsSync is
// false for EACCES too, so only a real not-found selects the absent posture.
const ABSENT_CODES = new Set(['ENOENT', 'ENOTDIR']);
function roadmapAbsent(p) {
  try { fs.statSync(p); return false; } catch (e) { return ABSENT_CODES.has(e && e.code); }
}
function roadmapGate(root, refId, relPath) {
  const roadmap = path.resolve(root, 'docs/ai/roadmap.yaml');
  if (!fs.existsSync(roadmap) && !roadmapAbsent(roadmap)) return { admitted: false, consulted: true, reason: 'roadmap not readable (stat failed, not a not-found) — fail closed' };
  if (!fs.existsSync(roadmap)) return { admitted: true, consulted: false, reason: 'roadmap absent — gate not consulted' };
  const gate = path.resolve(root, '.aai/scripts/ride-select.mjs');
  if (!fs.existsSync(gate)) return { admitted: false, consulted: true, reason: 'roadmap present but ride-select.mjs missing — fail closed' };
  if (refId == null) return { admitted: false, consulted: true, reason: 'candidate has no ref — cannot be gated' };
  // The roadmap is keyed by frontmatter slug ids. A mixed-ref candidate (work
  // item CHANGE-0002, frontmatter id a slug) must be gated by the SLUG, or the
  // gate's own --intake/--ref consistency check refuses a legitimate capability.
  let gateRef = refId;
  try {
    const head = fs.readFileSync(path.resolve(root, relPath), 'utf8').split('\n').slice(0, 30);
    const idLine = head.find((l) => /^id:\s*\S/.test(l));
    if (idLine) gateRef = idLine.replace(/^id:\s*/, '').trim().replace(/^["']|["']$/g, '');
  } catch { /* fall back to refId */ }
  try {
    const out = execFileSync(process.execPath, [gate, 'gate', '--ref', gateRef, '--intake', path.resolve(root, relPath), '--roadmap', roadmap, '--docs', path.resolve(root, 'docs')], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], timeout: 15000 });
    return { admitted: true, consulted: true, reason: String(out).trim().split('\n')[0] };
  } catch (e) {
    const msg = String((e && e.stderr) || (e && e.message) || 'gate failed').trim().split('\n')[0];
    return { admitted: false, consulted: true, reason: msg };
  }
}

// TREE_HASH_EXCLUDE_PATHS (role-verification-guards G2, B1 fix —
// validation-20260816T131500Z). Tracked, append-only telemetry/generated
// ledgers that ordinary factory operation writes as a BYPRODUCT of a ride,
// never as a reviewed change to the tree a validator judged. Excluding them
// from computeTreeHash below breaks two feedback loops the un-excluded hash
// created in THIS repository (proven by probe_g2b in the validation report):
//   1. self-invalidation — the --confirm stamp appends to
//      docs/ai/EVENTS.jsonl AFTER tree_hash is computed for that tick, so the
//      write invalidated its own hash, and because the stamp is
//      first-observation-only (D2 "who writes it") it never recovered: the
//      staleness advisory latched ON permanently with nothing else changed.
//   2. ordinary-ride churn — docs/ai/decisions.jsonl, the regenerated
//      docs/INDEX.md, docs/ai/overview.html and
//      docs/ai/tests/test-runs.jsonl are all TRACKED and all move within
//      minutes of routine ride activity that has nothing to do with the
//      judged verdict.
// Deliberately narrow (an itemized denylist, not a whole directory), so a
// real change under docs/ai/ that IS part of what a reviewer judged
// (docs-audit.yaml, pr-config.yaml, update-config.yaml, ...) still moves the
// hash. Each entry is the repo-relative posix path exactly as
// `git status --porcelain` prints it — the SAME strings also match the
// `diff --git a/<path> b/<path>` header paths filterExcludedDiff compares
// against below (B4 fix), so a content edit inside an excluded ledger is
// exactly as invisible as its status-letter change already was.
//
// Amendment 20 (validation-round4, B1-R4): the generated-page half of this
// list used to be a THIRD hand-written copy of close-ceremony-sweep's
// shared-page membership (alongside lib/docs-model.mjs's
// SHARED_GENERATED_PAGES and test-aai-doc-numbering.sh's STALE_SCAN_PAGES),
// and it had drifted on BOTH sides of the omission that finding B1-R4 found
// elsewhere: it named docs/ai/factory-report-data.json (so it, alone of the
// three lists, already had that one right) but was MISSING
// docs/USER_GUIDE.md, docs/SKILL_CATALOG.html and docs/skill-catalog-data.json
// — pages the SAME regen tail rewrites within minutes of routine ride
// activity, for the SAME "ordinary-ride churn" reason the comment above
// already gives for docs/INDEX.md and docs/ai/overview.html. Nothing ever
// compared this list to SHARED_GENERATED_PAGES, so the gap was as invisible
// as B1-R4's was. Fixed structurally: the generated-page members are now
// SPREAD from SHARED_GENERATED_PAGES itself (the single authority a
// generator's own output path is declared against) instead of re-typed here;
// only the two classes SHARED_GENERATED_PAGES does NOT cover — append-only
// ledgers, and docs/ai/dashboard.html/-data.json (generated by
// generate-dashboard.mjs, which close-work-item.mjs's regen tail never
// invokes, so it is not a close-ceremony shared page, but IS the same
// "moves within minutes of routine ride activity" class this set exists
// for) — are still named by hand, each with its own reason above.
export const TREE_HASH_EXCLUDE_PATHS = new Set([
  'docs/ai/EVENTS.jsonl',
  'docs/ai/METRICS.jsonl',
  'docs/ai/decisions.jsonl',
  'docs/ai/tests/test-runs.jsonl',
  'docs/ai/dashboard.html',
  'docs/ai/dashboard-data.json',
  ...SHARED_GENERATED_PAGES,
]);

// filterExcludedDiff(rawDiff) -> the `git diff HEAD` text with any per-file
// block whose path is a TREE_HASH_EXCLUDE_PATHS entry removed wholesale
// (role-verification-guards G2, B4 fix — validation-20260816T143000Z). Every
// file's hunks in unified diff output start with a `diff --git a/<path>
// b/<path>` header; dropping everything from a matching header up to (not
// including) the next one applies the exact SAME denylist used on the
// porcelain status lines below, so an uncommitted edit to an excluded ledger
// stays invisible to the hash on BOTH inputs, never just one.
//
// Corrected at remediation (external review, PR #261 F1 — Copilot and Codex
// both independently found this; fu-filterdiff-skipflag-leak): every file's
// header carries the literal `diff --git ` prefix EVEN WHEN git quotes the
// two paths that follow (core.quotepath is on by default — any path with a
// space, non-ASCII byte or control character is emitted as an octal-escaped
// quoted string the `a\/(.+) b\/(.+)` regex below does not match). The
// PREVIOUS version only reset `skipping` inside `if (m)`, so an unparseable
// header left `skipping` at whatever the PRIOR file set it to — a quoted-path
// file immediately following an excluded ledger in sorted diff order had its
// entire diff block silently dropped from the hash, fails silent. Boundary
// detection now keys off the literal prefix (matches every header,
// parseable or not) and `skipping` is recomputed FRESH on every boundary; an
// unparseable header defaults to `skipping = false` — fail toward INCLUDING
// the file's content in the hash, never toward dropping it.
function filterExcludedDiff(rawDiff) {
  if (!rawDiff) return '';
  const lines = rawDiff.split('\n');
  const kept = [];
  let skipping = false;
  for (const line of lines) {
    if (line.startsWith('diff --git ')) {
      const m = /^diff --git a\/(.+) b\/(.+)$/.exec(line);
      skipping = !!m && (TREE_HASH_EXCLUDE_PATHS.has(m[1]) || TREE_HASH_EXCLUDE_PATHS.has(m[2]));
      if (skipping) continue;
    }
    if (!skipping) kept.push(line);
  }
  return kept.join('\n');
}

// computeTreeHash(root) -> sha256 hex string, or null on any git failure
// (role-verification-guards G2, D2; content-sensitivity added at remediation
// — validation-20260816T143000Z B4). A TREE hash, NOT a spec content hash:
// sha256 over `git rev-parse HEAD`, `git status --porcelain=v1 -uno` (minus
// any line naming a TREE_HASH_EXCLUDE_PATHS entry, B1 fix) AND `git diff
// HEAD` for tracked changes (minus any per-file block naming a
// TREE_HASH_EXCLUDE_PATHS entry via filterExcludedDiff, same list, B4 fix).
// The status line alone carries only a path and an XY status letter, never
// content, so editing a tracked file that was ALREADY dirty left the pre-B4
// hash byte-identical — proven the dominant shape on a live ride (this
// repository sits at 20 modified tracked files as a matter of routine).
// Folding in the diff closes that blind spot while keeping every existing
// property: `-uno`/plain `git diff HEAD` (no `--no-index`) both ignore
// untracked files identically, the exclusion list still applies via the
// SAME Set to both inputs, and any git failure at any of the three calls
// fails the whole hash open to null, same as before. Measured cost on this
// repository (rsync copy, mktemp; never this repo — see D5): `git diff
// HEAD` adds roughly 20ms beside the ~10ms `git status` call already paid
// every tick, immaterial next to the rest of a dispatch tick's file I/O.
// What this still does NOT close (D5/RR-2): a tree that moved and moved
// back to byte-identical content is still invisible, and a COMMIT touching
// only an excluded path still moves `git rev-parse HEAD`.
function computeTreeHash(root) {
  try {
    const head = execFileSync('git', ['rev-parse', 'HEAD'], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
    });
    const rawStatus = execFileSync('git', ['status', '--porcelain=v1', '-uno'], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
    });
    const status = rawStatus.split('\n').filter((line) => {
      if (line.length <= 3) return true; // blank/malformed: keep, never seen in practice
      return !TREE_HASH_EXCLUDE_PATHS.has(line.slice(3).trim());
    }).join('\n');
    // maxBuffer raised 16 MB -> 64 MB (role-verification-guards remediation,
    // N-C): TREE_HASH_EXCLUDE_PATHS does NOT reduce what crosses this buffer
    // — filterExcludedDiff runs on the string AFTER execFileSync returns, so
    // a large regenerated EXCLUDED ledger counts against the limit in full
    // before it is ever filtered out. Costs nothing when unused; see D5.
    const rawDiff = execFileSync('git', ['diff', 'HEAD', '--'], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 64 * 1024 * 1024,
    });
    const diff = filterExcludedDiff(rawDiff);
    return crypto.createHash('sha256').update(head + status + diff).digest('hex');
  } catch {
    return null;
  }
}

// Why a plain flush of ref writes nothing, in the words of its own dry run;
// null when it can act or gave no answer (the caller then dispatches as before).
function flushRefusal(root, statePath, ref) {
  const flusher = path.join(path.dirname(fileURLToPath(import.meta.url)), 'metrics-flush.mjs');
  const ledger = (name) => path.resolve(root, 'docs/ai', name);
  try {
    const plan = JSON.parse(execFileSync(process.execPath, [flusher, '--dry-run', '--ref', ref, '--state', statePath,
      '--metrics', ledger('METRICS.jsonl'), '--events', ledger('EVENTS.jsonl'), '--ticks', ledger('LOOP_TICKS.jsonl'),
    ], { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], timeout: 15000, maxBuffer: 16 * 1024 * 1024 }));
    return plan.skipped[ref] ?? null;
  } catch {
    return null;
  }
}

// buildSnapshot(statePath, root) -> { snapshot, problems[] }
// problems non-empty => the CLI degrades fail-closed (exit 4, needs_llm).
// The focus work item as decide() sees it; `parked` is non-enumerable so
// state_summary keeps its shape (spec-stale-state-work-items-warning D6).
function workItemView(item, parkedRefs) {
  const view = { phase: item.phase, status: item.status };
  Object.defineProperty(view, 'parked', { enumerable: false, value: parkedRefs.has(item.ref_id) });
  return view;
}

// rideHasTick(root, ref) -> true when docs/ai/LOOP_TICKS.jsonl already holds
// a tick for this ref: the ride has started, the stale block was shown (D7).
function rideHasTick(root, ref) {
  let text;
  try { text = fs.readFileSync(path.resolve(root, 'docs/ai/LOOP_TICKS.jsonl'), 'utf8'); } catch { return false; }
  for (const line of text.split('\n')) {
    if (!line.includes(ref == null ? '"scope"' : ref)) continue;
    try { if (JSON.parse(line).scope === ref) return true; } catch { /* skip */ }
  }
  return false;
}

// The caller's evidence that the ride ran before this tick, or null.
function rideStarted(statePath, root, ref) {
  const { lines } = splitLines(fs.readFileSync(statePath, 'utf8'));
  if (agentRunsFor(lines, ref).length > 0) return 'a role has already run for it';
  const item = (parseWorkItems(lines) ?? []).find((i) => i.ref_id === ref);
  if (item && item.phase !== 'planning') return `STATE has it in the phase ${item.phase}`;
  const focusSpec = readScalar(lines, 'current_focus', 'ref_id') === ref ? readScalar(lines, 'current_focus', 'spec_path') : null;
  const spec = item?.spec_path ?? focusSpec;
  if (spec) return `STATE names its spec ${spec}`;
  return rideHasTick(root, ref) ? 'docs/ai/LOOP_TICKS.jsonl holds a tick of it' : null;
}

// Records the files that were dirty before the ride. Never changes the dispatch;
// returns the line a human should see, or null.
function noteRideStart(out, statePath, root) {
  const ref = out.ref_id;
  let r;
  try {
    r = recordRideStart({ root, ref, started: rideStarted(statePath, root, ref) });
  } catch (e) {
    return `orchestration-dispatch: NOTE — ride start of ${ref}: not recorded (${e.message})`;
  }
  if (r.dirty === 0) return null;
  return `orchestration-dispatch: NOTE — ride start of ${ref}: ${r.status === 'recorded'
    ? `recorded ${r.dirty} file(s) that were already dirty; nothing-left-behind.mjs lists those that stay unchanged and do not belong to the pull request`
    : `${r.dirty} dirty file(s) not recorded, because ${r.reason}; each of them will block the push`}`;
}

export function buildSnapshot(statePath, root) {
  const problems = [];
  if (!fs.existsSync(statePath)) {
    return { snapshot: null, problems: [`state_file_missing:${statePath}`] };
  }
  const raw = fs.readFileSync(statePath, 'utf8');
  const { lines } = splitLines(raw);
  for (const d of duplicateKeys(lines)) problems.push(`duplicate_top_level_key:${d.key}`);
  for (const c of inlineChildConflicts(lines)) problems.push(`inline_child_conflict:${c.key}`);
  if (problems.length > 0) return { snapshot: null, problems };

  const checkEnum = (value, allowed, field, { required = false } = {}) => {
    if (value == null) {
      if (required) problems.push(`missing_required_field:${field}`);
      return value;
    }
    if (!allowed.includes(value)) problems.push(`unknown_enum_value:${field}=${value}`);
    return value;
  };
  for (const block of ['current_focus', 'last_validation', 'code_review']) {
    if (!findBlock(lines, block)) problems.push(`missing_required_block:${block}`);
  }
  if (problems.length > 0) return { snapshot: null, problems };

  const projectStatus = checkEnum(topScalar(lines, 'project_status'), PROJECT_STATUSES, 'project_status', { required: true });
  const humanRequired = checkEnum(readScalar(lines, 'human_input', 'required'), BOOLS, 'human_input.required');
  const focusRef = readScalar(lines, 'current_focus', 'ref_id');
  const focus = {
    type: readScalar(lines, 'current_focus', 'type'),
    ref_id: focusRef,
    primary_path: readScalar(lines, 'current_focus', 'primary_path'),
  };
  const items = parseWorkItems(lines) ?? [];
  const item = items.find(it => it.ref_id === focusRef) ?? null;
  if (item) {
    checkEnum(item.phase, PHASES, 'active_work_items[].phase');
    checkEnum(item.status, ITEM_STATUSES, 'active_work_items[].status');
  }
  const specPath = (item && item.spec_path) || readScalar(lines, 'current_focus', 'spec_path');
  // ceremony_level (RFC-0009): read from the spec_path file's frontmatter,
  // FAIL-CLOSED to 2 (full ceremony) on absent field, missing file, missing
  // frontmatter, yaml null, or any token outside the literal enum 0|1|2|3.
  // content_hash / ac_green (CHANGE-0120) are the rule-9x confirm inputs; both
  // stay at their fail-closed defaults (null / false) whenever the spec is
  // absent or carries no AC or Test Plan table.
  const spec = { path: specPath ?? null, present: false, frozen: false, frontmatter_status: null, ceremony_level: 2, content_hash: null, ac_green: false };
  if (specPath) {
    const abs = path.resolve(root, specPath);
    if (fs.existsSync(abs)) {
      spec.present = true;
      const body = fs.readFileSync(abs, 'utf8').replace(/\r\n?/g, '\n');
      spec.frozen = /^SPEC-FROZEN: true$/m.test(body);
      spec.content_hash = specContentHash(body);
      spec.ac_green = acTableGreen(body).green;
      const fm = body.match(/^---\n([\s\S]*?)\n---/);
      if (fm) {
        const st = fm[1].match(/^status:\s*(\S+)/m);
        if (st) spec.frontmatter_status = st[1];
        const cl = fm[1].match(/^ceremony_level:\s*(\S+)\s*$/m);
        if (cl && ['0', '1', '2', '3'].includes(cl[1])) spec.ceremony_level = Number(cl[1]);
      }
    }
  }
  const strategy = checkEnum(readScalar(lines, 'implementation_strategy', 'selected'), STRATEGIES, 'implementation_strategy.selected');
  const stratRef = readScalar(lines, 'implementation_strategy', 'ref_id');
  let strategySelected = strategy;
  if (stratRef != null && focusRef != null && stratRef !== focusRef) {
    strategySelected = 'undecided';
  }
  checkEnum(readScalar(lines, 'worktree', 'user_decision'), USER_DECISIONS, 'worktree.user_decision');
  const decision = worktreeDecision(lines);
  const worktree = {
    recommendation: checkEnum(readScalar(lines, 'worktree', 'recommendation'), RECOMMENDATIONS, 'worktree.recommendation'),
    user_decision: decision.effective,
  };
  if (decision.effective !== decision.recorded) {
    worktree.uncounted_decision = { user_decision: decision.recorded, ref_id: decision.ref_id };
  }
  const validation = {
    status: checkEnum(readScalar(lines, 'last_validation', 'status'), VALIDATION_STATUSES, 'last_validation.status', { required: true }),
    ref_id: readScalar(lines, 'last_validation', 'ref_id'),
  };
  // validationRunAtUtc (role-verification-guards remediation, B-1) — the
  // recorded verdict's own timestamp, read from the SAME block as `validation`
  // above but DELIBERATELY kept OFF the `snapshot` object (and therefore off
  // `state_summary`, which is `snapshot` verbatim): Spec-AC-05 pins
  // state_summary as additive-only modulo exactly the two G2 fields
  // (`tree_hash`, `last_validation_verdict`); a third visible key would widen
  // that contract for a value only main()'s re-stamp condition needs, never
  // decide() or any consumer of the JSON. Returned as a sibling of `snapshot`
  // below instead.
  const validationRunAtUtc = readScalar(lines, 'last_validation', 'run_at_utc');
  const review = {
    required: parseBool(checkEnum(readScalar(lines, 'code_review', 'required'), BOOLS, 'code_review.required')),
    status: checkEnum(readScalar(lines, 'code_review', 'status'), REVIEW_STATUSES, 'code_review.status'),
  };
  if (problems.length > 0) return { snapshot: null, problems };

  // Rule-14 "already flushed" probe: a final ride summary, not lifecycle telemetry.
  let flushed = false;
  const metricsPath = path.resolve(root, 'docs/ai/METRICS.jsonl');
  if (focusRef && fs.existsSync(metricsPath)) {
    for (const line of fs.readFileSync(metricsPath, 'utf8').split(/\r?\n/)) {
      const t = line.trim();
      if (t === '' || t.startsWith('#')) continue;
      try {
        const record = JSON.parse(t);
        if (isMetricsFlushRecord(record) && !isRecoveryRecord(record) && record.ref_id === focusRef) { flushed = true; break; }
      } catch { /* unparseable ledger line: best-effort probe, skip */ }
    }
  }
  // Rule 4b close-event probe: a committed work_item_closed event for the
  // focus ref proves the close ceremony ran (possibly in another session or
  // clone whose local STATE verdicts never traveled). Best-effort scan of the
  // shared append-only audit log; any read/parse failure leaves the flag
  // false, which preserves pre-4b behavior exactly.
  // The SAME scan also carries the rule-9x comparison snapshot (CHANGE-0120):
  // the LAST phase_confirmed event for the focus ref. EVENTS.jsonl is the
  // storage on purpose — append-only, committed, and readable by any clone,
  // so the confirm arm needs no new STATE field (docs/ai/STATE.yaml is
  // gitignored per-dev runtime state, and state.mjs is a protected L3 surface
  // this change deliberately does not touch).
  let closeEventPresent = false;
  let lastPhaseConfirm = null;
  // role-verification-guards G2 — the LAST validation_verdict event for the
  // focus ref, from the SAME scan (last wins, matching the phase_confirmed
  // precedent immediately below). Null when no such event has ever been
  // recorded for this ref.
  let lastValidationVerdict = null;
  // spec-close-leaves-state-stale D8 — re-opening is a real lane: track the
  // ordinal (array index — the append-only log's own order) of the LAST
  // work_item_closed and the LAST doc_lifecycle carrying payload.from ===
  // "done", both for the focus ref, in this SAME scan (no new pass). A later
  // re-open must supersede an earlier close.
  let lastWorkItemClosedIdx = -1;
  let lastReopenFromDoneIdx = -1;
  // factory-round-cap D-CAP — the round counter reads the focus ref's round_reset and
  // round_extension lines from the SAME scan; round-budget.mjs owns the arithmetic.
  const roundEvents = [];
  const eventsPath = path.resolve(root, 'docs/ai/EVENTS.jsonl');
  if (focusRef && fs.existsSync(eventsPath)) {
    const eventLines = fs.readFileSync(eventsPath, 'utf8').split(/\r?\n/);
    for (let evIdx = 0; evIdx < eventLines.length; evIdx += 1) {
      const t = eventLines[evIdx].trim();
      if (t === '' || t.startsWith('#')) continue;
      try {
        const e = JSON.parse(t);
        if (!refMatches(e.ref, focusRef)) continue;
        if (e.event === 'round_reset' || e.event === 'round_extension') roundEvents.push({ ...e, ref: focusRef });
        if (e.event === 'work_item_closed') { closeEventPresent = true; lastWorkItemClosedIdx = evIdx; }
        else if (e.event === 'doc_lifecycle' && e.payload && e.payload.from === 'done') {
          lastReopenFromDoneIdx = evIdx;
        }
        else if (e.event === 'phase_confirmed' && e.payload) {
          lastPhaseConfirm = { phase: e.payload.phase ?? null, hash: e.payload.hash ?? null };
        } else if (e.event === 'validation_verdict' && e.payload) {
          // `ts` (role-verification-guards remediation, B-1) — the EVENT's
          // own auto-filled append-event.mjs timestamp, carried through so
          // main() can compare it against last_validation.run_at_utc and
          // tell a fresh stamp from a stale one. Every append-event.mjs line
          // carries `ts`; a hand-corrupted or pre-B-1 line without it falls
          // back to null, which the stamp condition below treats as "cannot
          // prove this stamp is fresh" (fail-closed to no-re-stamp, same
          // polarity as every other null-hash guard in this file).
          lastValidationVerdict = { status: e.payload.status ?? null, hash: e.payload.hash ?? null, ts: e.ts ?? null };
        }
      } catch { /* unparseable event line: best-effort probe, skip */ }
    }
  }
  // role-verification-guards G2 — TREE hash of the current working tree
  // (D2). Computed unconditionally (read-only git probe, no --confirm gate)
  // so the staleness comparison in decide() always has a fresh right-hand
  // side; git failure -> null, same fail-open contract as every other probe
  // here.
  const treeHash = computeTreeHash(root);
  // spec-close-leaves-state-stale D8 — true only when a close event exists
  // AND a later re-open doc_lifecycle (from done) follows it in the SAME
  // append-only log; -1 lastWorkItemClosedIdx (no close event at all) can
  // never be "superseded".
  const closeEventSupersededByReopen = lastWorkItemClosedIdx !== -1 && lastReopenFromDoneIdx > lastWorkItemClosedIdx;
  const runs = focusRef ? agentRunsFor(lines, focusRef) : [];
  // spec-stale-state-work-items-warning D6: one scan (EVENTS + METRICS read
  // once) gives the parked set and the ride-start stale list.
  const staleScan = scanStaleWorkItems({ root, statePath });
  const parkedRefs = new Set(staleScan.parked);
  const openIntakes = buildOpenIntakes(root, focusRef, items, parkedRefs);
  const snapshot = {
    project_status: projectStatus,
    human_input_required: parseBool(humanRequired) === true,
    technology_present: fs.existsSync(path.resolve(root, 'docs/TECHNOLOGY.md')),
    workflow_present: fs.existsSync(path.resolve(root, '.aai/workflow/WORKFLOW.md')),
    locks_present: fs.existsSync(path.resolve(root, '.aai/system/LOCKS.md')),
    focus,
    work_item: item ? workItemView(item, parkedRefs) : null,
    spec,
    strategy_selected: strategySelected,
    worktree,
    validation,
    review,
    flushed,
    close_event_present: closeEventPresent,
    // Recorded agent_runs for the focus ref (0 for an absent row AND for `agent_runs: []`).
    focus_flushable_runs: focusRef ? agentRunsFor(lines, focusRef).length : 0,
    close_event_superseded_by_reopen: closeEventSupersededByReopen,
    last_phase_confirm: lastPhaseConfirm,
    // role-verification-guards G2 — the two staleness-comparison inputs
    // (D2); decide() only ever compares them, never recomputes either.
    tree_hash: treeHash,
    last_validation_verdict: lastValidationVerdict,
    // Rule 9x prior-green bootstrap: an implementer actually ran for this ref
    // at some point. Paired with a fully green AC table it is the committed
    // proof that the phase WAS green before the re-plan bounced it back; on
    // its own it confirms nothing.
    prior_implementer_run: runs.some(r => IMPLEMENTER_ROLES.includes(r.role)),
    open_intakes: openIntakes,
    implementer_model: focusRef ? lastImplementerModel(lines, focusRef) : null,
    last_run_role: runs.length ? runs[runs.length - 1].role : null,
  };
  if (snapshot.work_item === null && runs.length > 0 && !flushed && closeEventPresent && !closeEventSupersededByReopen) {
    const refusal = flushRefusal(root, statePath, focusRef);
    if (refusal !== null) snapshot.focus_flush_refusal = refusal;
  }
  // factory-round-cap D-CAP — the round counter is NON-ENUMERABLE on the snapshot: decide() reads
  // it, but state_summary (the snapshot, JSON-stringified) stays byte-identical below the cap.
  // The stale scan is NON-ENUMERABLE like round_budget: main() prints it at
  // ride start, state_summary stays byte-identical.
  Object.defineProperty(snapshot, 'stale', { enumerable: false, value: staleScan });
  // spec-autonomy-setting-auto-picks-recommended D2/D3 — the base and the autonomy setting come from
  // the project config, read only when the ref has round lines (no line: no cap can be reached).
  let roundBudget = null;
  if (focusRef) {
    const cfg = roundEvents.length > 0 ? configuredBase(root) : { base: ROUND_CAP_BASE, autonomy: 'standard' };
    const used = roundsUsed(roundEvents, focusRef);
    const cap = roundCap(roundEvents, focusRef, cfg.base);
    roundBudget = {
      used, cap, standing_a: standingAExtensions(roundEvents, focusRef) > 0, autonomy: cfg.autonomy,
      auto_split_logged: cfg.autonomy === 'high' && used >= cap && autoSplitLogged(root, focusRef, `${used}/${cap}`),
    };
  }
  Object.defineProperty(snapshot, 'round_budget', { enumerable: false, value: roundBudget });
  return { snapshot, problems: [], validationRunAtUtc };
}

// --- CLI ---------------------------------------------------------------------------

function usage() {
  console.error(
    'Usage: orchestration-dispatch [--state <path>] [--root <dir>] [--human] [--rules] [--confirm]\n'
    + '  Deterministic orchestration tick: reads STATE + repo probes, prints ONE\n'
    + '  dispatch JSON on stdout. Exit: 0 dispatch, 3 no action, 4 LLM must take\n'
    + '  over (named reasons in JSON), 2 usage, 1 internal error.\n'
    + '  Reads only, with ONE opt-in exception: --confirm permits TWO idempotent\n'
    + '  docs/ai/EVENTS.jsonl appends — the rule-9x arm\'s phase_confirmed line\n'
    + '  (skipped once the last recorded confirmation already matches), and a\n'
    + '  first-observation validation_verdict stamp (role-verification-guards G2,\n'
    + '  skipped once one already exists for the ref). With the flag a tick also runs\n'
    + '  `state.mjs bind-check` (the check_binding block of STATE) for a Validation or\n'
    + '  Code Review round, and a Planning dispatch records the files that were dirty\n'
    + '  before the ride (in the git dir, once). The spec is NEVER written, and STATE is written only by that child.',
  );
}

function parseArgs(argv) {
  const opts = { state: 'docs/ai/STATE.yaml', root: process.cwd(), human: false, rules: false, confirm: false };
  for (let i = 2; i < argv.length; i += 1) {
    const tok = argv[i];
    if (tok === '--state' || tok === '--root') {
      const v = argv[i + 1];
      if (!v || v.startsWith('--')) { usage(); console.error(`orchestration-dispatch: ${tok} requires a value`); exit(2); }
      opts[tok.slice(2)] = v;
      i += 1;
    } else if (tok === '--human') {
      opts.human = true;
    } else if (tok === '--rules') {
      opts.rules = true;
    } else if (tok === '--confirm') {
      opts.confirm = true;
    } else if (tok === '-h' || tok === '--help') {
      usage();
      exit(2);
    } else {
      usage();
      console.error(`orchestration-dispatch: unknown flag "${tok}"`);
      exit(2);
    }
  }
  return opts;
}

function printRules() {
  console.log('ORCHESTRATION decision table (first match wins) — single source: this script');
  for (const r of RULES) {
    console.log(`${r.id}) IF ${r.when} -> ${r.then}`);
  }
  console.log('Post-remediation reset routing (SPEC-0012 G3) is emergent: reset-to-not_run');
  console.log('blocks make rules 10/12 not match and fall through to 11/13; a recorded pass');
  console.log('with only code_review reset routes to 13 and never re-fires 11.');
}

// Optional deterministic tier->model binding (.aai/system/MODEL_ROUTING.yaml).
// Absent file => suggested_model stays null and the orchestrator falls back to
// interpreting suggested_tier itself (pre-binding behavior, fully back-compat).
// Line-based parse mirroring the PROFILES.yaml discipline: two-space-indented
// `  <key>: <value>` rows under `tiers:` / `roles:` (and the cache-friendly-
// dispatch `effort_tiers:` / `effort_roles:`) sections only.
//
// harness-universal-routing (D1/D2): `tiers:` / `roles:` / `validation_alternate:`
// may each carry an `@<harness>` suffix (`tiers@codex:`, `roles@claude:`,
// `validation_alternate@gemini:`). A file with ZERO such sections is Mode A
// (`routing.mode === 'A'`) and resolves exactly as before, ignoring the
// detected harness entirely (Spec-AC-06 byte-identity). A file with ONE OR
// MORE such sections is Mode B (`routing.mode === 'B'`); each harness's own
// rows land under `routing.harnesses[<harness>]`, and — the bug this ride
// exists to remove — the UNSUFFIXED `tiers:`/`roles:`/`validation_alternate:`
// sections are no longer consulted for resolution once Mode B is active. A
// Mode B file that still carries unsuffixed model rows is a half migration:
// degrade and report (Constitution art. 4) rather than silently ignore or
// fail — ONE stderr NOTE names the leftover section(s) and stdout stays
// valid JSON. `effort_tiers:`/`effort_roles:` are NEVER harness-scoped (D2):
// reasoning effort is a property of the role, not the vendor.
//
// Row regex requires exactly two leading spaces followed immediately by a
// non-space character — NOT a general `\s+` — so a deeper (four-space)
// nesting attempt under an `@<harness>` section is silently not read,
// preserving the "one level of nesting" contract (TEST-060).
export function loadModelRouting(root) {
  const p = path.resolve(root, '.aai/system/MODEL_ROUTING.yaml');
  if (!fs.existsSync(p)) return null;
  const routing = {
    tiers: {}, roles: {}, effort_tiers: {}, effort_roles: {}, validation_alternate: null,
    // effort_params@<harness> level -> token maps (D-PARAM); never selects Mode B.
    effort_params: Object.create(null),
    // Object.create(null): a header typo like `tiers@constructor:` or
    // `tiers@toString:` must never resolve to an INHERITED Object.prototype
    // member (a function) instead of a fresh per-harness map — that was the
    // Codex P2 finding on PR #376 (review-harness-universal-routing-
    // 20260913T002056Z): harnessMap('constructor') returned the inherited
    // constructor function, and the next row's `.tiers[...] = ...` write
    // dereferenced `.tiers` on that function and crashed the whole tick.
    // A null-prototype dict has no such inherited members, so the plain
    // `if (!routing.harnesses[h])` check below is now a true own-property
    // check by construction — no separate hasOwnProperty needed.
    harnesses: Object.create(null), mode: 'A',
  };
  const harnessMap = (h) => {
    if (!routing.harnesses[h]) routing.harnesses[h] = { tiers: {}, roles: {}, validation_alternate: null };
    return routing.harnesses[h];
  };
  let section = null;        // 'tiers' | 'roles' | 'effort_tiers' | 'effort_roles' | null
  let sectionHarness = null; // non-null only while the active section is harness-scoped
  let paramsHarness = null;  // non-null only inside an effort_params@<harness> section
  // Every `@<suffix>` header seen during the parse, valid or not (harness-
  // universal-routing follow-up fu-routing-malformed-suffix-silent): swept
  // AFTER the loop below so a typo'd suffix is rejected with one NOTE per
  // offending header, never silently accepted into Mode B.
  const seenHeaders = [];
  let raw;
  try {
    raw = fs.readFileSync(p, 'utf8');
  } catch {
    return null;
  }
  for (const line of raw.split(/\r?\n/)) {
    if (line.trim() === '' || line.trim().startsWith('#')) continue;
    let m;
    if ((m = line.match(/^tiers(?:@([A-Za-z0-9_-]+))?:\s*$/))) {
      section = 'tiers';
      sectionHarness = m[1] || null;
      if (sectionHarness) {
        seenHeaders.push({ headerText: line.trim(), suffix: sectionHarness });
        harnessMap(sectionHarness); routing.mode = 'B';
      }
      continue;
    }
    if ((m = line.match(/^roles(?:@([A-Za-z0-9_-]+))?:\s*$/))) {
      section = 'roles';
      sectionHarness = m[1] || null;
      if (sectionHarness) {
        seenHeaders.push({ headerText: line.trim(), suffix: sectionHarness });
        harnessMap(sectionHarness); routing.mode = 'B';
      }
      continue;
    }
    // cache-friendly-dispatch: advisory reasoning-effort routing sections,
    // parsed exactly like tiers:/roles: (absent sections stay empty maps -> a
    // pre-effort MODEL_ROUTING.yaml resolves suggested_effort to null,
    // back-compat). NEVER harness-scoped (D2; spec-dispatch-state-sweep D14
    // extends the SAME never-scoped rule to a SUFFIXED effort header instead
    // of silently discarding it at the `if (/^\S/.test(line))` reset below —
    // the suffix is recognized, NOTEd, and ignored: section is still bound,
    // sectionHarness stays null unconditionally).
    if ((m = line.match(/^effort_(tiers|roles)(?:@([A-Za-z0-9_-]+))?:\s*$/))) {
      if (m[2]) {
        // Suffixed: NOTEd below via seenHeaders, and its rows are DISCARDED
        // entirely (section left null so the generic kv-store step below is
        // a no-op for them) — resolution reads the unsuffixed sections ONLY
        // (Spec-AC-16), never a value that arrived under a harness-looking
        // header this axis does not support.
        seenHeaders.push({ headerText: line.trim(), suffix: m[2], effortSuffix: true });
        section = null;
      } else {
        section = `effort_${m[1]}`;
      }
      sectionHarness = null;
      continue;
    }
    // spec-model-effort-routing D-PARAM: `effort_params@<harness>:` translates
    // a level into the harness's own token. An unsuffixed header or a suffix
    // outside the closed harness set is ignored with ONE NOTE; rows under it
    // are discarded (section left null).
    if ((m = line.match(/^effort_params(?:@([A-Za-z0-9_-]+))?:\s*$/))) {
      const effortParamsHarnessOk = m[1] !== undefined && HARNESS_VALUES.includes(m[1]);
      sectionHarness = null;
      if (!effortParamsHarnessOk) {
        console.error(`orchestration-dispatch: NOTE — MODEL_ROUTING.yaml section "${line.trim()}" ignored — effort_params needs an @<harness> suffix from ${HARNESS_VALUES.join(', ')}`);
        section = null; paramsHarness = null;
      } else {
        section = 'effort_params'; paramsHarness = m[1];
        if (!routing.effort_params[paramsHarness]) routing.effort_params[paramsHarness] = Object.create(null);
      }
      continue;
    }
    if ((m = line.match(/^validation_alternate(?:@([A-Za-z0-9_-]+))?:\s*(\S+)\s*$/))) {
      const val = m[2] === 'null' ? null : m[2];
      if (m[1]) {
        seenHeaders.push({ headerText: `validation_alternate@${m[1]}:`, suffix: m[1] });
        harnessMap(m[1]).validation_alternate = val; routing.mode = 'B';
      } else { routing.validation_alternate = val; }
      section = null; sectionHarness = null;
      continue;
    }
    if (/^\S/.test(line)) { section = null; sectionHarness = null; continue; }
    const kv = line.match(/^ {2}(\S[^:#]*):\s*(\S+)\s*$/);
    if (kv && section === 'effort_params') {
      const lvl = kv[1].trim();
      if (isEffortLevel(lvl)) routing.effort_params[paramsHarness][lvl] = kv[2];
      else console.error(`orchestration-dispatch: NOTE — MODEL_ROUTING.yaml effort_params row "${lvl}: ${kv[2]}" ignored — level is not one of ${EFFORT_LEVELS.join(', ')}`);
      continue;
    }
    if (kv && (section === 'effort_tiers' || section === 'effort_roles')) {
      const k = kv[1].trim(), v = kv[2];
      if (!isEffortLevel(v)) {
        // `default` is the legacy "harness decides" value: store null (an own
        // row that stops the role -> tier fallthrough). Anything else is ignored.
        if (v === 'default') routing[section][k] = null;
        else console.error(`orchestration-dispatch: NOTE — MODEL_ROUTING.yaml ${section} row "${k}: ${v}" ignored — value is not one of ${EFFORT_LEVELS.join(', ')} (or default)`);
      } else routing[section][k] = v;
      continue;
    }
    if (kv && section) {
      if (sectionHarness) harnessMap(sectionHarness)[section][kv[1].trim()] = kv[2];
      else routing[section][kv[1].trim()] = kv[2];
    }
  }
  // fu-routing-malformed-suffix-silent (Codex review on PR #376): an
  // `@<suffix>` outside HARNESS_VALUES (exact, case-sensitive) is a typo,
  // not a new harness — `tiers@CLAUDE:`/`tiers@codx:`/`roles@windsurf:` must
  // never silently resolve to a section nothing will ever match. Reject
  // each offending HEADER with its own NOTE (a typo repeated under both
  // tiers@ and roles@ is two mistakes, not one — hence the loop over
  // seenHeaders rather than over the deduplicated harness keys), then purge
  // every invalid harness key so it can never be looked up during
  // resolution. A file whose ONLY @<harness> section(s) were all invalid
  // never legitimately entered Mode B: revert to Mode A so any unsuffixed
  // sections it also carries resolve exactly as they would in a file with
  // zero @<harness> sections (Spec-AC-06 byte-identity), instead of being
  // silently swallowed by the D2 leftover-rows check below.
  for (const { headerText, suffix, effortSuffix } of seenHeaders) {
    if (effortSuffix) {
      // spec-dispatch-state-sweep D14: an effort header's suffix is ALWAYS
      // ignored, even when it names a real harness — effort sections are
      // never harness-scoped (SPEC-0177 D2), unlike tiers:/roles:.
      console.error(`orchestration-dispatch: NOTE — MODEL_ROUTING.yaml section "${headerText}" ignored — effort sections are never harness-scoped; suffix "${suffix}" has no effect`);
      continue;
    }
    if (!HARNESS_VALUES.includes(suffix)) {
      console.error(`orchestration-dispatch: NOTE — MODEL_ROUTING.yaml section "${headerText}" ignored — "${suffix}" is not a harness (${HARNESS_VALUES.join(', ')})`);
    }
  }
  for (const h of Object.keys(routing.harnesses)) {
    if (!HARNESS_VALUES.includes(h)) delete routing.harnesses[h];
  }
  if (routing.mode === 'B' && Object.keys(routing.harnesses).length === 0) {
    routing.mode = 'A';
  }
  // D2 loud degrade: a Mode B file that STILL carries unsuffixed
  // tiers:/roles:/validation_alternate: rows is a half migration. Those rows
  // are IGNORED for model resolution once any @<harness> section exists —
  // silence here would be indistinguishable from a typo.
  if (routing.mode === 'B') {
    const leftover = [];
    if (Object.keys(routing.tiers).length) leftover.push('tiers');
    if (Object.keys(routing.roles).length) leftover.push('roles');
    if (routing.validation_alternate !== null) leftover.push('validation_alternate');
    if (leftover.length) {
      console.error(`orchestration-dispatch: NOTE — MODEL_ROUTING.yaml declares @<harness> sections but still carries unsuffixed ${leftover.join(', ')} row(s), which are IGNORED for model resolution in Mode B (see the file header)`);
    }
  }
  return routing;
}

// suggested_model resolution order: lane-scoped role override (role@lane,
// e.g. "Validation@lightweight"), then per-role override, then tier default,
// then null. The lane key is built from out.lane.selected (produced by
// deriveLane() — "lightweight" on ceremony L0/L1, "full" otherwise) so a
// ceremony-lightweight dispatch can resolve a distinct model without
// touching the plain role/tier defaults every other dispatch relies on
// (additive/back-compat: configs and out shapes without a lane resolve
// byte-identically to before this step existed). Validator independence
// backstop applied AFTER, unchanged: when the routed Validation model equals
// the recorded implementer model, swap to validation_alternate (same
// weights = same blind spots; SUBAGENT_PROTOCOL.md validator rule).
// Per-map lookup shared by Mode A (routing itself) and Mode B (a single
// harness's own sub-map) — both shapes carry { tiers, roles }.
function resolveModelFromMap(map, role, laneKey, tier) {
  return (laneKey && map.roles[laneKey])
    ?? (role && map.roles[role])
    ?? (tier ? map.tiers[tier] : null)
    ?? null;
}

const TIER_ORDER = ['mechanical', 'standard', 'premium'];

// INFO-1 (review-harness-universal-routing-20260913T002056Z): this function
// both RETURNS the suggested model id and MUTATES out.validator_independence
// in place (the residual-token arm below) — safe because it has exactly one
// call site and the mutated object is the same one printed as the verdict,
// but worth flagging since the signature alone does not say so.
export function suggestModel(out, routing, overrides = null) {
  if (out.verdict !== 'dispatch') return null;
  // Consumer override (docs/ai/project-config.yaml, spec-consumer-config-routing-override):
  // role-level, for the detected harness only; null when no override applies.
  const override = overrides ? overrideFor(overrides, out.harness ?? 'unknown', out.role) : null;
  if (!routing) return override;
  const laneSelected = out.lane && out.lane.selected;
  const laneKey = out.role && laneSelected ? `${out.role}@${laneSelected}` : null;

  // Mode B (harness-universal-routing D2): the file declares at least one
  // @<harness> section. Resolution happens ENTIRELY inside the detected
  // harness's own map; a harness with no shipped section (unknown included)
  // resolves null, exactly like an absent routing file. Never a fallback to
  // the unsuffixed tiers:/roles: -- that fallthrough is the bug this ride
  // removes (a Codex loop handed a Claude id).
  if (routing.mode === 'B') {
    const harness = out.harness ?? 'unknown';
    const hmap = routing.harnesses[harness]
      ?? (override ? { tiers: {}, roles: {}, validation_alternate: null } : null);
    if (!hmap) return null;
    let model = override ?? resolveModelFromMap(hmap, out.role, laneKey, out.suggested_tier);
    // D4 — validator independence resolves INSIDE the detected harness's own
    // map: scan tiers@H at or above the routed tier, then
    // validation_alternate@H, else keep the model and record the residual.
    // Never an id from another harness's map.
    if (model && out.role === 'Validation'
        && out.validator_independence
        && out.validator_independence.implementer_model === model) {
      let replacement = null;
      const startIdx = TIER_ORDER.indexOf(out.suggested_tier);
      if (startIdx !== -1) {
        for (let i = startIdx; i < TIER_ORDER.length; i++) {
          const candidate = hmap.tiers[TIER_ORDER[i]];
          if (candidate && candidate !== model) { replacement = candidate; break; }
        }
      }
      if (!replacement && hmap.validation_alternate && hmap.validation_alternate !== model) {
        replacement = hmap.validation_alternate;
      }
      if (replacement) {
        model = replacement;
      } else {
        out.validator_independence = { ...out.validator_independence, residual: 'single_model_harness_reuse' };
      }
    }
    return model;
  }

  // Mode A — byte-identical to the pre-harness-routing resolution
  // (Spec-AC-06): the detected harness is never consulted.
  let model = override
    ?? (laneKey && routing.roles[laneKey])
    ?? (out.role && routing.roles[out.role])
    ?? (out.suggested_tier ? routing.tiers[out.suggested_tier] : null)
    ?? null;
  if (out.role === 'Validation' && model
      && out.validator_independence
      && out.validator_independence.implementer_model === model
      && routing.validation_alternate) {
    model = routing.validation_alternate;
  }
  return model;
}

// suggested_effort resolution (cache-friendly-dispatch): advisory reasoning-
// effort hint per role, MIRRORING suggestModel's config-driven contract.
// Resolution order: per-role override (effort_roles[role]) then tier default
// (effort_tiers[tier]) then null. Effort is a SEPARATE axis from the model
// tier (a standard-tier Validation is high-effort; a premium-tier Planning is
// default-effort), so it is per-role, never derived from suggested_tier alone.
// Absent file (routing null), absent sections, or a no-match all resolve to
// null -> today's output (the field simply carries null, advisory/never
// binding, exactly like suggested_model at introduction). No lane scoping:
// effort does not vary by ceremony lane. NEVER flip effort mid-session — the
// harness caches on it (see MODEL_ROUTING.yaml header pin).
export function suggestEffort(out, routing) {
  if (!routing || out.verdict !== 'dispatch') return null;
  // An own row holding null (a `default` value) stops the fallthrough.
  if (out.role && Object.hasOwn(routing.effort_roles, out.role)) return routing.effort_roles[out.role];
  return (out.suggested_tier ? routing.effort_tiers[out.suggested_tier] : null) ?? null;
}

// harness_effort (D-PARAM): the level mapped through the detected harness's
// effort_params section; null when the level is unset or the harness has no
// section (cursor, unknown, absent file, Mode A file without sections).
export function harnessEffort(out, routing, harness) {
  if (!routing || !out.suggested_effort) return null;
  const map = routing.effort_params[harness];
  if (!map) return null;
  return map[out.suggested_effort] ?? null;
}

// effort_override (D-OVERRIDE): the NAME of the env variable that beats an
// explicit per-dispatch effort on Claude Code; never its value.
export function effortOverride(env, harness) {
  if (harness !== 'claude') return null;
  const v = env && env.CLAUDE_CODE_EFFORT_LEVEL;
  return typeof v === 'string' && v !== '' ? 'CLAUDE_CODE_EFFORT_LEVEL' : null;
}

// recordConfirm (CHANGE-0120) — the ONLY write this script can perform, gated
// behind --confirm and reachable ONLY from the rule-9x arm. Idempotent by
// construction: the append is skipped when the LAST recorded confirmation for
// the ref already carries the same phase+hash, so re-ticking an unchanged
// scope never grows the ledger. Delegates to the sibling append-event.mjs so
// the EVENTS schema (v / ts / actor) keeps exactly ONE writer; `root` is the
// child's cwd, which is what decides where docs/ai/EVENTS.jsonl lands.
//
// Returns a TRI-STATE, because the two ways of NOT appending are opposites:
//   'appended' — a line was written
//   'skipped'  — the SAME confirmation is already on the ledger (idempotence:
//                the confirmation EXISTS, so the next tick will see it)
//   'failed'   — the child could not write it, so the confirmation does NOT
//                exist and never will; the caller must fail closed
// Collapsing the last two into one `false` is what let a failed recording read
// as a clean no_action: the tick reported a confirmation, the ledger stayed
// empty, and the NEXT tick re-derived the same confirm from the same state —
// forever, never advancing the phase and never saying why.
function recordConfirm(ev, root, snapshot) {
  const prior = snapshot && snapshot.last_phase_confirm;
  if (prior && prior.hash === ev.hash && prior.phase === ev.phase) return 'skipped';
  const appender = path.join(path.dirname(fileURLToPath(import.meta.url)), 'append-event.mjs');
  try {
    execFileSync(process.execPath, [appender,
      '--event', 'phase_confirmed', '--ref', ev.ref,
      '--phase', String(ev.phase), '--hash', ev.hash], { cwd: root, stdio: 'ignore' });
    return 'appended';
  } catch {
    return 'failed';
  }
}

// recordValidationVerdict (role-verification-guards G2, D2; re-stamp
// condition corrected at remediation B-1) — the SECOND write --confirm
// permits, independent of the rule-9x confirm arm above and of which rule
// fired this tick. PER-VERDICT, not per-ref-forever: fires when
// last_validation.status is 'pass' FOR THE FOCUS REF (refMatches, same guard
// rule 13/14 already apply to a leaked/stale verdict), tree_hash is known,
// and EITHER no validation_verdict event exists yet for that ref OR the
// recorded validation's own `run_at_utc` is strictly newer than the last
// stamped event's `ts` — i.e. a fresh validation round has been recorded
// since the last stamp. Until a newer verdict is observed, the SAME verdict
// is stamped once (repeated --confirm ticks with nothing new to observe do
// not re-append). This is D2's stated window trade ("who writes it"), NOT
// the phase_confirmed precedent: `recordConfirm` above DOES re-append
// whenever the hash moves (it only returns 'skipped' when
// `prior.hash === ev.hash && prior.phase === ev.phase`) — a corrected claim,
// validation-20260816T131500Z N2; the two writers deliberately differ.
//
// Corrected at remediation (B-1): the ORIGINAL condition was
// `!snapshot.last_validation_verdict` — gated on whether ANY stamp event
// existed for the ref, never on whether it was still the CURRENT verdict's
// stamp. After the first remediation lap on any ride, every later pass
// verdict stamped nothing, so `withStaleAdvisory` compared the current tree
// against a reference that was one or more remediations old and the
// `validation_verdict_stale` advisory latched permanently ON — exactly the
// motivating incident G2 exists to catch, reproduced end-to-end in the
// review that found it. The fix compares timestamps, not existence.
//
// A DIFFERENT design — refresh-on-hash-mismatch — was weighed for G2 and
// rejected, and that rejection still stands: because decide() reads the
// snapshot BUILT BEFORE this tick's own write, refreshing on a tree_hash
// mismatch would still print one stale line on the very tick that observes
// each tracked delta before healing itself, whereas TREE_HASH_EXCLUDE_PATHS
// (B1, above) removes that self-invalidation at its source instead.
// Refresh-on-NEW-VERDICT (this fix) is a different trigger with none of that
// behavior: it fires only when a validator records something new, never as a
// reaction to the tree moving.
//
// Delegates to append-event.mjs so the EVENTS schema keeps exactly ONE
// writer. Every failure is swallowed: unlike recordConfirm this write has no
// fail-closed fallback to take — it is purely additive telemetry for a NEXT
// tick's staleness comparison, never something THIS tick's verdict depends
// on.
function recordValidationVerdict(root, ref, status, hash) {
  const appender = path.join(path.dirname(fileURLToPath(import.meta.url)), 'append-event.mjs');
  try {
    execFileSync(process.execPath, [appender,
      '--event', 'validation_verdict', '--ref', ref,
      '--status', status, '--hash', hash], { cwd: root, stdio: 'ignore' });
    return true;
  } catch {
    return false;
  }
}

// recordCheckEvent (spec-cheap-transitions-slice D4) — the THIRD and FOURTH
// --confirm writes: check_dispatched (a Validation or Code Review dispatch) and
// check_verdict (the first --confirm tick that sees the verdict that dispatch
// produced). Both go through append-event.mjs, the one EVENTS writer; the plan
// itself comes from lib/recheck.mjs planCheckStamps. Like recordValidationVerdict
// every failure is swallowed: the stamps feed a LATER tick's delta decision, a
// missing one only keeps that decision on the full payload.
function recordCheckEvent(root, ref, stamp) {
  const appender = path.join(path.dirname(fileURLToPath(import.meta.url)), 'append-event.mjs');
  const args = [appender, '--event', stamp.event, '--ref', ref, '--role', stamp.role, '--head', stamp.head];
  if (stamp.event === 'check_dispatched') args.push('--seen', stamp.seen);
  else {
    args.push('--status', stamp.status);
    if (typeof stamp.security_relevant === 'boolean') args.push('--security-relevant', String(stamp.security_relevant));
  }
  try {
    execFileSync(process.execPath, args, { cwd: root, stdio: 'ignore' });
    return true;
  } catch {
    return false;
  }
}

// bindCheck (spec-recheck-verdict-binding D2/D10) — the FIFTH --confirm write: the check_binding
// block of STATE, written only by `state.mjs bind-check`, run here as a child process the way
// append-event.mjs is. The child reads every value it records from STATE, the reports STATE names
// and git; this function passes only the mode, the role and the ref. A failure (the child refuses
// under AAI_ROLE, STATE unreadable) is swallowed: a missing binding keeps the next round full.
function bindCheck(root, statePath, ref, roleToken, on) {
  const cli = path.join(path.dirname(fileURLToPath(import.meta.url)), 'state.mjs');
  try {
    execFileSync(process.execPath, [cli, 'bind-check', '--on', on, '--role', roleToken, '--ref', ref, '--state', statePath],
      { cwd: root, stdio: 'ignore' });
    return true;
  } catch {
    return false;
  }
}

// NB-4 (review-harness-universal-routing-20260913T002056Z): the --human
// "unbound" reason must not claim the routing file is ABSENT when it is
// PRESENT — a cursor/unknown dispatch under the shipped Mode B file used to
// print the file-absent string unconditionally. `routing` is null only when
// the file is genuinely missing/unreadable (see loadModelRouting's early
// return); when it is non-null but suggested_model is still null, name the
// real reason (no @<harness> section for a Mode B dispatch's detected
// harness, or -- Mode A, or a Mode B dispatch whose harness DOES have a
// section but no matching tier/role row -- no matching tier/role).
function suggestedModelUnboundReason(out, routing) {
  if (!routing) return '(unbound — no .aai/system/MODEL_ROUTING.yaml)';
  if (out.verdict === 'dispatch' && routing.mode === 'B' && !routing.harnesses[out.harness ?? 'unknown']) {
    return `(unbound — MODEL_ROUTING.yaml has no @${out.harness ?? 'unknown'} section for this harness)`;
  }
  return '(unbound — no matching tier/role in MODEL_ROUTING.yaml)';
}

function humanBlock(out, routing) {
  const lines = [
    '=== ORCHESTRATION DISPATCH (deterministic tick) ===',
    `Current state summary: ${JSON.stringify(out.state_summary)}`,
    `Decision rationale: rule ${out.rule ?? '-'} (${out.verdict})${out.reasons.length ? ` — reasons: ${out.reasons.join(', ')}` : ''}`,
    `Harness: ${out.harness ?? '(unknown)'}`,
    `Role: ${out.role ?? '(none)'}`,
    `Scope: ${out.ref_id ?? '(none)'}`,
    `Inputs: ${out.inputs.join(', ') || '(none)'}`,
    `Expected outputs: ${out.expected_outputs.join(', ') || '(none)'}`,
    `Stop condition: ${out.stop_condition}`,
    `Suggested model tier: ${out.suggested_tier ?? '(n/a)'}`,
    `Suggested model id: ${out.suggested_model ?? suggestedModelUnboundReason(out, routing)}`,
    `Suggested effort: ${out.suggested_effort ?? '(unset — no matching effort routing)'}`,
    `Harness effort: ${out.harness_effort ?? '(unset)'}`,
  ];
  if (out.effort_override) lines.push(`Effort override: ${out.effort_override} is set; the per-dispatch effort will not apply`);
  if (out.validator_independence) {
    let vi = `Validator independence: implementer_model=${out.validator_independence.implementer_model ?? 'null'} (validator model must differ)`;
    if (out.validator_independence.residual) {
      vi += ` — residual: ${out.validator_independence.residual}`;
    }
    lines.push(vi);
  }
  if (typeof out.prompt_hash === 'string') {
    lines.push(`Prompt hash: ${shortHash(out.prompt_hash)} (informational — content-addressed identity of the effective instruction stack)`);
    if (out.inherits) {
      lines.push(`Inherits: CONTRACT@${shortHash(out.inherits.contract)} LEARNED@${out.inherits.learned === null ? '(not sent)' : shortHash(out.inherits.learned)} (per-component provenance)`);
    }
  }
  console.error(lines.join('\n'));
}

function main() {
  const opts = parseArgs(process.argv);
  if (opts.rules) {
    printRules();
    exit(0);
  }
  const statePath = path.resolve(process.cwd(), opts.state);
  const root = path.resolve(process.cwd(), opts.root);
  let out;
  let routing = null;
  let rideStart = null; // { stale, focusRef } for the D7 ride-start block
  try {
    const { snapshot, problems, validationRunAtUtc } = buildSnapshot(statePath, root);
    if (snapshot && snapshot.stale) rideStart = { stale: snapshot.stale, focusRef: snapshot.focus ? snapshot.focus.ref_id : null };
    if (problems.length > 0) {
      out = needsLlm(snapshot, problems);
      out.state_summary = snapshot ?? {};
    } else {
      // spec-dispatch-state-sweep D2: rule 11s's `restamp_requires_confirm`
      // reason depends on whether THIS tick opted into --confirm — thread it
      // through (opts.skipConfirm stays the rule-9x-only knob below; this is
      // additive, so decideRuleTable's other opts.confirm-blind rules are unaffected).
      out = decide(snapshot, { confirm: opts.confirm });
      out.state_summary = snapshot;
    }
    // harness-universal-routing D6: detection runs ONCE per process, at this
    // single resolution site, and is recorded with the verdict -- on
    // dispatch, no_action AND needs_llm alike (unlike prompt_hash, which is
    // dispatch-only because it hashes a role prompt a no-action tick does
    // not have; harness is a property of the PROCESS, so every verdict can
    // state it). This is what preserves the file's HARD no-mid-session-flip
    // rule: nothing downstream re-detects.
    //
    // Corrected at remediation, BLOCKING-1 (validation-20260912T222805Z-
    // B1-confirm-fallback-loses-harness): `detectHarness` is called exactly
    // ONCE here into a local, but the stamp itself is APPLIED to whatever
    // object ends up being the printed verdict -- including the --confirm
    // record-failure fallback below, which builds a brand-new `decide()`
    // result and used to replace `out` wholesale (`out = fallback`) without
    // ever re-stamping it. `harness` (and the out-of-set NOTE) must be
    // re-applied after every such replacement, never re-detected.
    const harness = detectHarness(process.env);
    out.harness = harness;
    if (typeof process.env.AAI_HARNESS === 'string' && process.env.AAI_HARNESS !== ''
        && !HARNESS_VALUES.includes(process.env.AAI_HARNESS)) {
      console.error(`orchestration-dispatch: NOTE — AAI_HARNESS="${process.env.AAI_HARNESS}" is not one of ${HARNESS_VALUES.join('/')}; detectHarness() resolved "unknown"`);
    }
    // CHANGE-0120: --confirm records the rule-9x confirmation. Only that arm
    // ever sets confirm_event, so no other verdict can reach the writer.
    // Resolved BEFORE routing/prompt-hash so the fail-closed fallback below
    // gets its model tier, effort and prompt hash computed like any dispatch.
    if (opts.confirm && out.confirm_event) {
      const rec = recordConfirm(out.confirm_event, root, out.state_summary);
      out.confirm_recorded = rec === 'appended';
      if (rec === 'failed') {
        // FAIL CLOSED. A confirmation that could not be written does not exist:
        // the next tick reads the same state, re-confirms, and the phase never
        // advances — a silent permanent stall. Take the dispatch that rule 9x
        // suppressed instead, and say so on stderr.
        console.error('orchestration-dispatch: NOTE — --confirm could not record the phase_confirmed event; falling back to a real dispatch (an unrecorded confirmation is invisible to the next tick and would repeat forever)');
        const fallback = decide(snapshot, { skipConfirm: true });
        fallback.state_summary = snapshot;
        fallback.confirm_recorded = false;
        fallback.reasons = [...fallback.reasons, 'confirm_record_failed_fallback_dispatch'];
        // BLOCKING-1: re-stamp the SAME already-detected harness onto the
        // replacement object -- `out` is about to point at `fallback`, not
        // the object `out.harness` was set on a few lines above.
        fallback.harness = harness;
        out = fallback;
      }
    }
    // spec-cheap-transitions-slice D4/D6 — verdict stamps, then the recheck field. The
    // field is `full` (recheck_disabled) when AAI_RECHECK_MODE=full (or any value other than delta) opts out.
    // Placed BEFORE the validation_verdict stamp below so that line stays the last one
    // a --confirm tick appends. The verdict stamp comes first so that a verdict first seen on this very tick
    // is already on the ledger when the delta decision below reads it. Without
    // --confirm nothing is written and the decision reads only what is persisted.
    const stampRef = snapshot && snapshot.focus ? snapshot.focus.ref_id : null;
    const dispatchRole = out.verdict === 'dispatch' ? out.role : null;
    const planned = opts.confirm && stampRef
      ? planCheckStamps({ root, statePath, ref: stampRef, dispatchRole })
      : [];
    for (const stamp of planned.filter((x) => x.event === 'check_verdict')) recordCheckEvent(root, stampRef, stamp);
    // D2: a verdict first seen on this tick is bound before the delta decision below reads the binding.
    if (opts.confirm && stampRef) {
      for (const t of ['validation', 'code_review']) bindCheck(root, statePath, stampRef, t, 'verdict');
    }
    out.recheck = null;
    if (out.verdict === 'dispatch' && RECHECK_ROLES.has(out.role)) {
      out.recheck = recheckMode({ root, ref: out.ref_id, role: out.role, env: process.env, statePath });
      if (out.recheck.mode === 'delta') {
        // The identity of the FULL payload, so a canon refusal after this dispatch (the tree
        // moved, or canon was handed another ref) can record what was actually sent: the
        // delta identity is only ever recorded for a delta payload that was assembled.
        out.recheck.fallback = {
          system_prompt: out.system_prompt,
          prompt_hash: computeEffectivePromptHash(out.system_prompt, root),
        };
        out.system_prompt = RECHECK_PROMPT;
      } else {
        out.recheck.fallback = null;
      }
    }
    for (const stamp of planned.filter((x) => x.event === 'check_dispatched')) recordCheckEvent(root, stampRef, stamp);
    // D2: a Validation or Code Review dispatch, full or delta, records its head and report set.
    if (opts.confirm && stampRef && dispatchRole && tokenOfRole(dispatchRole)) {
      bindCheck(root, statePath, stampRef, tokenOfRole(dispatchRole), 'dispatch');
    }
    // role-verification-guards G2 (D2) — validation-verdict stamp, under the
    // SAME --confirm opt-in, independent of the rule-9x confirm_event arm
    // above (it can fire on ANY rule, e.g. the rule-14 metrics-flush arm a
    // fresh pass verdict typically lands on). PER-VERDICT (corrected at
    // remediation, B-1): re-stamps when either no validation_verdict event
    // exists yet for the ref, OR the recorded validation's own run_at_utc
    // (read separately from `snapshot` — see buildSnapshot's
    // `validationRunAtUtc`, kept OFF state_summary so Spec-AC-05's additive
    // key count does not grow) is strictly newer than the last stamped
    // event's ts — i.e. a validation round has completed SINCE the last
    // stamp. Both timestamps are ISO 8601 UTC strings, but at DIFFERENT
    // precision BY DESIGN — corrected at remediation, BLOCKING-1
    // (validation-20260816T203700Z): append-event.mjs's auto-filled `ts`
    // keeps milliseconds while state-engine.mjs's `nowIso()` (state.mjs's
    // self-stamped `run_at_utc`) truncates to the second. A prior version of
    // this comment claimed "lexicographic `>` is a correct newer-than
    // comparison" — that was FALSE: at string index 19 a truncated-second
    // string ends in `Z` (0x5A) while a millisecond string in the same
    // second has `.` (0x2E) there, so the truncated string sorts ABOVE the
    // millisecond one even though it is not later, and a verdict recorded in
    // the SAME wall-clock second as its own stamp compared as strictly
    // *newer* than that stamp — on every later tick, forever, since the
    // comparison is against the last stamp's `ts`, not the live clock. Both
    // sides are now parsed via `Date.parse` and compared as instants
    // (`validationRunAtMs`/`lastStampMs` below), each guarded by
    // `Number.isFinite`: an unparseable value — same as an absent one (an
    // old event predating this field, or a fixture/STATE without
    // `run_at_utc`) — fails the freshness check closed, no re-stamp, the
    // same polarity as every other missing-data guard in this file. A
    // same-second verdict and stamp now compare as NOT newer (truncation
    // makes the two instants equal), which is the correct fail-closed
    // reading: a verdict whose recorded second matches the stamp's cannot be
    // *proven* newer. None of this changes the "stamp once, ever" case: the
    // `!lvv` arm still covers first observation exactly as before.
    const validationRunAtMs = validationRunAtUtc ? Date.parse(validationRunAtUtc) : NaN;
    const lastStampMs = (snapshot && snapshot.last_validation_verdict && snapshot.last_validation_verdict.ts)
      ? Date.parse(snapshot.last_validation_verdict.ts) : NaN;
    if (opts.confirm && snapshot && snapshot.validation && snapshot.validation.status === 'pass'
      && snapshot.focus && snapshot.focus.ref_id
      && refMatches(snapshot.validation.ref_id, snapshot.focus.ref_id)
      && snapshot.tree_hash != null
      && (!snapshot.last_validation_verdict
        || (Number.isFinite(validationRunAtMs) && Number.isFinite(lastStampMs) && validationRunAtMs > lastStampMs))) {
      recordValidationVerdict(root, snapshot.focus.ref_id, snapshot.validation.status, snapshot.tree_hash);
    }
    // role-verification-guards G2 (D2) — stale-verdict advisory, printed
    // regardless of --confirm/--human and regardless of which rule fired;
    // decide() already computed the additive `advisories` key purely from
    // the snapshot.
    if (Array.isArray(out.advisories) && out.advisories.includes('validation_verdict_stale')) {
      console.error(
        `orchestration-dispatch: WARN validation_verdict_stale (rule ${out.rule ?? '11s'}) - ref ${out.ref_id ?? '(unknown)'}: `
        + 'the recorded pass verdict\'s tree hash no longer matches the tracked tree'
      );
    }
    routing = loadModelRouting(root);
    // Consumer override file: read only for a real dispatch (no stderr noise on
    // no_action / needs_llm ticks); malformed means NO override at all.
    const projectConfig = out.verdict === 'dispatch'
      ? loadProjectConfig(root)
      : { status: 'absent', overrides: Object.create(null), notes: [], errors: [] };
    for (const line of projectConfigNotes(projectConfig)) {
      console.error(`orchestration-dispatch: NOTE — ${PROJECT_CONFIG_REL} ${line}`);
    }
    const applied = overrideFor(projectConfig.overrides, out.harness ?? 'unknown', out.role);
    out.suggested_model = suggestModel(out, routing, projectConfig.overrides);
    // An unpriced override is still applied; the cost gap is made visible
    // (D-PRICE), but only when the override survived the backstop (D-DISPATCH-2).
    if (applied !== null && out.suggested_model === applied) {
      const costPricing = loadCostPricing(root, path.join(root, '.aai', 'system', 'PRICING.yaml'), projectConfig);
      if (!isPricedModel(costPricing, applied)) {
        console.error(`orchestration-dispatch: NOTE — ${PROJECT_CONFIG_REL} ${describeOverride({ harness: out.harness, role: out.role, model: applied })} is unpriced: metrics cannot cost the run`);
      }
      const ov = overrideVendor(costPricing, out.harness ?? 'unknown', applied);
      if (ov.crossVendor) {
        console.error(`orchestration-dispatch: NOTE — ${PROJECT_CONFIG_REL} ${describeOverride({ harness: out.harness, role: out.role, model: applied })} is cross-vendor: a ${ov.vendor} model on the ${out.harness} harness (${ov.harnessVendor}); applied`);
      }
    }
    // Advisory reasoning-effort hint (cache-friendly-dispatch), resolved from
    // the SAME routing load; null when the file/field is absent (back-compat).
    out.suggested_effort = suggestEffort(out, routing);
    out.harness_effort = harnessEffort(out, routing, out.harness);
    out.effort_override = effortOverride(process.env, out.harness);
    if (applied !== null) out.model_override = { file: PROJECT_CONFIG_REL, harness: out.harness, role: out.role, model: applied };
    // prompt-hash-telemetry Spec-AC-05: additive-only — only a real dispatch
    // (system_prompt present) gets a prompt_hash; no_action/needs_llm verdicts
    // (no role, no system_prompt) are untouched.
    if (out.system_prompt) {
      // A delta re-check payload carries no LEARNED.md (RECHECK_DELTA.prompt.md), so its
      // identity and provenance cover only the layers actually sent.
      const hashOpts = out.recheck && out.recheck.mode === 'delta' ? { sendsLearned: false } : {};
      out.prompt_hash = computeEffectivePromptHash(out.system_prompt, root, hashOpts);
      // Inheritance provenance (promptbook adoption 4): per-component
      // versions the role inherits, additive alongside the aggregate hash.
      out.inherits = componentHashes(out.system_prompt, root, hashOpts);
    }
  } catch (err) {
    console.error(`orchestration-dispatch: internal error: ${err && err.stack ? err.stack : err}`);
    exit(1);
  }
  console.log(JSON.stringify(out));
  if (opts.human) humanBlock(out, routing);
  const startNote = opts.confirm && out.verdict === 'dispatch' && out.role === 'Planning' && out.ref_id ? noteRideStart(out, statePath, root) : null;
  if (opts.human && startNote) console.error(startNote);
  // spec-stale-state-work-items-warning D7 — ride start: the stale block once,
  // on the ride's first tick; never changes the verdict or the exit code.
  if (opts.human && rideStart && rideStart.stale.stale.length > 0 && !rideHasTick(root, rideStart.focusRef)) {
    console.error(['=== STALE WORK ITEMS (ride start; close, park or keep) ===', ...formatStaleBlock(rideStart.stale)].join('\n'));
  }
  exit(out.verdict === 'dispatch' ? 0 : out.verdict === 'no_action' ? 3 : 4);
}

// Run as CLI only when invoked directly; importable for unit tests.
function realOrResolve(p) {
  try { return fs.realpathSync(p); } catch { return path.resolve(p); }
}
const isMain = process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(fileURLToPath(import.meta.url));
if (isMain) runMain(() => main());

export { RULES, TIERS };
