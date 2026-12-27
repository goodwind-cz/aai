#!/usr/bin/env node
// state.mjs — transactional STATE.yaml CLI (CHANGE-0006 / SPEC-0012 G1).
//
// Every runtime-state mutation the role prompts need, as closed-set validated
// subcommands over a STRUCTURAL LINE-EDIT engine (D2): no YAML library — the
// target top-level block is located by its column-0 key (shared TOP_KEY_RE from
// lib/state-core.mjs) and ONLY the lines inside that block are edited; comments,
// key order, and every other line survive byte-identical by construction. The
// commented schema header can never be mistaken for a real field (column-0 match
// — mechanically closes the CHANGE-0005 timestamp-regex mishap class).
//
// Subcommands (D1):
//   set-focus --type <t> [--ref <ID> --path <p>] [--clear spec_path]
//                                       (--type none nulls ref/path/spec_path;
//                                       technology_extraction exits 2 over a ride)
//   set-phase --ref <ID> --phase <p> [--status <s>] [--path <p>] [--spec-path <p>]
//   set-validation --status <s> [--ref <id>] [--model <id>] [--evidence <p>]...
//                  [--notes <text>]
//                  [--clear <f,f>]        (--clear alone allowed; no run_at_utc stamp)
//                  [--keep-verdict]       (refuse, exit 1, over any recorded status but not_run,
//                  and when --ref is not the ride in focus)
//                  --model = the VALIDATOR's model id (CHANGE-0010 D2): when a
//                  verdict (pass|fail) is set it is compared against the last
//                  Implementation/TDD Implementation run's model_id for the ref
//                  (normalized: trim, lowercase, one trailing [..] suffix
//                  stripped). Same base id = independence violation: WARNING +
//                  write + exit 0 by default; with `independence: enforce` in
//                  <dirname(state)>/docs-audit.yaml: NO write + exit 1. Missing
//                  data (no --model, unresolvable ref, no implementer run)
//                  skips safely with a stderr info line and exit 0.
//   set-code-review [--status <s>] [--required <b>] [--scope-path <p>]... [--scope <t>]
//                   [--base-ref <r>] [--head-ref <r>] [--report <p>]... [--notes <t>]
//                   [--clear <f,f>] (>=1 flag)
//                  --scope-path stores a list of literal repo-relative paths;
//                  --scope stores text (plain paths or a diff range) and exits 2
//                  when the text can be read two ways (lib/review-scope.mjs).
//                  On a STATE edited by hand these writes can still damage the
//                  file and exit 0; not every such edit is noticed.
//   set-strategy --selected <s> [--source <p>] [--rationale <t>] [--ref <id>]
//                  <s> = loop | tdd | hybrid | direct | untested | undecided.
//                  `untested` (no-tests lane) REQUIRES a non-empty --rationale
//                  or the command exits 2 pre-write (nothing written).
//                  `--ref` is optional: bind target is --ref if given, else
//                  current_focus.ref_id. Mismatch or neither set: exit 2, no write.
//   set-worktree [--recommendation <r>] [--user-decision <d>] [--base-ref <r>]
//                [--branch <b>] [--path <p>] [--inline-scope <t>] [--rationale <t>]
//                [--ref <id>] [--clear <f,f>] (>=1 flag)
//                  --user-decision worktree|inline|waived records its ride in
//                  worktree.ref_id, bound like set-strategy (--ref, else
//                  current_focus.ref_id; mismatch or neither: exit 2, no write).
//                  undecided nulls the ride. --ref needs one of the three.
//                  A decision that replaces another ride's nulls that ride's
//                  branch, path and inline_review_scope unless named here.
//
// `--clear <field,field,...>` (SPEC-0014 F1): explicitly null stale fields via
// closed per-subcommand whitelists (see CLEAR_FIELDS) — scalars/free-text to
// `field: null`, lists to `field: []`. Verdict/status/policy fields are not
// clearable by construction (reset-block keeps guard ownership); an unknown
// field or a clear+set of the same field in one invocation exits 2 pre-write.
//   set-tdd-cycle --status <IDLE|RED|GREEN|REFACTOR_COMPLETE> [--test-id ...]
//                 [--spec-path ...] [--test-path ...] [--red ...] [--green ...] [--refactor ...]
//   set-human-input --required <true|false> [--question <t>] [--reason <t>]
//                   [--option <label>]... [--recommended <n>]
//                  (decision-menu-options-parser: each --option becomes one item
//                  of the structured human_input.options list, in argument
//                  order; --recommended marks option n (1-based). Options need
//                  --question and --required true in the same call; a new
//                  --question without --option, or --required false, clears
//                  an existing list to `options: []`.)
//   append-run --ref <ID> --role <R> --model <id> --started <ISO-UTC>
//              [--note <t>] [--tokens-in N] [--tokens-out N] [--tdd-tests N]
//              [--prompt-hash <12-64 lowercase hex>]
//              (CHANGE-0010 D5: omitting --tokens-in/--tokens-out still exits 0
//              but prints ONE stderr WARNING after the successful write —
//              cost_usd can never be computed from null tokens at flush)
//              (prompt-hash-telemetry D1: --prompt-hash is OPTIONAL and
//              additive-only; a malformed value exits 2 pre-write; the field
//              is pushed AFTER the conditional tdd_tests line, so an absent
//              flag leaves all existing goldens byte-identical)
//   log-tick --tick N --role <t> --scope <ref> --started <ISO-UTC> [...]   (JSONL append; never touches STATE)
//   reset-block <last_validation|code_review> [<block>] [--force]                    (D6 guards)
//
// Global flags: --state <path> (default docs/ai/STATE.yaml)
//               --ticks <path> (default docs/ai/LOOP_TICKS.jsonl)
//
// Exit codes (closed contract; 0/1/2 mirror append-event.mjs / check-state.mjs,
// 3 is state.mjs-specific — the R-GUARD single-writer refusal, SPEC-0113):
//   0 — success, incl. idempotent no-ops (resetting an already-not_run block)
//   1 — integrity refusal: STATE already corrupt (duplicate top-level key), the
//       mutation would create one, the target block header carries an inline
//       value the line engine cannot safely splice under, or the file changed
//       on disk between load and commit (concurrent modification — retry).
//       ALSO: policy refusal (CHANGE-0010 D2) — set-validation independence
//       violation under `independence: enforce` — no write performed.
//       Original file preserved byte-identical in every case.
//   2 — usage/validation error before any write (unknown subcommand, UNKNOWN
//       FLAG for the subcommand, invalid enum, unknown block, bad --ref shape,
//       missing flag, malformed or >300s-future timestamp, missing STATE file,
//       newline in a plain-scalar value).
//   3 — R-GUARD single-writer refusal (SPEC-0113): a STATE-mutating subcommand
//       was invoked with the subagent marker `AAI_ROLE=subagent` set. The
//       orchestrator is the SOLE STATE writer (.aai/SUBAGENT_CONTRACT.md;
//       Constitution Art. 6); nothing is read or written. log-tick (LOOP_TICKS)
//       and the SEPARATE append-event.mjs (EVENTS.jsonl) stay allowed. HONESTY:
//       this is a guardrail against the honest/accidental subagent write ("my
//       update is tiny"), NOT a security boundary — an agent that unsets or
//       never inherits the marker defeats it; the flush-time forensic check
//       (metrics-flush.mjs S2, SPEC-0113) is the after-the-fact backstop.
//
// Atomic write (D3): duplicate-key scan on CURRENT file -> mutate in memory ->
// duplicate-key + inline-header-conflict scan on MUTATED content -> write
// <state>.tmp-<pid> in the SAME directory -> re-read the target and refuse if
// it no longer matches the content captured at load (optimistic concurrency
// recheck) -> fs.renameSync (the sole commit point). AAI_STATE_INJECT_CRASH=
// during-write|before-rename and AAI_STATE_INJECT_CONCURRENT=before-rename are
// test-only fault hooks (inert unless set).
//
// CONCURRENCY POSTURE (review-20260704T093742Z W4): the CLI assumes a
// SINGLE-WRITER discipline — coordination is prompt-level (the orchestrator is
// the sole STATE writer under parallel dispatch; .aai/SUBAGENT_PROTOCOL.md
// sole-writer rule; RFC-0004 docs-lock is the heavyweight coordination layer).
// It takes NO lock; instead of silently letting the last rename win, the
// pre-rename content recheck above turns a detected lost-update race into a
// loud exit-1 refusal ("concurrent modification detected — retry").
//
// Normalization rules (documented per D2): multi-line/free-text values are
// written as `>-` block scalars at the existing 2-space-step indentation; a
// file that uses CRLF throughout keeps it, mixed line endings become LF;
// a field named by the command is created at
// the end of its block when missing; fields the command does not name are left
// untouched; a user-supplied plain-scalar value that YAML could misparse
// (`: `, leading `#`/`[`/`{`/quote, trailing colon, ` #`, leading/trailing
// space) is written single-quoted with `''` escaping — already-safe values stay
// unquoted so diffs remain minimal. Every STATE-mutating subcommand bumps the
// REAL top-level `updated_at_utc:`; `log-tick` never touches STATE.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { BLOCK_SCALAR_REST_RE, splitLines } from './lib/state-core.mjs';
// The block/line engine lives in lib/state-engine.mjs (CHANGE-0009 D5) so
// metrics-flush.mjs / orchestration-dispatch.mjs share ONE implementation;
// behavior here is byte-identical to the pre-extraction private functions
// (the state suite guards the refactor).
import {
  setEngineFailPrefix, engineFail, nowIso,
  loadState, writeState, bumpUpdatedAt,
  findBlock, editBlock, entryProblem, valueOver, fieldSpan, fieldRe, scalarLine, indentOf,
  yq, yamlQuoted, textFieldLines, listFieldLines,
  setField, nullFieldIfPresent, appendListItems, readScalar, unquoteScalar,
  lastImplementerModel, metricsEntrySpan, readVerdicts, formRefusal, worktreeDecision, REF_RE, SLUG_RE,
} from './lib/state-engine.mjs';
import { scopeListLines, scopePathProblem, scopeTextProblem } from './lib/review-scope.mjs';
// Single JS parser of the docs-audit.yaml guard dials (CHANGE-0009 D8).
import { readGuardConfig } from './lib/guard-config.mjs';
import { ROUND_CAP_EXIT, appendRoundReset, resetGate } from './round-budget.mjs';
// telemetry-fields-not-prose D2/D9: the SAME harness-detection function pair 1
// shipped — never re-derived here. state.mjs runs as a child of the
// orchestrating session, so it inherits that session's harness environment.
import { detectHarness, HARNESS_VALUES } from './lib/harness.mjs';
// spec-dispatch-state-sweep D5: the SAME usage_total_tokens=<N> marker parser
// sweep 1 already shipped — never a private copy (S3 seam).
import { extractUsageTotal } from './lib/usage-note.mjs';
// spec-recheck-verdict-binding D1 to D3: the check_binding block and its one writer below.
import { ROLE_KEYS, checkoutOf, gitHeadOf, planBindCheck } from './lib/check-binding.mjs';
// spec-flow-metrics-waits-stalls-ci D1: the one writer of the flow events.
import { appendFlowEvent, hitlTrigger, readFlowEvents, stallOpen } from './lib/flow-metrics.mjs';

setEngineFailPrefix('state');

// --- closed sets -------------------------------------------------------------

const FOCUS_TYPES = ['intake_change', 'intake_issue', 'intake_prd', 'intake_hotfix',
  'intake_research', 'intake_rfc', 'intake_release', 'technology_extraction', 'maintenance', 'none'];
// spec-dispatch-state-sweep D3: `closed` is the seventh, TERMINAL phase — no
// dispatch rule arm in orchestration-dispatch.mjs lists it, so a work item in
// phase `closed` is never re-offered to any role.
const PHASES = ['planning', 'preparation', 'implementation', 'validation', 'code_review', 'remediation', 'closed'];
const ITEM_STATUSES = ['planned', 'in_progress', 'blocked', 'done'];
const VALIDATION_STATUSES = ['pass', 'fail', 'not_run'];
const REVIEW_STATUSES = ['not_run', 'pass', 'fail', 'waived'];
// implementation-mode-choice: `direct` (implement + targeted regression tests,
// no RED/GREEN ceremony) and `untested` (implement only, NO tests) are the two
// cheap lanes surfaced to the user at intake. `untested` REQUIRES a --rationale
// (enforced in cmdSetStrategy) so the no-tests lane is always a deliberate,
// audited choice — never a silent downgrade of rigor. Legacy values unchanged.
const STRATEGIES = ['loop', 'tdd', 'hybrid', 'direct', 'untested', 'undecided'];
const RECOMMENDATIONS = ['not_needed', 'optional', 'recommended', 'required'];
const USER_DECISIONS = ['undecided', 'worktree', 'inline', 'waived'];
const TDD_STATUSES = ['IDLE', 'RED', 'GREEN', 'REFACTOR_COMPLETE'];
const ROLES = ['Planning', 'Implementation', 'TDD Implementation', 'Validation',
  'Code Review', 'Remediation', 'Orchestration', 'Metrics Flush'];
const BOOLS = ['true', 'false'];
const TICK_TYPES = ['tick', 'recovery'];
const MODES = ['single', 'parallel'];
const RESETTABLE_BLOCKS = ['last_validation', 'code_review'];
const BIND_ONS = ['dispatch', 'verdict'];
// telemetry-fields-not-prose D1/D2: append-run's five new fields. `none` is
// the recorded-absence value (distinct from the field being entirely absent),
// valid for every role; Validation/Code Review refuse its OMISSION (D2/D3).
// spec-model-effort-routing D-RECORD: append-run's requested-effort and
// effort-applied value sets (emitted only when the flag was passed).
// spec-effort-direct-append D1: `direct` = the role ran in the orchestrating
// session (no dispatch, no per-dispatch effort knob).
const EFFORT_LEVELS_RUN = ['low', 'medium', 'high'];
const EFFORT_APPLIED_VALUES = ['param', 'not_supported', 'overridden', 'direct'];
const VERDICT_VALUES = ['pass', 'fail', 'none'];
const VERDICT_REQUIRED_ROLES = ['Validation', 'Code Review'];

