---
id: spec-worktree-decision-bound-to-ride
type: spec
number: 399
status: done
mutation_gate: v1
frozen_sha256: 4f026c4bac0c77ed8a638fef6f543d9ce4756b9748445f3e49d1a7eab7a20071
ceremony_level: 3
user_visible: true
product_doc: docs/product/ride-status-and-resume.md
links:
  requirement: worktree-decision-bound-to-ride
  rfc: null
  pr:
    - 772
  commits: []
---

# A worktree decision counts only for the ride it was recorded for

SPEC-FROZEN: true

## Links

- Requirement: worktree-decision-bound-to-ride (docs/issues/ISSUE-0170-worktree-decision-bound-to-ride.md)
- Pattern followed: SPEC-0192 (`set-strategy` stamps `implementation_strategy.ref_id`)
- Technology contract: docs/TECHNOLOGY.md

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-24; the owner approved this fix in chat on 2026-12-24

### Will do
- Record the ride with each worktree decision and compare it in rule 8.
- Update the readers and writers of the decision that need it, and their tests.

### Won't do
- Change when a worktree is recommended or required, or any other dispatch rule.
- Rewrite existing STATE files.

### Behaviour changes
- A new ride is asked for its own worktree decision where it silently inherited the previous one.
- A ride in progress during the update, whose decision has no ride recorded, is asked once more.

## Reproduction (origin/main a5f92176, 2026-12-24)

`state.mjs set-worktree --recommendation required --user-decision inline` for ride-a,
then focus on ride-b with a frozen `ceremony_level: 3` spec, planning done, strategy
tdd and `--recommendation required`: the dispatcher answers rule 9a (TDD
Implementation) and `state_summary.worktree.user_decision` reads `inline`. Expected:
rule 8, the worktree decision gate.

## Design

- D1 Field. `worktree.ref_id` names the ride of `worktree.user_decision`, the same
  name `implementation_strategy.ref_id` uses. `.aai/templates/STATE_TEMPLATE.yaml`
  gains it as `null`. No existing STATE file is migrated.
