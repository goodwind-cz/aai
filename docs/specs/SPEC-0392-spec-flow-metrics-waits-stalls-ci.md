---
id: spec-flow-metrics-waits-stalls-ci
type: spec
number: 392
status: done
mutation_gate: v1
frozen_sha256: 99ec5f8b3b6ee0e4bec2419fa769527e68c994080f77297c37bf7496d5d1b86b
ceremony_level: 3
user_visible: true
product_doc: docs/product/flow-metrics-waits-stalls-ci.md
links:
  requirement: flow-metrics-waits-stalls-ci
  intake: docs/issues/CHANGE-0292-flow-metrics-waits-stalls-ci.md
  rfc: null
  pr: []
  commits: []
---

# Flow metrics: owner waits, stalled rides, CI time and reruns per PR

SPEC-FROZEN: true

## Links

- Intake: `docs/issues/CHANGE-0292-flow-metrics-waits-stalls-ci.md` (ref `flow-metrics-waits-stalls-ci`). Its `## Confirmed Scope` was confirmed by the owner on 2026-12-19 and is copied below unchanged.
- Code read: `.aai/scripts/state.mjs` (`cmdSetHumanInput`, `main`, the `round_reset` append after the STATE write), `.aai/scripts/round-budget.mjs` (`appendRoundReset`, the direct EVENTS append idiom), `.aai/scripts/lib/live-project-routes.mjs` (`answer`, `appendProjectAnswer`), `.aai/scripts/lib/live-project-runs.mjs` (`executeWorkflow`, `resumeDraft`, `cancelDraft`), `.aai/scripts/metrics-flush.mjs` (`buildEntry`, `leadTime`), `.aai/scripts/lib/metrics-flush-record.mjs` (`isMetricsFlushRecord`, `foldRideSegments`), `.aai/scripts/generate-factory-report.mjs` (`buildModel`, `renderHtml`), `.aai/scripts/watch-ci.mjs`, `.aai/scripts/lib/github-checks.mjs`, `.aai/SKILL_MERGE.prompt.md`.
- Platform data shapes were read once from this repository's GitHub API through `gh` during planning (PR 724 and workflow run 50376398407): `gh pr view --json number,url,state,mergedAt,headRefName,headRefOid`, `gh pr checks --required --json name,bucket,completedAt`, `gh api repos/<repo>/actions/runs?branch=<b>` (`run_attempt`, `created_at`, `head_sha`) and `gh api repos/<repo>/actions/runs/<id>/attempts/<k>/jobs`. In a later attempt every job is listed with that attempt's number; a job that was not rerun keeps its earlier `started_at`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites, `gh` CLI for the platform).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about owner wait time, stalled rides, CI wall time or reruns.

## Confirmed Scope

Copied unchanged from the intake.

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

## Surface list (every path this scope may change, mapped to the Will do items)

Anything outside this list is an unannounced extra under the confirmed-scope rule.

