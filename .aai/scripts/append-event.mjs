#!/usr/bin/env node
// Append a single audit event to docs/ai/EVENTS.jsonl (RFC-0001 layer 5).
//
// Event types (closed set): ac_status, ac_evidence, defer_extended, doc_lifecycle,
//   docs_audit, work_item_closed, code_review_completed (SPEC-0011 G2),
//   phase_confirmed, spec_scope_edited (CHANGE-0120),
//   validation_verdict (role-verification-guards G2),
//   check_dispatched, check_verdict (spec-cheap-transitions-slice D4),
//   round_extension (spec-factory-round-cap D-EXT), full_sweep (D-SWEEP),
//   evidence_digest (spec-model-effort-routing D-DIGEST; written by evidence-digest.mjs run --record),
//   pr_sweep (Spec-AC-33, CHANGE-0060 step 5d mechanization / GitHub issue 338),
//   lane_decision (CHANGE pr-fast-lane-existing-commit; written by lane-gate.mjs --record),
//   work_item_stale (CHANGE stale-state-work-items-warning; written by
//   check-state.mjs --repair --close-stale/--park-stale).
// Required: --event, --ref. Auto-filled: v=1, ts (ISO UTC), actor (git slug).
//
// Examples:
//   append-event.mjs --event ac_status --ref SPEC-0042/Spec-AC-07 \
//     --from implementing --to deferred --review-by 2026-08-01 --notes "→ RFC-0051"
//   append-event.mjs --event ac_evidence --ref SPEC-0042/Spec-AC-01 --commit a1b2c3d
//   append-event.mjs --event defer_extended --ref SPEC-0042/Spec-AC-07 \
//     --old-review-by 2026-08-01 --new-review-by 2026-Q4 --notes "..."
//   append-event.mjs --event doc_lifecycle --ref RFC-0042 --from draft --to implementing
//   append-event.mjs --event pr_sweep --ref close-ceremony-sweep --pr 42 --lane heavy \
//     --reviewer-bots expected --threads-seen 2 --threads-unresolved 0 --outcome swept
//
// Multi-file parent IDs: use --ref PARENT-ID/<filename-suffix> for a
// file-specific transition, bare --ref PARENT-ID for a parent-level one.
// Sub-refs roll up to the parent in the docs audit (CHANGE-0002 D11).

import fs from 'node:fs';
import path from 'node:path';
import { execSync } from 'node:child_process';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { nowIso } from './lib/iso-time.mjs';
import { readEvents, standingAExtensions, errCode } from './round-budget.mjs';
import { PR_SWEEP_OUTCOMES, sweepContradictions, parseSweepCount } from './lib/pr-sweep.mjs';

const EVENTS_PATH = path.join(process.cwd(), 'docs/ai/EVENTS.jsonl');
const SCHEMA_VERSION = 1;
const EVENT_TYPES = new Set(['ac_status', 'ac_evidence', 'defer_extended', 'doc_lifecycle', 'docs_audit', 'work_item_closed', 'code_review_completed', 'phase_confirmed', 'spec_scope_edited', 'validation_verdict', 'pr_sweep', 'check_dispatched', 'check_verdict', 'round_extension', 'full_sweep', 'evidence_digest', 'lane_decision', 'work_item_stale']);
// work_item_stale (spec-stale-state-work-items-warning D5): one line per
// close or park of a stale STATE work item. The reason is derived from the
// action so the two can never disagree.
const STALE_ACTION_REASONS = Object.freeze({ close: 'stale-close', park: 'parked-stale' });
const STALE_OPEN_STATUSES = new Set(['planned', 'in_progress', 'blocked']);
const STALE_PHASES = new Set(['planning', 'preparation', 'implementation', 'validation', 'code_review', 'remediation', 'closed']);
// lane_decision (CHANGE pr-fast-lane-existing-commit): written by
// lane-gate.mjs --record, one line per PR ride.
const LANE_LEVEL_SOURCES = new Set(['declared', 'existing-commit', 'fail-closed-default']);
const CHECK_ROLES = new Set(['validation', 'code_review']);
const HEAD_SHA_RE = /^[0-9a-f]{40}$/;
// PR_SWEEP_OUTCOMES / sweepContradictions live in lib/pr-sweep.mjs — the SAME
// predicate lane-gate.mjs --sweep-check imports and re-runs on the read side
// (validation-round1 NB-2: two copies of one gate is the DEBT-0002 pattern
// this ride exists to avoid repeating).

