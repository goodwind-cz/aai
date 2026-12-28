---
id: untrue-reports
type: issue
number: 184
status: done
user_visible: true
capability: telemetry
links:
  pr:
    - 814
  commits: []
---

# Reports state things that are not true

## Summary
- Ten outputs of the AAI layer say something that did not happen, or present a missing measurement as a good result. The corrections make each of them say what is known, and name what is not.

## Type
- bug

## Impact
- Everyone who decides from these reports: a crashed check reads as clean, an unmeasured time reads as zero, a failed validation reads as one that never ran.
- Severity: medium.

## Current Behavior
Each item was reproduced or read in the code on `e364306b`.

1. `triage.mjs` reads a docs audit that exited non-zero without a verdict as CLEAN; `--check` exits 0. It counts `NEEDS-TRIAGE` anywhere in the audit output, also when the verdict line says CLEAN. In a folder that is not a Git repository it says "Working tree: clean".
2. The project overview shows "0 min agent time" for a delivered item when no duration was measured, and shows nothing when no metrics were recorded.
3. The project overview takes any file under `docs/ai/reviews/` whose name holds the ref as the code review. It links a test log as the review of `layer-profiles`.
4. The factory report says a waived ride "ran NO validation", also when one ran and failed. `close-work-item.mjs` records `validation: pass` in the close event of every close.
5. `evidence-digest.mjs` prints `GATE <name> rc=absent` and still `clean=true`.
6. `metrics-report.mjs` prints an empty `n/a` row for each typed ledger record (`worktree_create`, `pr_ci`) and counts them as items without a strategy.
7. `ci-metrics.mjs` counts the reruns of every workflow run of the head branch name, so runs of other pull requests with the same branch name are added.
8. `ride-status.mjs` counts archived mutation records together with the current ones.
9. `state.mjs append-run` and `amend-run` end an open stall as `resumed`, although they only book past work.
10. `tests-audit.mjs` skips the rest of a test file after a word that looks like an unclosed heredoc, and does not say so.

## Expected Behavior
- A check that crashed, was absent or was not measured is reported as that, never as a pass, a clean result or a zero.
- A count holds only what its label says.

## Steps to Reproduce (if applicable)
1) Replace the docs audit in a scratch copy with a script that exits 1 without output and run `node .aai/scripts/triage.mjs --check`: it prints `Triage verdict: CLEAN` and exits 0.
2) Run `node .aai/scripts/metrics-report.mjs` in this repository: seven rows start with `| n/a | n/a |`.
3) Look for `layer-profiles` in `docs/ai/project-overview.html`: the code review link ends in `.log`.

## Verification
- One test per item that is red on `e364306b` and green after the change.
- The generated pages of this repository no longer show the wrong link and the unmeasured zeros.

## Constraints / Risks
- `close-work-item.mjs` is pinned by its content hash in several suites.
- `state.mjs` and `close-work-item.mjs` are protected surfaces.
- Project rule: any generator or gate that skips, excludes or degrades an input names it in its output.
- Secrets preflight: no secret is referenced.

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

## Notes
- Registry items: fu-triage-crashed-audit-reads-clean, fu-triage-marker-outside-verdict-line, fu-overview-unflushed-time, fu-review-log-attribution, fu-factory-report-waiver-history, fu-digest-clean-with-absent-gates, fu-metrics-report-skips-typed-records, fu-ci-metrics-runs-by-pr-not-branch, fu-status-mutation-count-archived, fu-stall-end-on-bookkeeping-write, fu-tests-audit-unread-rest-of-file.
