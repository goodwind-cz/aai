---
id: dual-surface-decision-prototype
type: change
number: 276
status: done
links:
  pr:
    - TBD
  commits:
    - 0d1f40e6701ee4f1db91190eb399df7dbaf9739b
---

# Continue an agent task from either decision surface

## Summary

Prototype a two-option product decision that can be answered in the agent chat or a local browser. Either answer should continue the same task.

## Motivation / Business Value

Operators should answer once, through the surface they already use.

## Scope

A local demonstration with a bounded sample effect, a real Codex Desktop chat and a real Claude Code terminal. Store local runtime data separately for each run.

## Affected Area

Local agent integrations and decision presentation.

## Desired Behavior (To-Be)

Accept the first valid answer for the pending decision and return it to its original task. Reconcile a recorded answer after process loss.

## Acceptance Criteria

- AC-001: A chat or a panel answer produces a single effective selection for its bound task.
- AC-002: Capture direct evidence from Codex Desktop and Claude Code and identify any unavailable path.
- AC-003: Kill the prototype process after acceptance and verify delivery after restart with one effective application.

## Verification

Use the real local UI, the terminal client, and a process crash fixture. Compare the original task ID and durable effect count.

## Constraints / Risks

Keep the sample isolated from production work and preserve the clients' permission settings. Runtime support for withdrawing a visible menu requires native checks.
