---
id: spec-stale-open-90d-time-bomb
type: spec
number: 324
status: done
frozen_sha256: 42166cb0c39585ad8d34c09752337e03fa0aec3243e10b2c9d4736ea4caab7a6
ceremony_level: 2
links:
  requirement: stale-open-90d-time-bomb
  rfc: null
  pr: []
  commits: []
---

# Keep checks stable when backlog drafts age or are deferred

## Links
- Requirement: docs/issues/ISSUE-0130-stale-open-90d-time-bomb.md
- Technology contract: docs/TECHNOLOGY.md
- Historical window: PR #602, ec9bb00b..0abe784a

## Implementation strategy
- Strategy: loop
- Rationale: The behavior is narrow and already has observed failing fixture and live-corpus tests. One focused implementation pass must turn those probes green and run the affected suites.

## Isolation and review
- Worktree recommendation: not_needed
- Worktree rationale: A dedicated checkout already exists at /private/tmp/aai-defer-stale-backlog-pr; no new worktree is needed for this focused change.
- User decision: undecided
- Base ref: origin/main
- Worktree branch/path: /private/tmp/aai-defer-stale-backlog-pr
- Inline review scope: .aai/scripts/docs-audit.mjs, .aai/scripts/close-reconcile.mjs, tests/skills/test-aai-docs-audit.sh, tests/skills/test-aai-deslop.sh, tests/skills/test-aai-doc-numbering.sh, tests/skills/test-aai-close-reconcile.sh, docs/issues/ISSUE-0044-tripwire-reporting-and-run-dir-residuals.md, CHANGELOG.md, docs/issues/ISSUE-0130-stale-open-90d-time-bomb.md, and this spec, against origin/main

