---
id: flow-metrics-chat-stalls-live-merge
type: product
capability: flow-metrics-chat-stalls-live-merge
status: current
delivered_by:
  - flow-metrics-chat-stalls-live-merge
spec: docs/specs/SPEC-0393-spec-flow-metrics-chat-stalls-live-merge.md
updated: 2026-12-20
---

# Flow metrics: stalls of rides outside AAI Live, and CI records after an AAI Live merge

## What it does

The flow metrics of [flow-metrics-waits-stalls-ci](flow-metrics-waits-stalls-ci.md) had two gaps. A ride run outside AAI Live, for example a ride a coordinator started as a sub-agent, recorded no stall when it stopped without a pull request or a question. A pull request merged in the AAI Live panel got no CI record. Both are now recorded. A coordinator that sees a ride finish without a pull request, a question or a refusal records the stall from the ride's own state, and the ride's next state write records its end. A merge confirmed in the AAI Live panel by the merge call itself starts the CI recorder in the background: the merge never waits for it, and a recorder failure is one warning line. One stall is never recorded twice, whichever tool sees it first.

## How to use it

- Coordinators (`.aai/SUBAGENT_PROTOCOL.md`, "Nested dispatch"): when a ride reports that it finished with no PR URL, no HITL block and no refusal, run `node .aai/scripts/ride-stall.mjs record --root <the ride's worktree>`, report the stall, then resume the ride.
- Nothing to do for the end: the ride's next `state.mjs` write ends the stall (`resumed`), except `append-run` and `amend-run`, which only book past work; `state.mjs clear-focus`, or a `set-focus` to another ref, ends it as `closed`.
- Nothing to do after a merge in the AAI Live panel: it runs `ci-metrics.mjs record --pr <n> --ref <ref> --repo <owner/name>` from the project's checkout. If the server stops before the recorder finishes, run that command by hand.

## Data model

- `docs/ai/EVENTS.jsonl`: `ride_stalled` gains a second writer with payload `{ source: "coordinator" (or the --source value), next: <the ride's next role or command> }`; `ride_stall_ended` gains a second writer with payload `{ source: "state", how: "resumed" | "closed" }`.
- The one event writer (`appendFlowEvent`) now refuses a `ride_stalled` while a stall of the same ref is open, and a `ride_stall_ended` while none is open. This applies to the AAI Live writers too.
- `docs/ai/METRICS.jsonl`: unchanged shapes. A ride's `flow.stalls` and `flow.stalled_seconds` now count these stalls; a stall that never ended still makes `stalled_seconds` `unknown`. AAI Live merges add `pr_ci` records of the existing shape.

## Interfaces and contracts

- `node .aai/scripts/ride-stall.mjs record [--root <checkout>] [--source <slug>]`: records when the ride has a focus, a valid STATE, no parked question, a next step the factory owns and no recorded pull request. Prints `ride-stall: recorded for <ref> (next: <step>)`, `ride-stall: already open for <ref>`, or `ride-stall: not stalled (<reason>)` with reason `no_focus`, `state_invalid`, `parked_question`, `owner_next` or `pr_recorded`. Exit 0 for those three, 2 for a usage error, 1 when the ride state cannot be read (one `NOTE` line, nothing written).
- AAI Live merge: a recorder that exits non-zero, rejects or cannot start prints `aai-live: WARNING ci-metrics record for PR #<n> did not complete (<reason>)` on the server's stderr. A recorder that writes its record with `unknown` values relays its reason as one `aai-live: NOTE ci-metrics record for PR #<n> degraded (<reason>)` line. The merge result and its timing do not change.

## Limits and non-goals

- A top-level chat session that ends its own turn mid-ride, with no coordinator above it, still records no stall (follow-up `fu-stall-top-level-chat-turn`).
- The stall starts when the coordinator runs `ride-stall.mjs`, which can be later than the moment the ride stopped, so the stall time is a lower bound; it ends at the ride's next STATE write other than `append-run` and `amend-run`.
- A pull request merged by hand outside `/aai-merge` and AAI Live still needs `ci-metrics.mjs record` run for it.
- A merge that GitHub confirms only on a later read (a queued merge) starts no recorder; run `ci-metrics.mjs record` for it (follow-up `fu-live-queued-merge-no-pr-ci`).
- Every STATE write ends an open stall, run bookkeeping included: a coordinator that runs `state.mjs append-run` in the ride's own STATE right after `ride-stall.mjs record` ends the stall within seconds (follow-up `fu-stall-end-on-bookkeeping-write`).
- CI runs are still matched by branch name, and `metrics-report.mjs` still lists typed records as n/a rows; both are separate follow-ups.

## Links

- Request: docs/issues/CHANGE-0311-flow-metrics-chat-stalls-live-merge.md
- Spec: docs/specs/SPEC-0393-spec-flow-metrics-chat-stalls-live-merge.md
- Validation evidence: docs/ai/reports/ (the ride's VALIDATION report)
