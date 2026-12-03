---
id: spec-risk-based-test-plan
type: spec
number: 336
status: done
frozen_sha256: 95a472255ecff1d430367eb343c115310ee0f692a9a6bf7e755219aa966d8105
ceremony_level: 2
links:
  requirement: docs/issues/CHANGE-0281-risk-based-test-plan.md
  pr: []
  commits: []
---

# Select specification tests by risk

SPEC-FROZEN: true

## Links

- Requirement: docs/issues/CHANGE-0281-risk-based-test-plan.md
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy

- Strategy: direct
- Rationale: Target the workflow instructions and extend the existing integration fixtures for the two changed cases.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The change is isolated in a clean clone of main.
- User decision: inline
- Base ref: origin/main
- Inline review scope: Planning, Validation, the spec template, the existing intake suite, prompt-diet accounting, and delivery documents in this branch's diff.

## Constitution deviations

None.

## Acceptance Criteria Mapping

- AC-001 maps to Spec-AC-01 and TEST-001.
- AC-002 maps to Spec-AC-02 and TEST-002.
- AC-003 maps to Spec-AC-03 and TEST-003.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | WHEN Planning defines the tests it SHALL select relevant invalid and boundary cases by failure impact and reuse equivalent coverage. Validation SHALL check the chosen risks and observable effects. | done | `docs/ai/reviews/REVIEW-risk-based-test-plan.md` (workflow wiring and two Planning runs) | — | TEST-001 |
| Spec-AC-02 | WHEN a CSV batch includes one or more invalid quantities the example SHALL report each rejected row and retain the existing records. Only the partial policy stores the valid new rows. Quantity one SHALL be accepted at the floor. | done | `docs/ai/reviews/REVIEW-risk-based-test-plan.md` (CSV inventory and rejected rows) | — | TEST-002 |
| Spec-AC-03 | WHEN the same form key is retried the example SHALL keep one stored record with the original payload. A different payload SHALL report a conflict. An equal payload with a new key SHALL create a second record. | done | `docs/ai/reviews/REVIEW-risk-based-test-plan.md` (form retry and stored payload) | — | TEST-003 |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-001 | Spec-AC-01 | integration | tests/skills/csv-intake-decision.test.mjs | Check the role and template wiring. Produce two plans from the actual prompts in disposable target projects and check each plan's selected risk, input and observable. | — direct strategy | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/csv-intake-decision.test.mjs | Use an all-valid batch, a batch with one invalid quantity (zero) and a mixed batch with nonnumeric and fractional quantities, under both policies. Check rejected rows and stored inventory. Use value, type and row-count mutants to prove the assertions bite. | — direct strategy | green |
| TEST-003 | Spec-AC-03 | integration | tests/skills/csv-intake-decision.test.mjs | Exercise both retry outcomes and a conflicting payload and independently inspect the stored data. Verify the preservation assertion detects a silent overwrite. | — direct strategy | green |

## Verification

Run the intake, spec tools, and prompt-diet checks with the canonical wrapper. The underlying application behavior is exercised in disposable fixture projects using the actual AAI draft produced by intake.

Registry items closed by this scope: none.
