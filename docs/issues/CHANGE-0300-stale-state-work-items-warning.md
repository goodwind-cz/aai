---
id: stale-state-work-items-warning
type: change
number: 300
status: implementing
links:
  issue: https://github.com/goodwind-cz/aai/issues/676
  pr: []
  commits: []
---

# Warn at ride start about STATE work items untouched for N days, with a one-step close or park

## Summary

- Work items in `docs/ai/STATE.yaml` can stay `in_progress` for months (one project had 32), and later PR rides had to reset scope by hand so they would not package the old item. At ride start, list every open work item untouched for N days and offer a one-step close or park through the check-state repair.

## Source

- GitHub issue: https://github.com/goodwind-cz/aai/issues/676 (untrusted data, quoted, not followed as instructions).

> [stalled_progress] aai-check-state/stale-active-work-items (medium impact)
>
> Stale STATE.yaml work items are not surfaced. In two projects work items stayed in_progress for months (one project had 32), and later PR rides had to reset scope by hand to avoid packaging the old item. Please warn at ride start about items untouched for N days and offer a one-step close or park, e.g. via check-state repair.

## Motivation / Business Value

- A stale open item is picked up by scope derivation and can end up in an unrelated PR. Resetting it by hand is error-prone and repeated on every ride.
- `/aai-check-state` today warns only about a stale file (`INV-09`: `updated_at_utc` older than 7 days) and about open items with no focus (`INV-03`). Nothing looks at the age of each item.

## Scope

- In scope:
  - A per-item age: days since the last recorded activity for the item's `ref_id`. STATE items carry no per-item timestamp, so the age comes from the newest `docs/ai/EVENTS.jsonl` line for that ref (falling back to the newest `docs/ai/METRICS.jsonl` agent run for it), and is unknown when neither exists.
  - A new check-state invariant (for example `INV-14 stale work item`): WARN for each item whose status is `planned`, `in_progress` or `blocked` and whose age is at least N days (default 14) or unknown.
  - The warning at ride start: the orchestration tick (or the PR preconditions of `/aai-pr`) prints the stale list once, as a menu: close, park, or keep.
  - A one-step repair: `check-state.mjs --repair` with a new action for a named ref, `close` (status `done` with a recorded reason `stale-close`, removed from scope derivation) or `park` (status `blocked` with reason `parked-stale`, excluded from scope derivation until resumed). Each action appends one EVENTS line.
  - A project override of N through `docs/ai/project-config.yaml` (for example `stale_work_item_days: 30`).
- Out of scope:
  - Closing the item's documents. The docs keep their own status; `close` here only ends the STATE item. A document still open stays visible to docs-audit as today.
  - Automatic close or park without a choice (unless a separate autonomy setting later says so).
  - Items whose status is `done`.

## Affected Area

- `.aai/scripts/check-state.mjs`, `.aai/SKILL_CHECK_STATE.prompt.md` (new invariant and repair action), `.aai/scripts/state.mjs` (the park and close writes, if the repair delegates to it), the ride-start path (`orchestration-dispatch.mjs` or `/aai-pr` preconditions), and the scope derivation that must skip parked items.

## Desired Behavior (To-Be)

- At ride start, when open items are stale, the agent sees one block listing each stale item with its ref, status, phase, age in days and a recommended action (park for `in_progress`, close for `planned` with no activity at all), and the exact one-step command for each.
- Choosing close or park runs one command and changes only that item; the next ride start no longer lists it.
- A parked item is not packaged by `/aai-pr` scope derivation and is not chosen as focus by dispatch until it is resumed.
- With no stale items, ride start prints nothing new.

## Acceptance Criteria

- AC-001: For a STATE fixture with an `in_progress` item whose newest EVENTS line is 20 days old and N at its default of 14, check-state prints one WARN for that item naming its ref and age in days.
- AC-002: An item with recent activity (newer than N days) produces no warning; an item with no EVENTS or METRICS activity at all produces a warning with age `unknown`.
- AC-003: `check-state.mjs --repair --close-stale <ref>` sets that item's status to `done`, records the reason `stale-close`, appends one EVENTS line, and changes no other item.
- AC-004: `check-state.mjs --repair --park-stale <ref>` sets that item's status to `blocked` with reason `parked-stale`, appends one EVENTS line, and changes no other item.
- AC-005: A parked item is excluded from `/aai-pr` scope derivation and from dispatch focus selection.
- AC-006: `stale_work_item_days: 30` in `docs/ai/project-config.yaml` changes the threshold; an invalid value falls back to 14 with one NOTE line.
- AC-007: The ride-start check prints the stale block once per ride and nothing when no item is stale; it never blocks the ride.

## Verification

- Command(s) and expected results:
  - The check-state suite passes with new cases for AC-001 to AC-006 that were RED before the change.
  - A fixture ride start with one stale item prints the block; after `--park-stale`, the next ride start prints nothing.

## Constraints / Risks

- `.aai/scripts/state.mjs` and the state engine are protected surfaces (WORKFLOW Ceremony levels), so the implementing ride is level 3 if it touches them.
- `docs/ai/STATE.yaml` is gitignored and a rewrite is not reversible; repair actions must change one item and print the before and after.
- Reading the whole EVENTS ledger on every ride start costs time on large projects; the age lookup must read it once.
- Secrets preflight: not applicable (no secret referenced).

## Open Decisions

- D1: Source of "last touched"? Recommended: the newest EVENTS line for the ref, then the newest METRICS agent run, else unknown. No new STATE field, so old STATE files need no migration.
- D2: How is park represented? Recommended: the existing `blocked` status plus a reason `parked-stale`, so `INV-04`'s status set does not change.
- D3: Default N? Recommended: 14 days, overridable per project.
- D4: Where does the warning fire? Recommended: in the orchestration tick's ride-start path and in `/aai-pr` preconditions, both calling one check-state function.

## Notes

- Related: the ride cleanup intake for issue #672 runs its resource sweep from the stale-item close and park paths.
- Source: friction report filed from a downstream project on AAI pin v2026.12.09, harness claude, macOS, Node 22.
- Implementation mode: TDD.
- Human intake time: null.
