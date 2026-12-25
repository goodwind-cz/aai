---
id: load-flaky-tests
type: issue
number: 175
status: done
links:
  spec: null
  pr:
    - 783
  commits: []
---

# ISSUE DRAFT: tests that fail only on a loaded machine turn main and unrelated pull requests red

## Summary

- A few tests fail when the machine is slow or a clock ticks over, although the code under test is right. They turned main red twice on 2026-12-24 and cost reruns in most pull requests of that day.
- The most frequent one, TEST-3520 of `aai-hook-gate`, guards a safety property, so its limit must not simply be raised.

## Current Behaviour (evidence, origin/main at e5437af3)

- TEST-3520: skill-suite runs 51548639675 and 51547057131 on main failed with "merge, LC_ALL: no decision within 8000 ms (a hook that times out is an allow)". The test sends a 32 MiB command. If a real gate needs longer than its host allows, the merge is let through.
- Seen under load on 2026-12-23 and 2026-12-24, each passing alone: `aai-hook-gate` TEST-3518, `aai-run-tests` TEST-4170, `aai-hygiene-pack` test_101 and a race in `aai-follow-ups`.
- Open follow-ups of the same class: `fu-test4170-ceiling-margin`, `fu-follow-ups-test021-fifo-eintr`, `fu-test021c-fifo-open-eintr`, `fu-pcc-3454-baseline-sigpipe-flake`, `fu-673-elapsed-threshold-headroom`, `fu-test013-mutation-bite-load-dependent`, and three for one clock race in `aai-unattended` TEST-007: `fu-unattended-007-age-days-race`, `fu-unattended-t007-day-boundary-flake`, `fu-unattended-test007-age-flake`.

## Expected Behaviour

- A test fails when the code is wrong, not when the machine is busy. What each test guards today stays guarded.

## Acceptance Criteria

- AC-001: For every test named above the spec states the measured cause, with a reproduction under controlled load or a controlled clock, or says that it could not be reproduced.
- AC-002: TEST-3520 and TEST-3518 are treated first. The spec says whether the launcher itself can outlast the time limit its hosts configure. If it can, that is a defect of the gate: it is reported with a proposed change and not hidden by a larger limit in the test.
- AC-003: A reproduced test is fixed at its cause, for example by waiting for a condition, a fixed clock, retrying an interrupted open, or measuring work instead of elapsed time. Raising a limit alone is allowed only where the limit guards nothing, and the spec says so for that test.
- AC-004: Every changed test still fails when the behaviour it guards is broken, shown by a mutation.
- AC-005: The changed suites pass 20 times in a row under a stated load that made the old versions fail, and a full sweep passes.
- AC-006: Follow-ups solved here are closed with evidence; the others stay open with the finding added.

## Verification

- Repeated runs of the affected suites with self-terminating load generators, in one slot of the machine-wide sweep limit; one full sweep; CI.

## Notes

- Out of reach of this item: CI jobs that get no macOS runner, and the stray Windows directories of `fu-parity-win-odd-root-cause`.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-24

### Will do
- Find and fix the causes of the named load- and clock-dependent test failures, tests only.
- Report whether the merge gate can really run out of time on a slow machine.

### Won't do
- Change the merge gate, the hooks or other shipped scripts; a needed change there is proposed separately.
- Delete or skip tests, add automatic retries of failed tests, or loosen a limit that guards something.

### Behaviour changes
- None for users.
