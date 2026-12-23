---
id: tests-audit-with-remediation
type: change
number: 312
status: done
links:
  spec: null
  pr:
    - 760
  commits: []
---

# CHANGE DRAFT: tests audit with approved remediation (/aai-tests-audit)

## Summary

- Add `/aai-tests-audit`, the test counterpart of `/aai-docs-audit`: a read-only report of orphan, duplicate, stale, never-failing and always-skipping tests, plus an operator-approved remediation mode that reduces the suite to the necessary minimum without losing coverage.

## Motivation / Business Value

- `tests/skills/` holds 158 suites and nothing reviews them for redundancy; sweeps cost about 30 minutes.
- `/aai-test-canon` restructures tests per domain but keeps every test and adds stubs; it does not reduce.
- The hygiene ratchets catch single patterns (degenerate passes, `grep -q` pipes, nested suites), not redundant or obsolete tests.
- Owner request, chat 2026-12-23: a docs-audit-like review of tests with a way to fix it, reducing to the minimum while nothing is left out.

## Scope

- In scope:
  - Report (read-only): orphan suites (not in `tests/skills/suite-map.yaml` or never executed), duplicates (same TEST-id in more than one place, near-identical assertions), stale tests (reference a script, spec or doc id that no longer exists), never-failing tests (no mutation turns them red), always-skipping tests.
  - Test-to-acceptance-criteria traceability, reusing the `test-canon.mjs --phase1` matrix.
  - Remediation mode, operator-approved per batch: merge duplicates, move unnecessary tests with `git mv` to `tests/_archive/` with a reason and back-link. A test may be removed only when every acceptance criterion it covers and every mutation it catches stays covered by a remaining test; otherwise it is labelled suspect and kept. Each batch is followed by a full sweep and the mutation gate.
  - Only the CI wiring changes the moves require (suite-map, suite weights, pins).
- Out of scope:
  - Permanent deletion; any change without approval.
  - Rewriting tests into the canon structure; new tests for uncovered criteria.
  - Changing how CI selects jobs.
  - Tests whose behaviour no acceptance criterion describes (kept untouched).

## Acceptance Criteria

- AC-001: The report lists each finding with its class, the test file and TEST-id, and the evidence (missing path, duplicate location, mutation result, skip count); it writes nothing outside its report.
- AC-002: A test is proposed for removal only with recorded proof that its criteria and caught mutations are covered by remaining tests; without that proof it is reported as suspect.
- AC-003: Remediation runs only on an approved batch; it uses `git mv` into `tests/_archive/`, adds a reason and back-link, and deletes nothing.
- AC-004: After a remediation batch, the full sweep and mutation gate are run and their results recorded; a red result stops further batches.
- AC-005: Re-running the report after remediation is idempotent and does not report archived tests as orphans.

## Verification

- Fixture repository with planted orphan, duplicate, stale, never-failing and skipping tests; tests for AC-001..AC-005.
- One real report over this repository presented to the owner before any batch is approved.

## Notes

- Source: owner chat 2026-12-23; design choice audit-with-remediation over canon extension (canon reorganises, audit reduces).

## Confirmed Scope
Confirmed by: owner, 2026-12-23 (menu answer "Potvrdit a spustit")

### Will do
- Read-only report: orphan, duplicate, stale, never-failing and always-skipping tests, with evidence.
- Test-to-acceptance-criteria traceability (from test-canon phase 1).
- Approved, batched remediation: merge duplicates, `git mv` to `tests/_archive/` with reason; removal only with proof that criteria and mutations stay covered, else suspect and kept; full sweep and mutation gate after each batch.
- Only the CI wiring changes the moves require.

### Won't do
- Permanent deletion or unapproved changes.
- Canon restructuring or new tests for uncovered criteria.
- Changes to CI job selection.
- Touching tests whose behaviour no criterion describes.

### Behaviour changes
- New manual-only skill `/aai-tests-audit` and its script.
- Approved remediation shrinks `tests/skills/` and adds to `tests/_archive/`.
