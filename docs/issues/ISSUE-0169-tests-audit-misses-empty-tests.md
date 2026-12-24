---
id: tests-audit-misses-empty-tests
type: issue
number: 169
status: done
links:
  spec: null
  pr:
    - 778
  commits: []
---

# ISSUE DRAFT: tests audit reports zero never-failing tests while seven assert nothing

## Summary

- `/aai-tests-audit` (CHANGE-0312) finds a never-failing test only through a stored mutation record. Seven tests that only print a pass line are not reported, and the report does not say how many tests it could not judge.

## Current Behaviour (evidence, main checkout at 0e6bf622, 2026-12-23)

- The report says `Never-failing: 0`, with 1128 mutation records for 4095 shell test functions.
- These functions hold only log lines and are still called from their suites:
  - `tests/skills/test-aai-close-work-item.sh`: test_061, test_064, test_065 (retired per SPEC-0227).
  - `tests/skills/test-aai-release.sh`: test_625, test_626, test_627, test_648.
- A plain text scan also matches functions inside fixture heredocs in `test-aai-mutation-gate.sh` and `test-aai-test-canon.sh`; those are not real tests of the suite.

## Expected Behaviour

- A test function with no check in it is reported as never-failing without needing a mutation record.
- The report states how many tests have no mutation record, so a zero is not read as proof.
- The seven empty tests are gone.

## Acceptance Criteria

- AC-001: A function whose body holds only log, echo or no-op lines is reported as never-failing with that evidence; a function with any command that can fail is not.
- AC-002: Functions inside heredoc fixtures are not reported.
- AC-003: The report digest names the number of test functions without a conclusive mutation record next to the never-failing count.
- AC-004: The seven functions and their calls are removed, their retired TEST ids stay traceable to the spec that retired them, and the report over this repository lists none of them.
- AC-005: A full sweep passes.

## Verification

- Fixture tests for AC-001 to AC-003, RED on the old engine; the report over this repository before and after; one full sweep.

## Notes

- Source: self-run of the audit, 2026-12-23. Starts after `tests-audit-first-batch`, which edits the same engine and suite.

## Confirmed Scope
Confirmed by: owner, 2026-12-23 (chat answer "1": run this before the release)

### Will do
- Report test functions without any check as never-failing.
- State the number of tests without a conclusive mutation record in the report.
- Remove the seven empty tests and their calls.

### Won't do
- Create mutation records for unjudged tests.
- Remove or change any test that checks something.
- Touch the always-skipped tests TEST-313 and TEST-3121, or CI job selection.

### Behaviour changes
- The report can list more never-failing findings and has one more figure in its digest; seven fewer pass lines per full sweep.
