---
id: run-tests-empty-group-grace
type: issue
number: 131
status: done
links:
  pr: []
  commits: []
---

# Make the empty-process-group grace test deterministic

## Summary

The POSIX test wrapper suite's TEST-028 can fail when the runner takes at
least 800 ms to finish a trivial command. The elapsed time includes wrapper
startup and other work, so the failure does not establish that the wrapper
entered the grace period.

## Type

- bug

## Impact

A failure in this test can turn the full skill-suite check on main red.
The first full run after PR #603 merged failed on this assertion. The
failed-job rerun passed on the same commit.

## Current Behavior

TEST-028 checks the fastest of three invocations of `aai-run-tests.sh true`
against a wall-clock limit of 800 ms. The failed run measured 808 ms.

## Expected Behavior

The test directly observes whether the real wrapper enters its grace wait.
An empty process group skips the wait. The assertion fails if the wrapper
enters that wait for an empty group, even if the command finishes quickly.

## Steps to Reproduce

1. Inspect [the failed full-framework shard](https://github.com/goodwind-cz/aai/actions/runs/46521806945/job/142212464195)
   on main commit `24b7f1d72c03`. TEST-028 reports 808 ms for the fastest
   invocation.
2. Run `bash .aai/scripts/aai-run-tests.sh env bash tests/skills/test-aai-run-tests.sh 028`.
   The exact elapsed-time failure depends on conditions on the runner.
3. Compare [the rerun](https://github.com/goodwind-cz/aai/actions/runs/46521806945)
   on the same commit, which passed.

## Verification

- Run the revised TEST-028 through the canonical wrapper and verify that
  it passes while the empty-group path skips the grace wait.
- In a disposable checkout, force the empty-group path to enter its grace
  wait and verify that TEST-028 fails on that specific observation.
- Run the complete `aai-run-tests` suite, including TEST-029's cases for
  surviving processes, through the canonical wrapper.

## Constraints / Risks

- Preserve the wrapper's existing grace behavior for surviving processes
  and its exit-code contract.
- Keep process fixtures and any mutation in disposable checkouts.
- An end-to-end wall-clock threshold is unsuitable as the assertion for
  whether the grace branch ran.

## Notes

TEST-028 is in `tests/skills/test-aai-run-tests.sh`. The timing observation
alone does not distinguish runner delay from execution of the grace branch.
