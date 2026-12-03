---
id: live-workflow-progress
type: change
number: 283
status: done
capability: live-agent-dashboard-served-locally
user_visible: true
links:
  pr: []
  commits: []
---

# Show workflow progress in the AAI panels

## Summary

Show the current AAI work item, completed steps, current step, and observed
results near the top of the existing live panel. Show intake progress around
the existing decision menu for CSV and repeated form submissions.

## Motivation / Business Value

Operators can see whether the agent is working, whether a check succeeded, and
whether a decision needs attention without following repeated chat updates.

## Scope

- In scope: the local `/aai-live` page, the intake decision panel, and focused
  verification in Codex Desktop and Claude Code.
- Out of scope: a new server, workflow state or telemetry writes, new decision
  transports, and changes to when user approval is required.

## Affected Area

`.aai/scripts/aai-live-serve.mjs` and the existing intake panel served by
`.aai/scripts/lib/csv-broker.mjs`.

## Desired Behavior (To-Be)

Show a compact progress summary for the focused work item. Show completed
stages, the current stage, and validation and review outcomes when their
records belong to this item. If the state is missing, stale or incomplete,
identify the condition without claiming a result. Put an actionable decision
above the progress summary. In the intake panel, show whether rule lookup is
complete, whether a choice is required, and whether the specification write
has completed. Preserve the existing choice paths and winner semantics.

## Acceptance Criteria

- AC-001: The live panel shows a scope-bound progress summary from existing
  state and heartbeat records. A check from a different work item never
  appears as the current result. The panel distinguishes a known outcome,
  active work, and a missing progress signal.
- AC-002: A pending decision is prominent. The original intake menu works
  through chat or panel and moves through waiting, accepted, and written
  states. A stale decision is visibly inactive.
- AC-003: Validate the running panel with both Codex Desktop and Claude Code.
  Existing decision binding, recovery, and loopback configuration remain valid.

## Verification

Run the existing local live and CSV/form suites with focused progress cases.
Open the updated panel during an isolated task in each harness and confirm
visible progress, decision, and result against the saved records.

## Constraints / Risks

Use existing Node standard library and read-only state sources. Keep local
panel behavior intact. Evidence and transcripts stay local.

## Notes

The existing local server and answer channel are specified by
`docs/specs/SPEC-0167-spec-live-agent-dashboard-served-locally.md` and the
intake decision lifecycle by `docs/specs/SPEC-0331-spec-csv-intake-decision.md`.
