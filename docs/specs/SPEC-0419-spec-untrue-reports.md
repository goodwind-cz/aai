---
id: spec-untrue-reports
type: spec
number: 419
status: done
frozen_sha256: cf24511d9a0cb1b2a3dc9e147f3d44a04595e6522d56ae3e5d4b7a8b0fbd4db2
mutation_gate: v1
ceremony_level: 3
user_visible: true
product_doc: docs/product/telemetry.md
links:
  requirement: untrue-reports
  rfc: null
  pr:
    - 814
  commits: []
---

# Reports say what is known and name what is not

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `untrue-reports` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 suites).
- Replaces one clause in each of these frozen specs, which otherwise stay in force. Each replacement is a Will do item of the confirmed scope:
  - `spec-flow-metrics-chat-stalls-live-merge` D3, "every STATE mutator ends a stall": `append-run` and `amend-run` no longer do (D9).
  - `spec-flow-metrics-waits-stalls-ci` D5, "the workflow runs of the head branch": only the runs of the pull request (D7).
  - `spec-node-first-second-slice` D-10, D-11 and D-12: the three triage readings kept from the shell version (D1).
  - `spec-model-effort-routing` D-DIGEST, "clean only when all five counts are 0": a sixth count (D5).
  - The close ceremony spec (SPEC-0053), "validation is always pass" (D4).
  - `spec-node-first-third-slice` (SPEC-0249), TEST-2623, "the second-slice text unchanged": all of it but the triage line count, which TEST-2519 pins to the live files. It follows from D1.
- Registry items closed by this scope: `fu-triage-crashed-audit-reads-clean`, `fu-triage-marker-outside-verdict-line`, `fu-overview-unflushed-time`, `fu-review-log-attribution`, `fu-factory-report-waiver-history`, `fu-digest-clean-with-absent-gates`, `fu-metrics-report-skips-typed-records`, `fu-ci-metrics-runs-by-pr-not-branch`, `fu-status-mutation-count-archived`, `fu-stall-end-on-bookkeeping-write`, `fu-tests-audit-unread-rest-of-file`.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-28

### Will do
- Triage reports a docs audit that exited non-zero without a verdict as needing attention, reads `NEEDS-TRIAGE` only from the verdict line, and does not call a folder without Git clean.
- The overview shows an agent time that was not measured as not measured.
- The overview links only a review report as the code review.
- The factory report no longer says that a waived ride ran no validation when one ran; a new close records the validation result it can prove instead of always `pass`.
- The evidence digest is not clean when a gate is absent.
- The metrics report leaves typed records out of its work item tables.
- The CI metrics count only the runs of the pull request itself.
- The ride status counts only current mutation records.
- `append-run` and `amend-run` do not end an open stall.
- The tests audit prints a NOTE with the file and line when the rest of a file could not be read.
- The user documentation of these outputs and the changelog.

### Won't do
- New metrics or reports.
- Rewriting historical records.
- The other open follow-ups on metrics.

### Behaviour changes
- `triage --check` exits with an error after a crashed docs audit.
- The outputs named above change their text or counts as described; new close events can carry another validation value than `pass`.

## Implementation strategy

