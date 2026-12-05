---
id: live-update-windows-timeout
type: issue
number: 137
status: done
capability: live-agent-dashboard-served-locally
links:
  pr: []
  commits: []
---

# Windows CI times out waiting for an AAI Live update receipt

## Summary

The native Windows job on main failed twice after merging PR #629. The HTTP update integration test stopped polling while its real updater receipt was still running.

## Type

- bug

## Impact

A failing cross-platform check leaves the merged commit red and obscures actual update regressions.

## Current Behavior

TEST-003/004 in `tests/skills/live-project-update.test.mjs` fails after ten seconds of receipt polling with a running receipt, empty output, and no exit code. The other Windows dashboard cases, including recovery after runner loss, pass in both attempts.

## Expected Behavior

The Windows regression test reliably observes the terminal receipt for a healthy update. It still fails on a stuck update, verifies that two concurrent clicks result in one sync, and preserves the exact source SHA and checkout checks.

## Steps to Reproduce

1. Run the native Windows dashboard step in the skill-suite workflow for main commit `9569212eab48308330fe7a62833631b250a91cdc`.
2. Run `node --test tests/skills/live-project-control.test.mjs tests/skills/live-project-platform.test.mjs tests/skills/live-project-update.test.mjs` through the repository's PowerShell test wrapper.
3. Compare receipt polling and updater subprocess timings in TEST-003/004.

## Verification

Record the failing phase and completion timing on native Windows. Rerun the same dashboard tests through the native Windows workflow on the pull request and check its required CI results.

## Constraints / Risks

Use local fixtures and preserve source binding, serialization, receipt persistence and the existing runner-loss behavior from `docs/specs/SPEC-0345-spec-live-update-catalog.md`.

## Notes

- Original Windows jobs: https://github.com/goodwind-cz/aai/actions/runs/47519328518/job/145672015411 and https://github.com/goodwind-cz/aai/actions/runs/47519328518/job/145675483036.
- Human intake time: null (autopilot default).
