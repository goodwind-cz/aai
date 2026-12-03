---
id: intake-project-rules
type: change
number: 280
status: done
capability: intake-project-rules
links:
  pr: []
  commits: []
---

# Check project rules before asking during intake

## Summary

Resolve intake details from the request and current project evidence before asking the operator for a product decision.

## Motivation / Business Value

A question should resolve a decision that changes the delivered behavior or is needed to proceed safely. Existing intake prompts can ask through a checklist before looking for rules and can request process preferences after the product decision.

## Scope

- Shared decision triage in the intake router and all eight direct entry points.
- The existing CSV and form decision flows across chat and the local panel.
- Optional intake metrics and implementation preferences when requested.
- Existing durable decision application and recovery.

## Affected Area

AAI intake prompts and the existing intake decision menu.

## Desired Behavior (To-Be)

Use one applicable, current source to resolve a project rule. Gather relevant policy and behavior before asking. State reversible assumptions. For an unresolved blocking decision, offer a short menu with a recommended option and its reason.

## Acceptance Criteria

- AC-001: All intake entry points check the request and relevant project evidence before asking. When these resolve the task, no unsolicited questions are needed.
- AC-002: A missing or conflicting material decision produces one menu with a recommendation and viable alternatives. The existing CSV and form flows share the choices across chat and panel.
- AC-003: One accepted answer flows into the existing draft and Planning. Recovery reuses it without a second question or write.

## Verification

Run the intake, implementation-mode and prompt-diet suites. Exercise known, missing and conflicting rules and both response transports through the shipped commands.

## Constraints / Risks

Keep the normal intake type, artifact validation, approval, and same-session recovery contracts. Keep metrics and implementation choices available on explicit request.