- Strategy: tdd
- Rationale: every item is a wrong statement that a test can show on the old code; two protected scripts change.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: `state.mjs` is a protected surface (level 3) and another ride is in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/untrue-reports`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

## Design

- D1 Triage. The report gets the exit code of the audit. Exit code not 0 and no `### Verdict:` line: one line "Docs audit: failed without a verdict (exit N)", NEEDS-ATTENTION, and exit 1 with `--check`. `NEEDS-TRIAGE` counts only in the verdict line. When `git status` fails the tree line says `unknown`; the verdict and the exit code do not depend on it. Unchanged: an audit that exits 0 without a verdict, and an absent audit.
- D2 Overview, time. `agent_minutes` is a number only when the recorded durations of the ride add up to more than 0; otherwise it is `null`. A delivered work item then reads "agent time not measured". Drafts, work in progress and releases show no such text, because nothing is expected there.
- D3 Overview, review link. Only a Markdown file whose name starts with `review` (any case) is taken as the code review. All 682 review reports of this repository are named so; logs, scripts and usage files are not.
- D4 Waived rides. The text of the factory report says that a waived ride went on without a current validation pass and that a validation may have run and failed. `close-work-item.mjs` writes one of five values into `validation` of the close event, read from `last_validation` in the STATE file of the checkout with the readers of `validation-waiver.mjs`:
  - `pass`: a recorded pass for this ride, or one the metrics flush archived;
  - `waived`: a valid waiver for this ride;
  - `fail`: the recorded result is a fail;
  - `not_run`: recorded for this ride as not run, without a waiver;
  - `unknown`: no readable STATE, or its record names another ride.
  The value does not decide whether the close succeeds. No script reads the field today.
- D5 Digest. An absent gate script counts as `gates_absent=<n>` in the `DIGEST` line, after `gates_red`, and any count above 0 makes `clean=false`. An absent gate is still not red.
- D6 Metrics report. Records with a `type` and without a `ref_id` are left out of the tables per work item and per strategy. One line under the first table names their number and types. A ledger without such records gives the same bytes as before. The per-run tables do not change, because these records hold no runs.
- D7 CI metrics. A workflow run belongs to the pull request when it has the head branch, comes from the head repository, and was created while the pull request was open or for one of its commits. The time covers commits that a force push replaced; the commits cover a push run that started before the pull request was opened.
- D8 Ride status. A current record is `mutation-<TEST id>.txt`. A rotated one has a time stamp between the id and `.txt` and does not count.
- D9 Stall. `append-run` and `amend-run` never write `ride_stall_ended`. Every other write still ends the stall.
- D10 Tests audit. When the end of a file is reached inside a heredoc body, the NOTE names the file, the line of the opening word and the word. What is skipped does not change.

Behaviour for the user beyond the two entries of the confirmed scope: none.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification |
|---|---|---|
| Will do 1 | Spec-AC-01, Spec-AC-02 | TEST-9841, TEST-9842, TEST-9843 |
| Will do 2 | Spec-AC-03 | TEST-9844 |
| Will do 3 | Spec-AC-04 | TEST-9845 |
| Will do 4 | Spec-AC-05, Spec-AC-06 | TEST-9846, TEST-9847 |
| Will do 5 | Spec-AC-07 | TEST-9848 |
| Will do 6 | Spec-AC-08 | TEST-9849 |
| Will do 7 | Spec-AC-09 | TEST-9850 |
| Will do 8 | Spec-AC-10 | TEST-9851 |
| Will do 9 | Spec-AC-11 | TEST-9852 |
| Will do 10 | Spec-AC-12 | TEST-9853 |

