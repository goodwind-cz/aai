---
id: spec-ci-dry-run-shards
type: spec
number: 431
status: implementing
mutation_gate: v1
frozen_sha256: 0a06dac85e8c107f22882d88c0cc03e994392d01402ebdfb64cbf4618dcbf1b4
ceremony_level: 2
user_visible: false
capability: ci-test-impact-selection
links:
  requirement: ci-dry-run-shards
  rfc: null
  pr: []
  commits: []
---

# The release dry-run and the Node 22 tests run on several runners

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `ci-dry-run-shards` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, bash 3.2).
- Changes the contract of `spec-ci-node-24-baseline`, `spec-node-first-cleanup`, `spec-ci-critical-path`, `spec-docs-only-pr-ci-skip`, `spec-ci-body-only-rechecks`, `spec-release-dry-run-reader-timeout` and `spec-slowest-suite-hot-spots`; each gets an unsigned amendment.
- Registry items closed by this scope: `fu-release-split-weights-remeasure`.
- Two related items stay open: the one about a dry-run budget derived from the weights (the budget stays a fixed number) and the one about faster security-audit tests (they moved, they are not faster).

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-31

### Will do
- Run the release dry-run on three runners, with an independent completeness check: every file runs exactly once, and a file missing from every list, listed twice, or a missing shard result fails the run. The aggregate keeps the existing required check name and is red when any shard is red, cancelled or missing.
- Re-measure all suite weights from real runs and update the tests that pin them.
- Move the Node 22 tests from the self-hosting smoke into their own two-runner job. A failure there still blocks through the main required check.
- Compare at least five real runs before and after, with the median and the sample size, and state it honestly if the gain is smaller than expected.

### Won't do
- Drop, skip or narrow any test.
- Change suite selection, branch protection or required check names.
- Reuse the dry-run on PR description edits.
- Split suites, or change the document-only path.

### Behaviour changes
- Behaviour-change pull requests wait about 13 minutes instead of about 25 (estimate).
- The pull request page shows about four more jobs, and Node 22 failures appear in their own job.
- Each run uses about 2 to 4 more runner minutes.

## Implementation strategy

- Strategy: tdd
- Rationale: a split that loses a file must turn red, and a table of broken reports states that directly.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: other rides are in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `change/ci-dry-run-shards`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

## Observations

- [O1] The dry-run job of 24 complete reports holds about 55 readers with 5,556 s in total (median). The longest reader takes 596 s, so no split goes below about 10 minutes.
- [O2] `node --test <files>` starts files by name. With two runners the Node 22 part would end after 452 to 668 s in name order, and after 299 to 478 s longest first (replay of five recorded runs).
- [O3] The recorded runs since 2026-12-20 (2,856 jobs) reached 20 parallel jobs and never more. GitHub's limits page gives 20 for the Free plan. While 16 to 19 jobs ran, a new job waited a median 93 s and at most 769 s (55 jobs).
- [O4] Replay of 23 recorded behaviour pull requests with this split: median 1,554 s before and 886 s after, alone on the account; 97 and 106 runner minutes. Two such pull requests started together do not finish later than alone; three finish about 8 minutes later. Other workflows are not in the replay.
- [O6] Corrected estimate, after the scope was confirmed: from O4, about 26 to 15 minutes, not 25 to 13, and about 9 more runner minutes per run, not 2 to 4. The confirmed text above stays as the owner confirmed it. The owner decides on the measured figures of the pull request before the merge.
- [O5] With honest weights the PR #582 plan of `spec-node-first-cleanup` models 812 s on two runners, not 594 s. The suites did not get slower because of this change; the old numbers were too low.

## Decisions

### D1: the runner derives its own part

`release-dry-run.mjs --shard i/n` orders the full inventory longest first and gives each file to the part with the least planned time. All three runners check out the same commit, so they derive the same split. No plan is passed between jobs. The report names the part and its readers. Without `--shard` nothing changes. Budget and job limit stay.

### D2: the check reads what ran, not what was planned

