---
id: spec-codex-ship-operator-experience
type: spec
number: 327
status: done
mutation_gate: v1
frozen_sha256: d86c20e54fd342c99380c0d773f82fb357fd728db8909d5e2322bf48a67c79d8
ceremony_level: 2
links:
  requirement: codex-ship-operator-experience
  rfc: null
  pr: []
  commits: []
---

# Codex ship operator experience

SPEC-FROZEN: true

## Links
- Requirement: docs/issues/CHANGE-0274-codex-ship-operator-experience.md
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy
- Strategy: hybrid
- Rationale: RED-first integration fixtures for PR lookup, merge identity, and Stop eligibility; focused prompt and documentation tests for interaction wording. The existing merge and validation engines stay authoritative.

## Isolation and review
- Worktree recommendation: not_needed
- Worktree rationale: this ride already runs in an isolated clone on a dedicated branch; another linked worktree adds no isolation.
- User decision: undecided
- Base ref: origin/main
- Worktree branch/path: existing isolated clone
- Inline review scope: diff against origin/main for the scoped files in Implementation plan

## Acceptance Criteria Mapping

- Intake AC-001 → Spec-AC-01: WHEN ship, HITL, or directed merge has a genuine operator choice, the prompt SHALL present 2–3 actionable options with the recommended option first through a native choice tool when that client supports it, including Codex Default mode; otherwise it SHALL present the identical numbered options in text. A response SHALL be bound to the current ride and applied once; missing or ambiguous input SHALL not authorize a merge, waiver, or new head.
  - Verification: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-operator-experience.sh` exits 0; TEST-5101 and TEST-5102 check real skill references and the shared choice, fallback, and decision-binding contract. Codex manual session record is required for native UI behavior.
- Intake AC-002 → Spec-AC-02: WHEN a closed ride's branch is pushed and PR lookup returns unknown, `node .aai/scripts/ride-status.mjs probe` SHALL return a resume target naming that closed ref and a retryable PR lookup, never `resume: none`; ship SHALL recheck that same ref before any PR create and SHALL not run roadmap selection or create a duplicate while lookup remains unknown.
  - Verification: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-ride-status.sh` exits 0 with TEST-5103 and TEST-5104 fixture assertions for unknown → recovered and unknown → still unknown.
- Intake AC-003 → Spec-AC-03: WHEN an explicit `/aai-merge <n>` is waiting on a retryable preflight verdict, the merge prompt SHALL make at most two further preflight attempts within 60 seconds for the same PR and expected 40-hex head; it SHALL execute the engine's exact merge command only on exit 10 with matching PR/head. Changed head, refusal, or expiry SHALL stop with the engine reason and one exact next action; no new direction is inferred.
  - Verification: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-merge-cleanup.sh` exits 0 with TEST-5105 and TEST-5106 check the bounded retry prompts and exercise the real preflight and cleanup fixtures for readiness and refusal. Actual pending provider completion requires a supported provider session.
- Intake AC-004 → Spec-AC-04: WHEN ship or merge crosses an intake, dispatch, validation, review, PR, merge, or cleanup boundary, the operator-facing message SHALL state the last verified result, the current action, and whether operator input is needed in at most three short lines; command output remains available as evidence.
  - Verification: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-operator-experience.sh` exits 0 with TEST-5107 checking the actual three-line checkpoint and the separation of detailed evidence.
- Intake AC-004 → Spec-AC-05: WHEN a locally opted-in Codex Stop check sees one unfinished ride with a safe executable next action, it SHALL permit at most one continuation for that turn. It SHALL yield for explicit human stop, parked decision, missing or invalid state, in-flight dispatch, completed PR checkpoint, or repeated Stop call. It SHALL never install a hook globally or imply a client hook exists when unavailable.
  - Verification: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-operator-experience.sh` exits 0 with TEST-5108 exercises the project hook JSON lifecycle against real STATE/ride-status fixtures. A trusted Codex session is required to verify client delivery.
- Intake AC-005 → Spec-AC-06: WHEN the evidence contract requires a commit-bound full sweep, the validation prompt SHALL create a scoped immutable test commit before the first full sweep and record its full 40-hex SHA with the sweep event. The existing sweep reuse gate SHALL decide whether a later close-only commit preserves the tested inputs; a change to any tested suite body or declared input SHALL invalidate reuse. Review and operator merge gates SHALL still execute.
  - Verification: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-operator-experience.sh` exits 0 with TEST-5109 checking a fixture ride's sweep event, commit identity, close-only reuse, and changed-input refusal; TEST-5110 checks the ledger entry through the operator suite and the prompt-diet suite verifies the exact byte accounting.