// REF_RE (display ids) and SLUG_RE live in lib/state-engine.mjs.
// CHANGE-0012 / spec-slug-refs-across-tooling D1: SLUG shape — aligned with the
// SPEC-0015 deriveSlug output (lowercase kebab, max 48 chars) plus an optional
// 4-char base36 collision suffix (53 total); min 3 as a typo guard. DISJOINT
// from REF_RE by construction (case), so no ref can match both.
// Review W1 (CHANGE-0012): bare YAML-1.1 boolean/null keywords that SLUG_RE
// would otherwise accept but YAML parsers silently re-type when unquoted.
const YAML_KEYWORD_SLUGS = new Set(['null', 'true', 'false', 'yes', 'off']);
const ISO_RE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?Z$/;
const FUTURE_SLACK_MS = 300 * 1000;

// dispatch-state-sweep D16 (Spec-AC-18): the subcommand main() is currently
// dispatching, so fail() can append that subcommand's usage line to EVERY
// refusal it raises without touching any of the many individual call sites.
// Null before a subcommand is known (e.g. "missing subcommand" itself), and
// for a subcommand outside CMD_USAGE (there is none — every CMD_FLAGS key has
// an entry), in which case fail() falls back to its pre-D16 shape unchanged.
let currentCmd = null;

function fail(msg, code = 2) {
  const usage = currentCmd !== null ? CMD_USAGE[currentCmd] : undefined;
  engineFail(usage ? `${msg}\nusage: ${usage}` : msg, code);   // prints `state: <msg>` (prefix set above)
}

// --- argv --------------------------------------------------------------------

// `clear` accumulates like evidence/report (review-20260707T081303Z W1):
// last-wins would silently DROP a whole clear instruction, the exact silent-drop
// class the W5 strict-flag hardening exists to prevent.
// `option` and `recommended` accumulate too: a repeated --recommended must be
// REFUSED (at most one recommended option), not silently last-wins.
const MULTI_FLAGS = new Set(['evidence', 'report', 'clear', 'option', 'recommended', 'scope_path']);

function parseArgs(argv) {
  const pos = [];
  const flags = {};
  for (let i = 0; i < argv.length; i += 1) {
    const tok = argv[i];
    if (tok.startsWith('--')) {
      const key = tok.slice(2).replace(/-/g, '_');
      let val = true;
      if (!BOOL_FLAGS.has(key) && i + 1 < argv.length && !argv[i + 1].startsWith('--')) val = argv[++i];
      if (MULTI_FLAGS.has(key)) {
        if (!Array.isArray(flags[key])) flags[key] = [];
        flags[key].push(val);
      } else {
        flags[key] = val;
      }
    } else {
      pos.push(tok);
    }
  }
  return { pos, flags };
}

// Strict per-subcommand flag sets (review-20260704T093742Z W5): a typoed flag
// (`--evidnce`) is the most likely LLM mistake — it must fail LOUD (exit 2)
// instead of silently dropping the data. Keys are underscore-normalized.
// dispatch-state-sweep D16 (Spec-AC-18): `help` joins the global flags so
// `<cmd> --help` is never rejected as an unknown flag by rejectUnknownFlags
// below — it is accepted for every subcommand without a per-subcommand entry.
const GLOBAL_FLAGS = ['state', 'ticks', 'help'];
const CMD_FLAGS = {
  'set-focus': ['type', 'ref', 'path', 'spec_path', 'clear'],
  'set-phase': ['ref', 'phase', 'status', 'path', 'spec_path'],
  'set-validation': ['status', 'ref', 'model', 'evidence', 'notes', 'clear', 'keep_verdict'],
  'set-code-review': ['status', 'required', 'scope', 'scope_path', 'base_ref', 'head_ref', 'report', 'notes', 'clear'],
  'set-strategy': ['selected', 'source', 'rationale', 'ref'],
  'set-worktree': ['recommendation', 'user_decision', 'base_ref', 'branch', 'path', 'inline_scope', 'rationale', 'ref', 'clear'],
  'set-tdd-cycle': ['status', 'test_id', 'spec_path', 'test_path', 'red', 'green', 'refactor'],
  'set-human-input': ['required', 'question', 'reason', 'option', 'recommended'],
  'append-run': ['ref', 'role', 'model', 'started', 'note', 'tokens_in', 'tokens_out', 'tdd_tests', 'prompt_hash',
    'harness', 'tokens_total', 'verdict', 'requested_model', 'actual_model',
    'requested_effort', 'effort_applied', 'cache_read', 'cache_creation'],
  'amend-run': ['ref', 'role', 'started', 'tokens_total'],
  'clear-focus': ['ref'],
  'log-tick': ['tick', 'role', 'scope', 'started', 'type', 'exit_code', 'mode', 'k', 'harness',
    'tokens_in', 'tokens_out', 'cache_read', 'cache_creation', 'cost', 'lingering_procs', 'free_memory',
    'focus_before', 'validation_before'],
  'reset-block': ['force'],
  'bind-check': ['on', 'role', 'ref'],
};

// dispatch-state-sweep D16 (Spec-AC-18): the positional arguments a
// subcommand takes, named — `reset-block <block> --force` is the exact
// refusal-omits-this shape measured (three flag-grammar misses in one tick,
// 2026-09-13). `reset-block` is the only subcommand with one; everything
// else operates purely on flags.
const CMD_POSITIONALS = {
  'reset-block': ['<block> [<block>]'],
};

// dispatch-state-sweep D16: per-flag rendering metadata — `required` (a bare,
// non---clear invocation cannot succeed without it), `enum` (the EXACT
// constant array the parser validates against, referenced directly so a
// change to that array changes this line with it — never a hand-copied list
// of values), and `bool` (a bare flag carrying no value, e.g. --force).
// Every flag named in CMD_FLAGS above must have an entry here; a subcommand
// missing from CMD_FLAGS cannot reach this table (rejectUnknownFlags gates on
// CMD_FLAGS first), which is what keeps the two from drifting apart.
const CMD_FLAG_META = {
  'set-focus': {
    type: { required: true, enum: FOCUS_TYPES },
    ref: { required: true },
    path: { required: true },
    spec_path: {},
    clear: {},
  },
  'set-phase': {
    ref: { required: true },
    phase: { required: true, enum: PHASES },
    status: { enum: ITEM_STATUSES },
    path: {},
    spec_path: {},
  },
  'set-validation': {
    status: { required: true, enum: VALIDATION_STATUSES },
    ref: {},
    model: {},
    evidence: {},
    notes: {},
    clear: {},
    keep_verdict: { bool: true },
  },
  'set-code-review': {
    status: { enum: REVIEW_STATUSES },
    required: { enum: BOOLS },
    scope: {},
    scope_path: {},
    base_ref: {},
    head_ref: {},
    report: {},
    notes: {},
    clear: {},
  },
  'set-strategy': {
    selected: { required: true, enum: STRATEGIES },
    source: {},
    rationale: {},
    ref: {},
  },
  'set-worktree': {
    recommendation: { enum: RECOMMENDATIONS },
    user_decision: { enum: USER_DECISIONS },
    base_ref: {},
    branch: {},
    path: {},
    inline_scope: {},
    rationale: {},
    ref: {},
    clear: {},
  },
  'set-tdd-cycle': {
    status: { required: true, enum: TDD_STATUSES },
    test_id: {},
    spec_path: {},
    test_path: {},
    red: {},
    green: {},
    refactor: {},
  },
  'set-human-input': {
    required: { required: true, enum: BOOLS },
    question: {},
    reason: {},
    option: {},
    recommended: {},
  },
  'append-run': {
    ref: { required: true },
    role: { required: true, enum: ROLES },
    model: { required: true },
    started: { required: true },
    note: {},
    tokens_in: {},
    tokens_out: {},
    tdd_tests: {},
    prompt_hash: {},
    harness: { enum: HARNESS_VALUES },
    tokens_total: {},
    verdict: { enum: VERDICT_VALUES },
    requested_model: {},
    actual_model: {},
    requested_effort: { enum: EFFORT_LEVELS_RUN },
    effort_applied: { enum: EFFORT_APPLIED_VALUES },
    cache_read: {},
    cache_creation: {},
  },
  'amend-run': {
    ref: { required: true },
    role: { required: true, enum: ROLES },
    started: { required: true },
    tokens_total: { required: true },
  },
  'clear-focus': {
    ref: { required: true },
  },
  'log-tick': {
    tick: { required: true },
    role: { required: true },
    scope: { required: true },
    started: { required: true },
    type: { enum: TICK_TYPES },
    exit_code: {},
    mode: { enum: MODES },
    k: {},
    harness: {},
    tokens_in: {},
    tokens_out: {},
    cache_read: {},
    cache_creation: {},
    cost: {},
    lingering_procs: {},
    free_memory: {},
    focus_before: {},
    validation_before: {},
  },
  'reset-block': {
    force: { bool: true },
  },
  'bind-check': {
    on: { required: true, enum: BIND_ONS },
    role: { required: true, enum: ROLE_KEYS },
    ref: { required: true },
  },
};

// Flags that carry no value: the word after one is never consumed.
const BOOL_FLAGS = new Set(Object.values(CMD_FLAG_META)
  .flatMap(flags => Object.keys(flags).filter(name => flags[name].bool)));

// One flag rendered from CMD_FLAG_META — `required` overrides the flag's own
// meta.required (needed below, where the SAME flag is required in one
// set-focus alternative and optional in another); `literal` overrides the
// value placeholder entirely (needed for `--type none`, one specific enum
// member rather than the whole closed set).
function renderFlag(cmd, name, { required, literal } = {}) {
  const meta = (CMD_FLAG_META[cmd] ?? {})[name] ?? {};
  const flagName = `--${name.replace(/_/g, '-')}`;
  const rendered = literal !== undefined ? `${flagName} ${literal}`
    : meta.bool ? flagName
      : meta.enum ? `${flagName} <${meta.enum.join('|')}>`
        : `${flagName} <value>`;
  const req = required !== undefined ? required : meta.required;
  return req ? rendered : `[${rendered}]`;
}

// dispatch-state-sweep D16: ONE usage line per subcommand, DERIVED from
// CMD_FLAGS/CMD_FLAG_META/CMD_POSITIONALS — never hand-typed separately, so
// it cannot drift from what parseArgs/rejectUnknownFlags actually accept
// (M21/M22 pin this: dropping a subcommand from the loop, or hardcoding one
// enum's rendering, must redden independently of the others).
function renderUsage(cmd) {
  if (cmd === 'set-focus') return renderSetFocusUsage();
  const parts = [`state.mjs ${cmd}`, ...(CMD_POSITIONALS[cmd] ?? [])];
  for (const name of CMD_FLAGS[cmd] ?? []) parts.push(renderFlag(cmd, name));
  parts.push('[--state <path>] [--ticks <path>]');
  return parts.join(' ');
}

// Round 6 (Codex P2, state.mjs:273): cmdSetFocus (above) does not treat
// --type/--ref/--path as independently required or optional — it accepts
// exactly THREE shapes: a bare `--clear <field>` with none of the other
// three; `--type none` with --ref/--path OPTIONAL; or a real retarget where
// --type, --ref AND --path are ALL required together. The generic single-
// line renderUsage shape above cannot say that truthfully (one fixed
// required/optional marking per flag, chosen for every call regardless of
// which shape is in play), so set-focus gets its own three-alternative
// rendering — every flag still DERIVED via renderFlag from CMD_FLAG_META,
// never a hand-typed enum or value placeholder.
function renderSetFocusUsage() {
  const cmd = 'set-focus';
  const tail = '[--state <path>] [--ticks <path>]';
  // set-focus's only clearable field is spec_path (CLEAR_FIELDS['set-focus'],
  // declared later in this file for reasons unrelated to usage rendering);
  // named directly here rather than forward-referencing a const that is not
  // yet initialized when CMD_USAGE below builds every subcommand's line.
  const clearAlt = `state.mjs ${cmd} --clear <spec_path> ${tail}`;
  const noneAlt = `state.mjs ${cmd} ${renderFlag(cmd, 'type', { required: true, literal: 'none' })} `
    + `${renderFlag(cmd, 'ref', { required: false })} ${renderFlag(cmd, 'path', { required: false })} `
    + `${renderFlag(cmd, 'spec_path', { required: false })} ${tail}`;
  const fullAlt = `state.mjs ${cmd} ${renderFlag(cmd, 'type', { required: true })} `
    + `${renderFlag(cmd, 'ref', { required: true })} ${renderFlag(cmd, 'path', { required: true })} `
    + `${renderFlag(cmd, 'spec_path', { required: false })} ${tail}`;
  return [clearAlt, noneAlt, fullAlt].join('\n  or: ');
}
const CMD_USAGE = Object.fromEntries(Object.keys(CMD_FLAGS).map(cmd => [cmd, renderUsage(cmd)]));

function rejectUnknownFlags(cmd, flags) {
  const allowed = CMD_FLAGS[cmd];
  if (!allowed) return;   // unknown subcommand fails on its own, later
  const ok = new Set([...GLOBAL_FLAGS, ...allowed]);
  for (const k of Object.keys(flags)) {
    if (!ok.has(k)) {
      fail(`${cmd}: unknown flag --${k.replace(/_/g, '-')} `
        + `(valid: ${allowed.map(a => `--${a.replace(/_/g, '-')}`).join(' ')} | global: --state --ticks)`);
    }
  }
}

function strFlag(flags, name, cmd, { required = false } = {}) {
  const key = name.replace(/-/g, '_');
  const v = flags[key];
  if (v === undefined) {
    if (required) fail(`${cmd}: missing required --${name}`);
    return undefined;
  }
  if (v === true) fail(`${cmd}: --${name} requires a value`);
  return String(v);
}

function enumFlag(flags, name, allowed, cmd, { required = false } = {}) {
  const v = strFlag(flags, name, cmd, { required });
  if (v === undefined) return undefined;
  if (!allowed.includes(v)) fail(`${cmd}: invalid --${name} "${v}" (allowed: ${allowed.join(' | ')})`);
  return v;
}

function intFlag(flags, name, cmd, { required = false, nonNegative = false } = {}) {
  const v = strFlag(flags, name, cmd, { required });
  if (v === undefined) return undefined;
  if (!/^-?\d+$/.test(v)) fail(`${cmd}: --${name} must be an integer (got "${v}")`);
  if (nonNegative && v.startsWith('-')) fail(`${cmd}: --${name} must not be negative (got "${v}")`);
  return Number(v);
}