- D2 Writer. `set-worktree --user-decision worktree|inline|waived` binds to `--ref`
  when given, else to `current_focus.ref_id`, through the one resolver `set-strategy`
  uses: a `--ref` that disagrees with the focus, or neither present, exits 2 and
  writes nothing. `--user-decision undecided` is no decision: it needs no ride and
  nulls a present `ref_id`. `--ref` without one of the three decisions exits 2, so a
  recorded decision can never be moved to another ride. Calls that carry no
  `--user-decision` (Planning's recommendation) leave the decision and its ride alone.
- D3 Reader. One helper in `lib/state-engine.mjs`, `worktreeDecision(lines)`, returns
  the recorded value, its ride, the binding (`focus`, `other`, or `none` when no
  decision or no ride is recorded) and the effective value: `undecided` unless the
  binding is `focus`. Unlike the strategy reader, a missing ride is not honoured
  (intake AC-003).
- D4 Dispatcher. `buildSnapshot` puts the effective value into `worktree.user_decision`
  and, only when a recorded decision was not counted, `worktree.uncounted_decision`
  (`user_decision`, `ref_id`). Rule 8 keeps its condition and adds the reason
  `worktree_decision_without_ride` or `worktree_decision_of_other_ride:<ref>`.
- D5 ride-status prints and returns the recorded decision with its real
  `ref_binding`, and JSON gains `ref_id`.
- D6 ride-handoff stamps the ride on the worktree decision it writes. The origin
  reset takes the template block, so it nulls the ride with it.
- D7 metrics-flush full reset nulls a present `worktree.ref_id` with the decision.
- D8 AAI Live. A ship run stays in a linked checkout unless its recorded decision
  names another ride. A decision with no ride keeps the run where it is: focus and
  path already tie the checkout to the ref, a second worktree of the same name would
  be refused, and the dispatcher inside the run asks the worktree question again.
- D9 autonomy.mjs passes its `--ref` to `set-worktree`, so a pick for a ride that is
  not in focus is refused and nothing is logged. unattended-gate keeps its command:
  it runs on the focused ride and the CLI binds it.
- D10 generate-overview shows the effective decision of the ride in focus.
- D11 check-state.mjs has no rule on the worktree block and accepts both shapes; a
  test pins that. Prompts that state the gate condition or describe a hand edit of the
  block (ROLE_COMMON, SKILL_WORKTREE, SKILL_CHECK_STATE, STATE_FALLBACK) name the ride.

## Implementation strategy

- Strategy: tdd
- Rationale: protected state surface with a reproduced defect; every reader and writer needs an observed RED first.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: protected state engine (L3) while other rides are in flight.
- User decision: worktree
- Base ref: origin/main
- Worktree branch/path: fix/worktree-decision-bound-to-ride in /Users/ales/Projects/aai-worktrees/wt-binding
- Inline review scope: branch diff against origin/main

## Acceptance Criteria Mapping

- Maps to: AC-001 (Will do 1)
  - Spec-AC-01: a counted decision always carries its ride; no resolvable ride, no write.
  - Verification: `bash tests/skills/test-aai-state.sh`, `bash tests/skills/test-aai-autonomy.sh`, `bash tests/skills/test-aai-ride-handoff.sh`, exit 0.
- Maps to: AC-002 (Will do 1)
  - Spec-AC-02: rule 8 fires for ride B at L3 after ride A decided.
  - Verification: `bash tests/skills/test-aai-orchestration-dispatch.sh`, exit 0.
- Maps to: AC-003 (Will do 1)
  - Spec-AC-03: a decision with no ride is undecided and the dispatch says why.
  - Verification: `bash tests/skills/test-aai-orchestration-dispatch.sh`, exit 0.
- Maps to: AC-004 (Will do 2)
  - Spec-AC-04: readers and writers keep working for the bound ride and report the binding.
  - Verification: the ride-status, ride-handoff, metrics, live-serve and overview suites, exit 0.
- Maps to: AC-005 (Will do 2)
  - Spec-AC-05: both STATE shapes pass check-state; the full sweep passes.
  - Verification: `node .aai/scripts/check-state.mjs <fixture>` exit 0 for both shapes; one `tests/skills/test-framework.sh` run.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a worktree decision is written the system SHALL record its ride in worktree.ref_id, and SHALL exit 2 without a write when no ride resolves or the named ride is not the focused one. | done | docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-001.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-001.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-002.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-002.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-003.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-003.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-012.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-012.log | — | — |
| Spec-AC-02 | WHEN a decision recorded for ride A stands and ride B at L3 is in focus the dispatcher SHALL answer rule 8 and name ride A in its reasons, until ride B records its own decision. | done | docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-004.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-004.log | — | — |
| Spec-AC-03 | WHEN a recorded decision names no ride the dispatcher SHALL treat it as undecided and give the reason worktree_decision_without_ride. | done | docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-005.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-005.log | — | — |
| Spec-AC-04 | WHEN the decision names the focused ride, handoff, flush, AAI Live, overview and ride-status SHALL behave as before, and ride-status SHALL report the binding focus, other or none. | done | docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-006.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-006.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-007.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-007.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-008.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-008.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-009.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-009.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-010.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-010.log | — | — |
| Spec-AC-05 | check-state SHALL accept a worktree block with and without ref_id, a fresh STATE SHALL carry it as null, and the full sweep SHALL pass. | done | docs/ai/tdd/spec-worktree-decision-bound-to-ride/red-TEST-011.log, docs/ai/tdd/spec-worktree-decision-bound-to-ride/green-TEST-011.log, docs/ai/reports/VALIDATION-20261224T040850Z-worktree-decision-bound-to-ride-r2.md | — | Full sweep test-20261224-042034, rc 0, 155 passed and 1 skipped of 156 |

## Implementation plan

- `.aai/scripts/lib/state-engine.mjs`: `worktreeDecision`.
- `.aai/scripts/state.mjs`: shared ride resolver, `set-worktree --ref`, header text.
- `.aai/scripts/orchestration-dispatch.mjs`, `ride-status.mjs`, `ride-handoff.mjs`,
  `metrics-flush.mjs`, `generate-overview.mjs`, `autonomy.mjs`, `lib/live-project-runs.mjs`.
- `.aai/templates/STATE_TEMPLATE.yaml`, the four prompts of D11, the prompt-diet ledger
  entry and its pin, `docs/product/ride-status-and-resume.md`, `CHANGELOG.md`.
- Edge cases: quoted refs, `undecided` with a leftover ride, a recorded decision with
  no focus (rule 8 is never reached: `no_focus_ref`).

Seams: state.mjs writes what the dispatcher reads (TEST-004 runs both real CLIs);
ride-handoff writes what the dispatcher in the worktree reads (TEST-007); state.mjs
writes what AAI Live reads (TEST-009).

Registry items closed by this scope: fu-worktree-decision-not-ref-bound.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-state.sh | set-worktree stamps the focused ride for all three decisions, an explicit ref binds with no focus, undecided nulls the ride, a recommendation-only call leaves decision and ride alone | state.mjs `sed:s/rideRef === null \? 'null' : yq\(rideRef\)/'null'/` | green |
| TEST-002 | Spec-AC-01 | integration | tests/skills/test-aai-state.sh | a foreign ref, no focus and no ref, and a ref without a decision each exit 2 with STATE byte-identical | state.mjs `sed:s/explicitRef !== focusRef/false/` | green |
| TEST-003 | Spec-AC-01 | integration | tests/skills/test-aai-autonomy.sh | the L3 auto-pick records its ride; for a ride not in focus it exits 1, writes no STATE and logs nothing | autonomy.mjs `sed:s/'--ref', ref, '--rationale'/'--rationale'/` | green |
| TEST-004 | Spec-AC-02 | integration | tests/skills/test-aai-orchestration-dispatch.sh | real CLIs: decide for ride A, focus ride B at L3, get rule 8 naming ride A; record ride B's decision, rule 8 is gone | state-engine.mjs `sed:s/binding !== 'focus' \? 'undecided'/binding === 'none' ? 'undecided'/` | green |
| TEST-005 | Spec-AC-03 | integration | tests/skills/test-aai-orchestration-dispatch.sh | a decision with no ref_id line and one with a null ref_id both give rule 8 with worktree_decision_without_ride; at L2 with an optional recommendation rule 8 still does not fire | state-engine.mjs `sed:s/binding !== 'focus' \? 'undecided'/binding === 'other' ? 'undecided'/` | green |
| TEST-006 | Spec-AC-04 | integration | tests/skills/test-aai-ride-status.sh | text and JSON report focus, other and none with the recorded ref | ride-status.mjs `sed:s/ref_binding: wt\.binding/ref_binding: 'none'/` | green |
| TEST-007 | Spec-AC-04 | integration | tests/skills/test-aai-ride-handoff.sh | handoff stamps the ride on the worktree decision and nulls it in a reset origin block; the dispatcher in the worktree does not ask again | ride-handoff.mjs `sed:s/scalarLine\(2, 'ref_id', yq\(ref\)\)/scalarLine(2, 'ref_id', 'null')/` | green |
| TEST-008 | Spec-AC-04 | integration | tests/skills/test-aai-metrics.sh | a full flush nulls the ride with the decision | metrics-flush.mjs `sed:s/nullFieldIfPresent\(bl, 2, 'ref_id'\);//` | green |
| TEST-009 | Spec-AC-04 | integration | tests/skills/test-aai-live-serve.sh | a ship in a linked checkout stays in place for its own decision and for one with no ride, and moves to its own worktree when the decision names another ride | live-project-runs.mjs `sed:s/decision\.binding !== 'other'/true/` | green |
| TEST-010 | Spec-AC-04 | integration | tests/skills/test-aai-overview.sh | the overview shows the bound decision and shows undecided for another ride's | generate-overview.mjs `sed:s/decision\.effective/decision.recorded/` | green |
| TEST-011 | Spec-AC-05 | integration | tests/skills/test-aai-state.sh | check-state exits 0 for the shape with and without ref_id, and check-state --repair creates the field as null | STATE_TEMPLATE.yaml `sed:s/ref_id: null\ncode_review:/other: null\ncode_review:/` | green |
| TEST-012 | Spec-AC-01 | integration | tests/skills/test-aai-state.sh | the canon that states the gate or a hand edit of the block names worktree.ref_id | ROLE_COMMON.md `sed:s/worktree\.ref_id/worktree.path/` | green |

Residual risk: a missing `worktree` block or `user_decision` key never triggered rule 8
and still does not (null is not `undecided`); that is another dispatch condition and is
out of scope here.

## Verification

- Commands: the suites named above, `node .aai/scripts/spec-lint.mjs`, one full sweep.
- Evidence artifacts: docs/ai/tdd logs and mutation records (local, gitignored).
- PASS criteria: all TEST-xxx green and all Spec-AC in a terminal status.
