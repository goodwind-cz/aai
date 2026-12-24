---
id: tests-audit-first-batch
type: issue
number: 168
status: done
links:
  spec: null
  pr:
    - 764
  commits: []
---

# ISSUE DRAFT: first tests-audit batch, and two false duplicate findings

## Summary

- Merge the real duplicate tests that `/aai-tests-audit` found (CHANGE-0312), remove the references to a deleted script, and fix the audit rule that reported two pairs of different tests as duplicates.

## Current Behaviour (evidence, main at 0e6bf622)

- Five functions run the identical command `docs-audit.mjs --check --strict --no-event` over the repository and assert only its exit code: `test-aai-debug-gate.sh` test_008, `test-aai-verify-gate.sh` test_008, `test-aai-advisory-skills.sh` test_014, `test-aai-hooks-overlay.sh` test_015, `test-aai-constitution.sh` test_010.
- `test-aai-friction-wiring.sh` test_449 and `test-aai-feedback-upsert.sh` test_404 each test their own local copy of the helper `nested_suite_fail` (lines 149 and 54).
- FALSE POSITIVE: `test-aai-debug-gate.sh` test_001 and `test-aai-verify-gate.sh` test_001 have equal text but `GATE_FILE` names a different prompt in each suite.
- FALSE POSITIVE: `test-aai-release-notes.sh` test_6433 and test_6627 pass a different `--test-name-pattern`; `normalizeBody` in `.aai/scripts/lib/tests-audit-core.mjs` rewrites every TEST id to `TEST-#`, including ids that are arguments.
- `close-before-push-guard.mjs` is deleted, but `test-aai-branch-guard.sh:45` still sets an unused `CBPG_SCRIPT`, and `test-aai-close-work-item.sh:92` sets `CLOSE_BEFORE_PUSH_GUARD`, used only by a helper at line 1086.

## Expected Behaviour

- One repository-wide strict-audit test stands in for the five; one shared `nested_suite_fail` has one test; no leftover reference to the deleted script except the test that asserts its absence.
- The audit does not report the two false pairs, and still reports the real ones.

## Acceptance Criteria

- AC-001: Exactly one of the five strict-audit functions remains, and the criteria the other four covered are recorded as covered by it.
- AC-002: `nested_suite_fail` lives in one shared library used by both suites and is tested once with the same assertions.
- AC-003: `CBPG_SCRIPT`, `CLOSE_BEFORE_PUSH_GUARD` and any helper only they fed are gone; the absence test (TEST-006) stays.
- AC-004: The duplicate rule does not flag functions that differ in a TEST id used as an argument, or that read a suite variable with a different value; a fixture of each fails on the old rule.
  - Narrowed by the owner, 2026-12-23: the promise covers the Bash forms listed in decision D5 of the spec; every other form is a known limit, named in the spec and in `docs/product/tests-audit.md`.
  - Narrowed again by the owner, 2026-12-23: a form is promised only as spelled in the TEST-9407 and TEST-9408 fixtures; every other spelling is a known limit.
- AC-005: A full sweep passes after the batch.
- AC-006: A change of only `tests/skills/lib/nested-suite-fail.sh` selects `aai-feedback-upsert` and `aai-friction-wiring` in CI; no other path selects differently.

## Verification

- Fixture tests for AC-004, RED on the old rule; mutation evidence that breaking the audited condition still turns the remaining tests red; one full sweep.

## Notes

- Source: tests-audit report 2026-12-23, checked by reading the test bodies. Follow-up `fu-stale-cbpg-refs-two-suites`.

## Confirmed Scope
Confirmed by: owner, 2026-12-23 (chat answer "1": merge the duplicates and fix the two stale references); the corrected duplicate list and the audit-rule fix confirmed by the orchestrator under the owner's standing grant 2026-12-13, 2026-12-23; the CI selection of the shared library added by the owner (chat answer "2" to the PR #764 merge menu, relayed 2026-12-24)

### Will do
- Reduce the five identical strict-audit tests to one, with proof that criteria and caught mutations stay covered.
- Share `nested_suite_fail` and test it once.
- Remove the stale references to `close-before-push-guard.mjs`.
- Fix the duplicate rule so the two false pairs are not reported.
- Make a change of only `tests/skills/lib/nested-suite-fail.sh` select `aai-feedback-upsert`, which tests it, and `aai-friction-wiring`, which also uses it.

### Won't do
- Remove either test of the two false pairs.
- Touch the other suites that also run the strict audit, the always-skipped tests TEST-313 and TEST-3121, or CI job selection for anything but that one library.
- Add automatic merging of functions to the tool.

### Behaviour changes
- Four fewer strict-audit runs and one fewer helper test per full sweep; the tests-audit report lists fewer duplicates.
- A pull request that changes only the shared library also runs those two suites and their existing companion `aai-layer-profiles`.