`file-shard-check.mjs` runs in the gate job. It builds the expected list from `--list` and from its own scan of tracked tests, and compares it with the results in the reports. It shares no code with the split. The gate's older condition on the job result stays, so a red, cancelled or skipped part is red twice.

### D3: Node 22 in a job of two runners

Job `node-floor` carries every Node 22 check of the smoke. The syntax check, the smoke script and the doctor run once, on the last runner. The lib tests run one process per file, longest first (O2). The plan is checked in each runner before it runs. A body-only edit may reuse a run only if both parts passed in it.

### D4: one window for all suite weights

Median of the five newest successful main runs. A suite that only skips on the hosted runner keeps the largest measured weight. The weights of single files are a separate table, `test-file-weights.tsv`.

### D5: the gate job does more

It now checks out the repository and downloads the reports, on pull requests that run the dry-run. This adds well under a minute at the end.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN release-dry-run.mjs runs once per part of i/n THEN the parts together SHALL run every discovered reader exactly once, for any weights file; an invalid part SHALL be refused before any reader runs. | done | docs/ai/tdd/spec-ci-dry-run-shards/green-TEST-9971.txt | — | D1 |
| Spec-AC-02 | WHEN a reader is in no part, in two parts or planned but not run, or a report is missing, cut off, incomplete, red, doubled or of another commit, THEN file-shard-check.mjs --dry-run SHALL exit 1 and name it; a reader lost by the shared discovery SHALL be named too. | done | docs/ai/tdd/spec-ci-dry-run-shards/green-TEST-9972.txt | — | D2 |
| Spec-AC-03 | The workflow SHALL run the dry-run on three runners and SHALL run the check in the gate job, which keeps its name and its if: always(). | done | docs/ai/tdd/spec-ci-dry-run-shards/green-TEST-9973.txt | — | D2, D5 |
| Spec-AC-04 | Every measured suite weight SHALL come from one window of five successful main runs, and an unmeasured suite SHALL carry the largest measured weight. | done | docs/ai/tdd/spec-ci-dry-run-shards/green-TEST-4037.txt | — | D4 |
| Spec-AC-05 | The file weights SHALL balance both real splits within 5 percent of the mean or the longest single file. | done | docs/ai/tdd/spec-ci-dry-run-shards/green-TEST-9974.txt | — | D4 |
| Spec-AC-06 | WHEN a part of the Node 22 job runs THEN it SHALL run each of its files once, longest first, and SHALL exit 1 on any red file; an incomplete plan SHALL be refused by the check. | done | docs/ai/tdd/spec-ci-dry-run-shards/green-TEST-9975.txt | — | D3 |
| Spec-AC-07 | The gate SHALL be red when the Node 22 job is not success, except that it SHALL be skipped for a docs-only or body-only run; every former Node 22 check SHALL run in that job. | done | docs/ai/tdd/spec-ci-dry-run-shards/green-TEST-9976.txt | — | D3 |
| Spec-AC-08 | WHEN a run lacks a green result of either Node 22 part THEN a body-only edit SHALL not reuse it. | done | docs/ai/tdd/spec-ci-dry-run-shards/green-TEST-9977.txt | — | D3 |
| Spec-AC-09 | The capability page SHALL state the split jobs, the check and the three jobs that a docs-only pull request skips. | done | docs/ai/tdd/spec-ci-dry-run-shards/green-TEST-9978.txt | — | D1 to D3 |
| Spec-AC-10 | At least five real runs before and five after SHALL be compared, with the median and the sample size. | deferred | — | 2027-01-31 | The runs after the change exist only once it is pushed |

## Implementation plan