The documentation (Will do 11) is checked by `product-doc-check.mjs` and `release-notes-gate.mjs` in the PR ceremony.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN the docs audit exits non-zero without a verdict line THEN triage SHALL say so, SHALL print NEEDS-ATTENTION and SHALL exit 1 with `--check`; `NEEDS-TRIAGE` outside the verdict line SHALL change nothing. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9841.log, docs/ai/tdd/spec-untrue-reports/green-TEST-9842.log | — | — |
| Spec-AC-02 | WHEN `git status` fails THEN triage SHALL print the working tree as unknown and SHALL not print clean. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9843.log | — | — |
| Spec-AC-03 | WHEN no duration above 0 is recorded for a ride THEN `agent_minutes` SHALL be null and its delivered card SHALL read "agent time not measured". | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9844.log | — | — |
| Spec-AC-04 | WHEN only a log names the ride under `docs/ai/reviews/` THEN the overview SHALL link no code review; a review report SHALL be linked. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9845.log | — | — |
| Spec-AC-05 | The factory report SHALL not state that a waived ride ran no validation. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9846.log | — | — |
| Spec-AC-06 | WHEN a work item is closed THEN every close event SHALL carry the validation value that D4 gives for the STATE file. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9847.log | — | — |
| Spec-AC-07 | WHEN a gate script is absent THEN the digest SHALL print `gates_absent` above 0 and `clean=false`. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9848.log | — | — |
| Spec-AC-08 | WHEN the ledger holds typed records THEN the metrics report SHALL print no row for them and SHALL name their number and types. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9849.log | — | — |
| Spec-AC-09 | WHEN another pull request used the same branch name THEN its workflow runs SHALL not count in `ci_reruns` and `rerun_jobs`. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9850.log | — | — |
| Spec-AC-10 | WHEN rotated mutation records exist THEN `mutation_records` SHALL count only the current ones. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9851.log | — | — |
| Spec-AC-11 | WHEN `append-run` or `amend-run` writes during an open stall THEN the stall SHALL stay open, and the next other write SHALL end it. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9852.log | — | — |
| Spec-AC-12 | WHEN a test file ends inside a heredoc body THEN the tests audit SHALL print one NOTE with the file and the line of the opening word. | done | docs/ai/tdd/spec-untrue-reports/green-TEST-9853.log | — | — |

## Implementation plan

- Changed: `.aai/scripts/triage.mjs`, `generate-overview.mjs`, `generate-factory-report.mjs`, `close-work-item.mjs` (hash pin last), `evidence-digest.mjs`, `metrics-report.mjs`, `ci-metrics.mjs`, `ride-status.mjs`, `state.mjs`, `lib/tests-audit-core.mjs`.
- Suites: the files of the test plan, `tests/skills/lib/triage.test.mjs`, `tests/skills/lib/ride-status.test.mjs`, `tests/skills/lib/close-work-item-pin.sh`.
- Companions: the product docs of the changed outputs, `docs/USER_GUIDE.md`, `CHANGELOG.md`, the generated pages and the ledgers.

