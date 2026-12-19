---
id: flow-metrics-waits-stalls-ci
type: change
number: 292
status: draft
links:
  spec: null
  pr: []
  commits: []
---

# CHANGE DRAFT: flow metrics for human waits, stalled rides and CI time

## Summary

- Record three flow measurements that today exist only in chat history: how long a question waits for the owner, how long a ride sat stalled, and how much CI wall time and how many reruns each PR needed.

## Motivation / Business Value

- On 2026-12-09 two rides sat stalled for about 8 hours and nobody saw it in the metrics.
- Docs-only PRs waited about 20 minutes on CI jobs they cannot break; the saving of the fix cannot be measured today.
- Flaky tests cost reruns, but nothing counts them per test.
- Owner request, 2026-12-10, asked what else the metrics could collect beyond creation and realization dates (CHANGE-0291).

## Scope

- In scope:
  - HITL wait: time from a question being raised (`state.mjs set-human-input`, panel decision, intake decision menu) to its answer.
  - Stalled ride: a ride that reports finished without a PR or a final verdict, and the time until it was resumed or closed.
  - CI per PR: wall time from push to all required checks settled, the number of reruns, and the names of jobs that needed a rerun.
- Out of scope:
  - Creation and realization dates and the lead-time split (CHANGE-0291).
  - Any change to how CI jobs are selected.

## Affected Area

- `docs/ai/EVENTS.jsonl` event writers in `state.mjs`, the AAI Live answer route, and the merge and watch-ci tooling.
- `docs/ai/METRICS.jsonl` flush, and the factory report and overview that read it.

## Desired Behavior (To-Be)

- Each question records when it was raised and when it was answered; the flush reports the wait.
- A stall is recorded when a ride ends without a PR or verdict; its end is recorded when it resumes.
- Each PR records CI wall time and its reruns with job names; the factory report lists the jobs rerun most often.

## Acceptance Criteria

- AC-001: Raising and answering a question appends events whose timestamps give the wait; the METRICS record for the item carries `hitl_wait_seconds`.
- AC-002: A ride ending without a PR or verdict appends a stall event; resuming it appends the end; the METRICS record carries `stalled_seconds`.
- AC-003: For a merged PR, the record carries `ci_wall_seconds`, `ci_reruns` and the rerun job names, derived from the platform's check data.
- AC-004: The factory report shows the most-rerun jobs over a chosen window.
- AC-005: A missing boundary is recorded as unknown, never guessed.

## Verification

- Test cases for AC-001 to AC-005 pass in the state, live and metrics suites.
- After one real ride, the METRICS record shows the three fields.

## Constraints / Risks

- CI data comes from the platform API; on platforms without it the fields stay unknown.
- Event volume grows; keep each event small and append-only.

## Notes

- Source: owner approval in chat, 2026-12-10, split from the CHANGE-0291 discussion.

## Confirmed Scope
Confirmed by: owner, 2026-12-19 (menu answer "Potvrdit a spustit")

### Will do
- HITL wait: an event when a question for the owner is raised and when it is answered, and the wait time per ride in METRICS.
- Stalled ride: a ride reported finished without a PR or final verdict is recorded, with the time until it was resumed or closed.
- CI per PR: wall time from push to all required checks settled, rerun count, and the names of rerun jobs.
- The three fields in METRICS and in the factory report.

### Won't do
- Creation and realization dates and the lead-time split (CHANGE-0291).
- Any change to how CI jobs are selected.

### Behaviour changes
- New event types in `docs/ai/EVENTS.jsonl` and new columns in METRICS and the factory report; an unknown boundary is recorded as unknown.