- `.aai/scripts/release-dry-run.mjs`, `.aai/scripts/ci-select.mjs`, `.github/workflows/skill-suite.yml`.
- New: `tests/skills/lib/file-shard-check.mjs`, `tests/skills/lib/node-floor-shard.mjs`, `tests/skills/lib/ci-file-shards.test.mjs`, `tests/skills/test-file-weights.tsv`.
- `tests/skills/suite-weights.tsv`, `tests/skills/suite-map.yaml` (globs for the new files), `docs/product/ci-test-impact-selection.md`.
- Pinning tests: `tests/skills/test-aai-suite-select.sh`, `tests/skills/test-aai-hygiene-pack.sh`, `tests/skills/test-aai-ci-carry-forward.sh`, `tests/skills/lib/ci-body-recheck.test.mjs`, `tests/skills/lib/release-first.test.mjs`.

## Test Plan

Command: `bash <file path> <function>`, where the function name starts with `test_<number>`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9971 | Spec-AC-01 | integration | tests/skills/test-aai-suite-select.sh | Real parts of a fixture repository; weights absent, broken and doubled; more parts than files; refused values | sed:s/return parts\[index-1\];/return parts[0];/ in .aai/scripts/release-dry-run.mjs gives every runner the first part | green |
| TEST-9972 | Spec-AC-02 | integration | tests/skills/test-aai-suite-select.sh | Good reports pass; fifteen broken sets are each named | sed:s/if\(!owners\.has\(file\)\)problems/if(false)problems/ in tests/skills/lib/file-shard-check.mjs overlooks a lost file | green |
| TEST-9973 | Spec-AC-03 | integration | tests/skills/test-aai-suite-select.sh | Workflow text, and the gate step's own command on real reports with and without one part | sed:s/        shard: \[1, 2, 3\]/        shard: [1, 2]/ in .github/workflows/skill-suite.yml runs two parts | green |
| TEST-4037 | Spec-AC-04 | integration | tests/skills/test-aai-suite-select.sh | Source runs, sample lines, medians and fallback rows of the weights | sed:s/# source run 52773046736/# source run 1/ in tests/skills/suite-weights.tsv names another run | green |
| TEST-9974 | Spec-AC-05 | unit | tests/skills/test-aai-suite-select.sh | The real file weights load without a warning and balance both splits | sed:s/dry-run\ttests\/skills\/lib\/security-audit\.test\.mjs\t603/dry-run\tbroken/ in tests/skills/test-file-weights.tsv breaks a row | green |
| TEST-9975 | Spec-AC-06 | integration | tests/skills/test-aai-suite-select.sh | Plan, check and run of a small lib folder; a red file; seven broken plans | sed:s/if\(!await execute\(file\)\)failed\.push\(file\)/await execute(file)/ in tests/skills/lib/node-floor-shard.mjs forgets a red file | green |
| TEST-9976 | Spec-AC-07 | integration | tests/skills/test-aai-suite-select.sh | The job's checks, and the gate script for every mode and result | sed:s/self-hosting-smoke, node-floor, tracked-ignored/self-hosting-smoke, tracked-ignored/ in .github/workflows/skill-suite.yml drops the need | green |
| TEST-9977 | Spec-AC-08 | unit | tests/skills/test-aai-ci-carry-forward.sh | A source run without a Node 22 part, with a third one, a cancelled one or one without its identity step is not reused | sed:s/return 'job-node-floor';/void 0;/ in .aai/scripts/ci-select.mjs accepts such a run | green |
| TEST-9978 | Spec-AC-09 | unit | tests/skills/test-aai-suite-select.sh | Statements of the capability page | sed:s/release-note reader ran exactly once/file ran/ in docs/product/ci-test-impact-selection.md weakens the statement | green |
| TEST-9979 | Spec-AC-10 | manual | tests/skills/suite-weights.tsv | Comparison of recorded CI runs, reported in the pull request | sed:s/# source run 52773046736/# source run 1/ in tests/skills/suite-weights.tsv | deferred |

Residual risk: a reader that names the release notes only through a helper module is known to the shared discovery alone; the checker's own scan does not see it.

## Verification

- `bash tests/skills/test-framework.sh --skill aai-suite-select --skill aai-ci-carry-forward --skill aai-release-first --skill aai-hygiene-pack`
- One full sweep before close, and the CI runs of the pull request.
- PASS: every TEST-xxx green or deferred and every Spec-AC in a terminal status.