| Path | Will do | Why |
|------|---------|-----|
| `.aai/scripts/lib/flow-metrics.mjs` (new) | 1, 2, 4 | The one writer of the four flow events and the pure fold that turns them into the METRICS flow fields. |
| `.aai/scripts/state.mjs` | 1 | `set-human-input` appends `hitl_raised` and `hitl_answered` on the required false-to-true and true-to-false transitions. |
| `.aai/scripts/lib/live-project-routes.mjs` | 1 | The AAI Live answer route appends `hitl_answered` when it records the owner's answer. |
| `.aai/scripts/lib/live-project-runs.mjs` | 2 | A ship run that ends without a PR and without a parked question appends `ride_stalled`; resuming or cancelling it appends `ride_stall_ended`. |
| `.aai/scripts/metrics-flush.mjs` | 1, 2, 4 | Each new ledger entry carries `flow`. |
| `.aai/scripts/ci-metrics.mjs` (new) | 3, 4 | Reads a merged PR's check data through `gh` and appends one `pr_ci` record to METRICS. |
| `.aai/SKILL_MERGE.prompt.md` | 3 | One step: record the CI metrics after a successful cleanup. |
| `.aai/scripts/generate-factory-report.mjs` | 4 | A Flow section: owner wait, stalls, CI wall time, reruns and the most-rerun jobs over a chosen window. |
| `.aai/system/PROFILES.yaml` | — | Governance pin: classify the two new `.aai` files. |
| `tests/skills/test-aai-state.sh`, `tests/skills/test-aai-metrics.sh`, `tests/skills/live-project-control.test.mjs`, `tests/skills/test-aai-live-serve.sh`, `tests/skills/test-aai-factory-report.sh`, `tests/skills/suite-map.yaml`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh` | 1 to 4 | The tests of this scope, existing goldens whose expected flush output gains `flow`, the `aai-metrics` suite-map globs for `ci-metrics.mjs` and `generate-factory-report.mjs`, and the prompt-diet true-up for the SKILL_MERGE line. |
| `docs/product/flow-metrics-waits-stalls-ci.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md` | 1 to 4 | Product doc, user docs, one `## [unreleased] — <title>` heading. |
| Ride records (`docs/specs/` this spec, `docs/issues/` the intake, `docs/ai/` ledgers, roadmap, generated index and report pages) | — | The factory's own ride bookkeeping, written by its scripts. |

Not changed: how CI jobs are selected (`ci-select.mjs`, `select-suites.mjs`, `.github/workflows/*`), `watch-ci.mjs`, `merge-cleanup.mjs`, `lib/github-checks.mjs`, `lead_time` and every CHANGE-0291 field, the overview, the AAI Live merge route.

## Frontmatter status values

- draft: spec being written, not yet ready for implementation
- implementing: spec frozen, work in flight
- done: all Spec-AC reached terminal status; validation PASS recorded

## Implementation strategy

