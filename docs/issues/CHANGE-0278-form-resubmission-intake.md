---
id: form-resubmission-intake
type: change
number: 278
status: done
links:
  pr:
    - 613
  commits:
    - 0d1f40e6701ee4f1db91190eb399df7dbaf9739b
---

# Resolve repeated form submissions during intake

## Summary
Use the intake decision flow to specify repeated submission of the same form with the same submission key and payload.

## Motivation / Business Value
An operator should only choose when the project leaves duplicate-request behavior open. The original task continues after the choice.

## Scope
For identical submissions with one key, allow exactly one write. Reuse an applicable project rule or offer the operator the choice of returning the original result or reporting an already processed request. Different payload under the same key is a conflict. Different keys identify separate submissions.

## Affected Area
Normal AAI intake, local panel and chat decision, specification and Planning handoff.

## Desired Behavior
Save the chosen rule in the actual specification. Preserve it exactly once across duplicate answers and process interruption.

## Acceptance Criteria
- AC-001: When one applicable project rule exists, the resulting spec cites it and no question opens.
- AC-002: Otherwise the same question can be answered in chat or panel and ordinary Planning receives the same ref and spec.
- AC-003: Recovery after durable acceptance and after the spec rename leaves precisely one rule and no repeated choice.
- AC-004: The sample form writes one record for an identical repeat under either policy, treats changed payload under the same key as a conflict, and accepts a different key as a separate submission.

## Verification
Use an isolated example project. Read the resulting draft and exercise the form fixture against its resolved behavior. Test competing decisions and interrupt the writer at both save boundaries.

## Constraints / Risks
Keep generated content local. Preserve frozen specs, manual changes and existing CSV behavior.