## Constitution deviations

None. Directed merge remains an explicit per-PR, per-head operator instruction under the existing merge policy and preflight; this scope does not widen that authority.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | A genuine choice has native or numbered 2–3 options and one ride-bound answer; silence grants nothing. | done | docs/ai/reports/VALIDATION-20261201-172238Z-codex-ship-operator-experience-handoff-pass.md | — | Codex UI behavior separately observed. |
| Spec-AC-02 | Unknown PR lookup preserves a closed pushed ride for retry without new selection or duplicate create. | done | docs/ai/reports/VALIDATION-20261201-172238Z-codex-ship-operator-experience-handoff-pass.md | — | Closes fu-resume-none-hides-unreadable-pr. |
| Spec-AC-03 | Pending directed merge retries at most twice in 60 seconds for one PR/SHA and otherwise reports one next action. | done | docs/ai/reports/VALIDATION-20261201-172238Z-codex-ship-operator-experience-handoff-pass.md | — | Merge engine owns head/check/cleanup gates. |
| Spec-AC-04 | Ship and merge milestone text has result, action, and operator-needed state in at most three lines. | done | docs/ai/reports/VALIDATION-20261201-172238Z-codex-ship-operator-experience-handoff-pass.md | — | Scope-specific prose only. |
| Spec-AC-05 | Opt-in local Codex Stop decision continues at most once and yields on all parked/finished/stopped cases. | done | docs/ai/reports/VALIDATION-20261201-172238Z-codex-ship-operator-experience-handoff-pass.md | — | No global installation. |
| Spec-AC-06 | Required full sweep is bound to a scoped test commit and reuse is decided by tested-input identity. | done | docs/ai/reports/VALIDATION-20261201-172238Z-codex-ship-operator-experience-handoff-pass.md | — | Existing review and merge gates persist. |

## Implementation plan

