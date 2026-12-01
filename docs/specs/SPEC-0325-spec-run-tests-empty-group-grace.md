---
id: spec-run-tests-empty-group-grace
type: spec
number: 325
status: done
frozen_sha256: b7d03de5371a6053a438a8125f37a7d8b7b44e89a76a4bcd15436cb4b619888d
ceremony_level: 1
links:
  requirement: run-tests-empty-group-grace
  rfc: null
  pr: []
  commits: []
---

# Observe the empty-group grace branch directly

Ceremony justification: This is a single test-file correction to TEST-028; the POSIX wrapper and its public behavior do not change.

SPEC-FROZEN: true

## Links

- Requirement: docs/issues/ISSUE-0131-run-tests-empty-group-grace.md
- Technology contract: docs/TECHNOLOGY.md
- Registry items closed by this scope: none. Open wrapper follow-ups concern other behavior and remain open.

## Implementation strategy

- Strategy: loop
- Rationale: One focused test edit, with an observed failing disposable mutant and green runs of the declared tests, is proportionate to a test-only fix. The RED observation may be stored in `docs/ai/tdd/` for review but is not a TDD phase gate.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The shipping diff is limited to one test file; the adversarial wrapper mutation must be made only in a disposable copy. The existing scoped checkout is already isolated.
- User decision: undecided
- Base ref: main
- Inline review scope: tests/skills/test-aai-run-tests.sh

## Acceptance Criteria Mapping

- Intake expected behavior → Spec-AC-01: WHEN the real POSIX wrapper runs a trivial command whose process group is empty at reap, TEST-028 SHALL observe zero one-second grace sleeps made by the wrapper process and a zero exit code. Verification: `bash .aai/scripts/aai-run-tests.sh env bash tests/skills/test-aai-run-tests.sh 028` exits 0 and prints `PASS: ...TEST-028...`; the test's own assertion checks the parent PID of each intercepted sleep, so the watchdog's separate process does not count. A wall-clock cutoff is not an assertion.
- Intake adversarial verification → Spec-AC-02: WHEN a disposable wrapper copy is changed so the empty-group path takes the one-second grace, the revised TEST-028 SHALL exit nonzero and name the observed wrapper-process sleep. Verification: `AAI_RUN_TESTS_SCRIPT=<absolute disposable mutant path> bash .aai/scripts/aai-run-tests.sh env bash tests/skills/test-aai-run-tests.sh 028` exits 1 with a TEST-028 failure naming the grace sleep; record the exact mutation and output. The mutant path is never under the shipping tree.
- Intake preservation → Spec-AC-03: WHEN the complete `aai-run-tests` suite runs through the canonical wrapper, TEST-029 SHALL still prove the surviving TERM trapper completes within grace and the TERM ignorer is killed; the suite SHALL exit 0. Verification: `bash .aai/scripts/aai-run-tests.sh env bash tests/skills/test-aai-run-tests.sh` exits 0 and prints PASS lines for TEST-028, TEST-029 and the selected suite.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the empty group is reaped THEN TEST-028 SHALL observe zero wrapper-process grace sleeps and exit 0. | done | docs/ai/reports/VALIDATION-20261130T225350Z-run-tests-empty-group-grace.md | — | — |
| Spec-AC-02 | WHEN the empty-group branch is mutated to sleep THEN TEST-028 SHALL fail on the observed wrapper-process sleep. | done | docs/ai/reports/VALIDATION-20261130T225350Z-run-tests-empty-group-grace.md | — | — |
| Spec-AC-03 | WHEN the full wrapper suite runs THEN TEST-029 SHALL keep proving grace and KILL for survivors, with suite exit 0. | done | docs/ai/reports/VALIDATION-20261130T225350Z-run-tests-empty-group-grace.md | — | — |

## Implementation plan

- Change only `tests/skills/test-aai-run-tests.sh` TEST-028. Run a trivial command through `$RUN_TESTS_SCRIPT` with a fixture `sleep` shim on `PATH`; have the shim log its argument and actual parent PID, then call the real sleep. Assert inner wrapper exit 0 and no one-second sleep whose parent PID equals the inner wrapper PID. The watchdog is a separate process and can call sleep without causing a false failure. Keep the fixture local to TEST-028 and clean it up with the suite's existing temp handling.
- Before counting green evidence, make one disposable wrapper copy and force the empty-group reap to sleep in its parent process; run TEST-028 against that copy and record the failing assertion. Never mutate `.aai/scripts/aai-run-tests.sh` in the scoped checkout.
- Keep TEST-029 unchanged and run the complete suite through the canonical wrapper. The seam is the test fixture's PATH shim observing the real wrapper process; the second seam is the full suite's TEST-029 survivor fixture exercising the same reap function's positive branch.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-run-tests.sh | `bash .aai/scripts/aai-run-tests.sh env bash tests/skills/test-aai-run-tests.sh 028` exits 0 after asserting no wrapper-parent one-second sleep and no elapsed-time cutoff. | Force the empty-group branch to call `sleep 1` in a disposable wrapper copy. | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/test-aai-run-tests.sh | `AAI_RUN_TESTS_SCRIPT=<absolute disposable mutant path> bash .aai/scripts/aai-run-tests.sh env bash tests/skills/test-aai-run-tests.sh 028` exits 1 and reports the observed wrapper-parent sleep. | Force the empty-group branch to call `sleep 1` in that disposable wrapper copy. | green |
| TEST-003 | Spec-AC-03 | integration | tests/skills/test-aai-run-tests.sh | `bash .aai/scripts/aai-run-tests.sh env bash tests/skills/test-aai-run-tests.sh` exits 0, including TEST-029's trapper marker and killed ignorer assertions. | Remove the positive grace branch only in a disposable wrapper copy; TEST-029 must fail. | green |

## Verification

- Run TEST-028 against the real wrapper and against the disposable mutant; save the commands, exit codes, and output in `docs/ai/tdd/run-tests-empty-group-grace/`.
- Run the complete suite through the canonical wrapper and retain its output in `docs/ai/tdd/run-tests-empty-group-grace/`.
- PASS requires every Test Plan row green and every Spec-AC terminal with evidence. Planning has not run these implementation checks.

## Evidence contract

- Record the ref id, Spec-AC and TEST links, exact command, exit code, output path, and diff range in implementation and validation reports. The loop strategy requires per-test green runs and observed RED proof; storage of the RED output is optional, though recommended for this regression.
- Review scope: `tests/skills/test-aai-run-tests.sh` against `main`.
