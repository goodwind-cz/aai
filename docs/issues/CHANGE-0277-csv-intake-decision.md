---
id: csv-intake-decision
type: change
number: 277
status: done
links:
  pr:
    - TBD
  commits:
    - 0d1f40e6701ee4f1db91190eb399df7dbaf9739b
---

# Resolve CSV row errors during intake

## Summary
Use project evidence or one operator decision to specify how a CSV import handles a batch containing an invalid row.

## Motivation / Business Value
An operator should only choose when the project leaves a material behaviour open. Work continues from the same intake.

## Scope
Integrate the verified local decision mechanism with the normal AAI intake and planning handoff. Exercise an example import with all-valid input and mixed input.

## Affected Area
Intake prompts, vendored decision tooling, draft specification, Codex and Claude Code operator flows.

## Desired Behavior
Consult relevant project requirements, importer code and tests. When the rule is missing, offer the same atomic or partial import choice in the chat and local panel. Once a choice is saved, continue without another operator action.

## Acceptance Criteria
- AC-001: A supported, applicable project rule produces a source-cited specification without a question.
- AC-002: A missing rule offers one decision. Either surface supplies the winning answer and the original intake continues.
- AC-003: Process loss after the answer or specification write and competing deliveries produce exactly one specification rule while preserving unrelated text.

## Verification
Exercise the intake in isolated example projects and examine the actual specification and next planning step. Check a valid batch and a batch with an invalid row.

## Constraints / Risks
Keep generated project content local, preserve human edits and frozen specifications, and distinguish contradictions from an established rule.
