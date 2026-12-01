---
id: watch-ci-pre-execution-block
type: issue
number: 133
status: done
capability: release-command-finish
links:
  pr: []
  commits: []
  issue: https://github.com/goodwind-cz/aai/issues/609
---

# Report GitHub Actions billing blocks before job execution

## Summary

`watch-ci.mjs` reports a failed check even when GitHub Actions says that billing or a spending limit prevented the job from starting. Identify that failure separately so the PR workflow can give the operator the correct next action.

## Type

Bug.

## Impact

A failed job that never started can send an AAI agent down a test-debugging or same-head rerun path. The upstream report observed the billing annotation on eight downstream PR heads and two unchanged-head reruns.

## Current Behavior

A terminal check with a failed conclusion yields the same `FAILED` diagnostic as a test failure.

## Expected Behavior

- AC-001: With explicit pre-execution billing evidence for a failed GitHub Actions check on the current PR head, report the affected check and billing or spending-limit block separately. Keep the existing non-passing settlement.
- AC-002: Ordinary failures, missing or inconclusive evidence, and mixed results retain the existing failure behaviour for every affected check. A changed PR head invalidates the observation. The report tells the operator to resolve a confirmed billing block before retrying.

## Steps to Reproduce

1. Run `watch-ci.mjs --pr <number>` with a failed Actions job whose check-run annotations identify a pre-execution billing or spending-limit block.
2. Observe the generic `FAILED` line and compare it with the check-run annotation.

## Verification

Run the current-head CI and watcher regression fixtures with a confirmed pre-execution billing block, an ordinary job failure, unavailable annotation data, and a moving PR head. Confirm mixed results and failure exit `5`.

## Constraints / Risks

Use synthetic transport fixtures so tests require neither credentials nor a real billing block. Keep release and merge check interpretation intact. Scope the change to watcher diagnostics and the corresponding operator guidance.

## Notes

Source: https://github.com/goodwind-cz/aai/issues/609.
