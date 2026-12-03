---
id: ci-critical-path
type: change
number: 282
status: done
capability: ci-test-impact-selection
links:
  spec: spec-ci-critical-path
  pr: []
  commits: []
---

# Shorten AAI verification on the CI critical path

## Summary

Reduce repeated release-rehearsal work and rebalance the full skill suite with recent measurements.

## Motivation / Business Value

The release rehearsal took 1,207 seconds on PR #618. Its test discovery included the long merge-cleanup, metrics and recheck runtimes for a few repository-document assertions. Full pushes spent 12–15 minutes in skill-suite and left material gaps between finishing shards.

## Scope

- Separate live release-note assertions from the three operational suites while preserving each assertion and its existing execution path.
- Refresh the skill weights with five successful GitHub main-push runs and replay the old and new schedules against the recorded runtimes.
- Verify the portable changed checks on Linux, macOS and native Windows.

## Affected Area

Release rehearsal inputs, the skill suite map and timing data, and focused cross-platform CI.

## Desired Behavior (To-Be)

Release rehearsal discovers and executes every tracked runnable reader (SPEC-0257 D3). A scoped documentation reader covers the same changes without running the unrelated runtime fixtures a second time. Full skill CI still schedules each suite once. Recent actual timings replace the outdated shard estimates. Platform jobs exercise the changed contract on the three requested operating systems.

## Acceptance Criteria

1. The released-tree reader still performs all extracted assertions. The ordinary suites retain their operational cases, and missing or wrong review content fails the relocated checks.
2. The old and updated schedules are compared against five historical successful runs, with complete, disjoint coverage, and the estimated critical path improves on the recent baseline.
3. The same targeted check runs successfully on hosted Linux, macOS and Windows. CI falls open to the existing complete checks when ordinary impact planning requires them.

## Verification

Compare actual workflow and individual suite timings, audit conservative reader discovery and four-shard coverage, run the focused old and new suites, and monitor the PR's CI and portable verification runs.

## Constraints / Risks

Keep the release rehearsal and its fail-closed contract. Treat replay of historical durations as an estimate and report hosted measurements separately. Leave the operational workflows and required contexts in place.