// spec-model-effort-routing D-RECORD: --requested-effort, closed to the
// dispatch effort vocabulary; out-of-set exits 2 before any write.
function effortFlag(flags, name, cmd) {
  const v = strFlag(flags, name, cmd);
  if (v === undefined) return undefined;
  if (!EFFORT_LEVELS_RUN.includes(v)) fail(`${cmd}: invalid --${name} "${v}" (allowed: ${EFFORT_LEVELS_RUN.join(' | ')})`);
  return v;
}

function numFlag(flags, name, cmd) {
  const v = strFlag(flags, name, cmd);
  if (v === undefined) return undefined;
  if (!/^-?\d+(\.\d+)?$/.test(v)) fail(`${cmd}: --${name} must be a number (got "${v}")`);
  return Number(v);
}

function refFlag(flags, name, cmd, { required = false } = {}) {
  const v = strFlag(flags, name, cmd, { required });
  if (v === undefined) return undefined;
  // CHANGE-0012 D1/D5: closed set of two disjoint shapes; anything else fails
  // closed (exit 2, pre-write) with a usage message naming BOTH shapes.
  if (!REF_RE.test(v) && !SLUG_RE.test(v)) {
    fail(`${cmd}: --${name} "${v}" matches neither the display shape ^[A-Z]+-\\d+$ `
      + 'nor the slug shape ^(?=[a-z0-9-]{3,53}$)[a-z0-9]+(?:-[a-z0-9]+)*$');
  }
  // Review W1 (CHANGE-0012): a bare YAML-keyword slug (null/true/false/yes/no/
  // on/off) would be written unquoted and silently re-typed by YAML parsers
  // (ref_id: null -> None). Fail closed instead; deriveSlug never NEEDS these
  // as full slugs and longer slugs containing them (e.g. null-handling) pass.
  if (YAML_KEYWORD_SLUGS.has(v)) {
    fail(`${cmd}: --${name} "${v}" is a bare YAML keyword and would be re-typed `
      + 'when the state file is parsed; use a longer slug');
  }
  return v;
}

// 12-64 lowercase hex chars (prompt-hash-telemetry Spec-AC-02): the shortest
// grouping-safe prefix through the full sha256 digest. Bad shape -> usage
// error naming BOTH the flag and the hex rule, exit 2, no write.
const PROMPT_HASH_RE = /^[0-9a-f]{12,64}$/;
function hexFlag(flags, name, cmd, { required = false } = {}) {
  const v = strFlag(flags, name, cmd, { required });
  if (v === undefined) return undefined;
  if (!PROMPT_HASH_RE.test(v)) {
    fail(`${cmd}: --${name} "${v}" must be 12-64 lowercase hex characters`);
  }
  return v;
}

// --- R-GUARD S1 predicate (spec-dispatch-state-sweep D12) --------------------
//
// The guard's stated purpose is the honest/accidental subagent write to the
// SHIPPING STATE. Pre-D12 it refused on the marker ALONE, with no reference to
// WHICH file --state names — so every CORE suite fixture (built by mktemp
// OUTSIDE the repository; measured true for test-aai-check-state.sh,
// test-aai-docs-audit.sh, test-aai-hygiene-pack.sh) tripped it too, and 44
// call sites across two suites carry `env -u AAI_ROLE` purely to route around
// that over-broad refusal. D12 narrows the refusal to a decidable two-armed
// predicate over the RESOLVED --state path:
//
//   Arm A (own repo) — the resolved path is INSIDE the repository root of the
//   RUNNING script itself (this file's own `../..`). Every mktemp fixture
//   lives under $TMPDIR, always outside any repository root, so this arm
//   never fires on a fixture and always fires on the real
//   docs/ai/STATE.yaml — in the main checkout AND in every worktree, since
//   each has its own .aai/scripts/state.mjs and hence its own "own repo root".
//
//   Arm B (someone else's project) — the resolved path's final three path
//   segments are exactly docs/ai/STATE.yaml AND a sibling
//   <that other root>/.aai/scripts/state.mjs exists — i.e. it names some
//   OTHER AAI project's canonical STATE, not merely a fixture that happens to
//   sit under a docs/ai-shaped directory.
//
// Honesty, unchanged from the pre-D12 guard: this remains a guardrail against
// HABIT, not a security boundary (SPEC-0113). An agent that unsets or never
// inherits AAI_ROLE still defeats the whole guard. Arm B narrows the obvious
// bypass (pointing a copied script at a real project's STATE); it does not
// close it for a project that vendors .aai without state.mjs (R3).
//
// realpathDirTarget — resolve a path's CONTAINING DIRECTORY to its real
// (symlink-free) target before judging it (validation-round1 B1): a directory
// symlink defeats a spelling-only predicate (`ln -s <repo>/docs/ai
// <scratch>/fake/docs/ai` reads as an outside-root scratch path but the
// rename lands on the real file through the link). The LEAF need not exist
// (the create path for a fresh scratch fixture) — only its parent directory
// is realpath'd; a parent that does not exist yet cannot itself be a symlink
// into the repo, so it falls back to the plain resolved spelling.
function realpathDirTarget(resolved) {
  const dir = path.dirname(resolved);
  let realDir;
  try {
    realDir = fs.realpathSync(dir);
  } catch {
    return resolved;   // parent directory does not exist (yet) — nothing to resolve
  }
  return path.join(realDir, path.basename(resolved));
}

function isGuardedStatePath(statePath) {
  const resolved = realpathDirTarget(path.resolve(statePath));
  const ownRoot = fs.realpathSync(path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..'));
  const rel = path.relative(ownRoot, resolved);
  if (rel === '' || (!rel.startsWith(`..${path.sep}`) && rel !== '..' && !path.isAbsolute(rel))) {
    return true;   // Arm A
  }
  const segs = resolved.split(path.sep);
  if (segs.length >= 3 && segs.slice(-3).join('/') === 'docs/ai/STATE.yaml') {
    const otherRoot = path.dirname(path.dirname(path.dirname(resolved)));
    const otherScript = path.join(otherRoot, '.aai', 'scripts', 'state.mjs');
    if (otherRoot !== ownRoot && fs.existsSync(otherScript)) return true;   // Arm B
  }
  return false;
}

function isoFlag(flags, name, cmd, { required = false } = {}) {
  const v = strFlag(flags, name, cmd, { required });
  if (v === undefined) return undefined;
  if (!ISO_RE.test(v) || Number.isNaN(Date.parse(v))) {
    fail(`${cmd}: --${name} "${v}" is not an ISO-8601 UTC timestamp (YYYY-MM-DDTHH:MM:SSZ)`);
  }
  if (Date.parse(v) - Date.now() > FUTURE_SLACK_MS) {
    fail(`${cmd}: --${name} "${v}" is more than 300s in the future vs the system clock`);
  }
  return v;
}

// --- field clearing (SPEC-0014 F1 / D1-D2) ------------------------------------
//
// `--clear <field,field,...>` on set-worktree / set-code-review /
// set-validation / set-focus. Closed per-subcommand whitelists (field names as
// they appear in the YAML block, NOT flag names). Scalars/free-text clear to
// `field: null`, lists to `field: []`; a missing whitelisted field is created
// (setField's create-at-end normalization). Verdict/status/policy fields are
// excluded BY CONSTRUCTION — `status` refusals name reset-block (D6 guard
// ownership untouched). `flag` is the set-flag whose value would contradict
// clearing the same field in one invocation (exit 2 before any write).
const CLEAR_FIELDS = {
  'set-worktree': {
    branch: { kind: 'scalar', flag: 'branch' },
    path: { kind: 'scalar', flag: 'path' },
    base_ref: { kind: 'scalar', flag: 'base_ref' },
    inline_review_scope: { kind: 'scalar', flag: 'inline_scope' },
    rationale: { kind: 'scalar', flag: 'rationale' },
  },
  'set-code-review': {
    scope: { kind: 'scalar', flag: 'scope' },
    base_ref: { kind: 'scalar', flag: 'base_ref' },
    head_ref: { kind: 'scalar', flag: 'head_ref' },
    report_paths: { kind: 'list', flag: 'report' },
    notes: { kind: 'scalar', flag: 'notes' },
  },
  'set-validation': {
    ref_id: { kind: 'scalar', flag: 'ref' },
    evidence_paths: { kind: 'list', flag: 'evidence' },
    notes: { kind: 'scalar', flag: 'notes' },
  },
  'set-focus': {
    spec_path: { kind: 'scalar', flag: 'spec_path' },
  },
};

// Validate `--clear` for a subcommand: returns the (deduplicated) field list,
// or [] when the flag is absent. Every refusal exits 2 BEFORE any write.
function resolveClearList(cmd, flags) {
  if (flags.clear === undefined) return [];
  const spec = CLEAR_FIELDS[cmd];
  const valid = Object.keys(spec).join(' ');
  // `clear` is a MULTI_FLAG (W1): every occurrence accumulates; merge them into
  // one comma-list. Any valueless/blank occurrence is refused outright.
  const rawParts = Array.isArray(flags.clear) ? flags.clear : [flags.clear];
  if (rawParts.some(v => v === true || String(v).trim() === '')) {
    fail(`${cmd}: --clear requires a comma-separated field list (clearable: ${valid})`);
  }
  const fields = rawParts.join(',').split(',').map(s => s.trim()).filter(s => s !== '');
  if (fields.length === 0) {
    fail(`${cmd}: --clear requires a comma-separated field list (clearable: ${valid})`);
  }
  const seen = new Set();
  for (const f of fields) {
    // Own-property membership only (review-20260707T081303Z E1): plain spec[f]
    // let Object.prototype names (toString, __proto__, ...) pass the "closed"
    // whitelist and write junk keys into STATE with exit 0.
    const info = Object.hasOwn(spec, f) ? spec[f] : undefined;
    if (!info) {
      const hint = f === 'status' && (cmd === 'set-validation' || cmd === 'set-code-review')
        ? ' — a verdict status is guard-owned: use the sanctioned reset-block path instead'
        : '';
      fail(`${cmd}: --clear field "${f}" is not clearable (valid clearable set: ${valid})${hint}`);
    }
    if (flags[info.flag] !== undefined) {
      fail(`${cmd}: --clear ${f} contradicts --${info.flag.replace(/_/g, '-')} in the same invocation `
        + '— a field cannot be cleared and set at once');
    }
    seen.add(f);
  }
  return [...seen];
}

// Apply validated clears inside a block: scalar/free-text -> `field: null`,
// list -> `field: []`. Re-clearing an already-null/[] field is an idempotent
// field-level no-op (setField rewrites the identical line).
function applyClears(blockLines, cmd, fields) {
  const spec = CLEAR_FIELDS[cmd];
  for (const f of fields) {
    setField(blockLines, 2, f, [scalarLine(2, f, spec[f].kind === 'list' ? '[]' : 'null')]);
  }
  return blockLines;
}

// --- validator independence (CHANGE-0010 / spec-model-tiering-with-teeth D2/D3)

// Normalize a model id for the independence comparison: trim, lowercase, strip
// ONE trailing bracket suffix (`claude-opus-4-8[1m]` -> `claude-opus-4-8` — a
// context-window variant runs the same weights, hence the same blind spots).
// No family taxonomy: different weights are treated as independent by design.
function normalizeModelId(s) {
  return String(s).trim().toLowerCase().replace(/\[[^\]]*\]$/, '');
}

// Read the `independence:` guard dial from the committed guard-policy file
// sibling to the STATE file (D3: <dirname(statePath)>/docs-audit.yaml) via the
// SHARED reader lib/guard-config.mjs (CHANGE-0009 D8 — one JS parser, no fork).
// Default when the file, the key, or a valid value is absent: report-only
// (fail-open to warn — enforcement must not block single-model environments
// unless explicitly opted in). Invalid values warn on stderr (review W1).
function readIndependencePolicy(statePath) {
  const cfg = readGuardConfig(path.dirname(statePath), { warnPrefix: 'state' });
  return { policy: cfg.independence, cfgPath: cfg.cfgPath };
}

// --- subcommands ---------------------------------------------------------------

function cmdSetFocus(state, flags) {
  const clears = resolveClearList('set-focus', flags);
  // A pure `--clear` invocation needs no --type (SPEC-0014 D1); any set flag
  // re-engages the normal required-type contract.
  const clearOnly = clears.length > 0 && flags.type === undefined
    && flags.ref === undefined && flags.path === undefined && flags.spec_path === undefined;
  const type = clearOnly ? undefined : enumFlag(flags, 'type', FOCUS_TYPES, 'set-focus', { required: true });
  let ref = null;
  let p = null;
  if (type === 'none') {
    if (flags.ref !== undefined) ref = refFlag(flags, 'ref', 'set-focus');
    if (flags.path !== undefined) p = strFlag(flags, 'path', 'set-focus');
  } else if (type !== undefined) {
    ref = refFlag(flags, 'ref', 'set-focus', { required: true });
    p = strFlag(flags, 'path', 'set-focus', { required: true });
  }
  // Technology extraction runs beside a ride and never replaces it.
  const focused = focusRefOf(state.lines);
  if (type === 'technology_extraction' && focused && focused !== '~' && !['technology_extraction', 'none'].includes(readScalar(state.lines, 'current_focus', 'type'))) {
    fail(`set-focus: ${focused} is in focus and technology extraction does not take the focus from a ride — nothing written. `
      + `Leave the focus as it is and go on; only when ${focused} is no longer worked on, run set-focus --type none first`);
  }
  editBlock(state.lines, 'current_focus', bl => {
    applyClears(bl, 'set-focus', clears);
    if (type !== undefined) {
      setField(bl, 2, 'type', [scalarLine(2, 'type', type)]);
      setField(bl, 2, 'ref_id', [scalarLine(2, 'ref_id', ref ?? 'null')]);
      setField(bl, 2, 'primary_path', [scalarLine(2, 'primary_path', p === null ? 'null' : yq(p))]);
      // spec-dispatch-state-sweep D1: a `--type` call rewrites the WHOLE
      // current_focus block, spec_path included — `--spec-path` when
      // supplied, `null` otherwise. Previously spec_path was left UNTOUCHED
      // for a non-`none` retarget unless `--spec-path` was also passed, so a
      // retarget to a NEW ref/scope could leave the PREVIOUS scope's
      // spec_path standing — the defect this closes. `--type none` keeps its
      // own normalization (now just the general case: no --spec-path given).
      if (flags.spec_path !== undefined) {
        setField(bl, 2, 'spec_path', [scalarLine(2, 'spec_path', yq(strFlag(flags, 'spec-path', 'set-focus')))]);
      } else {
        setField(bl, 2, 'spec_path', [scalarLine(2, 'spec_path', 'null')]);
      }
    }
    return bl;
  });
  return type !== undefined
    ? `set-focus: type=${type} ref=${ref ?? 'null'}`
    : `set-focus: cleared ${clears.join(',')}`;
}

