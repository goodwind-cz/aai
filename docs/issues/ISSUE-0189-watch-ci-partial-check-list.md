---
id: watch-ci-partial-check-list
type: issue
number: 189
status: done
user_visible: true
capability: release-command-finish
links:
  pr:
    - 829
  commits: []
---

# The CI watch reports success when only some checks have registered

## Summary
- `.aai/scripts/watch-ci.mjs` exits 0 once every check it can see has passed, even when a workflow run of the same commit has not registered its checks yet.

## Type
- bug

## Impact
- Everybody who runs `/aai-pr` or the watch by hand on GitHub. A false success ends the wait, and a suite that is still running or red can be taken for passed.
- Severity: P2.

## Current Behavior
- PR #821, head `2dc0718a`: the watch saw 2 checks of `docs-numbering`, both passed, and reported "all passed". The `skill-suite` run 52591486068 had been cancelled without registering a check, and its replacement 52591488393 was in progress and had not registered one either. It registered 11 checks in the next minute.

## Expected Behavior
- Success is reported only when the check list of the current head is complete, as far as the platform lets the watch tell. Otherwise the watch keeps waiting, and at its deadline it exits 3 (could not tell), never 0.

## Steps to Reproduce (if applicable)
1) Push a commit and edit the pull request body right after it, so that one workflow is cancelled and started again.
2) Run `node .aai/scripts/watch-ci.mjs --pr <n>` once the quick workflow has passed and before the new run registers its checks.

## Verification
- A test with the recorded state of PR #821 fails on the old watch and passes on the new one.
- `bash tests/skills/test-framework.sh --skill <suite>` for the affected suites; one full sweep before close.

## Constraints / Risks
- Current rule (context): `watch-ci.mjs` header, "0 every check settled PASS", and `docs/product/release-command-finish.md`, "Current-head CI results".
- A pull request with few checks, a repository without workflows or with path-filtered workflows, and checks from outside GitHub Actions must still settle soon.
- `--required` keeps its meaning: an optional check cannot hold the wait.
- The Azure DevOps watch shares the loop, and the release command shares the reader. Both keep their behaviour.
- No secret is referenced.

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

## Notes
- Follow-up addressed: fu-watch-ci-partial-check-list-green.
