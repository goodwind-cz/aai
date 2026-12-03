---
id: risk-based-test-plan
type: change
number: 281
status: done
capability: risk-based-test-plan
links:
  spec: spec-risk-based-test-plan
  pr: []
  commits: []
---

# Select specification tests by risk

## Summary

Make Planning choose negative and boundary inputs that can expose a meaningful failure. Make Validation check the chosen coverage and its observable effects.

## Motivation / Business Value

A user should get credible checks for likely or costly defects with fewer equivalent cases to run and maintain.

## Scope

- Acceptance criteria and targeted test selection in Planning, the spec template, and Validation.
- Executable intake examples for CSV imports and repeated form submissions.
- Companion prompt accounting and the existing test evidence contract.

## Affected Area

AAI Planning, Validation, and the CSV and form intake verification suite.

## Desired Behavior (To-Be)

Choose cases from project rules and concrete failure effects. Group equivalent inputs, reuse relevant coverage, and verify persisted state where failure can cause partial, duplicate, or overwritten writes. Record material gaps explicitly.

## Acceptance Criteria

- AC-001: Planning and Validation use a short shared contract for risk, representative inputs, relevant boundaries, and observable results.
- AC-002: CSV examples cover malformed quantities, the inclusive lower boundary, and stored rows under each documented batch policy.
- AC-003: Form examples check identical repeats, key conflicts with changed payload, and a distinct key, with the original payload preserved.

## Verification

Run the shipped intake integration suite and prompt checks. Use disposable target-project examples to exercise the Planning instructions against known CSV and form rules.

## Constraints / Risks

Use the current role prompts and test-plan format. Scope checks to the affected behavior and continue to honor required suite gates.