// The lines [start, end) of the work item of `ref` inside the active_work_items block, or null.
function workItem(bl, ref) {
  for (let i = 1; i < bl.length; i += 1) {
    if (!/^ {2}- /.test(bl[i])) continue;
    let end = bl.length;
    for (let j = i + 1; j < bl.length; j += 1) {
      if (/^ {2}- /.test(bl[j]) || (bl[j].trim() !== '' && indentOf(bl[j]) < 4)) { end = j; break; }
    }
    if (bl.slice(i, end).some(l => new RegExp(`^( {2}- | {4})ref_id: ${ref}$`).test(l))) return { start: i, end };
    i = end - 1;
  }
  return null;
}

// Replaces a field of a work item, or creates it. A field parked after a blank
// line is replaced in place; a new one goes inside the contiguous lines of the
// item (SPEC-0014 D3), spec_path directly after primary_path.
function setItemField(bl, item, name, value) {
  for (let i = item.start; i < item.end; i += 1) {
    if (new RegExp(`^( {4}| {2}- )${name}:(\\s|$)`).test(bl[i])) {
      bl[i] = `${bl[i].slice(0, 4)}${name}: ${value}`;
      return;
    }
  }
  let at = item.start + 1;
  while (at < item.end && bl[at].trim() !== '') at += 1;
  if (name === 'spec_path') {
    const primary = bl.slice(item.start, at).findIndex(l => /^( {4}| {2}- )primary_path:(\s|$)/.test(l));
    if (primary !== -1) at = item.start + primary + 1;
  }
  bl.splice(at, 0, `    ${name}: ${value}`);
  item.end += 1;
}

function cmdSetPhase(state, flags) {
  const ref = refFlag(flags, 'ref', 'set-phase', { required: true });
  const phase = enumFlag(flags, 'phase', PHASES, 'set-phase', { required: true });
  const status = enumFlag(flags, 'status', ITEM_STATUSES, 'set-phase');
  const p = strFlag(flags, 'path', 'set-phase');
  const sp = strFlag(flags, 'spec-path', 'set-phase');

  // allowInline: the empty inline list is converted to block form right below.
  editBlock(state.lines, 'active_work_items', bl => {
    // Inline empty list -> block form.
    if (/^active_work_items:\s*\[\]\s*$/.test(bl[0])) bl[0] = 'active_work_items:';
    const found = workItem(bl, ref);
    if (found === null) {
      // Upsert: append a new item at the end of the block.
      let at = bl.length;
      while (at > 1 && (bl[at - 1].trim() === '' || bl[at - 1].startsWith('#'))) at -= 1;
      const item = [`  - ref_id: ${ref}`, `    status: ${status ?? 'in_progress'}`, `    phase: ${phase}`];
      if (p !== undefined) item.push(`    primary_path: ${yq(p)}`);
      if (sp !== undefined) item.push(`    spec_path: ${yq(sp)}`);
      bl.splice(at, 0, ...item);
    } else {
      setItemField(bl, found, 'phase', phase);
      if (status !== undefined) setItemField(bl, found, 'status', status);
      if (p !== undefined) setItemField(bl, found, 'primary_path', yq(p));
      if (sp !== undefined) setItemField(bl, found, 'spec_path', yq(sp));
    }
    return bl;
  }, [], { allowInline: /^\[\]$/ });
  // spec-dispatch-state-sweep D1: `set-phase --spec-path` for the CURRENTLY
  // focused ref also refreshes current_focus.spec_path — the documented
  // two-call sequence (.aai/PLANNING.prompt.md step 12: set-focus then
  // set-phase --spec-path) ends in the same place set-focus alone would have,
  // now that set-focus itself nulls spec_path on every retarget (D1 above).
  // Never for a DIFFERENT ref (only "the focused ref"): a set-phase call for
  // some other in-flight item must not overwrite the current scope's own
  // spec_path.
  if (sp !== undefined && readScalar(state.lines, 'current_focus', 'ref_id') === ref) {
    editBlock(state.lines, 'current_focus', bl => {
      setField(bl, 2, 'spec_path', [scalarLine(2, 'spec_path', yq(sp))]);
      return bl;
    });
  }
  return `set-phase: ${ref} phase=${phase}${status ? ` status=${status}` : ''}`;
}

// spec-dispatch-state-sweep D3: `clear-focus --ref <REF>` — ONE atomic write
// (one writeState transaction; main() bumps updated_at_utc + writes once
// after this function returns) that nulls the WHOLE current_focus block and
// marks the named ref's own work item `phase: closed status: done`. REFUSES
// (exit 2, nothing written) when --ref does not equal the CURRENT
// current_focus.ref_id — this can never clear a focus the caller is not in
// (the shared-worktree hazard, P1 2026-09-06).
function cmdClearFocus(state, flags) {
  const ref = refFlag(flags, 'ref', 'clear-focus', { required: true });
  const current = readScalar(state.lines, 'current_focus', 'ref_id');
  if (current !== ref) {
    fail(`clear-focus: --ref "${ref}" does not match current_focus.ref_id `
      + `(${current === null ? 'null' : `"${current}"`}) — refusing to clear a focus this call is not in; nothing written`, 2);
  }
  editBlock(state.lines, 'current_focus', bl => {
    setField(bl, 2, 'type', [scalarLine(2, 'type', 'none')]);
    setField(bl, 2, 'ref_id', [scalarLine(2, 'ref_id', 'null')]);
    setField(bl, 2, 'primary_path', [scalarLine(2, 'primary_path', 'null')]);
    setField(bl, 2, 'spec_path', [scalarLine(2, 'spec_path', 'null')]);
    return bl;
  });
  // Only what the file has is edited: a block that is not there is not created.
  let closed = false;
  if (findBlock(state.lines, 'active_work_items')) {
    editBlock(state.lines, 'active_work_items', bl => {
      const item = workItem(bl, ref);
      if (item === null) return bl;
      setItemField(bl, item, 'phase', 'closed');
      setItemField(bl, item, 'status', 'done');
      closed = true;
      return bl;
    }, [], { allowInline: /^\[\]$/ });
  }
  // validation round 6 NB-5 (PR #382): the retired scope's provenance stamp
  // must not outlive the focus it names, or check-committed-scope
  // --from-state degrades on the next ride (S4 shape, fails closed).
  if (findBlock(state.lines, 'code_review')) {
    editBlock(state.lines, 'code_review', bl => nullFieldIfPresent(bl, 2, 'scope_ref_id'));
  }
  return `clear-focus: ${ref} cleared (current_focus nulled; `
    + `${closed ? 'work item phase=closed status=done' : `no work item ${ref} in active_work_items, so none was closed`})`;
}

