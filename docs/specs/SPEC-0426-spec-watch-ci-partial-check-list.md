---
id: spec-watch-ci-partial-check-list
type: spec
number: 426
status: done
mutation_gate: v1
frozen_sha256: 43519f427d2398df2aa79f32fa0a71965affe7c396ffe133b6a9e2c1544b9849
ceremony_level: 2
user_visible: true
product_doc: docs/product/release-command-finish.md
links:
  requirement: watch-ci-partial-check-list
  rfc: null
  pr:
    - 829
  commits: []
---

# The CI watch passes only on a complete check list

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `watch-ci-partial-check-list` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md`.
- Builds on `spec-dispatch-state-sweep` Spec-AC-09 (exit codes) and `spec-watch-ci-cancelled-runs-and-release-gate-docs` (superseded cancelled runs). Both stay in force. One clause of the latter is narrowed: the workflow-run list is now read on every poll of the watch, and still only after a cancelled run in the release command's reads.
- Registry items closed by this scope: `fu-watch-ci-partial-check-list-green`.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-30

### Will do
- `watch-ci` reports success only when the check list for the current head is complete, as far as the platform lets it tell; otherwise it keeps waiting, and at the deadline it exits 3 (could not tell), never 0.

### Won't do
- New exit codes or a new CI gate.
- Changes to the workflows.
- Changes to who merges.

### Behaviour changes
- Shortly after a push the watch may wait longer.

## Implementation strategy

- Strategy: tdd
- Rationale: every outcome is visible through the exit code and text of the CLI against a stubbed `gh`. The recorded state of PR #821 gives the first failing test.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: another ride is in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/watch-ci-partial-check-list`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3`.

## Observations

Read from the GitHub API on 2026-12-30.

- [O1] PR #821, head `2dc0718a`. Run 52591486068 (`skill-suite`) was created at 18:59:45Z and ended cancelled at 18:59:47Z without a check run. Its replacement 52591488393 was created at 18:59:46Z; its first check runs started at 19:00:21Z. The two checks of `docs-numbering` had passed at 19:00:08Z. In between, the workflow-run list showed the replacement as in progress while the check list showed two passes.
- [O2] The last 1000 pull request runs of this repository, 383 heads from 2026-12-02 to 2026-12-30: the first runs of all workflows of one head were created within 1 second of each other, on every head. The fastest successful run took 19 seconds.
- [O3] 150 of those heads: the first workflow run was created 3 to 9 seconds after GitHub had registered the push for another installed app.
- [O4] On all 150 heads that other app left a check suite `queued` with no check run, for good. A queued check suite therefore says nothing about completeness and is not used.
- [O5] `GET /repos/{repo}/branches/{branch}` returns the required contexts of classic protection with read access; `GET /repos/{repo}/rules/branches/{branch}` returns those of rulesets. The release command already reads both.

## Decisions

### D1: the signal is the workflow-run list

A pass needs a complete list. On every poll the watch reads the workflow runs of the head before it reads the check runs, so a run that ends in between is seen with all its checks. A run is unreported, and holds the pass, when one of these is true:

- it has not completed (any status other than `completed`), whether or not a newer run of the same workflow exists; this includes the moment between two jobs when every registered check has passed;
- it completed with a conclusion other than success, neutral or skipped, no newer run of the same workflow and event exists, and none of its own check runs failed or was cancelled. Examples: cancelled before its first job, waiting for an approval, a workflow file that does not start.

A failed check still gives exit 5 as soon as nothing is pending. A list in which every check was skipped waits in the same way before it gives exit 3.

### D2: required contexts

A context that the base branch requires and that is not in the list holds the pass, with and without `--required`. This covers checks from outside GitHub Actions. GitHub itself blocks the merge in that state, so a path-filtered required workflow that never starts ends in exit 3 with its name.

A source that answers HTTP 403 or 404 (for example rulesets of a private repository on the free plan) is named once in a NOTE line and the reported checks decide. Any other failure or a malformed answer is exit 3. The two sources are read only on a poll that would pass otherwise.

### D3: the settling delay

The run list cannot show a run that does not exist yet. Only while the head has no run of a pull request event, the same passing list must be seen on three polls in a row: 30 seconds with the default interval, against at most 9 seconds observed [O3]. This is what a repository without workflows, with path-filtered workflows or with push workflows only pays. With a pull request run there is no delay: [O2] shows its siblings exist long before the first one can end.

### D4: --required

An optional check or run never holds the wait. Besides D2 only one thing holds it: a newer unreported run of the workflow and event that a listed required check came from, because that check is about to be repeated. D3 does not apply.

### D5: the release command keeps its behaviour

`release-finish.mjs` runs the watch and then waits for missing required contexts itself, with its own refusal causes `required-checks` and `required-contexts`. If the watch held on them too, those causes and their timing would change. It therefore passes `--required-reported`: the required checks reported so far, which is what `--required` meant until now. The help text and the product doc name it. Its reader calls do not change; the two functions that parse required contexts move to the shared reader without a change.

### D6: other readers

- Azure DevOps (`lib/azure-checks.mjs`) does not have this defect: the policy evaluations of a pull request list a build or status before it reports, a missing one is pending, and a push that Azure has not registered is pending. Its output and exit codes do not change. `--required-reported` equals `--required` there.
- The merge policy (`merge-policy.mjs`) does not use this reader. It also requires `mergeStateStatus: CLEAN`, which covers missing required checks.

### D7: what stays undetectable

An optional check from outside GitHub Actions that has not reported and is not required; a rerun that GitHub has not registered yet; a pull request head that GitHub still reports as the previous push.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN every listed check has passed and a workflow run of the head is unreported (D1), `watch-ci.mjs` SHALL keep waiting, name that run, and exit 3 at the deadline; the recorded state of PR 821 SHALL give exit 3, and exit 0 or 5 once its run has completed. | done | docs/ai/tdd/spec-watch-ci-partial-check-list/green-TEST-8701.txt | — | D1 |
| Spec-AC-02 | A head whose runs have all reported SHALL settle on the first poll, also with a single check, a skipped run, a replaced cancelled run or a check replaced by a newer one of the same name. | done | docs/ai/tdd/spec-watch-ci-partial-check-list/green-TEST-8702.txt | — | D1 |
| Spec-AC-03 | WHILE the head has no run of a pull request event, a pass SHALL need the same list on three polls in a row; a run that appears meanwhile SHALL be waited for; a deadline before the third poll SHALL give exit 3. | done | docs/ai/tdd/spec-watch-ci-partial-check-list/green-TEST-8703.txt | — | D3 |
| Spec-AC-04 | A missing required context SHALL hold the pass in both modes and be named; with `--required` an optional run SHALL NOT hold it, and a newer unreported run of a required check's workflow SHALL; HTTP 403 and 404 SHALL give one NOTE and no hold, any other failed or malformed read exit 3. | done | docs/ai/tdd/spec-watch-ci-partial-check-list/green-TEST-8704.txt | — | D2, D4 |
| Spec-AC-05 | The release command SHALL make the same requests and keep the same refusals as before. | done | docs/ai/tdd/spec-watch-ci-partial-check-list/green-TEST-8705.txt | — | D5 |
| Spec-AC-06 | A failed check SHALL give exit 5 without waiting for an unreported run or context. | done | docs/ai/tdd/spec-watch-ci-partial-check-list/green-TEST-8706.txt | — | D1 |
| Spec-AC-07 | On Azure DevOps the output and exit codes SHALL be those of before. | done | docs/ai/tdd/spec-watch-ci-partial-check-list/green-TEST-9881.txt | — | D6 |
| Spec-AC-08 | The product doc SHALL describe the complete check list, the delay and `--required-reported`; the changelog SHALL hold one entry. | done | docs/ai/tdd/spec-watch-ci-partial-check-list/green-TEST-8708.txt | — | D3, D5 |

Every Spec-AC maps to the one Will do item. Spec-AC-05 to 07 guard what must not change with it.

## Implementation plan

- `.aai/scripts/lib/github-checks.mjs`: option `completeness`; returns the reasons the list is incomplete, whether a pull request run exists, and unreadable context sources. Holds the two context parsers.
- `.aai/scripts/watch-ci.mjs`: holds the pass, prints what it waits for, `--required-reported`.
- `.aai/scripts/release-finish.mjs`: imports the parsers, passes `--required-reported`.
- `docs/product/release-command-finish.md`, `CHANGELOG.md`.
- Tests: `tests/skills/lib/current-head-ci.test.mjs`, `tests/skills/test-aai-current-head-ci.sh`, `tests/fixtures/watch-ci-pr821.json`, `tests/skills/suite-map.yaml`; the `gh` stubs of `tests/skills/lib/release-first.test.mjs` and `tests/skills/test-aai-orchestration-dispatch.sh` learn the run list.

## Test Plan

The cases of TEST-87xx live in `tests/skills/lib/current-head-ci.test.mjs`. Command: `bash tests/skills/test-aai-current-head-ci.sh test_<number>`; for TEST-9881 `bash tests/skills/test-aai-platform-adapter.sh TEST-9881`. TEST-8705 and TEST-8706 pin what must not move, so parts of them are green before the change.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-8701 | Spec-AC-01 | integration | tests/skills/test-aai-current-head-ci.sh | Replay of PR 821 in both modes, then the run completes with a pass and with a failure | sed:s/if \(hold\.length > 0\)/if (false)/ in .aai/scripts/watch-ci.mjs ignores an incomplete list | green |
| TEST-8702 | Spec-AC-01, Spec-AC-02 | integration | tests/skills/test-aai-current-head-ci.sh | Seven unreported runs hold, four reported heads settle on the first poll | sed:s/'neutral','skipped'\]/'neutral','skipped','cancelled']/ in .aai/scripts/lib/github-checks.mjs takes a cancelled run as reported | green |
| TEST-8703 | Spec-AC-03 | integration | tests/skills/test-aai-current-head-ci.sh | No run and push run only settle on poll three, a late run is waited for, a short deadline gives 3 | sed:s/QUIET_POLLS = 3/QUIET_POLLS = 1/ in .aai/scripts/watch-ci.mjs drops the settling delay | green |
| TEST-8704 | Spec-AC-04 | integration | tests/skills/test-aai-current-head-ci.sh | Missing classic and ruleset contexts, optional run, repeated workflow, unreadable and failed reads | sed:s/\.\.\.contexts\.filter\(/...[].filter(/ in .aai/scripts/lib/github-checks.mjs ignores required contexts | green |
| TEST-8705 | Spec-AC-05 | integration | tests/skills/test-aai-current-head-ci.sh | The release mode and reader make no new request and keep the old answer; the release command passes the mode | sed:s/'--required-reported'/'--required'/ in .aai/scripts/release-finish.mjs makes the release wait twice | green |
| TEST-8706 | Spec-AC-06 | integration | tests/skills/test-aai-current-head-ci.sh | A failure with an unreported run and a missing context exits 5 at once | sed:s/if \(failed\.length > 0\)/if (false)/ in .aai/scripts/watch-ci.mjs does not report a failure | green |
| TEST-8707 | Spec-AC-01 | integration | tests/skills/test-aai-current-head-ci.sh | The run list is requested before the check runs | sed:s/const runsBefore=/readCheckRuns();const runsBefore=/ in .aai/scripts/lib/github-checks.mjs reads the checks first | green |
| TEST-8708 | Spec-AC-08 | integration | tests/skills/test-aai-current-head-ci.sh | Product doc and changelog text | sed:s/check list is complete/check list is read/ in docs/product/release-command-finish.md drops the rule | green |
| TEST-9881 | Spec-AC-07 | integration | tests/skills/test-aai-platform-adapter.sh | Existing test, unchanged: exit codes of the Azure watch over all check states; TEST-9882 to TEST-9888 of the same suite cover the rest | sed:s/failed: 'fail', error/failed: 'pass', error/ in .aai/scripts/lib/azure-checks.mjs reads a failed status as passed | green |

Residual risk: no test runs against the live GitHub API; the recorded answers of PR #821 and the live run on this scope's own pull request stand in for it. The delay of D3 rests on this repository's runs only.

## Verification

- `bash tests/skills/test-framework.sh --skill aai-current-head-ci --skill aai-release-first --skill aai-release --skill aai-orchestration-dispatch --skill aai-platform-adapter`
- One full sweep before close.
- PASS: every TEST-xxx green and every Spec-AC in a terminal status.
