---
id: risk-based-test-plan
type: product
capability: risk-based-test-plan
status: current
delivered_by:
  - risk-based-test-plan
spec: docs/specs/SPEC-0336-spec-risk-based-test-plan.md
updated: 2026-12-03
---

# Select tests by risk

## What it does

Planning chooses cases for rules that can fail in meaningfully different ways.
The Test Plan names a representative input, the failure it detects, and the
observable response or state. Existing assertions can cover these cases.
Validation checks the plan against the affected rules and confirms that the
selected tests observe the intended effects.

## How to use it

Describe the rule and any limits in the intake. Planning can derive most
cases from the rule, the code, and existing tests. Give data-integrity risks
priority and combine representative inputs where one run can prove their
different outcomes.

| Rule | Selected cases | What to observe |
| --- | --- | --- |
| CSV accepts positive integer quantities | All-valid batch including quantity 1. Batch with one invalid quantity at zero. Mixed batch containing a nonnumeric quantity and a fractional number. | The atomic policy writes zero new records for either rejected batch. The partial policy writes just the valid rows. Both report each rejected line and preserve existing inventory. |
| A form submission key may be retried | First submission, identical repeat, changed payload with the same key, identical payload with a new key. | Use the configured repeat response. Reject the conflicting payload and preserve the original stored value. The new key creates a second record. |

The examples combine checks for distinct behaviors. Another nonnumeric
quantity covers the same numeric failure. Repeating the same payload with
another new key covers the same independent-write behavior.

## Data model

Use the existing Spec-AC and Test Plan rows. The description names the
input, expected effect, and any existing test it reuses. Record material
untested risks and their rationale in the plan.

## Interfaces and contracts

Planning selects the cases and Validation checks their outcomes. The
existing spec, suite, and verification gates apply to the selected plan.
The CSV and form examples are disposable integrations that use the rule
published by AAI intake.