// telemetry-fields-not-prose D7: stamp `validation: {status, at}` onto an
// ALREADY-EXISTING metrics.work_items[<ref>] entry. Never auto-inits a
// missing entry (M6) — a verdict for a ref with no recorded runs would mint a
// metrics entry the flush can then never flush ("no agent_runs recorded"),
// which is how strands are born; creating more of them to fix stranding
// would be self-defeating. `bl` is the full `metrics:` block's lines.
function stampPerRefValidation(bl, ref, status, atIso) {
  let wiIdx = -1;
  for (let i = 1; i < bl.length; i += 1) {
    if (/^ {2}work_items:\s*$/.test(bl[i])) { wiIdx = i; break; }
  }
  if (wiIdx === -1) return;   // no work_items block at all — nothing to stamp

  const blockEnd = () => {
    let at = bl.length;
    while (at > 1 && (bl[at - 1].trim() === '' || bl[at - 1].startsWith('#'))) at -= 1;
    return at;
  };

  let e0 = -1;
  let e1 = -1;
  for (let i = wiIdx + 1; i < bl.length; i += 1) {
    if (bl[i].trim() !== '' && !/^\s*#/.test(bl[i]) && indentOf(bl[i]) < 4) break;   // past work_items
    if (bl[i].trimEnd() === `    ${ref}:`) {
      e0 = i;
      e1 = blockEnd();
      for (let j = i + 1; j < bl.length; j += 1) {
        if (bl[j].trim() !== '' && !/^\s*#/.test(bl[j]) && indentOf(bl[j]) <= 4) { e1 = Math.min(e1, j); break; }
      }
      break;
    }
  }
  if (e0 === -1) return;   // D7: never auto-init a missing entry.

  let vIdx = -1;
  for (let i = e0 + 1; i < e1; i += 1) {
    if (/^ {6}validation:\s*$/.test(bl[i])) { vIdx = i; break; }
  }
  const freshLines = ['      validation:', scalarLine(8, 'status', status), scalarLine(8, 'at', atIso)];
  if (vIdx === -1) {
    bl.splice(e1, 0, ...freshLines);
    return;
  }
  let vEnd = vIdx + 1;
  while (vEnd < e1 && bl[vEnd].trim() !== '' && indentOf(bl[vEnd]) >= 8) vEnd += 1;
  bl.splice(vIdx, vEnd - vIdx, ...freshLines);
}

const MIXED_EOL_RE = /\r(?!\n)|(?<!\r)\n/;

// Loads STATE for a write; a file that uses CRLF throughout keeps it.
function loadForWrite(statePath) {
  const state = loadState(statePath);
  if (state.raw.includes('\r\n') && !MIXED_EOL_RE.test(state.raw)) state.eol = '\r\n';
  return state;
}

// Refuses, before any change, a write that could not leave every byte outside
// the named fields of `block` as it is.
function onlyEntries(state, cmd, block, names) {
  const b = findBlock(state.lines, block);
  for (const name of b ? names : []) {
    const p = entryProblem(state.lines.slice(b.start, b.end), 2, name);
    const key = state.lines.findIndex((l, i) => i > b.start && i < b.end && fieldRe(2, name).test(l));
    const over = p ? null : valueOver(state.lines, key === -1 ? b.end : key);
    if (over !== null) fail(`${cmd}: ${block}.${name} cannot be replaced safely: the value that starts on this line runs over it: ${JSON.stringify(over)} — nothing written; correct it by hand first`, 1);
    if (p) fail(`${cmd}: ${block}.${name} cannot be replaced safely: ${p.why}: ${JSON.stringify(p.lines)} — nothing written; correct these lines by hand first`, 1);
  }
  const { raw } = state;
  if (/\r/.test(raw)) {
    if (MIXED_EOL_RE.test(raw)) fail(`${cmd}: ${state.statePath} mixes line endings — nothing written; save it with one kind first`, 1);
  }
  if (!Buffer.from(raw, 'utf8').equals(fs.readFileSync(state.statePath))) {
    fail(`${cmd}: ${state.statePath} is not valid UTF-8 or changed meanwhile — nothing written`, 1);
  }
}

// The verdict this STATE holds for `ref`: last_validation, else the ride's own
// record that another ride's flush leaves behind. null when both are not_run or
// absent; a STATE in any other form than the tools write is refused whole.
function recordedVerdict(lines, ref, cmd) {
  const read = readVerdicts(lines, ref);
  if (read.line !== undefined) fail(`${cmd}: REFUSED — ${formRefusal(read)}; nothing written`, 1);
  if (read.last !== 'not_run') return `last_validation records ${read.last} for ${readScalar(lines, 'last_validation', 'ref_id') ?? 'no ride'}`;
  return read.own === null || read.own === 'not_run' ? null : `the record of ${ref} holds status: ${read.own}`;
}

function cmdSetValidation(state, flags) {
  const clears = resolveClearList('set-validation', flags);
  // `--clear` alone is a valid invocation (SPEC-0014 D1); --status stays
  // required otherwise. A clear-only call must NOT re-stamp run_at_utc — no
  // validation ran.
  const status = enumFlag(flags, 'status', VALIDATION_STATUSES, 'set-validation', { required: clears.length === 0 });
  const ref = strFlag(flags, 'ref', 'set-validation');
  const model = strFlag(flags, 'model', 'set-validation');
  const notes = strFlag(flags, 'notes', 'set-validation');
  const evidence = Array.isArray(flags.evidence) ? flags.evidence.map(String) : undefined;
  // Checked on the lines this call writes back, so a verdict recorded or a
  // focus moved meanwhile meets the concurrency check of the commit, never a
  // stale answer.
  if (flags.keep_verdict !== undefined) {
    const held = recordedVerdict(state.lines, ref ?? null, 'set-validation');
    if (held) fail(`set-validation: REFUSED (--keep-verdict) — ${held}; nothing written`, 1);
    const focus = readScalar(state.lines, 'current_focus', 'ref_id');
    if (focus !== ref) fail(`set-validation: REFUSED (--keep-verdict) — the ride in focus is ${focus ?? 'unset'}, not ${ref ?? 'named'}; nothing written`, 1);
    onlyEntries(state, 'set-validation', 'last_validation', []);   // line endings and encoding; the form is checked above
  }

  // Validator-independence check (CHANGE-0010 D2) — runs ONLY when a verdict
  // is being set (pass|fail); placed BEFORE editBlock so an enforce refusal
  // never touches the file. `--status not_run` and clear-only invocations
  // never trigger it. Skip paths never block honest work (info line, exit 0).
  if (status === 'pass' || status === 'fail') {
    const skip = reason => console.error(`state: set-validation: independence not checked: ${reason}`);
    if (model === undefined) {
      skip('--model not provided (pass the validator model id to enable the maker≠checker check)');
    } else {
      const checkRef = ref !== undefined ? ref : readScalar(state.lines, 'last_validation', 'ref_id');
      if (checkRef === null) {
        skip('no --ref given and last_validation.ref_id is null');
      } else {
        const impl = lastImplementerModel(state.lines, checkRef);
        if (impl === null) {
          skip(`no Implementation/TDD Implementation run with a model_id found under metrics.work_items[${checkRef}].agent_runs`);
        } else if (normalizeModelId(model) === normalizeModelId(impl)) {
          const { policy, cfgPath } = readIndependencePolicy(state.statePath);
          if (policy === 'enforce') {
            fail(`set-validation: REFUSED — independence violation: validator model "${model}" `
              + `equals implementer model "${impl}" for ${checkRef} (\`independence: enforce\` in ${cfgPath}); `
              + 'no write performed — set the verdict from a different model or dial the key to report-only', 1);
          }
          console.error(`state: set-validation: WARNING independence violation — validator model "${model}" `
            + `equals implementer model "${impl}" for ${checkRef}`);
        }
        // different normalized base ids: independent — silent pass.
      }
    }
  }

  editBlock(state.lines, 'last_validation', bl => {
    applyClears(bl, 'set-validation', clears);
    if (status !== undefined) {
      setField(bl, 2, 'status', [scalarLine(2, 'status', status)]);
      setField(bl, 2, 'run_at_utc', [scalarLine(2, 'run_at_utc', nowIso())]);   // self-stamped
    }
    if (ref !== undefined) setField(bl, 2, 'ref_id', [scalarLine(2, 'ref_id', yq(ref))]);
    if (evidence !== undefined) setField(bl, 2, 'evidence_paths', listFieldLines(2, 'evidence_paths', evidence));
    if (notes !== undefined) setField(bl, 2, 'notes', textFieldLines(2, 'notes', notes));
    return bl;
  });
  // D7: the per-ref stamp — ONLY when a status is actually being set and a
  // ref names which work item it belongs to; and ONLY when a `metrics:` block
  // already exists (never auto-created just to hold this stamp).
  if (status !== undefined && ref !== undefined && findBlock(state.lines, 'metrics')) {
    const stampAt = nowIso();
    editBlock(state.lines, 'metrics', bl => {
      stampPerRefValidation(bl, ref, status, stampAt);
      return bl;
    });
  }
  return status !== undefined
    ? `set-validation: status=${status} (run_at_utc self-stamped)`
    : `set-validation: cleared ${clears.join(',')}`;
}

// The checkout a STATE file belongs to: docs/ai/STATE.yaml sits two folders
// under its root; any other --state path belongs to the current directory.
function projectRootOf(statePath) {
  const dir = path.dirname(path.resolve(statePath));
  return dir.split(path.sep).slice(-2).join('/') === 'docs/ai' ? path.dirname(path.dirname(dir)) : process.cwd();
}

// Validates --scope-path before any write; undefined when the flag is absent.
function scopePathsFlag(flags, clears) {
  const paths = flags.scope_path;
  if (paths === undefined) return undefined;
  if (flags.scope !== undefined) fail('set-code-review: --scope-path and --scope are two forms of one field — give one');
  if (clears.includes('scope')) fail('set-code-review: --clear scope contradicts --scope-path in the same invocation');
  for (const p of paths) {
    const problem = p === true ? '--scope-path needs a path' : scopePathProblem(p);
    if (problem) fail(`set-code-review: ${problem} — nothing written`);
  }
  return paths;
}

function cmdSetCodeReview(state, flags) {
  const clears = resolveClearList('set-code-review', flags);
  const known = ['status', 'required', 'scope', 'scope_path', 'base_ref', 'head_ref', 'report', 'notes'];
  if (clears.length === 0 && !known.some(k => flags[k] !== undefined)) {
    fail('set-code-review: at least one of --status/--required/--scope/--scope-path/--base-ref/--head-ref/--report/--notes/--clear is required');
  }
  const status = enumFlag(flags, 'status', REVIEW_STATUSES, 'set-code-review');
  const required = enumFlag(flags, 'required', BOOLS, 'set-code-review');
  const scopePaths = scopePathsFlag(flags, clears);
  const scope = strFlag(flags, 'scope', 'set-code-review');
  if (scope !== undefined) {
    const problem = scopeTextProblem(scope, projectRootOf(state.statePath));
    if (problem) {
      fail(`set-code-review: --scope is ambiguous: ${problem} — nothing written. Name each path on its own: `
        + '--scope-path <path> [--scope-path <path>]...');
    }
  }
  const baseRef = strFlag(flags, 'base-ref', 'set-code-review');
  const headRef = strFlag(flags, 'head-ref', 'set-code-review');
  const notes = strFlag(flags, 'notes', 'set-code-review');
  const reports = Array.isArray(flags.report) ? flags.report.map(String) : undefined;
  if (scope !== undefined || scopePaths !== undefined) onlyEntries(state, 'set-code-review', 'code_review', ['scope', 'scope_ref_id']);
  else if (clears.includes('scope')) onlyEntries(state, 'set-code-review', 'code_review', ['scope']);
  editBlock(state.lines, 'code_review', bl => {
    applyClears(bl, 'set-code-review', clears);
    if (required !== undefined) setField(bl, 2, 'required', [scalarLine(2, 'required', required)]);
    if (status !== undefined) setField(bl, 2, 'status', [scalarLine(2, 'status', status)]);
    if (scope !== undefined || scopePaths !== undefined) {
      setField(bl, 2, 'scope', scopePaths !== undefined
        ? scopeListLines(2, 'scope', scopePaths)
        : textFieldLines(2, 'scope', scope));
      // NON-BLOCKING-A (review-telemetry-fields-not-prose-20260913T105322Z):
      // scope_ref_id is a PROVENANCE stamp on the scope, only ever written by
      // metrics-flush.mjs's applyPartialReset — this ride's own scope write
      // must refresh it too, or an OLDER flush's stamp outlives the scope it
      // named and check-committed-scope degrades a scope this ride just set
      // correctly. Refreshed to current_focus.ref_id (never left stale).
      const focusRef = readScalar(state.lines, 'current_focus', 'ref_id');
      setField(bl, 2, 'scope_ref_id', [scalarLine(2, 'scope_ref_id', focusRef === null ? 'null' : yq(focusRef))]);
    }
    if (baseRef !== undefined) setField(bl, 2, 'base_ref', [scalarLine(2, 'base_ref', yq(baseRef))]);
    if (headRef !== undefined) setField(bl, 2, 'head_ref', [scalarLine(2, 'head_ref', yq(headRef))]);
    if (reports !== undefined) appendListItems(bl, 2, 'report_paths', reports);
    if (notes !== undefined) setField(bl, 2, 'notes', textFieldLines(2, 'notes', notes));
    return bl;
  });
  return 'set-code-review: applied';
}

// The ride a recorded decision belongs to: --ref when given, else the focused
// ride. A malformed --ref, one that disagrees with the focus, or no ride at all, is refused.
function resolveRideRef(state, flags, cmd) {
  const explicitRef = refFlag(flags, 'ref', cmd);
  const focusRef = focusRefOf(state.lines) || null;
  if (explicitRef !== undefined && focusRef != null && explicitRef !== focusRef) {
    fail(`${cmd}: --ref ${explicitRef} disagrees with current_focus.ref_id ${focusRef}`);
  }
  const rideRef = explicitRef !== undefined ? explicitRef : focusRef;
  if (rideRef == null) {
    fail(`${cmd}: --ref is required when current_focus.ref_id is unset`);
  }
  return rideRef;
}

function cmdSetStrategy(state, flags) {
  const selected = enumFlag(flags, 'selected', STRATEGIES, 'set-strategy', { required: true });
  const source = strFlag(flags, 'source', 'set-strategy');
  const rationale = strFlag(flags, 'rationale', 'set-strategy');
  // implementation-mode-choice: the no-tests lane must record WHY (audit trail;
  // never a silent rigor downgrade). Reject pre-write so nothing is written.
  if (selected === 'untested' && (rationale === undefined || rationale.trim() === '')) {
    fail('set-strategy: --selected untested requires a non-empty --rationale (the no-tests lane must record why tests are skipped)');
  }
  const bindRef = resolveRideRef(state, flags, 'set-strategy');
  editBlock(state.lines, 'implementation_strategy', bl => {
    setField(bl, 2, 'selected', [scalarLine(2, 'selected', selected)]);
    if (source !== undefined) setField(bl, 2, 'source', [scalarLine(2, 'source', yq(source))]);
    if (rationale !== undefined) setField(bl, 2, 'rationale', textFieldLines(2, 'rationale', rationale));
    setField(bl, 2, 'ref_id', [scalarLine(2, 'ref_id', yq(bindRef))]);
    return bl;
  });
  return `set-strategy: selected=${selected}`;
}

// Nulls the branch, path and review scope of `ride` that this call does not
// name, and names them in one NOTE after the write.
function dropDecisionDetails(state, bl, ride, flags) {
  const valueOf = name => {
    const at = bl.findIndex((l, i) => i > 0 && fieldRe(2, name).test(l));
    if (at === -1) return null;
    const [first, ...more] = bl.slice(at, at + fieldSpan(bl, at, 2)).map(l => l.trim()).filter(l => l !== '');
    const inline = first.slice(name.length + 1).trim();
    const text = (BLOCK_SCALAR_REST_RE.test(inline) ? more : [inline, ...more]).join(' ');
    return ['', 'null'].includes(text) ? null : text;
  };
  const dropped = [];
  for (const [name, flag] of [['branch', 'branch'], ['path', 'path'], ['inline_review_scope', 'inline_scope']]) {
    const value = flags[flag] === undefined ? valueOf(name) : null;
    if (value === null) continue;
    dropped.push(`${name} ${value}`);
    nullFieldIfPresent(bl, 2, name);
  }
  if (dropped.length === 0) return;
  const base = flags.base_ref === undefined ? valueOf('base_ref') : null;
  state.postWriteWarnings = [`state: NOTE set-worktree: removed what the decision of ${ride} recorded: ${dropped.join('; ')}`
    + `${base === null ? '' : `. Kept base_ref ${base}; pass --base-ref if this ride has another base`}`];
}

function cmdSetWorktree(state, flags) {
  const clears = resolveClearList('set-worktree', flags);
  const known = ['recommendation', 'user_decision', 'base_ref', 'branch', 'path', 'inline_scope', 'rationale', 'ref'];
  if (clears.length === 0 && !known.some(k => flags[k] !== undefined)) {
    fail('set-worktree: at least one of --recommendation/--user-decision/--base-ref/--branch/--path/--inline-scope/--rationale/--clear is required');
  }
  const rec = enumFlag(flags, 'recommendation', RECOMMENDATIONS, 'set-worktree');
  const dec = enumFlag(flags, 'user-decision', USER_DECISIONS, 'set-worktree');
  const baseRef = strFlag(flags, 'base-ref', 'set-worktree');
  const branch = strFlag(flags, 'branch', 'set-worktree');
  const p = strFlag(flags, 'path', 'set-worktree');
  const inlineScope = strFlag(flags, 'inline-scope', 'set-worktree');
  const rationale = strFlag(flags, 'rationale', 'set-worktree');
  const decided = dec !== undefined && dec !== 'undecided';
  if (refFlag(flags, 'ref', 'set-worktree') !== undefined && !decided) {
    fail('set-worktree: --ref names the ride of a decision and needs --user-decision worktree | inline | waived');
  }
  const rideRef = decided ? resolveRideRef(state, flags, 'set-worktree') : null;
  // The recorded decision of another ride goes, and with it the details only a
  // decision writes. base_ref stays: Planning writes it for the new ride before
  // the decision, and STATE does not say whose it is.
  const recorded = worktreeDecision(state.lines).ref_id;
  const ride = rideRef ?? focusRefOf(state.lines);
  const foreign = dec !== undefined && ![null, '~'].includes(recorded) && ![null, '~'].includes(ride) && recorded !== ride;
  editBlock(state.lines, 'worktree', bl => {
    applyClears(bl, 'set-worktree', clears);
    if (foreign) dropDecisionDetails(state, bl, recorded, flags);
    if (rec !== undefined) setField(bl, 2, 'recommendation', [scalarLine(2, 'recommendation', rec)]);
    if (dec !== undefined) {
      setField(bl, 2, 'user_decision', [scalarLine(2, 'user_decision', dec)]);
      setField(bl, 2, 'ref_id', [scalarLine(2, 'ref_id', rideRef === null ? 'null' : yq(rideRef))]);
    }
    if (baseRef !== undefined) setField(bl, 2, 'base_ref', [scalarLine(2, 'base_ref', yq(baseRef))]);
    if (branch !== undefined) setField(bl, 2, 'branch', [scalarLine(2, 'branch', yq(branch))]);
    if (p !== undefined) setField(bl, 2, 'path', [scalarLine(2, 'path', yq(p))]);
    if (inlineScope !== undefined) setField(bl, 2, 'inline_review_scope', textFieldLines(2, 'inline_review_scope', inlineScope));
    if (rationale !== undefined) setField(bl, 2, 'rationale', textFieldLines(2, 'rationale', rationale));
    return bl;
  });
  return 'set-worktree: applied';
}

function cmdSetTddCycle(state, flags) {
  const status = enumFlag(flags, 'status', TDD_STATUSES, 'set-tdd-cycle', { required: true });
  const testId = strFlag(flags, 'test-id', 'set-tdd-cycle');
  const specPath = strFlag(flags, 'spec-path', 'set-tdd-cycle');
  const testPath = strFlag(flags, 'test-path', 'set-tdd-cycle');
  const red = strFlag(flags, 'red', 'set-tdd-cycle');
  const green = strFlag(flags, 'green', 'set-tdd-cycle');
  const refactor = strFlag(flags, 'refactor', 'set-tdd-cycle');

  editBlock(state.lines, 'tdd_cycle', bl => {
    if (status === 'IDLE') {
      // IDLE names ALL fields (the SKILL_TDD cycle-clean shape).
      return ['tdd_cycle:',
        '  status: IDLE',
        '  test_id: null',
        '  spec_path: null',
        '  test_path: null',
        '  evidence:',
        '    red: null',
        '    green: null',
        '    refactor: null',
        ...bl.filter(l => l.trim() === '').slice(0, 1)];
    }
    setField(bl, 2, 'status', [scalarLine(2, 'status', status)]);
    if (testId !== undefined) setField(bl, 2, 'test_id', [scalarLine(2, 'test_id', yq(testId))]);
    if (specPath !== undefined) setField(bl, 2, 'spec_path', [scalarLine(2, 'spec_path', yq(specPath))]);
    if (testPath !== undefined) setField(bl, 2, 'test_path', [scalarLine(2, 'test_path', yq(testPath))]);
    if (red !== undefined || green !== undefined || refactor !== undefined) {
      // Ensure the nested `evidence:` map exists, then set its sub-fields.
      let evIdx = -1;
      for (let i = 1; i < bl.length; i += 1) {
        if (fieldRe(2, 'evidence').test(bl[i])) { evIdx = i; break; }
      }
      if (evIdx === -1) {
        let at = bl.length;
        while (at > 1 && (bl[at - 1].trim() === '' || bl[at - 1].startsWith('#'))) at -= 1;
        bl.splice(at, 0, '  evidence:');
        evIdx = at;
      }
      const evEnd = () => {
        let e = evIdx + 1;
        while (e < bl.length && bl[e].trim() !== '' && indentOf(bl[e]) >= 4) e += 1;
        return e;
      };
      const setEv = (name, value) => {
        if (value === undefined) return;
        const re = fieldRe(4, name);
        for (let i = evIdx + 1; i < evEnd(); i += 1) {
          if (re.test(bl[i])) { bl[i] = scalarLine(4, name, yq(value)); return; }
        }
        bl.splice(evEnd(), 0, scalarLine(4, name, yq(value)));
      };
      setEv('red', red);
      setEv('green', green);
      setEv('refactor', refactor);
    }
    return bl;
  });
  return `set-tdd-cycle: status=${status}`;
}

// decision-menu-options-parser (CHANGE-0176): the options of a parked question
// are written as their OWN list, so no reader ever has to guess them out of the
// folded question text (two heuristic rounds failed in opposite directions).
const HUMAN_INPUT_OPTIONS_MAX = 10;
const HUMAN_INPUT_LABEL_MAX = 500;

// Validates --option/--recommended BEFORE any write (exit 2 on refusal) and
// returns the list to write, or null when the call carries no options.
function humanInputOptions(flags, required, question) {
  const labels = Array.isArray(flags.option) ? flags.option : [];
  const marks = Array.isArray(flags.recommended) ? flags.recommended : [];
  if (marks.length > 1) fail('set-human-input: --recommended given more than once — at most one option is recommended');
  if (labels.length === 0) {
    if (marks.length === 1) fail('set-human-input: --recommended needs at least one --option');
    return null;
  }
  if (question === undefined) fail('set-human-input: --option needs --question in the same call — options belong to the question they answer');
  if (required !== 'true') fail('set-human-input: --option needs --required true');
  if (labels.length > HUMAN_INPUT_OPTIONS_MAX) {
    fail(`set-human-input: ${labels.length} options given — at most ${HUMAN_INPUT_OPTIONS_MAX}`);
  }
  for (const label of labels) {
    if (typeof label !== 'string' || label.trim() === '') fail('set-human-input: --option needs a non-empty label');
    if (label.length > HUMAN_INPUT_LABEL_MAX) {
      fail(`set-human-input: an --option label is ${label.length} characters — at most ${HUMAN_INPUT_LABEL_MAX}`);
    }
    if (!label.isWellFormed()) fail('set-human-input: an --option label is not well-formed text (lone surrogate)');
  }
  if (new Set(labels).size !== labels.length) fail('set-human-input: two options share a label — each option needs its own');
  let recommended = 0;
  if (marks.length === 1) {
    const mark = String(marks[0]);
    if (!/^[1-9][0-9]*$/.test(mark) || Number(mark) > labels.length) {
      fail(`set-human-input: --recommended must be an option number from 1 to ${labels.length}, got ${JSON.stringify(marks[0])}`);
    }
    recommended = Number(mark);
  }
  return labels.map((label, index) => ({ label, recommended: index + 1 === recommended }));
}

function optionFieldLines(options) {
  const out = ['  options:'];
  for (const option of options) {
    out.push(`    - label: ${yamlQuoted(option.label)}`, `      recommended: ${option.recommended}`);
  }
  return out;
}

// Options belong to the question they answer: a new question without options,
// or an unblock, empties an existing list. An absent field stays absent, so a
// STATE that never carried options stays byte-identical.
function clearOptionsIfPresent(bl) {
  if (bl.some(line => fieldRe(2, 'options').test(line))) setField(bl, 2, 'options', [scalarLine(2, 'options', '[]')]);
}

// spec-flow-metrics-waits-stalls-ci D2: set by cmdSetHumanInput on a required
// transition; main() appends it beside the STATE file after the STATE write.
let pendingFlow = null;

function cmdSetHumanInput(state, flags) {
  const required = enumFlag(flags, 'required', BOOLS, 'set-human-input', { required: true });
  const question = strFlag(flags, 'question', 'set-human-input');
  const reason = strFlag(flags, 'reason', 'set-human-input');
  const options = humanInputOptions(flags, required, question);
  const before = readScalar(state.lines, 'human_input', 'required');
  if (before !== 'true' && required === 'true') pendingFlow = { event: 'hitl_raised', payload: { source: 'state', trigger: hitlTrigger(reason) } };
  if (before === 'true' && required === 'false') pendingFlow = { event: 'hitl_answered', payload: { source: 'state' } };
  if (pendingFlow !== null) {
    const focus = readScalar(state.lines, 'current_focus', 'ref_id');
    pendingFlow.ref = focus === null ? null : unquoteScalar(focus);
  }
  editBlock(state.lines, 'human_input', bl => {
    setField(bl, 2, 'required', [scalarLine(2, 'required', required)]);
    if (question !== undefined) setField(bl, 2, 'question', textFieldLines(2, 'question', question));
    if (reason !== undefined) setField(bl, 2, 'blocking_reason', textFieldLines(2, 'blocking_reason', reason));
    if (required === 'false' && question === undefined && reason === undefined) {
      // Unblock: clear the stale question/reason (documented normalization).
      nullFieldIfPresent(bl, 2, 'question');
      nullFieldIfPresent(bl, 2, 'blocking_reason');
    }
    if (options) setField(bl, 2, 'options', optionFieldLines(options));
    else if (question !== undefined || required === 'false') clearOptionsIfPresent(bl);
    return bl;
  });
  return options ? `set-human-input: required=${required} options=${options.length}` : `set-human-input: required=${required}`;
}

// The recorded run of `ref` that ended last: { role, ended_utc, ended }, or null.
function lastEndedRun(lines, ref) {
  const span = metricsEntrySpan(lines, ref);
  let last = null;
  let role = null;
  for (const l of span ? lines.slice(span.start, span.end) : []) {
    const m = /^ {8}(?:- | {2})(role|ended_utc): (.+)$/.exec(l);
    if (!m) continue;
    const value = unquoteScalar(m[2].trim());
    if (m[1] === 'role') role = value;
    else if (Date.parse(value) > (last?.ended ?? -Infinity)) last = { role, ended_utc: value, ended: Date.parse(value) };
  }
  return last;
}

function cmdAppendRun(state, flags) {
  const ref = refFlag(flags, 'ref', 'append-run', { required: true });
  const role = enumFlag(flags, 'role', ROLES, 'append-run', { required: true });
  const model = strFlag(flags, 'model', 'append-run', { required: true });
  const started = isoFlag(flags, 'started', 'append-run', { required: true });
  const note = strFlag(flags, 'note', 'append-run');
  const tokensIn = intFlag(flags, 'tokens-in', 'append-run');
  const tokensOut = intFlag(flags, 'tokens-out', 'append-run');
  const tddTests = intFlag(flags, 'tdd-tests', 'append-run');
  const promptHash = hexFlag(flags, 'prompt-hash', 'append-run');
  // telemetry-fields-not-prose D1/D2/D3: --harness given an out-of-set value
  // is a REFUSAL (enumFlag, exit 2, pre-write) — NOT a degrade to "unknown"
  // the way the ambient-env detectHarness ladder degrades (M3: this must stay
  // enumFlag, never strFlag, or the bogus-value arm stops exiting 2).
  const harnessFlag = enumFlag(flags, 'harness', HARNESS_VALUES, 'append-run');
  const tokensTotal = intFlag(flags, 'tokens-total', 'append-run');
  const verdictFlag = enumFlag(flags, 'verdict', VERDICT_VALUES, 'append-run');
  const requestedModel = strFlag(flags, 'requested-model', 'append-run');
  const actualModel = strFlag(flags, 'actual-model', 'append-run');
  const requestedEffort = effortFlag(flags, 'requested-effort', 'append-run');
  const effortApplied = enumFlag(flags, 'effort-applied', EFFORT_APPLIED_VALUES, 'append-run');
  const cacheReadRun = intFlag(flags, 'cache-read', 'append-run', { nonNegative: true });
  const cacheCreationRun = intFlag(flags, 'cache-creation', 'append-run', { nonNegative: true });

  // D2/D3: Validation and Code Review REFUSE an absent --verdict — exit 2,
  // BEFORE any write (checked here, ahead of editBlock, so the byte-identity
  // guarantee holds even if the refusal moved — see M5, which moves this
  // check AFTER editBlock to prove the ordering matters). Role matching is
  // exact-set membership over the closed ROLES enum (no prefix normalizer
  // needed — enumFlag above already closes the spelling space).
  if (VERDICT_REQUIRED_ROLES.includes(role) && verdictFlag === undefined) {
    fail(`append-run: --verdict is required when --role is "${role}" `
      + `(pass|fail|none) — a missing verdict must never be indistinguishable from a passing one`);
  }

  // D1 emission rule: `harness` and `verdict` are ALWAYS emitted (both carry
  // defaults); `tokens_total`/`requested_model`/`actual_model` are emitted
  // ONLY when the flag was passed — an absent key must stay distinguishable
  // from a recorded absence.
  const harnessValue = harnessFlag !== undefined ? harnessFlag : detectHarness(process.env);
  const verdictValue = verdictFlag !== undefined ? verdictFlag : 'none';

  // spec-dispatch-state-sweep D5: a costless run is FLAGGED at append time,
  // never silently free. `usage_basis` is derived — never a caller-supplied
  // value — so it cannot drift from the actual source of the number: `field`
  // when --tokens-total was given, `note` when a well-formed
  // usage_total_tokens=<N> marker was found in --note (parsed by the SAME
  // lib/usage-note.mjs sweep 1 shipped, never a private copy), `absent`
  // otherwise. On `absent` this still WRITES (exit stays 0 — the record of a
  // run that happened is worth more than refusing it, D5) and prints exactly
  // ONE stderr line naming the ref, the role, and the two ways to supply the
  // number, AFTER the successful write (main() drains state.postWriteWarnings).
  const last = lastEndedRun(state.lines, ref);
  const usageBasis = tokensTotal !== undefined
    ? 'field'
    : (extractUsageTotal(note) !== null ? 'note' : 'absent');

  const ended = nowIso();   // SELF-STAMPED from the system clock
  const duration = Math.max(0, Math.round((Date.parse(ended) - Date.parse(started)) / 1000));

  const runLines = [`        - role: ${role}`, `          model_id: ${yq(model)}`];
  // An empty note is no note.
  if (note !== undefined && note.trim() !== '') runLines.push(...textFieldLines(10, 'note', note));
  runLines.push(
    `          started_utc: ${started}`,
    `          ended_utc: ${ended}`,
    `          duration_seconds: ${duration}`,
    `          tokens_in: ${tokensIn ?? 'null'}`,
    `          tokens_out: ${tokensOut ?? 'null'}`,
    '          cost_usd: null',
  );
  if (tddTests !== undefined) runLines.push(`          tdd_tests: ${tddTests}`);
  if (promptHash !== undefined) runLines.push(`          prompt_hash: ${promptHash}`);
  // telemetry-fields-not-prose D1: five discrete pushes (M1 deletes ONE field
  // at a time in turn) — harness/verdict always emitted, the rest conditional.
  runLines.push(`          harness: ${harnessValue}`);
  if (tokensTotal !== undefined) runLines.push(`          tokens_total: ${tokensTotal}`);
  runLines.push(`          verdict: ${verdictValue}`);
  if (requestedModel !== undefined) runLines.push(`          requested_model: ${yq(requestedModel)}`);
  if (actualModel !== undefined) runLines.push(`          actual_model: ${yq(actualModel)}`);
  if (requestedEffort !== undefined) runLines.push(`          requested_effort: ${requestedEffort}`);
  if (effortApplied !== undefined) runLines.push(`          effort_applied: ${effortApplied}`);
  if (cacheReadRun !== undefined) runLines.push(`          cache_read_tokens: ${cacheReadRun}`);
  if (cacheCreationRun !== undefined) runLines.push(`          cache_creation_tokens: ${cacheCreationRun}`);
  runLines.push(`          usage_basis: ${usageBasis}`);   // D5: always emitted, derived, never hardcoded

  editBlock(state.lines, 'metrics', bl => {
    // Ensure `  work_items:` exists directly under metrics.
    let wiIdx = -1;
    for (let i = 1; i < bl.length; i += 1) {
      if (/^ {2}work_items:\s*$/.test(bl[i])) { wiIdx = i; break; }
      if (/^ {2}work_items:\s*\[\]\s*$/.test(bl[i])) { bl[i] = '  work_items:'; wiIdx = i; break; }
    }
    if (wiIdx === -1) { bl.splice(1, 0, '  work_items:'); wiIdx = 1; }

    // End of the meaningful block content (before trailing blank/comment lines).
    const blockEnd = () => {
      let at = bl.length;
      while (at > 1 && (bl[at - 1].trim() === '' || bl[at - 1].startsWith('#'))) at -= 1;
      return at;
    };

    // Locate the ref entry `    REF:`.
    let e0 = -1;
    let e1 = -1;
    for (let i = wiIdx + 1; i < bl.length; i += 1) {
      if (new RegExp(`^ {4}${ref}:\\s*$`).test(bl[i])) {
        e0 = i;
        e1 = blockEnd();
        for (let j = i + 1; j < bl.length; j += 1) {
          if (/^ {4}[\w-]+:\s*$/.test(bl[j]) || (bl[j].trim() !== '' && indentOf(bl[j]) < 4)) { e1 = Math.min(e1, j); break; }
        }
        break;
      }
    }
    if (e0 === -1) {
      // AUTO-INIT a missing metrics.work_items.<ref> entry (D1).
      const at = blockEnd();
      bl.splice(at, 0,
        `    ${ref}:`,
        '      human_time_minutes:',
        '        intake: null',
        '        reviews: null',
        '      agent_runs:',
        ...runLines);
      return bl;
    }

    // Locate agent_runs within the entry.
    let arIdx = -1;
    for (let i = e0 + 1; i < e1; i += 1) {
      if (/^ {6}agent_runs:\s*$/.test(bl[i])) { arIdx = i; break; }
      if (/^ {6}agent_runs:\s*\[\]\s*$/.test(bl[i])) {
        // Convert the inline auto-init form to block form WITHOUT duplicating
        // the nested key (ISSUE-0004 / Codex P2 shape).
        bl[i] = '      agent_runs:';
        arIdx = i;
        break;
      }
      if (/^ {6}agent_runs:\s*\S/.test(bl[i])) {
        fail(`append-run: unsupported non-empty inline agent_runs for ${ref} — convert to block form first`);
      }
    }
    if (arIdx === -1) {
      bl.splice(e1, 0, '      agent_runs:', ...runLines);
      return bl;
    }
    // Insert after the last line of the agent_runs field content.
    let ins = arIdx + 1;
    while (ins < e1 && bl[ins].trim() !== '' && indentOf(bl[ins]) >= 8) ins += 1;
    bl.splice(ins, 0, ...runLines);
    return bl;
  }, ['  work_items:']);
  // Token-capture teeth (CHANGE-0010 D5): warn — never block — when usage was
  // not recorded. Printed by main() AFTER the successful atomic write.
  state.postWriteWarnings = state.postWriteWarnings ?? [];
  if (tokensIn === undefined || tokensOut === undefined) {
    state.postWriteWarnings.push(
      `state: append-run: WARNING tokens_in/tokens_out null for ${ref} role=${role} — cost_usd cannot `
      + 'be computed at flush; pass --tokens-in/--tokens-out when the platform exposes usage',
    );
  }
  // Not refused: roles run side by side, and runs are recorded late.
  if (last !== null && Date.parse(started) < last.ended) {
    state.postWriteWarnings.push(
      `state: append-run: WARNING --started ${started} is before the ${last.role} run of ${ref} ended (${last.ended_utc}) — right when `
      + `the two ran side by side or that run was recorded late, otherwise the start is wrong. The record stays as written (duration_seconds ${duration}); `
      + 'pass the time noted when the role started',
    );
  }
  // spec-dispatch-state-sweep D5: exactly ONE stderr line on the `absent`
  // basis, naming the ref, the role, and the two ways to supply the number.
  if (usageBasis === 'absent') {
    state.postWriteWarnings.push(
      `state: append-run: WARNING usage_basis absent for ${ref} role=${role} — pass --tokens-total, `
      + 'or embed a usage_total_tokens=<N> marker in --note, so the run is not counted as costless',
    );
  }
  return `append-run: ${ref} role=${role} duration_seconds=${duration} (ended_utc self-stamped ${ended})`;
}

// spec-dispatch-state-sweep D6: `amend-run` fills a usage_basis hole ONCE and
// never rewrites a recorded number. `bl` is the full `metrics:` block's
// lines. Every arm is fail-closed: on ANY ambiguity (zero matches, more than
// one match, an already-numeric tokens_total) this calls fail() DIRECTLY,
// which exits the process before editBlock's splice ever runs and before
// main() reaches writeState — so "exit 2, nothing written" holds by
// construction, not by a separate byte-identity check.
function amendAgentRun(bl, ref, role, started, tokensTotal) {
  let wiIdx = -1;
  for (let i = 1; i < bl.length; i += 1) {
    if (/^ {2}work_items:\s*$/.test(bl[i])) { wiIdx = i; break; }
  }
  const blockEnd = () => {
    let at = bl.length;
    while (at > 1 && (bl[at - 1].trim() === '' || bl[at - 1].startsWith('#'))) at -= 1;
    return at;
  };

  let e0 = -1;
  let e1 = -1;
  if (wiIdx !== -1) {
    for (let i = wiIdx + 1; i < bl.length; i += 1) {
      if (new RegExp(`^ {4}${ref}:\\s*$`).test(bl[i])) {
        e0 = i;
        e1 = blockEnd();
        for (let j = i + 1; j < bl.length; j += 1) {
          if (/^ {4}[\w-]+:\s*$/.test(bl[j]) || (bl[j].trim() !== '' && indentOf(bl[j]) < 4)) { e1 = Math.min(e1, j); break; }
        }
        break;
      }
    }
  }

  let arIdx = -1;
  if (e0 !== -1) {
    for (let i = e0 + 1; i < e1; i += 1) {
      if (/^ {6}agent_runs:\s*$/.test(bl[i])) { arIdx = i; break; }
    }
  }

  // Walk every run item (`        - role:` at 8-space indent) inside
  // agent_runs, collecting every one whose role AND started_utc both match.
  const matches = [];
  if (arIdx !== -1) {
    let arEnd = e1;
    for (let i = arIdx + 1; i < e1; i += 1) {
      if (/^ {6}[\w-]+:\s*$/.test(bl[i]) || (bl[i].trim() !== '' && indentOf(bl[i]) < 8)) { arEnd = i; break; }
    }
    for (let i = arIdx + 1; i < arEnd; i += 1) {
      const m = /^ {8}- role: (.+)$/.exec(bl[i]);
      if (!m) continue;
      let itemEnd = arEnd;
      for (let j = i + 1; j < arEnd; j += 1) {
        if (/^ {8}- /.test(bl[j])) { itemEnd = j; break; }
      }
      let itemStarted = null;
      let tokensLine = -1;
      let usageBasisLine = -1;
      for (let j = i; j < itemEnd; j += 1) {
        const sm = /^ {10}started_utc: (.+)$/.exec(bl[j]);
        if (sm) itemStarted = unquoteScalar(sm[1]);
        if (/^ {10}tokens_total:\s*.+$/.test(bl[j])) tokensLine = j;
        if (/^ {10}usage_basis:\s*.+$/.test(bl[j])) usageBasisLine = j;
      }
      if (unquoteScalar(m[1]) === role && itemStarted === started) {
        matches.push({ start: i, end: itemEnd, tokensLine, usageBasisLine });
      }
      i = itemEnd - 1;
    }
  }

  if (matches.length !== 1) {
    fail(`amend-run: expected exactly 1 matching agent_runs entry for ref=${ref} role="${role}" `
      + `started=${started}, found ${matches.length} — nothing written`);
  }
  const match = matches[0];
  if (match.tokensLine !== -1) {
    const val = bl[match.tokensLine].slice(bl[match.tokensLine].indexOf(':') + 1).trim();
    if (/^-?\d+$/.test(val)) {
      fail(`amend-run: refused — the matched run's tokens_total is already ${val} (a NUMBER); `
        + 'a recorded number is history, only a null/absent hole is amendable — nothing written');
    }
  }
  // Round 6 (Codex P2, fu-amend-run-overwrite-note-basis-number): a NUMBER
  // already recorded is not only the tokens_total FIELD — a run appended
  // with a well-formed `usage_total_tokens=<N>` --note marker carries its
  // number as usage_basis: note with tokens_total absent (D5's own emission
  // rule), and the check above never sees it. "fills a hole once, never
  // rewrites a number" must cover that shape too, or amend-run silently
  // overrides the note's number, flips usage_basis to field, and leaves the
  // now-contradicting note text standing on the same record.
  if (match.usageBasisLine !== -1) {
    const basisVal = bl[match.usageBasisLine].slice(bl[match.usageBasisLine].indexOf(':') + 1).trim();
    if (basisVal === 'note') {
      fail('amend-run: refused — the matched run\'s usage_basis is already "note" (usage came from the '
        + '--note marker); filling is for an absent usage hole only, not for overriding a note-derived '
        + 'number — nothing written');
    }
  }

  // Mutate in place, END of item first, so earlier indices stay valid.
  let end = match.end;
  const stampLine = `          amended_at_utc: ${nowIso()}`;
  if (match.usageBasisLine !== -1) {
    bl[match.usageBasisLine] = '          usage_basis: field';
  } else {
    bl.splice(end, 0, '          usage_basis: field');
    end += 1;
  }
  if (match.tokensLine !== -1) {
    bl[match.tokensLine] = `          tokens_total: ${tokensTotal}`;
  } else {
    bl.splice(end, 0, `          tokens_total: ${tokensTotal}`);
    end += 1;
  }
  bl.splice(end, 0, stampLine);
}

function cmdAmendRun(state, flags) {
  const ref = refFlag(flags, 'ref', 'amend-run', { required: true });
  const role = enumFlag(flags, 'role', ROLES, 'amend-run', { required: true });
  const started = isoFlag(flags, 'started', 'amend-run', { required: true });
  const tokensTotal = intFlag(flags, 'tokens-total', 'amend-run', { required: true });

  if (!findBlock(state.lines, 'metrics')) {
    fail(`amend-run: STATE has no top-level "metrics" block — 0 matching agent_runs entries for ref=${ref} `
      + `role="${role}" started=${started} — nothing written`);
  }
  editBlock(state.lines, 'metrics', bl => {
    amendAgentRun(bl, ref, role, started, tokensTotal);
    return bl;
  });
  return `amend-run: ${ref} role=${role} started=${started} tokens_total=${tokensTotal} (usage_basis -> field)`;
}

// Set by cmdResetBlock once the cap gate passed; main() writes the round_reset line after the STATE write.
let pendingRound = null;

// Every named block is checked first (D-JOINT): a refusal on any block refuses the whole call.
function checkResetBlock(state, block, force) {
  if (!RESETTABLE_BLOCKS.includes(block)) {
    fail(`reset-block: unknown block "${block}" (allowed: ${RESETTABLE_BLOCKS.join(' | ')})`);
  }
  const b = findBlock(state.lines, block);
  if (!b) fail(`reset-block: STATE has no top-level "${block}" block`);
  const current = readScalar(state.lines, block, 'status');
  if (current === null) fail(`reset-block: "${block}" has no status field to reset`);
  if (current === 'not_run') return { block, current, noop: true };
  let refusedBlock = null;
  if ((current === 'pass' || current === 'waived') && !force) {
    refusedBlock = `reset-block: REFUSED — ${block}.status is "${current}" (not fail); a passing/waived verdict `
      + 'must not be clobbered by remediation. Use --force only with an explicit human decision.';
  } else if (current !== 'fail' && !force && !['pass', 'waived'].includes(current)) {
    refusedBlock = `reset-block: unexpected ${block}.status "${current}" — repair STATE first`;
  }
  if (refusedBlock) fail(refusedBlock);
  return { block, current, noop: false };
}

function cmdResetBlock(state, pos, flags, statePath) {
  const names = pos.slice(1);
  if (names.length === 0) fail('reset-block: missing block name (last_validation | code_review)');
  if (names.length > 2) fail(`reset-block: at most two block names, got ${names.length}`);
  if (names.length === 2 && names[0] === names[1]) fail(`reset-block: block "${names[0]}" named twice`);
  const force = flags.force === true;
  const checks = names.map(name => checkResetBlock(state, name, force));
  const changed = checks.filter(c => !c.noop);
  if (changed.length === 0) {
    // Idempotent no-op: NO file write (D6).
    for (const c of checks) console.log(`state: reset-block ${c.block}: already not_run — no-op (file not rewritten)`);
    process.exit(0);
  }
  // Round cap (spec-factory-round-cap D-CAP): a reset that would change a block is one counted round; a
  // joint call is ONE round (D-JOINT). The gate reads the EVENTS beside the STATE file and refuses BEFORE any
  // edit: no STATE, no EVENTS write.
  const roundRef = readScalar(state.lines, 'current_focus', 'ref_id');
  if (roundRef !== null && roundRef !== 'null') {
    const gate = resetGate(path.join(path.dirname(statePath), 'EVENTS.jsonl'), roundRef);
    if (gate.refused) {
      console.error(gate.message);
      process.exit(ROUND_CAP_EXIT);
    }
    pendingRound = { ref: roundRef, payloads: changed.map(c => ({ block: c.block, from: c.current, forced: force })) };
  } else {
    console.error('state: NOTE reset-block: no current_focus.ref_id; the round cap gate and the round_reset event are skipped');
  }
  for (const c of changed) applyBlockReset(state, c.block);
  return changed.map(c => `reset-block: ${c.block} ${c.current} -> not_run (${statePath})`).join('\nstate: ');
}

function applyBlockReset(state, block) {
  editBlock(state.lines, block, bl => {
    setField(bl, 2, 'status', [scalarLine(2, 'status', 'not_run')]);
    if (block === 'last_validation') {
      // Append the reset marker to notes; prior run_at_utc/evidence_paths stay
      // as audit history (D6).
      const marker = `reset by remediation ${nowIso()}; pending independent re-validation`;
      const re = fieldRe(2, 'notes');
      let idx = -1;
      for (let i = 1; i < bl.length; i += 1) {
        if (re.test(bl[i])) { idx = i; break; }
      }
      if (idx === -1) {
        setField(bl, 2, 'notes', textFieldLines(2, 'notes', marker));
      } else {
        const rest = bl[idx].slice(bl[idx].indexOf(':') + 1).trim();
        const n = fieldSpan(bl, idx, 2);
        if (BLOCK_SCALAR_REST_RE.test(rest)) {
          // ANY block-scalar header (`>-`, `|-`, `|+`, `>`, `|2`, ...): append
          // the marker INSIDE the scalar at the existing content indentation —
          // prior note lines are audit history and must survive (D6; review W1).
          const contentIndent = n > 1 ? indentOf(bl[idx + 1]) : 4;
          bl.splice(idx + n, 0, `${' '.repeat(contentIndent)}${marker}`);
        } else if (rest === 'null' || rest === '') {
          bl.splice(idx, n, ...textFieldLines(2, 'notes', marker));
        } else {
          bl.splice(idx, n, '  notes: >-', `    ${rest}`, `    ${marker}`);
        }
      }
    } else if (block === 'code_review') {
      // NON-BLOCKING-A (review-telemetry-fields-not-prose-20260913T105322Z):
      // a code_review reset invalidates the scope's provenance too — clear
      // scope_ref_id only when present, same idiom as current_focus.spec_path
      // in applyFullReset (metrics-flush.mjs), so a stale stamp from BEFORE
      // this reset can never be read as naming the NEXT ride's scope.
      nullFieldIfPresent(bl, 2, 'scope_ref_id');
    }
    return bl;
  });
}

function cmdLogTick(state, flags, ticksPath) {
  const tick = intFlag(flags, 'tick', 'log-tick', { required: true });
  const role = strFlag(flags, 'role', 'log-tick', { required: true });
  const scope = strFlag(flags, 'scope', 'log-tick', { required: true });
  const started = isoFlag(flags, 'started', 'log-tick', { required: true });
  const type = enumFlag(flags, 'type', TICK_TYPES, 'log-tick') ?? 'tick';
  const exitCode = intFlag(flags, 'exit-code', 'log-tick') ?? 0;
  const mode = enumFlag(flags, 'mode', MODES, 'log-tick');
  const k = intFlag(flags, 'k', 'log-tick');
  const harness = strFlag(flags, 'harness', 'log-tick');
  const tokensIn = intFlag(flags, 'tokens-in', 'log-tick');
  const tokensOut = intFlag(flags, 'tokens-out', 'log-tick');
  const cacheRead = intFlag(flags, 'cache-read', 'log-tick', { nonNegative: true });
  const cacheCreation = intFlag(flags, 'cache-creation', 'log-tick', { nonNegative: true });
  const cost = numFlag(flags, 'cost', 'log-tick');
  const lingering = intFlag(flags, 'lingering-procs', 'log-tick');
  const freeMemory = strFlag(flags, 'free-memory', 'log-tick');

  // "after" values default to the CURRENT STATE.yaml values; "before" values are
  // supplied by the caller (default: same as after / unchanged) — D7.
  const focusNow = readScalar(state.lines, 'current_focus', 'ref_id');
  const validationNow = readScalar(state.lines, 'last_validation', 'status');
  const modeNow = mode ?? readScalar(state.lines, 'orchestration', 'mode') ?? 'single';
  const kNowRaw = k ?? readScalar(state.lines, 'orchestration', 'k');
  const kNow = kNowRaw === null || kNowRaw === undefined ? 1 : Number(kNowRaw) || 1;

  const ended = nowIso();   // SELF-STAMPED
  const duration = Math.max(0, Math.round((Date.parse(ended) - Date.parse(started)) / 1000));

  const entry = {
    type,
    tick,
    role,
    scope,
    started_utc: started,
    ended_utc: ended,
    duration_seconds: duration,
    exit_code: exitCode,
    focus_ref_id_before: strFlag(flags, 'focus-before', 'log-tick') ?? focusNow,
    focus_ref_id_after: focusNow,
    validation_status_before: strFlag(flags, 'validation-before', 'log-tick') ?? validationNow,
    validation_status_after: validationNow,
    orchestration_mode: modeNow,
    orchestration_k: kNow,
    harness_version: (harness === undefined || String(harness).trim() === '') ? 'unknown' : harness,
  };
  // Optional usage/leak fields ONLY when their flag was passed — the helper
  // never fabricates usage (D7).
  if (tokensIn !== undefined) entry.input_tokens = tokensIn;
  if (tokensOut !== undefined) entry.output_tokens = tokensOut;
  if (cacheRead !== undefined) entry.cache_read_tokens = cacheRead;
  if (cacheCreation !== undefined) entry.cache_creation_tokens = cacheCreation;
  if (cost !== undefined) entry.est_cost_usd = cost;
  if (lingering !== undefined) entry.lingering_procs = lingering;
  if (freeMemory !== undefined) entry.free_memory = freeMemory;

  fs.mkdirSync(path.dirname(ticksPath), { recursive: true });
  fs.appendFileSync(ticksPath, JSON.stringify(entry) + '\n');
  // Token-capture-canary teeth (Spec-AC-02): warn — never block — on stderr,
  // AFTER the successful append, when the tick's own signals look bogus.
  // Mirrors the append-run warn-on-null-tokens teeth (line ~798 above).
  if (duration === 0) {
    console.error(`state: log-tick: WARNING duration_seconds is 0 for tick ${tick} role=${role} scope=${scope} `
      + '— the computed duration rounded to zero (a sub-second tick, or a bogus/late-captured --started passed at log time instead of the real role start)');
  }
  if (harness === undefined || String(harness).trim() === '') {
    console.error(`state: log-tick: WARNING harness_version recorded as "unknown" for tick ${tick} role=${role} scope=${scope} `
      + '— pass a non-empty --harness so a behavior regression can be correlated with a harness upgrade');
  }
  console.log(`state: log-tick appended to ${ticksPath}: ${JSON.stringify(entry)}`);
}

// --- bind-check (spec-recheck-verdict-binding D1 to D3) ------------------------------------
//
// The ONLY writer of the check_binding block. It takes no head, report, digest or marker from
// its caller: every value it records is read from STATE, from the report files STATE names and
// from git run in the repository that holds the STATE file. BIND_ROLE_GUARD refuses it for any
// non-empty AAI_ROLE (whitespace included), for any --state path, before STATE is read.
const BIND_ROLE_GUARD = true;

function cmdBindCheck(statePath, flags) {
  const on = enumFlag(flags, 'on', BIND_ONS, 'bind-check', { required: true });
  const role = enumFlag(flags, 'role', ROLE_KEYS, 'bind-check', { required: true });
  const ref = strFlag(flags, 'ref', 'bind-check', { required: true });
  const roleEnv = process.env.AAI_ROLE;
  if (BIND_ROLE_GUARD && typeof roleEnv === 'string' && roleEnv !== '') {
    fail('bind-check: single-writer rule refusal (AAI_ROLE is set): bind-check is run by the orchestrator tick only '
      + '(.aai/SUBAGENT_CONTRACT.md; Constitution Art. 6). Nothing was read or written.', 3);
  }
  const state = loadForWrite(statePath);
  const focus = readScalar(state.lines, 'current_focus', 'ref_id');
  if (focus === null || unquoteScalar(focus) !== ref) {
    fail(`bind-check: --ref "${ref}" is not current_focus.ref_id (${focus === null ? 'null' : focus}) — nothing written`);
  }
  const root = checkoutOf(path.dirname(statePath));
  if (root === null || gitHeadOf(root) === null) fail('bind-check: git cannot name the checkout or HEAD of the repository that holds --state — nothing written', 1);
  const plan = planBindCheck({ lines: state.lines, root, on, role, ref });
  if (plan === null) {
    console.log(`state: bind-check --on ${on} --role ${role}: nothing to write (${statePath} untouched)`);
    return;
  }
  writeState(statePath, plan.lines, state.trailingNewline, state.raw, { eol: state.eol });
  console.log(`state: bind-check ${plan.note} -> ${statePath}`);
}

// --- main ----------------------------------------------------------------------

// spec-flow-metrics-chat-stalls-live-merge D3: after a STATE write, end an open
// stall of the ride whose focus was written. `closed` for the ref that was
// focused before a clear-focus or a focus switch, `resumed` for the focus after.
function focusRefOf(lines) {
  const v = readScalar(lines, 'current_focus', 'ref_id');
  return v === null || v === undefined ? null : unquoteScalar(v);
}

function endOpenStall(statePath, before, after, cmd) {
  try {
    const eventsPath = path.join(path.dirname(statePath), 'EVENTS.jsonl');
    let text;
    try { text = fs.readFileSync(eventsPath, 'utf8'); } catch (err) { if (err.code === 'ENOENT') return; throw err; }
    if (!text.includes('ride_stalled')) return;
    const events = readFlowEvents(eventsPath) ?? [];
    const ends = [];
    if (before && (cmd === 'clear-focus' || before !== after)) ends.push([before, 'closed']);
    if (after && cmd !== 'clear-focus') ends.push([after, 'resumed']);
    for (const [ref, how] of ends) {
      if (stallOpen(events, ref)) appendFlowEvent(eventsPath, 'ride_stall_ended', ref, { source: 'state', how });
    }
  } catch (err) {
    console.error(`state: WARNING ${cmd}: the STATE write is done but its ride_stall_ended event was not (${err.message})`);
  }
}

function main() {
  const { pos, flags } = parseArgs(process.argv.slice(2));
  const statePath = path.resolve(process.cwd(), typeof flags.state === 'string' ? flags.state : 'docs/ai/STATE.yaml');
  const ticksPath = path.resolve(process.cwd(), typeof flags.ticks === 'string' ? flags.ticks : 'docs/ai/LOOP_TICKS.jsonl');
  const cmd = pos[0];
  if (!cmd) fail('missing subcommand (set-focus | set-phase | set-validation | set-code-review | set-strategy | set-worktree | set-tdd-cycle | set-human-input | append-run | amend-run | clear-focus | log-tick | reset-block | bind-check)');
  // dispatch-state-sweep D16 (Spec-AC-18): set BEFORE rejectUnknownFlags, so a
  // typo'd flag for a KNOWN subcommand also carries the usage line — only an
  // UNKNOWN subcommand (CMD_USAGE has no entry) leaves fail() at its pre-D16
  // shape.
  currentCmd = cmd;
  // `<cmd> --help` exits 0 and prints the derived usage line, for every
  // subcommand CMD_FLAGS knows — checked before rejectUnknownFlags so `--help`
  // alone (no other flags) never needs a real STATE file to answer.
  if (flags.help !== undefined && CMD_USAGE[cmd]) {
    console.log(CMD_USAGE[cmd]);
    return;
  }
  rejectUnknownFlags(cmd, flags);   // typo-class flags fail LOUD before any read/write (W5)

  const MUTATORS = {
    'set-focus': cmdSetFocus,
    'set-phase': cmdSetPhase,
    'set-validation': cmdSetValidation,
    'set-code-review': cmdSetCodeReview,
    'set-strategy': cmdSetStrategy,
    'set-worktree': cmdSetWorktree,
    'set-tdd-cycle': cmdSetTddCycle,
    'set-human-input': cmdSetHumanInput,
    'append-run': cmdAppendRun,
    'amend-run': cmdAmendRun,
    'clear-focus': cmdClearFocus,
  };

  // --- R-GUARD S1: env-marker single-writer refusal (SPEC-0113) ----------
  // AFTER rejectUnknownFlags (a typo still fails LOUD exit 2 first) and BEFORE
  // any load/dispatch: if a STATE-mutating subcommand (the MUTATORS keys plus
  // reset-block, which also writes STATE) is invoked with AAI_ROLE=subagent,
  // refuse with exit 3 and write NOTHING — the file is never even opened.
  // Additive-only: with the marker absent this branch is inert and behavior is
  // byte-for-byte identical to before. log-tick (LOOP_TICKS, not STATE) is not
  // in the set, so it stays allowed; the SEPARATE append-event.mjs (the
  // sanctioned subagent append path) never reads AAI_ROLE and is untouched.
  //
  // HONESTY (verbatim posture from the intake, SPEC-0113 RR-1 — MUST NOT be
  // softened): this is a guardrail against the honest/accidental path — the
  // well-intentioned "my update to STATE is tiny" rationalization row in
  // .aai/SUBAGENT_CONTRACT.md — NOT a security boundary. An agent that unsets or
  // never inherits the marker defeats it; metrics-flush.mjs S2 may flag such a
  // write after the fact via the strategy-provenance HEURISTIC (and S3 via the
  // committed EVENTS history) — STATE itself is gitignored, so there is NO
  // durable git timeline of STATE writes and S2 is detection-best-effort, not
  // proof (SPEC-0113 RR-2). This mirrors the merge marker's
  // posture in SKILL_PR.prompt.md ("a guardrail against habit, not a security
  // boundary"). It does NOT make a rogue subagent STATE write impossible.
  const STATE_MUTATORS = new Set([...Object.keys(MUTATORS), 'reset-block']);
  if (STATE_MUTATORS.has(cmd) && process.env.AAI_ROLE === 'subagent' && isGuardedStatePath(statePath)) {
    fail('single-writer rule refusal (AAI_ROLE=subagent): the orchestrator is the SOLE writer of '
      + 'docs/ai/STATE.yaml (.aai/SUBAGENT_CONTRACT.md; Constitution Art. 6) — and --state '
      + `"${statePath}" resolves to a SHIPPING STATE (this project's own, or another AAI project's). `
      + 'A dispatched subagent MUST return a result block, never mutate STATE. Sanctioned subagent append '
      + 'paths stay open: append-event.mjs (docs/ai/EVENTS.jsonl) and state.mjs log-tick (LOOP_TICKS). '
      + 'A scratch/mktemp --state fixture outside every AAI project root is unaffected. Nothing was written.',
    3);
  }

  if (cmd === 'bind-check') {
    cmdBindCheck(statePath, flags);
    return;
  }

  if (cmd === 'log-tick') {
    // Reads STATE for defaults; never mutates it (no updated_at_utc bump).
    const state = loadStateReadOnly(statePath);
    cmdLogTick(state, flags, ticksPath);
    return;
  }

  if (cmd === 'reset-block') {
    const state = loadForWrite(statePath);
    const focusBefore = focusRefOf(state.lines);
    const msg = cmdResetBlock(state, pos, flags, statePath);
    bumpUpdatedAt(state.lines);
    writeState(statePath, state.lines, state.trailingNewline, state.raw, { eol: state.eol });
    endOpenStall(statePath, focusBefore, focusRefOf(state.lines), cmd);
    if (pendingRound !== null) {
      try {
        appendRoundReset(path.join(path.dirname(statePath), 'EVENTS.jsonl'), pendingRound.ref, pendingRound.payloads);
      } catch (err) {
        console.error(`state: WARNING reset-block: the reset is written but its round_reset event was not (${err.message}); the round goes uncounted`);
      }
    }
    console.log(`state: ${msg}`);
    return;
  }

  const fn = MUTATORS[cmd];
  if (!fn) fail(`unknown subcommand "${cmd}"`);
  const state = loadForWrite(statePath);
  const focusBefore = focusRefOf(state.lines);
  const msg = fn(state, flags);
  bumpUpdatedAt(state.lines);
  writeState(statePath, state.lines, state.trailingNewline, state.raw, { eol: state.eol });
  endOpenStall(statePath, focusBefore, focusRefOf(state.lines), cmd);
  if (pendingFlow !== null) {
    if (pendingFlow.ref === null) {
      console.error(`state: NOTE set-human-input: no current_focus.ref_id; the ${pendingFlow.event} event is skipped`);
    } else {
      try {
        appendFlowEvent(path.join(path.dirname(statePath), 'EVENTS.jsonl'), pendingFlow.event, pendingFlow.ref, pendingFlow.payload);
      } catch (err) {
        console.error(`state: WARNING set-human-input: the STATE write is done but its ${pendingFlow.event} event was not (${err.message})`);
      }
    }
  }
  // Post-write warnings (CHANGE-0010 D5): only after the successful commit.
  for (const w of state.postWriteWarnings ?? []) console.error(w);
  console.log(`state: ${msg} -> ${statePath}`);
}

// log-tick tolerates a corrupt-but-readable STATE (it only reads defaults) but
// still requires the file to exist (D1: every command exits 2 on missing STATE).
function loadStateReadOnly(statePath) {
  if (!fs.existsSync(statePath)) fail(`STATE file not found: ${statePath}`);
  const { lines, trailingNewline } = splitLines(fs.readFileSync(statePath, 'utf8'));
  return { lines, trailingNewline };
}

main();
