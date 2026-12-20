---
id: spec-state-suite-ci-baseline
type: spec
number: 395
status: done
frozen_sha256: b48396530e7c515658bf9577aaf1b153a8d38e21bba81c02ea7544c77a1f7de6
ceremony_level: 2
user_visible: false
product_doc: skip — internal CI verification and timing
links:
  requirement: state-suite-ci-baseline
  rfc: smaller-node-core-and-faster-feedback
  pr:
    - TBD
  commits: []
---

# Establish a completed aai-state CI baseline

SPEC-FROZEN: true

## Links

- Requirement: state-suite-ci-baseline
- Parent: RFC-0017
- Technology contract: docs/TECHNOLOGY.md
- Registry items closed by this scope: none.

## Confirmed Scope

Confirmed by: user in chat, 2026-12-20

### Will do
- Initialize missing state for `aai-state` in its disposable test checkout and verify isolation with a regression test.
- Record a completed hosted CI baseline and reconcile phase 0 of RFC-0017 with the observed result.

### Won't do
- Changes to production state behavior, pricing, unrelated test suites, or the rest of the RFC rollout.

### Behaviour changes
- Fresh isolated framework runs can execute the state guard cases without requiring a developer's saved state.
- The baseline will distinguish `PASS` from `SKIP` and keep any timing claim tied to its run.

## Implementation strategy

- Strategy: loop
- Rationale: One shared execution path and its real isolation fixture cover the behavior, with a hosted smoke point for calibration.

## Isolation and review

- Worktree recommendation: optional
- Worktree rationale: The dedicated checkout keeps the original Cloud workspace and its local metrics intact.
- Base ref: origin/main
- Inline review scope: test framework and isolation regression, intake and spec, RFC-0017 phase 0 evidence, and generated index and lifecycle ledger companions.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a fresh disposable checkout runs aai-state, the framework SHALL initialize missing canonical STATE from the repository template and run the complete suite. | done | [isolated state suite PASS](https://github.com/goodwind-cz/aai/actions/runs/50696548219/job/156435695033) | — | No change to a seeded existing file |
| Spec-AC-02 | The initialization SHALL leave the caller and neighboring suite checkouts untouched, including in the concurrent execution path. | done | [suite isolation regression PASS](https://github.com/goodwind-cz/aai/actions/runs/50696548219/job/156435695033) | — | Isolation regression fixture |
| Spec-AC-03 | A successful hosted invocation SHALL report aai-state PASS with an observed duration and the exact run and commit. Record the evidence in RFC-0017 phase 0. | done | [aai-state PASS (57.0s)](https://github.com/goodwind-cz/aai/actions/runs/50696548219/job/156435695033) | — | Prior skip data is not a successful timing |

## Test Plan

| TEST | Spec-AC | Type | Where | What | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-framework.sh | Run selected aai-state on a fresh checkout; verify isolated PASS and no caller STATE. | none | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/test-aai-suite-isolation.sh | Run the state and neighboring fixture suites concurrently; verify state is visible only to aai-state. | none | green |
| TEST-003 | Spec-AC-03 | integration | .github/workflows/skill-suite.yml | Capture a completed hosted runner PASS line, stable commit identity and measured suite duration. | none | green |

## Verification

- Use the existing test wrapper for the focused isolation case. Save RED on the original framework and GREEN with isolated state initialization.
- Run the selected framework aai-state case against a clean detached checkout. Keep PASS, SKIP, and FAIL separate.
- Check the hosted run logs for the suite result before reconciling RFC-0017.

## Constitution deviations

None.
