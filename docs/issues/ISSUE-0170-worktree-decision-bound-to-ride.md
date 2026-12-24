---
id: worktree-decision-bound-to-ride
type: issue
number: 170
status: done
links:
  spec: null
  pr:
    - 772
  commits: []
---

# ISSUE DRAFT: one ride's worktree decision skips the worktree gate of the next ride

## Summary

- The worktree decision in STATE names no ride. A decision recorded for one ride still counts when the focus moves to another, so rule 8 of the dispatcher does not ask again, also for a protected (L3) ride.
- Follow-up: `fu-worktree-decision-not-ref-bound` (P2, 2026-10-31).

## Current Behaviour (evidence, origin/main at e5a1222a, 2026-12-24)

- `cmdSetWorktree` in `.aai/scripts/state.mjs` writes `user_decision` without a ref; its field list has none.
- Rule 8 in `.aai/scripts/orchestration-dispatch.mjs` tests only `user_decision === 'undecided'`.
- `.aai/scripts/ride-status.mjs` reports the decision with `ref_binding: 'none'`.
- The strategy decision is already bound: `set-strategy` writes `ref_id`.

## Expected Behaviour

- A worktree decision counts only for the ride it was recorded for.

## Acceptance Criteria

- AC-001: Every writer of a worktree decision records the ride it belongs to; without a resolvable ride it refuses, or writes no decision.
- AC-002: Rule 8 treats a decision bound to another ride as undecided. A regression test records a decision for ride A, focuses ride B at L3 and gets the worktree gate.
- AC-003: A decision with no recorded ride (an older STATE) is treated as undecided, with a reason that says so.
- AC-004: A decision bound to the focused ride works as before, including `ride-handoff.mjs`, `metrics-flush.mjs`, the AAI Live ship worktree and `ride-status.mjs`, which reports the binding.
- AC-005: The state checker accepts both the old and the new shape. A full sweep passes.

## Verification

- Fixture tests RED on the current code for AC-001 to AC-004; one full sweep.

## Notes

- `state.mjs` is a protected surface: L3 ceremony.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-24; the owner approved this fix in chat on 2026-12-24

### Will do
- Record the ride with each worktree decision and compare it in rule 8.
- Update the readers and writers of the decision that need it, and their tests.

### Won't do
- Change when a worktree is recommended or required, or any other dispatch rule.
- Rewrite existing STATE files.

### Behaviour changes
- A new ride is asked for its own worktree decision where it silently inherited the previous one.
- A ride in progress during the update, whose decision has no ride recorded, is asked once more.