- Strategy: tdd
- Rationale: every field is a derived duration whose failure is silent (a wrong pairing, a guessed boundary, a double count). Each case is written first and observed failing on the unchanged tree, and every Test Plan row gets a mutation record. Fixtures are scratch directories, a stub `gh` on PATH and the existing fake-agent harness of the AAI Live tests; no test calls GitHub.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: the scope changes `.aai/scripts/state.mjs`, a protected L3 surface (`protected_paths_l3`), and is PR-bound across seven code surfaces.
- User decision: worktree (made by the dispatching orchestrator before the ride, which created the ride's worktree; recorded with that rationale)
- Base ref: origin/main
- Worktree branch/path: `change/flow-metrics-waits-stalls-ci` at `/Users/ales/Projects/aai-worktrees/flow-metrics`
- Inline review scope: `.aai/scripts/lib/flow-metrics.mjs`, `.aai/scripts/state.mjs`, `.aai/scripts/lib/live-project-routes.mjs`, `.aai/scripts/lib/live-project-runs.mjs`, `.aai/scripts/metrics-flush.mjs`, `.aai/scripts/ci-metrics.mjs`, `.aai/SKILL_MERGE.prompt.md`, `.aai/scripts/generate-factory-report.mjs`, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-state.sh`, `tests/skills/test-aai-metrics.sh`, `tests/skills/live-project-control.test.mjs`, `tests/skills/test-aai-live-serve.sh`, `tests/skills/test-aai-factory-report.sh`, `tests/skills/suite-map.yaml`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `docs/product/flow-metrics-waits-stalls-ci.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`
- Code review required: true

## Scope

D1 (events). Four new event types in `docs/ai/EVENTS.jsonl`, each the usual `{ v: 1, ts, actor, event, ref, payload }` line, written by one function, `appendFlowEvent(eventsPath, event, ref, payload)` in the new `lib/flow-metrics.mjs`: `ts` from `lib/iso-time.mjs` `nowIso()`, `actor` the git email slug, one `appendFileSync` of one line. It returns false and writes nothing when the directory of `eventsPath` does not exist. Callers treat it as best effort: an exception prints one `WARNING` line on stderr and never changes the caller's own result or exit code.
- `hitl_raised` `{ source, trigger }`: `trigger` is the `[HITL-<n>]` token of the blocking reason, else null.
- `hitl_answered` `{ source }`: `source` is `state` or `aai-live`.
- `ride_stalled` `{ source: 'aai-live', mode }`.
- `ride_stall_ended` `{ source: 'aai-live', how }`: `how` is `resumed` or `closed`.
The following exact line is a contract (indentation free):
- `const line = { v: 1, ts: nowIso(), actor: actorSlug(), event, ref, payload };`

D2 (HITL raise and answer, Will do 1). `state.mjs set-human-input` reads `human_input.required` before its edit. A false (or absent) to true transition appends `hitl_raised` with `source: 'state'`; a true to false transition appends `hitl_answered` with `source: 'state'`. A call that keeps the value (true to true with a new question, false to false) appends nothing. The ref is `current_focus.ref_id`; with no focus the call prints one `NOTE` line and appends nothing. The event goes to `EVENTS.jsonl` beside the STATE file, after the STATE write, the same place and order as the existing `round_reset` append. The AAI Live answer route appends `hitl_answered` with `source: 'aai-live'` to the checkout's `docs/ai/EVENTS.jsonl` when it records a new answer for a HITL decision (not for an answer it had already recorded, not for a dashboard intake card). The following exact lines are a contract (indentation free):
- `if (before !== 'true' && required === 'true') pendingFlow = { event: 'hitl_raised', payload: { source: 'state', trigger: hitlTrigger(reason) } };`
- `recordFlowEvent(checkout, 'hitl_answered', waiting.ref, { source: 'aai-live' });`

D3 (stalled ride, Will do 2). AAI Live is the one runner that sees a ride end. When a `ship` run ends with state `blocked` (no PR link in its result and no parked question), `executeWorkflow` appends `ride_stalled` to that run's checkout. When `resumeDraft` claims a run whose state was `blocked`, it appends `ride_stall_ended` with `how: 'resumed'`; when `cancelDraft` ends a run whose state was `blocked`, it appends `ride_stall_ended` with `how: 'closed'`. A ride in any other runner (a chat session) records no stall: the residual risk below names it. The following exact line is a contract (indentation free):
- `if (state === 'blocked' && mode === 'ship') recordFlowEvent(root, 'ride_stalled', draft.ref, { source: 'aai-live', mode });`

D4 (METRICS flow fields, Will do 1, 2, 4). `metrics-flush.mjs` adds `flow: { hitl_wait_seconds, hitl_questions, stalled_seconds, stalls }` as the last key of every new ledger entry (after `verdict`, before the optional `flush_segment` and `validation_waiver`), computed by `flowOf(events, ref)` from the ref's events in timestamp order (ties keep ledger order):
- each `hitl_raised` opens a question; the first `hitl_answered` after it closes it, its wait the whole seconds between the two; a later `hitl_answered` with no open question (the STATE clear after a Live answer) is ignored;
- each `ride_stalled` opens a stall; the first `ride_stall_ended` after it closes it the same way;
- `hitl_questions` and `stalls` count the opened items; `hitl_wait_seconds` and `stalled_seconds` are the sums;
- a question or stall that is still open at the end, or is followed by a second opening before it closed, or whose close precedes its opening, has an unknown duration, and then its sum is the string `unknown` (the count stays a number);
- with no event at all the counts and sums are 0.
The fold reads every event of the ref, so a continuation line (`flush_segment`) carries the ride's cumulative values and `foldRideSegments`, which keeps the latest segment's other fields, shows the whole ride. The following exact line is a contract (indentation free):
- `flow: flowOf(readFlowEvents(eventsPath), entry.ref),`

Amendment (2026-12-19, implementation; contract class, signoff none, ACs unchanged). Two corrections found while making TEST-8502 and the existing flush suite green:
- `flow` is the last key of the entry, after the optional `flush_segment` and `validation_waiver`, not before them: the existing TEST-3735 pins `flush_segment` right after `verdict`. The contract line above becomes `ledgerEntry.flow = flowOf(readFlowEvents(eventsPath), entry.ref);`.
- A flush with no EVENTS source (no `--events` path, as in `--recover-archives`, or an EVENTS file that cannot be read) writes all four `flow` values as `unknown`; 0 is written only when the ledger was read and holds no flow event for the ref.

D5 (CI per PR, Will do 3, 4). A new CLI `node .aai/scripts/ci-metrics.mjs record --pr <n> --ref <ref> [--repo <owner/name>] [--metrics <path>]` reads the PR through `gh` and appends one record to `docs/ai/METRICS.jsonl` in the shape of the ledger's existing typed records (`timestamp`, `type`, `task`; it carries no `ref_id` and no `date_utc`, so no reader takes it for a ride summary):
`{ timestamp, type: 'pr_ci', task: <ref>, pr, merged_utc, ci_wall_seconds, ci_reruns, rerun_jobs: [{ name, reruns }], settle_basis, note }`.
- `gh pr view <n> --json number,url,state,mergedAt,headRefName,headRefOid`. A PR whose state is not `MERGED` is refused with exit 3 and nothing is written.
- `ci_wall_seconds`: from the earliest `created_at` of the workflow runs on the PR's final head commit to the latest `completedAt` of its required checks (`gh pr checks <n> --required --json name,bucket,completedAt`; `settle_basis: 'required'`), or of all its checks when the repository requires none (`settle_basis: 'all'`). A pending check, a check without `completedAt`, no workflow run on the head commit, or an end before the start makes it `unknown`.
- `ci_reruns`: the sum of `run_attempt - 1` over the workflow runs of the PR's head branch (`gh api --paginate --slurp repos/<repo>/actions/runs?branch=<headRefName>&per_page=100`, filtered on `head_branch`).
- `rerun_jobs`: for every such run with `run_attempt` above 1 and every attempt k from 2, the jobs of attempt k (`gh api --paginate --slurp repos/<repo>/actions/runs/<id>/attempts/<k>/jobs?per_page=100`) whose conclusion is not `skipped` and whose `started_at` differs from the same-named job of attempt k-1 (or that attempt k-1 lacks); `reruns` counts those attempts per job name. Sorted by reruns descending, then name.
- When `gh` is missing, the origin is not GitHub or any read fails, the record is still written with `merged_utc`, `ci_wall_seconds`, `ci_reruns` and `rerun_jobs` set to `unknown` and `note` naming the reason, one `NOTE` line goes to stderr, and the exit is 0 (Degrade-with-NOTE). A failure after the PR view leaves the fields read so far and sets the rest to `unknown`.
- A second run for a PR whose latest `pr_ci` record has a numeric `ci_wall_seconds` appends nothing and prints `already recorded`; otherwise it appends a new record, and readers take the latest record per PR.
- Amendment (2026-12-19, PR #750 Codex review; contract class, signoff none): `already recorded` needs every measurement of the latest record known (`merged_utc`, `ci_wall_seconds`, `ci_reruns` and `rerun_jobs`), so a partial record is superseded by the next run.
- `.aai/SKILL_MERGE.prompt.md` gains one step after a successful `merge-cleanup apply`: run `ci-metrics.mjs record --pr <n> --ref <ref>` in the origin checkout; its outcome never changes the merge report.
The following exact line is a contract (indentation free):
- `const rerun = job.conclusion !== 'skipped' && (!prev || prev.started_at !== job.started_at);`

D6 (factory report, Will do 4). `generate-factory-report.mjs` adds `flow` to its data model and a "Flow" section to the page:
- `flow.hitl`: rides with a `flow` field, rides whose wait is `unknown`, questions, median and total wait over the rides with a known wait;
- `flow.stalls`: rides with a stall, stalls, rides whose stall time is `unknown`, total stalled time;
- `flow.ci`: the latest `pr_ci` record per PR inside the window; PRs, PRs with an unknown wall time, median wall time over the known ones, total reruns, and `top_rerun_jobs` (job name, reruns, PRs) sorted by reruns descending then name, at most 10 rows;
- the window is `--ci-window-days <n>` (default 30, a positive integer) days ending at the newest `pr_ci` timestamp in the ledger, so the same ledger always gives the same page; `flow.ci.window` names `days`, `from` and `to`;
- an `unknown` value is shown as `unknown` and never counted as 0.
The following exact line is a contract (indentation free):
- `const inWindow = ciRecords.filter((r) => Date.parse(r.timestamp) > windowStartMs && Date.parse(r.timestamp) <= windowEndMs);`

Non-goals: creation and realization dates (CHANGE-0291); any change to CI job selection; instrumenting chat-only questions (intake menus asked in chat, `AskUserQuestion`) and dashboard intake cards; a stall detector for rides that run outside AAI Live; recording CI after a merge made in the AAI Live panel; the overview.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01 (Will do 1) and Spec-AC-02 (Will do 1, 4). Verification: TEST-8500, TEST-8501, TEST-8502.
- Intake AC-002 maps to Spec-AC-03 (Will do 2) and Spec-AC-04 (Will do 2, 4). Verification: TEST-8503, TEST-8504.
- Intake AC-003 maps to Spec-AC-05 (Will do 3, 4). Verification: TEST-8505.
- Intake AC-004 maps to Spec-AC-06 (Will do 4). Verification: TEST-8506.
- Intake AC-005 maps to Spec-AC-07 (Will do 1 to 4). Verification: TEST-8507.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `state.mjs set-human-input` turns `human_input.required` from false to true, or from true to false, for a focused ref the system SHALL append exactly one `hitl_raised`, respectively `hitl_answered`, event for that ref to the EVENTS file beside STATE, and SHALL append nothing when the value does not change. | done | docs/ai/tdd/flow-metrics-waits-stalls-ci/green/test_8500.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/red/test_8500.log | — | D1, D2 |
| Spec-AC-02 | WHEN the AAI Live answer route records a new owner answer for a HITL decision the system SHALL append one `hitl_answered` event with source `aai-live` for the decision's ref, and WHEN a ref with a raised and answered question is flushed the system SHALL write `flow.hitl_wait_seconds` equal to the seconds from the raise to the first answer after it. | done | docs/ai/tdd/flow-metrics-waits-stalls-ci/green/test_8501.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/red/test_8501.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/green/test_8502.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/red/test_8502.log | — | D2, D4 |
| Spec-AC-03 | WHEN an AAI Live ship run ends blocked (no PR, no parked question) the system SHALL append one `ride_stalled` event for its ref, and WHEN that run is resumed or cancelled the system SHALL append one `ride_stall_ended` event with how `resumed`, respectively `closed`. | done | docs/ai/tdd/flow-metrics-waits-stalls-ci/green/test_8503.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/red/test_8503.log | — | D1, D3 |
| Spec-AC-04 | WHEN a ref with a stall and its end is flushed the system SHALL write `flow.stalled_seconds` equal to the seconds between the two events and `flow.stalls` equal to the number of stalls. | done | docs/ai/tdd/flow-metrics-waits-stalls-ci/green/test_8504.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/red/test_8504.log | — | D4 |
| Spec-AC-05 | WHEN `ci-metrics.mjs record` runs for a merged PR the system SHALL append one `pr_ci` METRICS record whose `ci_wall_seconds` is the seconds from the first workflow run on the head commit to the last required check completion, whose `ci_reruns` is the sum of extra run attempts on the head branch, and whose `rerun_jobs` names each rerun job with its rerun count, and SHALL refuse an open PR with exit 3 and no write. | done | docs/ai/tdd/flow-metrics-waits-stalls-ci/green/test_8505.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/red/test_8505.log | — | D5 |
| Spec-AC-06 | WHEN the factory report is generated with `--ci-window-days N` the system SHALL list in `flow.ci.top_rerun_jobs` and on the page the jobs rerun most often across the `pr_ci` records of the N days ending at the newest record, and SHALL leave out records older than the window. | done | docs/ai/tdd/flow-metrics-waits-stalls-ci/green/test_8506.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/red/test_8506.log | — | D6 |
| Spec-AC-07 | WHEN a boundary is missing (a question never answered, a stall never ended, `gh` unavailable, a check still pending) the system SHALL record the affected value as the string `unknown`, never a number, SHALL print one NOTE line for the CLI degrade, and the factory report SHALL show `unknown` and leave the value out of its sums and medians. | done | docs/ai/tdd/flow-metrics-waits-stalls-ci/green/test_8507_flush.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/red/test_8507_flush.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/green/test_8507_ci.log, docs/ai/tdd/flow-metrics-waits-stalls-ci/red/test_8507_ci.log | — | D4, D5, D6 |

## Implementation plan

- `lib/flow-metrics.mjs`: `FLOW_EVENT_TYPES`, `appendFlowEvent`, `readFlowEvents(eventsPath)` (absent or unreadable file gives `[]`, a bad line is skipped), `flowOf(events, ref)`, `hitlTrigger(reason)`, `recordFlowEvent(root, event, ref, payload)` (the best-effort wrapper over `<root>/docs/ai/EVENTS.jsonl` used by the two Live modules).
- `state.mjs`: `cmdSetHumanInput` reads the prior `required` with `readScalar` and the focus ref, and sets a module-level `pendingFlow` (like `pendingRound`); `main` appends it after `writeState`, inside try/catch with a `WARNING` line.
- `live-project-routes.mjs`: in `answer`, after `appendProjectAnswer` returns a record that this call wrote (not a `first` it found), call `recordFlowEvent`. `appendProjectAnswer` is changed to report whether it wrote.
- `live-project-runs.mjs`: `executeWorkflow` after its final `own(...)` update; `resumeDraft` reads the prior state before `claim` and records after a successful claim; `cancelDraft` reads the prior state inside its transaction and records after it ends.
- `metrics-flush.mjs`: `buildEntry` adds the `flow` key; `eventsPath` is the flush's existing `--events` path.
- `ci-metrics.mjs`: `gh` through `spawnSync('gh', args)` with argument arrays; the computation is a pure function over the parsed responses so the suite drives it through a stub `gh`. Exit codes: 0 written, already recorded or degraded; 2 usage; 3 PR not merged.
- `generate-factory-report.mjs`: `buildModel` reads `flow` off the folded ride records and the `pr_ci` records off the raw rows; `--ci-window-days` in `parseArgs`; `renderHtml` gets one section.
- Edge cases: two raises with one answer (first unknown, second measured, sum `unknown`); a Live answer followed by the STATE clear (one wait, from the Live answer); a stall resumed twice; a PR with no required checks; a rerun of only the failed jobs (the other jobs keep `started_at`); a skipped job in a later attempt; a ledger with no `pr_ci` record (window and lists empty, no crash).

## Test Plan

| Test ID  | Spec-AC    | Type        | File path (expected) | Description | Mutation | Status  |
|----------|------------|-------------|----------------------|-------------|----------|---------|
| TEST-8500 | Spec-AC-01 | integration | tests/skills/test-aai-state.sh | `test_8500_hitl_events`: a scratch STATE focused on ref `hitl-ref` runs set-human-input true, true again with a new question, false, false again: the EVENTS file beside it holds exactly two lines, `hitl_raised` (trigger `HITL-3` from the reason `[HITL-3] x`) then `hitl_answered`, both ref `hitl-ref` and source `state`. With no focus a raise writes no event and prints a NOTE. RED pre-change: no EVENTS file. | target `.aai/scripts/state.mjs`; `sed:s/if \(before !== 'true' && required === 'true'\) pendingFlow/if (false) pendingFlow/` drops the raise and the case must fail | green |
| TEST-8501 | Spec-AC-02 | integration | tests/skills/test-aai-live-serve.sh | `TEST-8501`: a parked HITL decision answered through `POST /project/decisions/<token>` appends one `hitl_answered` line with source `aai-live` and the decision's ref to that checkout's `docs/ai/EVENTS.jsonl`; a second POST of the same decision appends nothing. Run by `test_8501_live_answer_event` in tests/skills/test-aai-live-serve.sh. RED pre-change: no event. | target `.aai/scripts/lib/live-project-routes.mjs`; `sed:s/recordFlowEvent\(checkout, 'hitl_answered', waiting\.ref, \{ source: 'aai-live' \}\);/void 0;/` and the case must fail | green |
| TEST-8502 | Spec-AC-02 | integration | tests/skills/test-aai-metrics.sh | `test_8502_flow_hitl_wait`: the seam. A fixture STATE is raised and answered through the real `state.mjs`; then the EVENTS ts values are pinned to 10:00:00Z (raise) and 10:05:00Z (answer), a Live-shaped `hitl_answered` at 10:02:00Z is inserted before the STATE answer, and a second raise and answer pair adds 60 s. The flush writes `flow.hitl_wait_seconds` 180 and `flow.hitl_questions` 2, `flow` the last key after `verdict`. RED pre-change: no `flow`. | target `.aai/scripts/lib/flow-metrics.mjs`; `sed:s/if \(open === null\) continue;/if (open === null) { open = { ts: e.ts }; continue; }/` pairs the late STATE answer and the case must fail | green |
| TEST-8503 | Spec-AC-03 | integration | tests/skills/test-aai-live-serve.sh | `TEST-8503`: a ship run whose fake agent ends without a PR URL ends `blocked` and its checkout's EVENTS holds one `ride_stalled` line for the ref; resuming it appends `ride_stall_ended` how `resumed`; a second blocked run that is cancelled appends `ride_stall_ended` how `closed`. Run by `test_8503_live_stall_events` in tests/skills/test-aai-live-serve.sh. RED pre-change: no event. | target `.aai/scripts/lib/live-project-runs.mjs`; `sed:s/if \(state === 'blocked' && mode === 'ship'\) recordFlowEvent/if (false) recordFlowEvent/` and the case must fail | green |
| TEST-8504 | Spec-AC-04 | integration | tests/skills/test-aai-metrics.sh | `test_8504_flow_stalls`: EVENTS with `ride_stalled` 08:00:00Z, `ride_stall_ended` 10:00:00Z (resumed), `ride_stalled` 11:00:00Z, `ride_stall_ended` 11:30:00Z (closed) for the flushed ref, and one stall of another ref: `flow.stalled_seconds` 9000 and `flow.stalls` 2. RED pre-change: no `flow`. | target `.aai/scripts/lib/flow-metrics.mjs`; `sed:s/if \(e\.event === STALL_END\)/if (e.event === 'never')/` and the case must fail | green |
| TEST-8505 | Spec-AC-05 | integration | tests/skills/test-aai-metrics.sh | `test_8505_record_merged_pr`: a stub `gh` on PATH serves a merged PR (head `h2`), runs on the branch (one on an older head `h1`, `skill-suite` on `h2` with `run_attempt` 3 created 10:00:00Z, `docs` on `h2` attempt 1), attempt job lists where job `shard 2` is rerun in attempts 2 and 3, `shard 3` in attempt 2 only, `select` keeps its `started_at` and `notes` is skipped, and required checks completing last at 10:40:00Z. The record: `ci_wall_seconds` 2400, `ci_reruns` 2, `rerun_jobs` `shard 2` 2 then `shard 3` 1, `settle_basis` required, no `ref_id` key. A second run prints `already recorded` and appends nothing; an OPEN PR exits 3 with the ledger unchanged. RED pre-change: no script. | target `.aai/scripts/ci-metrics.mjs`; `sed:s/prev\.started_at !== job\.started_at/true/` counts the copied job and the case must fail | green |
| TEST-8506 | Spec-AC-06 | integration | tests/skills/test-aai-factory-report.sh | `test_8506_top_rerun_jobs_window`: a METRICS fixture with three `pr_ci` records (newest 2026-06-30, one 2026-06-20, one 2026-05-01) and two flush records with `flow`. With `--ci-window-days 30` `flow.ci.prs` is 2 and `top_rerun_jobs` lists the two in-window records' jobs summed (`shard 2` 3 reruns over 2 PRs first), without the May job; the page has a Flow section naming `shard 2`; `--ci-window-days 90` adds the May record. RED pre-change: no `flow` in the data. | target `.aai/scripts/generate-factory-report.mjs`; `sed:s/Date\.parse\(r\.timestamp\) > windowStartMs && //` keeps the old record and the case must fail | green |
| TEST-8507 | Spec-AC-07 | integration | tests/skills/test-aai-metrics.sh | `test_8507_unknown_never_guessed`: four arms. `gh` absent from PATH: one record with all four fields `unknown`, a NOTE naming gh, exit 0. A pending required check: `ci_wall_seconds` `unknown`, reruns still counted. Flush of a ref whose question is raised but never answered: `flow.hitl_wait_seconds` `unknown`, `hitl_questions` 1 (run through tests/skills/test-aai-metrics.sh `test_8507_flow_unknown`). The factory report over a ledger with one known and one unknown wall time shows `unknown` on the page and a median from the known one only. RED pre-change: no script, no `flow`. | target `.aai/scripts/ci-metrics.mjs`; `sed:s/const UNKNOWN = 'unknown';/const UNKNOWN = 0;/` writes 0 for every value it could not read and the case must fail (the flush arm's open-question rule is pinned by the same sed on `known && open === null` over test_8507_flow_unknown, run as a check) | green |

Residual risks:
- A ride outside AAI Live (a chat session that ends without a PR, as on 2026-12-09) records no stall: no script sees such a session end. AAI Live is the only runner that observes it today.
- Questions asked only in chat (intake menus, `AskUserQuestion`) and dashboard intake cards record no wait; `hitl_questions` counts only questions parked in STATE.
- The answer instant of a question cleared in chat is the moment the agent runs `set-human-input --required false`, which can be later than the owner's reply; a Live answer records the owner's own moment.
- CI is recorded only after `/aai-merge`; a PR merged in the AAI Live panel or by hand gets no `pr_ci` record unless someone runs `ci-metrics.mjs record` for it.
- `ci_wall_seconds` covers the PR's final head commit only; earlier pushes count in `ci_reruns` only when a run was rerun.
- The rerun rule (a different `started_at` than the previous attempt) is read from the GitHub API as observed on 2026-12-19; the suite uses fixtures of that shape and no live call.
- EVENTS grows by up to four short lines per question or stall.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-state.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-metrics.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-live-serve.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-factory-report.sh` exits 0.
- Selected suites plus CORE between rounds; one full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, and the delivery matches the surface list.

## Evidence contract

Per artifact: ref_id `flow-metrics-waits-stalls-ci`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/flow-metrics-waits-stalls-ci/` (RED and GREEN logs) and the mutation records, and the commit SHA once committed. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.

### Evidence by strategy

Strategy `tdd`: a stored RED artifact per AC-gating test under `docs/ai/tdd/`, the GREEN runs, a mutation record per Test Plan row, and the verification matrix above.