function parseArgs(argv) {
  const args = {};
  for (let i = 2; i < argv.length; i += 1) {
    const tok = argv[i];
    if (!tok.startsWith('--')) continue;
    const key = tok.slice(2).replace(/-/g, '_');
    const val = (i + 1 < argv.length && !argv[i + 1].startsWith('--')) ? argv[++i] : true;
    args[key] = val;
  }
  return args;
}

function actorSlug() {
  try {
    const email = execSync('git config user.email', { encoding: 'utf8' }).trim();
    return email.toLowerCase().replace(/[^a-z0-9._-]+/g, '_') || 'unknown';
  } catch {
    return 'unknown';
  }
}

function fail(msg, exitCode = 2) {
  console.error(`append-event: ${msg}`);
  exit(exitCode);
}

function main() {
  const args = parseArgs(process.argv);
  if (!args.event) fail('missing --event');
  if (!EVENT_TYPES.has(args.event)) fail(`unknown event type "${args.event}" (allowed: ${[...EVENT_TYPES].join(', ')})`);
  if (!args.ref) fail('missing --ref');

  const entry = {
    v: SCHEMA_VERSION,
    ts: nowIso(),
    actor: actorSlug(),
    event: args.event,
    ref: args.ref,
  };

  switch (args.event) {
    case 'ac_status':
      if (!args.from || !args.to) fail('ac_status requires --from and --to');
      entry.payload = { from: args.from, to: args.to };
      if (args.review_by) entry.payload.review_by = args.review_by;
      if (args.notes) entry.payload.notes = args.notes;
      break;
    case 'ac_evidence':
      if (!args.commit && !args.evidence) fail('ac_evidence requires --commit or --evidence');
      entry.payload = {};
      if (args.commit) entry.payload.commit = args.commit;
      if (args.evidence) entry.payload.evidence = args.evidence;
      break;
    case 'defer_extended':
      if (!args.old_review_by || !args.new_review_by) fail('defer_extended requires --old-review-by and --new-review-by');
      entry.payload = { old_review_by: args.old_review_by, new_review_by: args.new_review_by };
      if (args.notes) entry.payload.notes = args.notes;
      break;
    case 'doc_lifecycle':
      if (!args.from || !args.to) fail('doc_lifecycle requires --from and --to');
      entry.payload = { from: args.from, to: args.to };
      break;
    case 'docs_audit':
      entry.payload = {
        total: Number(args.total ?? 0),
        orphans: Number(args.orphans ?? 0),
        drifted: Number(args.drifted ?? 0),
        stale: Number(args.stale ?? 0),
        false_open: Number(args.false_open ?? 0),
        mode: typeof args.mode === 'string' ? args.mode : 'full',
      };
      if (args.notes) entry.payload.notes = args.notes;
      break;
    case 'work_item_closed':
      // SPEC-0011 G2 — telemetry-at-close. --ref <DOC-ID> (already required above).
      // Payload: validation + code_review status tokens, BOTH required so an empty
      // close event cannot satisfy the docs-audit missing-close-telemetry check while
      // carrying no real closeout signal.
      if (!args.validation || !args.code_review) fail('work_item_closed requires --validation and --code-review');
      entry.payload = { validation: args.validation, code_review: args.code_review };
      if (args.notes) entry.payload.notes = args.notes;
      // spec-product-doc-on-every-path D4 — optional product-doc decision record.
      if (args.product_doc_skip_reason) entry.payload.product_doc_skip_reason = args.product_doc_skip_reason;
      if (args.product_doc_path) entry.payload.product_doc_path = args.product_doc_path;
      break;
    case 'code_review_completed':
      // SPEC-0011 G2 — code-review completion. --ref <DOC-ID> (required above),
      // --verdict <pass|fail>, optional --report <path>.
      if (!args.verdict) fail('code_review_completed requires --verdict');
      entry.payload = { verdict: args.verdict };
      if (args.report) entry.payload.report = args.report;
      if (args.notes) entry.payload.notes = args.notes;
      break;
    case 'phase_confirmed':
      // CHANGE-0120 confirm-by-script — orchestration-dispatch.mjs rule 9x
      // proved the frozen spec's AC/test contract green and UNCHANGED, so no
      // implementer was dispatched. `hash` is the spec content hash
      // (docs-model specContentHash) that the NEXT tick compares against, and
      // `phase` is the work item's phase at the moment of confirmation. This
      // line IS the comparison snapshot — never hand-write one.
      if (!args.phase || !args.hash) fail('phase_confirmed requires --phase and --hash');
      entry.payload = { phase: args.phase, hash: args.hash };
      if (args.notes) entry.payload.notes = args.notes;
      break;
    case 'spec_scope_edited':
      // CHANGE-0120 — spec-scope-edit.mjs moved ONE path in/out of a frozen
      // spec's review-scope list without a Planning dispatch. `target` is the
      // path, `op` is include|exclude, `base_ref` records which diff the
      // no-ride-touch refusal was evaluated against (the audit is worthless
      // without it).
      if (!args.op || !args.target) fail('spec_scope_edited requires --op and --target');
      entry.payload = { op: args.op, target: args.target };
      if (args.base_ref) entry.payload.base_ref = args.base_ref;
      if (args.spec) entry.payload.spec = args.spec;
      if (args.notes) entry.payload.notes = args.notes;
      break;
    case 'validation_verdict':
      // role-verification-guards G2 — orchestration-dispatch.mjs stamps the
      // TREE hash a recorded validation verdict was judged against. `hash` is
      // the sha256 tree_hash (rev-parse HEAD + `status --porcelain -uno` +
      // `diff HEAD`, both filtered by TREE_HASH_EXCLUDE_PATHS — the `diff`
      // fold-in was added at remediation B4 so a content edit inside an
      // already-dirty tracked file is not invisible to the hash; see
      // computeTreeHash in orchestration-dispatch.mjs for the exact
      // definition, never re-derive it here), `status` is the validation
      // status at stamp time. The NEXT tick's decide() compares this line's
      // hash against the current tree_hash to report staleness — never a
      // re-implemented hash function.
      if (!args.status || !args.hash) fail('validation_verdict requires --status and --hash');
      entry.payload = { status: args.status, hash: args.hash };
      if (args.notes) entry.payload.notes = args.notes;
      break;
    case 'check_dispatched':
    case 'check_verdict': {
      // spec-cheap-transitions-slice D4 — orchestration-dispatch.mjs stamps that a
      // Validation or Code Review round was dispatched (check_dispatched, with the
      // verdict identity it was handed in --seen) and, on the first tick that sees
      // the verdict it produced, that it was judged (check_verdict, with the
      // dispatched --head, never a later one). They are telemetry: lib/recheck.mjs does
      // not read them; it compares the check_binding block of STATE that state.mjs
      // bind-check writes (spec-recheck-verdict-binding).
      // B9/F1/F2 mitigation: the stamps are the orchestrator's alone, the same single-writer
      // posture state.mjs enforces for STATE. A dispatched subagent (AAI_ROLE set) cannot
      // append them through this script. A raw hand append is not stopped here, and it
      // changes nothing recheck.mjs compares (fu-recheck-verdict-not-bound-to-check).
      if (String(process.env.AAI_ROLE ?? '') !== '') fail(`${args.event} refused: single-writer rule (AAI_ROLE is set); the orchestrator stamps check events`, 3);
      if (!args.role || !CHECK_ROLES.has(args.role)) fail(`${args.event} requires --role validation|code_review`);
      if (typeof args.head !== 'string' || !HEAD_SHA_RE.test(args.head)) fail(`${args.event} requires --head as 40 lowercase hex characters`);
      entry.payload = { role: args.role, head: args.head };
      if (args.event === 'check_dispatched') {
        if (typeof args.seen !== 'string' || args.seen === '') fail('check_dispatched requires --seen');
        entry.payload.seen = args.seen;
      } else {
        if (args.status !== 'pass' && args.status !== 'fail') fail('check_verdict requires --status pass|fail');
        entry.payload.status = args.status;
        // NB-6: the security_relevant marker of the judged round's report at verdict time;
        // optional, and an absent one makes the next round run full.
        if (args.security_relevant !== undefined) {
          if (args.security_relevant !== 'true' && args.security_relevant !== 'false') fail('check_verdict --security-relevant must be true or false');
          entry.payload.security_relevant = args.security_relevant === 'true';
        }
      }
      break;
    }
    case 'round_extension': {
      // spec-factory-round-cap D-EXT — one more review round for the ref. standing-a is wave-2-roadmap
      // STANDING DECISION (a) and is single use per ref; owner extensions are unlimited and each is a
      // visible ledger line. A refusal writes nothing.
      if (args.authority !== 'standing-a' && args.authority !== 'owner') fail('round_extension requires --authority standing-a|owner', 1);
      if (typeof args.reason !== 'string' || args.reason.trim() === '') fail('round_extension requires a non-empty --reason', 1);
      let standingAUsed = false;
      let eventsUnreadable = null;
      if (args.authority === 'standing-a') {
        try { standingAUsed = standingAExtensions(readEvents(EVENTS_PATH).events, args.ref) > 0; } catch (err) { eventsUnreadable = err; }
      }
      if (eventsUnreadable) fail(`round_extension refused: cannot read ${EVENTS_PATH} (${errCode(eventsUnreadable)}); the standing-a limit cannot be checked`, 1);
      if (standingAUsed) fail(`round_extension refused: STANDING DECISION (a) allows one extension per ride and ${args.ref} already has it; a second is a STOP that asks the owner (use --authority owner)`, 1);
      entry.payload = { authority: args.authority, reason: args.reason };
      break;
    }
    case 'full_sweep': {
      // spec-factory-round-cap D-SWEEP — the ride's one full sweep: --head <40-hex> --rc <int> --run-id <id>.
      // A malformed record is refused whole and writes nothing.
      const fullSweepOk = typeof args.head === 'string' && HEAD_SHA_RE.test(args.head)
        && typeof args.rc === 'string' && /^-?\d+$/.test(args.rc)
        && typeof args.run_id === 'string' && args.run_id.trim() !== '';
      if (!fullSweepOk) fail('full_sweep requires --head <40-hex sha>, --rc <integer> and a non-empty --run-id', 1);
      entry.payload = { head: args.head, rc: Number(args.rc), run_id: args.run_id };
      break;
    }
    case 'evidence_digest': {
      // spec-model-effort-routing D-DIGEST — evidence-digest.mjs run --record: --head <40-hex> --clean <true|false>
      // --flags <non-negative integer>. A malformed record is refused whole and writes nothing.
      const digestOk = typeof args.head === 'string' && HEAD_SHA_RE.test(args.head)
        && (args.clean === 'true' || args.clean === 'false')
        && typeof args.flags === 'string' && /^\d+$/.test(args.flags);
      if (!digestOk) fail('evidence_digest requires --head <40-hex sha>, --clean true|false and --flags <non-negative integer>', 1);
      entry.payload = { head: args.head, clean: args.clean === 'true', flags: Number(args.flags) };
      break;
    }
    case 'lane_decision': {
      // CHANGE pr-fast-lane-existing-commit D4 — which lane a PR ride took and
      // why: --lane fast|heavy --level 0..3 --level-source <declared|
      // existing-commit|fail-closed-default> --first-failing <predicate|none>.
      // A malformed record is refused whole and writes nothing.
      const laneOk = args.lane === 'fast' || args.lane === 'heavy';
      const levelOk = typeof args.level === 'string' && /^[0-3]$/.test(args.level);
      const sourceOk = LANE_LEVEL_SOURCES.has(args.level_source);
      const failingOk = typeof args.first_failing === 'string' && /^[a-z][a-z0-9_-]*$/.test(args.first_failing);
      if (!(laneOk && levelOk && sourceOk && failingOk)) {
        fail(`lane_decision requires --lane fast|heavy, --level 0|1|2|3, --level-source ${[...LANE_LEVEL_SOURCES].join('|')} and --first-failing <predicate|none>`, 1);
      }
      entry.payload = { lane: args.lane, level: Number(args.level), level_source: args.level_source, first_failing: args.first_failing };
      break;
    }
    case 'work_item_stale': {
      const reason = Object.prototype.hasOwnProperty.call(STALE_ACTION_REASONS, args.action) ? STALE_ACTION_REASONS[args.action] : null;
      const ageOk = typeof args.age_days === 'string' && /^(?:[0-9]+|unknown)$/.test(args.age_days);
      const statusOk = STALE_OPEN_STATUSES.has(args.status_before);
      const phaseOk = STALE_PHASES.has(args.phase_before);
      if (!(reason && ageOk && statusOk && phaseOk)) {
        fail('work_item_stale requires --action close|park, --age-days <whole number|unknown>, '
          + `--status-before ${[...STALE_OPEN_STATUSES].join('|')} and --phase-before ${[...STALE_PHASES].join('|')}`, 1);
      }
      entry.payload = {
        action: args.action,
        reason,
        age_days: args.age_days === 'unknown' ? null : Number(args.age_days),
        status_before: args.status_before,
        phase_before: args.phase_before,
      };
      break;
    }
    case 'pr_sweep': {
      // CHANGE-0060 step 5d mechanization (Spec-AC-33, GitHub issue 338): a
      // merge-readiness claim ("the post-open bot sweep happened") is a
      // sentence a role writes; lane-gate.mjs --sweep-check (Spec-AC-34)
      // reads this record back before a merge is judged allowed. A record
      // whose fields contradict each other is refused WHOLE — nothing
      // written — so the ledger can never carry a claim the record itself
      // disproves.
      if (args.pr === undefined) fail('pr_sweep requires --pr');
      if (!args.lane || !['fast', 'heavy'].includes(args.lane)) fail('pr_sweep requires --lane fast|heavy');
      if (!args.reviewer_bots) fail('pr_sweep requires --reviewer-bots');
      if (!args.outcome || !PR_SWEEP_OUTCOMES.has(args.outcome)) {
        fail(`pr_sweep requires --outcome ${[...PR_SWEEP_OUTCOMES].join('|')}`);
      }
      // B3 (validation-round1): a count that is not a non-negative integer
      // is a usage error, not a silent NaN -- Number('abc') coerced past
      // every sweepContradictions comparison (NaN <= 0 and NaN > 0 are both
      // false) and wrote `null` counts. Refuse whole, nothing written, name
      // the field.
      // NB-5 (validation-round2): --pr was the sibling of B3, three lines
      // away from the fix -- `Number(args.pr)` was unvalidated, so "abc"
      // silently minted `"pr":null` and "0x181" minted `"pr":385` for a PR
      // number nobody typed. SAME parseSweepCount helper as the count
      // fields: a non-negative integer or a refusal naming --pr.
      let pr;
      let threadsSeen;
      let threadsUnresolved;
      try {
        pr = parseSweepCount(args.pr, 'pr');
        threadsSeen = parseSweepCount(args.threads_seen, 'threads_seen');
        threadsUnresolved = parseSweepCount(args.threads_unresolved, 'threads_unresolved');
      } catch (err) {
        fail(`pr_sweep ${err.message}`);
      }
      // validation-round3 (remediation, Amendment 19): parseSweepCount's
      // non-negative-integer rule is shared with the count fields, where 0
      // is a legitimate count -- but --pr names a pull request, and there is
      // no PR 0. Refuse it separately; the count fields keep accepting 0.
      if (pr === 0) fail('pr_sweep --pr must be a positive integer (there is no PR 0), got 0');
      const payload = {
        pr,
        lane: args.lane,
        reviewer_bots: args.reviewer_bots,
        threads_seen: threadsSeen,
        threads_unresolved: threadsUnresolved,
        outcome: args.outcome,
      };
      const bad = sweepContradictions(payload);
      if (bad.length) fail(`pr_sweep record contradicts itself: ${bad.join('; ')}`);
      // P1 (Codex, PR #385 bot review, Amendment 27): bind the record to the
      // REVIEWED head. Before this, a pr_sweep payload named only the PR and
      // lane, so once recorded, ANY later push to that PR (a remediation
      // commit, or an entirely new one) still satisfied --sweep-check without
      // the new diff ever being reviewed. `head_sha` is derived HERE, from
      // this process's own `git rev-parse HEAD` — never accepted as a caller
      // flag, which a stale/copy-pasted value could spoof — so it can only
      // ever name the commit the sweep was ACTUALLY run against. Best-effort:
      // a non-git cwd or a repo with no commits yet cannot name a head at
      // all, and null is written rather than failing the whole write (this
      // event predates the invariant in every corpus that already has
      // pr_sweep records; lane-gate.mjs --sweep-check degrades the same way
      // — see its own header note — when either side of the comparison is
      // unknown).
      let headSha = null;
      try {
        headSha = execSync('git rev-parse HEAD', { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim() || null;
      } catch { /* non-git cwd / no commits yet -- head_sha stays null */ }
      payload.head_sha = headSha;
      entry.payload = payload;
      break;
    }
  }

  fs.mkdirSync(path.dirname(EVENTS_PATH), { recursive: true });
  fs.appendFileSync(EVENTS_PATH, JSON.stringify(entry) + '\n');
  console.log(`Appended: ${JSON.stringify(entry)}`);
}

runMain(() => main());