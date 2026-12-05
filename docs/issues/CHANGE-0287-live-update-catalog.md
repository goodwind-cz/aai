---
id: live-update-catalog
type: change
number: 287
status: done
user_visible: true
capability: live-agent-dashboard-served-locally
links:
  requirements: [local-project-control-dashboard]
  pr: []
  commits: []
---

# Check and run AAI updates from the Live skill catalog

## Summary

Expose an installed `aai-update` action in AAI Live. Check for an available layer update in the background, apply it on explicit selection and retain its result in the existing local skill history.

## Motivation / Business Value

Operators using the dashboard can see whether the selected project is current, apply an available update without switching to chat and review its outcome after a reload.

## Scope

- Reuse the canonical pin and upstream check and the installed Node updater. Serve update availability separately from the existing periodic board response.
- Extend the typed skill action and existing receipt model for the update, preserving read-only audit behavior and existing receipts.
- Show a compact availability indicator, detail and guidance in Czech and English. Document how to use the action and what to do after a successful update.

## Affected Area

AAI Live skill catalog, project control routes and local skill worker. The existing update policy and durable history are dependencies.

## Desired Behavior (To-Be)

The panel shows the installed pin, the available upstream revision and the check time when those values are known. Network failure produces an unavailable check rather than a false current state. The user targets a checkout and clicks Update AAI once. The existing updater applies the detected upstream to the selected eligible project and leaves an attributable result in Run history. A successful update identifies when a panel restart is needed.

## Acceptance Criteria

- AC-001: Availability checks run in the background and report current, update available or unavailable, with the installed and upstream revisions and last-check time when known. Checking never launches a sync.
- AC-002: Only an explicit panel action can start the installed updater for its selected eligible checkout. The canonical repository and linked checkout keep the existing refusals. Browser input cannot supply a command, upstream or force flag. Competing starts cannot launch a second catalog update.
- AC-003: The existing skill history retains the outcome, times, exit code and useful output after reload for success, failure and interruption. A successful update shows restart guidance and refreshes the available revision. Existing audit receipts remain readable.

## Verification

Use disposable vendored checkouts with a controlled upstream. Cover stale/current/offline availability, the eligibility boundaries, one explicit start under repetition, a real canonical updater run, results and failure in history, and the localized browser entry point.

## Constraints / Risks

Apply `PRD-0002` AC-010, AC-013 and AC-014 in `docs/requirements/PRD-0002-local-project-control-dashboard.md`. `.aai/SKILL_UPDATE.prompt.md` and `.aai/scripts/aai-update.mjs` own updater behavior, checkout refusals and reporting. `.aai/scripts/layer-drift.mjs` owns pin comparison. The panel remains loopback-only and no secrets are introduced. A check must never activate the session hook's auto-update mode.

## Notes

The project-owned update source is used for both discovery and application. The operator's explicit update action is the checkpoint. Human intake time is unknown. Further catalog actions are separate work items.
