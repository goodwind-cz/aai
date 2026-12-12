---
id: stale-state-work-items-warning
type: product
capability: stale-state-work-items-warning
status: current
delivered_by:
  - stale-state-work-items-warning
spec: docs/specs/SPEC-DRAFT-spec-stale-state-work-items-warning.md
updated: 2026-12-11
---

# Ride start lists STATE work items nobody has touched for two weeks, and one command closes or parks each

## What it does

Work items in `docs/ai/STATE.yaml` used to stay `in_progress` for months, and a later `/aai-pr` ride had to reset its scope by hand so it would not package an old item. Now every open work item (status `planned`, `in_progress` or `blocked`) gets an age: the days since its last recorded activity, read from `docs/ai/EVENTS.jsonl` and `docs/ai/METRICS.jsonl`. An item older than the threshold (14 days by default), or with no activity at all, is listed once at ride start with a recommended action and the one command for it. You choose close, park or keep; nothing is closed or parked on its own.

A parked item stays in STATE as `blocked`, but the orchestration tick no longer routes a role to it, it is no longer offered as the next intake, and `/aai-pr` does not package it, until you resume it.

## How to use it

List stale items (never writes, exit 0):

```
node .aai/scripts/check-state.mjs --stale
```

Each stale item prints one line, for example
`WARN [INV-15] stale work item fix-login status=in_progress phase=implementation age=20 days (threshold 14) recommended=park`,
followed by its close and park commands. A `planned` item with no activity at all recommends close, everything else recommends park.

Close or park one item:

```
node .aai/scripts/check-state.mjs --repair --close-stale <ref>
node .aai/scripts/check-state.mjs --repair --park-stale <ref>
```

Each prints the item before and after and changes only that item. To resume a parked item, set it back to work: `node .aai/scripts/state.mjs set-phase --ref <ref> --phase <phase> --status in_progress`.

Change the threshold for a project in `docs/ai/project-config.yaml`:

```
stale_work_item_days: 30
```

## Data model

- `docs/ai/STATE.yaml`: no new field. Close sets the item to `status: done`, `phase: closed` (for the current focus it also clears the focus, as `state.mjs clear-focus` does). Park sets `status: blocked` and keeps the phase.
- `docs/ai/EVENTS.jsonl`: new event `work_item_stale` with payload `action` (`close` or `park`), `reason` (`stale-close` or `parked-stale`), `age_days` (a number, or `null` when unknown), `status_before` and `phase_before`. An item is parked while its status is `blocked` and its newest `work_item_stale` line is a park.
- `docs/ai/project-config.yaml`: new optional top-level key `stale_work_item_days` (whole number, 1 to 3650).

## Interfaces and contracts

- `check-state.mjs --stale [--json] [<path>]`: prints a `NOTE:` line for an invalid threshold, then the stale block, or nothing. `--json` prints `days`, `note`, `stale` and `parked`. Exit 0 when STATE is readable, 2 when it is missing. The plain `check-state.mjs` run is unchanged.
- `check-state.mjs --repair --close-stale <ref>` and `--park-stale <ref>`: write through `state.mjs` and `append-event.mjs`; exit 2 with nothing written for an unknown ref, a `done` item, an item without a phase or both flags; exit 1 when STATE changed but the event could not be written.
- `append-event.mjs --event work_item_stale --ref <ref> --action <close|park> --age-days <n|unknown> --status-before <status> --phase-before <phase>`: refuses a malformed record and writes nothing.
- `orchestration-dispatch.mjs`: new rule `4p`, `no_action` with reason `focus_work_item_parked` for a parked focus; an open intake whose work item is parked is no longer a candidate; with `--human`, the stale block prints on stderr on the ride's first tick (no `docs/ai/LOOP_TICKS.jsonl` line for the focus yet). JSON and exit codes are unchanged.
- `check-committed-scope.mjs --from-state`: a parked focus degrades with `nothing checked`, so `--strict` fails.
- `/aai-pr` preconditions run `check-state.mjs --stale` once and relay the block as a menu; it never stops the pull request.

## Limits and non-goals

- Closing a STATE item does not close its documents; an open document stays visible to the docs audit.
- Agent runs still in the STATE `metrics:` block are not read, so an in-flight item that wrote no EVENTS line can be listed early. Keep it, or let its next event reset the age.
- A ref spelled differently in STATE and EVENTS (a display id against a slug) reads as `age=unknown`.
- `done` items are never listed.

## Links

- Request: docs/issues/CHANGE-0300-stale-state-work-items-warning.md (GitHub issue 676)
- Spec: docs/specs/SPEC-DRAFT-spec-stale-state-work-items-warning.md
- Validation evidence: docs/ai/reports/ (the ride's VALIDATION report)