Seams: the metrics flush and `validation-waiver.mjs` write the STATE record that the close reads (TEST-9847 writes it with `state.mjs`); `mutation-run.mjs` names the rotated records that the ride status reads (TEST-9851 takes the names from `lib/mutation-record.mjs`); `ride-stall.mjs` opens the stall that `state.mjs` ends (TEST-9852 runs both).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-9841 | Spec-AC-01 | integration | tests/skills/test-aai-triage.sh | An audit that exits 1 without a verdict gives the failed line, NEEDS-ATTENTION and exit 1 with `--check`, 0 without; one that exits 1 with a clean verdict stays clean. | sed:s/crashed = status !== 0/crashed = false/ in .aai/scripts/triage.mjs reads the crash as clean | pending |
| TEST-9842 | Spec-AC-01 | integration | tests/skills/test-aai-triage.sh | `NEEDS-TRIAGE` in another line beside a clean verdict stays clean with exit 0; in the verdict line it exits 1. | sed:s/verdicts\.some/lines.some/ in .aai/scripts/triage.mjs reads every line | pending |
| TEST-9843 | Spec-AC-02 | integration | tests/skills/test-aai-triage.sh | A folder without Git reads unknown, not clean. | sed:s/unknown \(git status failed/clean (git status failed/ in .aai/scripts/triage.mjs calls it clean | pending |
| TEST-9844 | Spec-AC-03 | integration | tests/skills/test-aai-overview.sh | Delivered items with no runs, with runs of 0 seconds, with a null duration and without a ledger line read not measured; one with 180 seconds reads 3 min; a draft and a release carry no such text. | sed:s/effort\.get\(ref\) > 0/effort.has(ref)/ in .aai/scripts/generate-overview.mjs brings the zero back | pending |
| TEST-9845 | Spec-AC-04 | integration | tests/skills/test-aai-overview.sh | A log that sorts after the report is not linked; with the log alone there is no link. | sed:s/, REVIEW_REPORT\)/)/ in .aai/scripts/generate-overview.mjs takes any file | pending |
| TEST-9846 | Spec-AC-05 | integration | tests/skills/test-aai-factory-report.sh | The data note and the page say "without a current validation pass" and nowhere that the ride ran none. | sed:s/went on without a current validation pass/ran NO validation/ in .aai/scripts/generate-factory-report.mjs brings the claim back | pending |
| TEST-9847 | Spec-AC-06 | integration | tests/skills/test-aai-close-work-item.sh | Real closes over STATE files written by `state.mjs`: pass, fail, waived after a fail, not run, another ride, no STATE; the spec closed with the item gets the same value. | sed:s/'--validation', validationResult/'--validation', 'pass'/ in .aai/scripts/close-work-item.mjs records pass for every close | pending |
| TEST-9848 | Spec-AC-07 | integration | tests/skills/test-aai-model-effort.sh | A copy of the scripts without `mutation-gate.mjs` gives `gates_absent=1`, `gates_red=0` and `clean=false`; the full copy gives `clean=true`. | sed:s/gatesRed, gatesAbsent,/gatesRed,/ in .aai/scripts/evidence-digest.mjs leaves the absent gate out | pending |
| TEST-9849 | Spec-AC-08 | integration | tests/skills/test-aai-metrics.sh | A ledger with one ride and three typed records prints one row, one strategy item and the line that names them; without them the bytes are those of the ride alone. | sed:s/filter\(e => !isTypedRecord\(e\)\)/slice()/ in .aai/scripts/metrics-report.mjs prints the empty rows | pending |
| TEST-9850 | Spec-AC-09 | integration | tests/skills/test-aai-metrics.sh | Runs of an earlier pull request with the same branch name and of the same branch name in another repository do not count; a run of a replaced commit and a push run before the pull request do. | sed:s/\.filter\(\(r\) => belongsToPr\(r, pr\)\)// in .aai/scripts/ci-metrics.mjs counts by branch name | pending |
| TEST-9851 | Spec-AC-10 | integration | tests/skills/test-aai-ride-status.sh | Two current records beside two rotated ones, named by the functions of the runner, count as 2. | sed:s/\[\^\.\]\+/.*/ in .aai/scripts/ride-status.mjs counts the rotated ones | pending |
| TEST-9852 | Spec-AC-11 | integration | tests/skills/test-aai-metrics.sh | After a recorded stall `append-run` and `amend-run` write no end; `set-phase` then writes one. | sed:s/if \(RUN_BOOKKEEPING\.has\(cmd\)\) return;// in .aai/scripts/state.mjs ends the stall on a booking | pending |
| TEST-9853 | Spec-AC-12 | integration | tests/skills/test-aai-test-canon.sh | A file with an unclosed heredoc word gives one NOTE with file and line; a file whose heredoc closes, also on its last line, gives none. | sed:s/if \(term !== null\) onUnclosed\(opened, term\);// in .aai/scripts/lib/tests-audit-core.mjs stays silent | pending |

Residual risks: a review report whose name only contains the ref of another ride is
still linked for it, as before. A word that looks like a heredoc and is closed by
chance later in the file still hides the lines between. A pull request whose fork was
deleted is matched by its branch, time and commits against runs that also name no
repository. A ride with some measured and some unmeasured runs shows the measured sum.

## Verification

- `env -u AAI_ROLE bash tests/skills/<suite>` for each suite of the test plan and the suites that pin `close-work-item.mjs` exit 0.
- One full sweep and CI.
- PASS criteria: all TEST rows green and all Spec-AC in a terminal status.

## Evidence contract

RED, GREEN and mutation records per TEST row under `docs/ai/tdd/spec-untrue-reports/`
(not committed), the validation report, the review verdict and the diff range.
