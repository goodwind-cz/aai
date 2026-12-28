---
id: flow-metrics-waits-stalls-ci
type: product
capability: flow-metrics-waits-stalls-ci
status: current
delivered_by:
  - flow-metrics-waits-stalls-ci
spec: docs/specs/SPEC-0392-spec-flow-metrics-waits-stalls-ci.md
updated: 2026-12-19
---

# Flow metrics: owner waits, stalled rides, CI time and reruns

## What it does

The metrics now record three kinds of waiting that used to show only in chat history. How long a question parked for the owner waited for its answer. How long a ride run in AAI Live sat stalled after it ended without a pull request or a parked question. How long each merged pull request waited on CI, how many times CI was rerun, and which jobs needed the reruns. Each closed work item's metrics record carries the wait and stall times, each merged pull request gets its own CI record, and the factory report shows all three with the jobs rerun most often over a chosen window. A time whose start or end was never recorded is written as `unknown`, never guessed.

## How to use it

- Nothing to do for the owner waits: every `node .aai/scripts/state.mjs set-human-input --required true` records when a question is raised, and `--required false` (or an answer given in the AAI Live panel, whichever comes first) records when it is answered.
- Nothing to do for stalls of rides started in AAI Live: a ship run that ends without a pull request and without a question records a stall; resuming or cancelling it in the panel records its end.
- After a merge, `/aai-merge <n>` runs `node .aai/scripts/ci-metrics.mjs record --pr <n> --ref <ref>` in the main checkout. Run it by hand for a pull request merged another way. It needs `gh` and a GitHub remote; without them it still writes a record whose values are `unknown`.
- `node .aai/scripts/generate-factory-report.mjs [--ci-window-days <n>]` (default 30 days, ending at the newest CI record): `docs/ai/factory-report.html` gains a Flow section.

## Data model

- `docs/ai/EVENTS.jsonl` gains four event types, each one short line with the ride's ref: `hitl_raised` (payload `source`, `trigger` = the `[HITL-n]` token or null), `hitl_answered` (`source`: `state` or `aai-live`), `ride_stalled` (`source: aai-live`, `mode`), `ride_stall_ended` (`source: aai-live`, `how`: `resumed` or `closed`).
- Each new ride record in `docs/ai/METRICS.jsonl` ends with `flow: { hitl_wait_seconds, hitl_questions, stalled_seconds, stalls }`. Each raised question is paired with the first answer after it; a later answer with no open question is ignored. A question or stall that never ended makes its sum `unknown` while its count stays a number. A flush that could not read the event ledger writes all four as `unknown`; a ride with no such event gets 0.
- `docs/ai/METRICS.jsonl` also gains one `pr_ci` record per merged pull request: `{ timestamp, type: "pr_ci", task: <ref>, pr, merged_utc, ci_wall_seconds, ci_reruns, rerun_jobs: [{ name, reruns }], settle_basis, note }`. `ci_wall_seconds` runs from the first workflow run on the final head commit to the last required check completion (all checks when the repository requires none); `ci_reruns` sums the extra attempts of the workflow runs of this pull request (same head branch and head repository, created while it was open or for one of its commits), so another pull request with the same branch name does not count; a job counts as rerun in an attempt when it was not skipped and started anew in that attempt. The latest record per pull request counts.
- `docs/ai/factory-report-data.json` gains `flow: { hitl, stalls, ci, note }`, with `ci.window`, `ci.top_rerun_jobs` (at most 10 rows) and `ci.per_pr`.

## Interfaces and contracts

- `node .aai/scripts/ci-metrics.mjs record --pr <n> --ref <ref> [--repo <owner/name>] [--metrics <path>]`: exit 0 written, already recorded or degraded (one `NOTE` line on stderr names what could not be read); exit 2 usage; exit 3 the pull request is not merged (nothing written). A second run for a pull request whose latest record has every value appends nothing; a partial record (one value `unknown`) is superseded by the next run.
- `generate-factory-report.mjs --ci-window-days <n>`: a positive whole number of days; anything else exits 2.
- The four EVENTS types and the `flow` and `pr_ci` fields are append-only additions; no existing field changed.

## Limits and non-goals

- A ride run outside AAI Live records a stall only when a coordinator records it with `ride-stall.mjs` (see [flow-metrics-chat-stalls-live-merge](flow-metrics-chat-stalls-live-merge.md)); a top-level chat session that ends its own turn records none.
- Questions asked only in chat and dashboard intake cards record no wait; a question answered in chat is counted until the agent clears it in STATE.
- A pull request merged by hand gets no CI record until `ci-metrics.mjs record` runs for it; a merge confirmed by the AAI Live panel's merge call runs it (see [flow-metrics-chat-stalls-live-merge](flow-metrics-chat-stalls-live-merge.md)).
- CI wall time covers the final head commit only. How CI jobs are selected did not change.
- Creation and realization dates and the lead-time split are a separate feature.

## Links

- Request: docs/issues/CHANGE-0292-flow-metrics-waits-stalls-ci.md
- Spec: docs/specs/SPEC-0392-spec-flow-metrics-waits-stalls-ci.md
- Validation evidence: docs/ai/reports/ (the ride's VALIDATION report)