- Reuse `.aai/scripts/ride-status.mjs` as the read-only source for resume and local Stop eligibility. Unknown remote PR lookup is an unknown state, never evidence of absence. Preserve the closed ref from the close ledger and branch even if current focus is cleared. The ship prompt may retry lookup but may not create on unknown.
- Update `.aai/SKILL_SHIP.prompt.md`, `.aai/SKILL_HITL.prompt.md`, `.aai/SKILL_MERGE.prompt.md`, and only the validation/PR prompt lines needed for commit-bound sweep ordering. Keep the merge-cleanup preflight as the sole gate and run its printed command byte-for-byte. The prompt's bounded wait does not change merge engine semantics.
- Implement the Stop decision in the read-only status command with a Codex command hook adapter and explicit project-local opt-in documentation in `docs/USER_GUIDE.md`. If Codex exposes no compatible Stop hook in the tested client, the local command remains opt-in and reports that client activation was not verified; no global installation or background process.
- Update `tests/skills/lib/ride-status.test.mjs`, `tests/skills/test-aai-ride-status.sh`, `tests/skills/test-aai-merge-cleanup.sh`, and a scoped operator suite. Add its selector metadata only if the suite is new. Update `tests/skills/lib/prompt-diet-ledger.sh` with measured new prompt bytes and bump the `tests/skills/test-aai-prompt-diet.sh` TEST-012 checkpoint.
- Seam 1: close ledger + branch → ride-status probe → ship resume. TEST-5103/TEST-5104 run actual probe lookups, including the ship retry command against an ordered platform fixture.
- Seam 2: preflight's PR/SHA/check verdict → merge prompt command → cleanup outcome. TEST-5105/TEST-5106 use platform fixtures around the real preflight and cleanup. The retry window is checked in the canonical prompt.
- Seam 3: STATE + ride-status → local Stop decision → Codex hook surface. TEST-5108 crosses local state, decision, and stale turn cleanup; actual client delivery is manual residual risk until observed.
- Seam 4: validation sweep event → tested-input binding → lane-gate/merge preflight. TEST-5109 uses the real event and gate readers with a close-only commit and a changed tested input.
- Registry items closed by this scope: fu-resume-none-hides-unreadable-pr. Other merge/ride-status follow-ups remain outside this operator slice.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-5101 | Spec-AC-01 | contract | tests/skills/test-aai-operator-experience.sh | Ship/HITL/merge genuine choices select native tool when present and identical numbered fallback otherwise. | sed:s/request_user_input/native_choice_disabled/g | green |
| TEST-5102 | Spec-AC-01 | contract | tests/skills/test-aai-operator-experience.sh | Explicit ride-bound answer applies once; blank, stale, and ambiguous replies leave merge and waiver unapproved. | sed:s/blank answer refuses/blank answer accepts/ | green |
| TEST-5103 | Spec-AC-02 | integration | tests/skills/test-aai-ride-status.sh | Closed pushed ref with transient PR unknown remains retryable; recovered PR resumes merge on same ref. | sed:s/pr_lookup_retry ref=/none ref=/ | green |
| TEST-5104 | Spec-AC-02 | integration | tests/skills/test-aai-ride-status.sh | Ship consumes unknown probe without roadmap selection or PR create, then resumes exactly once after recovery. | sed:s/effects.pr_open.state === 'unknown'/effects.pr_open.state === 'done'/ | green |
| TEST-5105 | Spec-AC-03 | integration | tests/skills/test-aai-merge-cleanup.sh | Check the same-PR/SHA retry and no second write contract, and exercise the ready preflight and verified cleanup fixture. | sed:s/expected head matches/expected head ignored/ | green |
| TEST-5106 | Spec-AC-03 | integration | tests/skills/test-aai-merge-cleanup.sh | Check the two-retry time bound and terminal outcomes, and exercise the real refusal preflight fixture. | sed:s/two retries/ten retries/g | green |
| TEST-5107 | Spec-AC-04 | contract | tests/skills/test-aai-operator-experience.sh | Ship/merge milestone fixture gives verified result, action, operator-needed state in at most three lines. | sed:s/Operator needed:/Operator omitted:/ | green |
| TEST-5108 | Spec-AC-05 | integration | tests/skills/test-aai-operator-experience.sh | Opt-in Stop decision continues once for eligible ride and yields on all parked/finished/stopped states; default remains off. | sed:s/e.stop_hook_active === false/e.stop_hook_active === true/ | green |
| TEST-5109 | Spec-AC-06 | integration | tests/skills/test-aai-operator-experience.sh | Scoped test commit precedes full sweep event; close-only commit reuses it and changed tested input refuses reuse at lane-gate. | sed:s/scoped_test_commit/pre_commit_head/ | green |
| TEST-5110 | Spec-AC-06 | contract | tests/skills/test-aai-operator-experience.sh | Prompt additions have measured ledger true-up and bumped TEST-012 checkpoint. | sed:s/codex-ship-operator-experience/codex-ship-credit-removed/ | green |

RED protocol: write each fixture/assertion first, run its exact suite through `bash .aai/scripts/aai-run-tests.sh bash <suite>` against the pre-change tree, and retain the failing output under `docs/ai/tdd/codex-ship-operator-experience/red-TEST-xxx.log` for the hybrid gating rows. Green runs use the same commands and store logs beside them. A manual Codex decision/Stop exercise is recorded separately from automated green runs.

## Verification

- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-operator-experience.sh` → exit 0, TEST-5101/TEST-5102/TEST-5107/TEST-5108/TEST-5109 green; evidence under `docs/ai/tdd/codex-ship-operator-experience/`.
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-ride-status.sh` → exit 0, TEST-5103/TEST-5104 green; same evidence directory.
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-merge-cleanup.sh` → exit 0, TEST-5105/TEST-5106 green; same evidence directory.
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-prompt-diet.sh` → exit 0, byte floor and independent ledger sum pass; TEST-5110 runs through the operator suite.
- Full discovered validation suite through the dispatcher on the scoped test commit when `round-budget.mjs sweep-plan` says full. Record event with exact head and run id, then let existing sweep reuse and merge preflight judge a later close-only commit by tested inputs. Do not claim manual Codex UI behavior from prompt text alone.
- PASS criteria: all ten tests green, all six ACs terminal with cited evidence, independent Validation and Code Review pass, and the Codex manual behavior either observed or disclosed as an unresolved client limitation.

## Evidence contract

- Hybrid: store RED artifact per gating test and the full declared verification matrix; record each command, exit code, path, and tested head SHA. For the prompt-only TEST-5107/TEST-5110, retain the observed RED output and green output as well.
- Implementation and Validation cite the same ref and TEST/AC links in their reports. Code review covers the diff against origin/main, including every prompt, script, test, ledger, and user guide edit. No merge is authorized by this spec.
