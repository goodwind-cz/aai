---
id: live-submit-intake
type: change
number: 288
status: done
capability: live-agent-dashboard-served-locally
user_visible: true
links:
  pr: []
  commits: []
---

# Submit an AAI Live draft to the project

## Summary

Add a Submit to project action for a local draft. Run the existing documentation-only intake submission and display the result in the same card.

## Motivation / Business Value

Operators can queue a proposal without using Git by hand or starting implementation.

## Scope

Use the canonical intake submission helper for the selected checkout. Keep dashboard progress and the resulting PR durable across a restart. Show the numbered indexed draft once after merge and sync. The author keeps their local copy and edits.

## Acceptance Criteria

- AC-001: A local draft exposes one bilingual submission action. The existing helper owns numbering and publication. A double click makes one PR.
- AC-002: If Live stops after the host creates the PR, restarting recovers the same verified PR with no second create, even if main moved or the source branch has been removed after merge.
- AC-003: After main includes the indexed numbered draft, the card and detail use that document exactly once while the original local file remains intact.

## Verification

Use an isolated checkout, local Git remote and simulated host. Launch the real dashboard and submission helper, exercise concurrent requests, crash before the dashboard records the host result, then merge and sync in the fixture.
