---
id: live-run-progress-log-ui
type: change
number: 320
status: done
user_visible: true
capability: live-agent-dashboard-served-locally
links:
  pr:
    - 825
  commits: []
---

# AAI Live shows the steps of an agent run in the task detail

## Summary
- AAI Live stores what an agent does in a run (commands, messages, denials, the result) and serves it, but no page shows it. The task detail gets a new part that shows the latest stored steps.

## Motivation / Business Value
- An owner who starts a run from the board sees only its state. What the agent is doing, and what it did before it stopped, can be read only by calling the local endpoint by hand.
- Reproduced on main c4bb2b04: `GET /project/progress/<worktree id>/<ref>` answers with rows, `.aai/scripts/lib/live-project-panel.js` never requests it, and the product doc says "The panel does not display it yet".

## Scope
- In scope: a view of the stored steps in the task detail, its refresh while a run is active, its states, tests, the product doc.
- Out of scope: full transcripts, tool output, runs started outside AAI Live, any change to what is stored or for how long.

## Affected Area
- `.aai/scripts/lib/live-project-panel.js`, `.aai/scripts/lib/live-control.css`.

## Desired Behavior (To-Be)
- The task detail shows up to the latest 200 steps, oldest first, each with its time, kind and at most 500 characters of text.
- While the run is active and the view is open, it refreshes itself. After the run ends it reads once more, stops, and stays readable.
- Refreshing keeps the scroll position, focus and text selection. It follows new steps only when the reader is at the end of the list.
- Steps are stored per task and not per run, so the view says that steps of earlier runs of the task can be in the list.

## Acceptance Criteria
- AC-001: the task detail shows the stored steps with time, kind and text, and never interprets step text as HTML.
- AC-002: reads happen only while the view is open and the run is active, never two at a time, plus one last read after the run ends.
- AC-003: a refresh keeps scroll position, focus and text selection.
- AC-004: no steps yet, a failed read (the last steps stay shown) and an ended run each have their own clear text.
- AC-005: the view works by keyboard, a screen reader is told about state changes but not about every step, and the view is usable in light and dark and in a narrow window.
- AC-006: the page states the limits and that steps of earlier runs of the same task can be listed.

## Verification
- `bash tests/skills/test-framework.sh --skill <suite>` for the affected suites; a check in a real browser against a scratch project; one full sweep before close.

## Constraints / Risks
- Step text comes from agents and their tools and is untrusted.
- No secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-29

### Will do
- The task detail in AAI Live shows up to the latest 200 steps of the agent (commands, messages, denials, result), each at most 500 characters.
- It refreshes itself while the run is active and stays readable after the run ends.

### Won't do
- Full transcripts.
- Runs started outside AAI Live.

### Behaviour changes
- A new part in the task detail. What is stored does not change.

## Notes
- Closes follow-up `fu-live-run-progress-log-ui`.