## Acceptance Criteria Mapping
- Maps to: Intake Expected Behavior, live audit verdict. Spec-AC-01: WHEN a valid issue is stale only by age, the ordinary `--check --no-event` audit SHALL report its probable-stale-open finding and NEEDS-TRIAGE with exit 0; `--stale-open-advisory` SHALL retain the finding and report CLEAN with exit 0. Verification: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-docs-audit.sh`; TEST-002's stale fixture assertions pass. Evidence: suite log and /private/tmp/aai-stale-open-red.log (pre-change RED).
- Maps to: Intake Expected Behavior, other findings. Spec-AC-02: WHEN the advisory mode sees stale age and a separate drift finding, it SHALL report NEEDS-TRIAGE; strict failure behavior SHALL remain governed by the existing audit checks. Verification: the same docs-audit suite; TEST-002's mixed-fixture and existing strict checks pass. Evidence: suite log.
- Maps to: Intake Impact, live-corpus checks. Spec-AC-03: WHEN repository backlog drafts cross 90 days, live-corpus assertions in deslop, doc numbering, docs content, and the tripwire consumer SHALL still accept a CLEAN advisory audit while naming stale findings, with all four suites exiting 0. Verification: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-deslop.sh`, `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-numbering.sh`, `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-docs-audit.sh`, and `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-repo-tripwire.sh`. Evidence: suite logs; /private/tmp/aai-stale-open-red.log records the pre-change fixture RED.
- Maps to: Intake Expected Behavior, deferred close. Spec-AC-04: WHEN a deferred document has a matching latest `doc_lifecycle` transition to deferred, close-reconcile SHALL omit terminal-without-telemetry for that document; a later reopen or a done document without delivery evidence SHALL still produce terminal-without-telemetry. Verification: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-close-reconcile.sh`; TEST-524's three fixture arms pass. Evidence: suite log and /private/tmp/aai-defer-close-fixture-red.log (pre-change RED).
- Maps to: Intake Notes, record reconciliation. Spec-AC-05: WHEN the issue and release note changes are reviewed, ISSUE-0044 SHALL cite verified PR #601 run-directory and registry evidence while retaining deferred status, and CHANGELOG.md SHALL state the two shipped CLI behaviors. Verification: `git diff --check` exits 0 and `git diff -- docs/issues/ISSUE-0044-tripwire-reporting-and-run-dir-residuals.md CHANGELOG.md` contains those claims. Evidence: scoped diff and verified historical record cited in the issue.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN age alone marks an issue stale, the ordinary audit SHALL ask for triage and advisory mode SHALL report CLEAN while retaining the finding. | done | docs/ai/reports/VALIDATION-20261130T173821Z-stale-open-90d-time-bomb-round3.md | — | — |
| Spec-AC-02 | WHEN other drift accompanies stale age, advisory mode SHALL still ask for triage. | done | docs/ai/reports/VALIDATION-20261130T173821Z-stale-open-90d-time-bomb-round3.md | — | — |
| Spec-AC-03 | WHEN the live backlog ages, the four corpus-consuming suites SHALL pass using the advisory verdict. | done | docs/ai/reports/VALIDATION-20261130T173821Z-stale-open-90d-time-bomb-round3.md | — | — |
| Spec-AC-04 | WHEN latest lifecycle evidence confirms deferral, close reconciliation SHALL accept it while refusing reopened or unsupported done items. | done | docs/ai/reports/VALIDATION-20261130T173821Z-stale-open-90d-time-bomb-round3.md | — | — |
| Spec-AC-05 | WHEN delivery documentation is reviewed, it SHALL accurately reconcile ISSUE-0044 and describe both CLI changes. | done | docs/ai/reports/VALIDATION-20261130T173821Z-stale-open-90d-time-bomb-round3.md | — | — |

## Implementation plan
- Add an opt-in advisory verdict for age-only stale-open findings to `.aai/scripts/docs-audit.mjs`; preserve finding visibility, default triage, and other classifications.
- Use the advisory mode only at live-corpus regression assertions. Fixture tests exercise both modes and mixed findings.
- In `.aai/scripts/close-reconcile.mjs`, use the latest matching lifecycle state to recognize an intentional deferral without weakening done delivery evidence.
- Reconcile ISSUE-0044 narrowly against verified #601 run-directory and registry records; document the shipped CLI changes in CHANGELOG.md.
- Registry items to close after validation: `fu-stale-open-90d-time-bomb` and `fu-docs-content-1349-stale-time-bomb`. Other `ci-flake-root-causes` findings are out of scope.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-002 | Spec-AC-01, Spec-AC-02 | int | tests/skills/test-aai-docs-audit.sh | Backdated issue yields default NEEDS-TRIAGE and advisory CLEAN with finding visible. Mixed stale and false-done findings still yield NEEDS-TRIAGE. | Remove the advisory tally exclusion or exclude all drift classes; the corresponding fixture must redden. | green |
| TEST-028 | Spec-AC-03 | int | tests/skills/test-aai-deslop.sh | Live-corpus deslop assertion uses advisory audit. | Drop advisory flag; live corpus must redden. | green |
| TEST-013 | Spec-AC-03 | int | tests/skills/test-aai-doc-numbering.sh | Live-corpus numbering assertion uses advisory audit. | Drop advisory flag; live corpus must redden. | green |
| TEST-1349 | Spec-AC-03 | int | tests/skills/test-aai-docs-audit.sh | Live-corpus docs-content assertion uses advisory audit. | Drop advisory flag; live corpus must redden. | green |
| TEST-006 | Spec-AC-03 | int | tests/skills/test-aai-repo-tripwire.sh | Tripwire accepts the four green consuming suites. | Drop one consumer's advisory flag; tripwire must redden. | green |
| TEST-524 | Spec-AC-04 | int | tests/skills/test-aai-close-reconcile.sh | Matching deferral accepted; reopened and done controls refused. | Ignore lifecycle state; deferred fixture must redden. | green |
| TEST-4202 | Spec-AC-05 | inspection | docs/issues/ISSUE-0044-tripwire-reporting-and-run-dir-residuals.md | Review scoped issue and changelog diff against verified evidence. | Remove #601 link or one CLI release note; scoped review must reject. | green |

## Verification
- First read the observed RED logs: /private/tmp/aai-stale-open-red.log and /private/tmp/aai-defer-close-fixture-red.log. The live-corpus historical RED is bound to ec9bb00b..0abe784a. Record any unobserved RED arm honestly.
- Run the five named suites through the canonical POSIX wrapper from the repository root. Capture per-suite exits and logs. For TEST-4202, inspect `git diff --check` and the scoped documentation diff.
- Replay close-reconcile over the fixed PR #602 window in a disposable copy; require CLEAN for intentional deferrals and refusal controls in TEST-524.
- Validation records evidence for all planned TEST rows. Closeout records terminal AC rows after independent validation and review.

## Evidence contract
- Implementation records per-test green exits and scoped diff. Loop strategy requires observed RED proof; RED artifact storage is optional.
- Validation independently runs the five suites, checks the fixed historical replay, reads the scoped diff, and records its verdict in a report under docs/ai/reports/.
- Code review covers the exact inline review scope above. Do not claim CI or PR readiness from local logs alone.

SPEC-FROZEN: true
