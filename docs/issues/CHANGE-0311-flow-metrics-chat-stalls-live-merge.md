---
id: flow-metrics-chat-stalls-live-merge
type: change
number: 311
status: draft
links:
  spec: null
  pr: []
  commits: []
---

# CHANGE DRAFT: flow metrics for chat-session stalls and AAI Live merges

## Summary

- Close the two largest gaps left by CHANGE-0292 (SPEC-0392): stalled rides outside AAI Live are not recorded, and a PR merged from the AAI Live panel gets no CI record.

## Motivation / Business Value

- The 2026-12-09 stall that motivated CHANGE-0292 was a chat-session ride; today it would still record nothing.
- PRs merged from the AAI Live panel are missing from the CI rerun statistics, so the factory report undercounts.

## Scope

- In scope:
  - Record `ride_stalled` (and its end) for a ride that is not run through AAI Live: a sub-agent / chat ride that ends its turn without a PR and without a parked owner question, detected from ride state the AAI tooling already writes.
  - Run the existing `ci-metrics.mjs record` after a successful merge from the AAI Live panel (live-project-platform merge route), with the same degrade-to-unknown behaviour.
- Out of scope:
  - Binding CI runs to the PR instead of the branch name (`fu-ci-metrics-runs-by-pr-not-branch`).
  - The typed-record rows in `metrics-report.mjs` (`fu-metrics-report-skips-typed-records`).
  - HITL wait for questions asked only in chat.
  - Any change to CI job selection.

## Acceptance Criteria

- AC-001: A non-Live ride that ends without a PR and without a parked question appends one `ride_stalled` event; resuming or closing it appends the end; the METRICS `flow.stalled_seconds` reflects it.
- AC-002: A ride that ends with a PR or a parked question records no stall (no false positives), and a stall is never recorded twice for one ending.
- AC-003: A successful merge from the AAI Live panel appends one `pr_ci` record via `ci-metrics.mjs record`; a failure of the recorder never fails or delays the merge and is reported as one line.
- AC-004: A missing boundary is recorded as unknown, never guessed.

## Verification

- Tests for AC-001..AC-004 with fixtures and a stub `gh`; no live GitHub calls.

## Notes

- Source: CHANGE-0292 follow-ups `fu-stall-outside-aai-live` and `fu-ci-metrics-after-live-merge`; owner chat 2026-12-20 ("Ano" to running 1 and 2 as one ride).

## Confirmed Scope
Confirmed by: owner, 2026-12-20 (chat answer "Ano" to "fix 1 and 2 as one ride")

### Will do
- Stall detection and its end for rides outside AAI Live, from existing ride state.
- `pr_ci` recording after a merge from the AAI Live panel, non-blocking.
- Close `fu-stall-outside-aai-live` and `fu-ci-metrics-after-live-merge` on delivery.

### Won't do
- PR-bound CI run matching, metrics-report typed rows, chat-only HITL wait, CI job selection.

### Behaviour changes
- New `ride_stalled` events for non-Live rides; AAI Live merge now also writes a `pr_ci` METRICS record (failure is reported, never blocks the merge).
