---
id: local-control-skill-launcher
type: change
number: 285
status: done
user_visible: true
capability: live-agent-dashboard-served-locally
links:
  requirements: [local-project-control-dashboard]
  pr:
    - TBD
  commits: []
---

# Launch installed AAI skills from the project dashboard

## Summary

Add a searchable AAI skill catalog with contextual help and durable draftless runs. Keep direct access to the settings agent inventory and compact recent-work history.

## Motivation / Business Value

Operators should be able to run tasks such as a documentation audit directly from the dashboard, inspect the result and continue with the same project context.

## Scope

- Discover installed AAI wrappers for the selected checkout, identify supported browser actions and show their documented inputs and effects.
- Introduce typed local action receipts and provide a documentation audit as the first verified execution path. Preserve the existing role and decision checkpoints.
- Present compact recent completed history and supported harness choices. The project roadmap, update UI, production actions and configuration forms have their own acceptance criteria in the parent PRD.

## Affected Area

The loopback dashboard, installed skill discovery, checkout-bound operations and local result history.

## Desired Behavior (To-Be)

Search the installed catalog by name or documented purpose. Select a checkout and an available action. A read-only audit can run without a draft. The result remains available after browser refresh and uses the original run ID. A client or skill without a supported action explains the prerequisite.

## Acceptance Criteria

- AC-001: The board shows five recent completed items sorted by evidence date, paginates history, and reports CLI and desktop client detection independently from launch support.
- AC-002: The catalog uses installed wrappers, shows contextual help and supports browser-local favorites. A forged skill or checkout cannot start a process.
- AC-003: A dashboard documentation audit uses the installed canonical script and its read-only mode. Result, target and execution time persist with the same run across reload. A repeated submission cannot start a duplicate run for the same action and scope.
- AC-004: Loss of a runner or failed script produces an attributable interrupted or failed receipt. The dashboard can read and inspect that evidence after restart.

## Verification

Run checkout-bound HTTP and local runtime fixtures through the canonical test wrapper. Inspect the catalog, result and history in Codex Desktop. Cover a missing launcher and unavailable skill, a forged request and simultaneous start.

## Constraints / Risks

Use the existing loopback boundary, typed executable and args, and one live mutation slot per checkout. Show docs audit as read-only. Expose existing skill policy where installed. Keep writes bound to explicit owner actions. No secret references were introduced.

## Notes

Enables parent PRD AC-011, AC-013, AC-014 and AC-018. The preview history and agent settings are existing work to verify with this delivery.
