---
id: hook-gate-cpu-time-rounding
type: issue
number: 194
status: done
user_visible: false
links:
  pr:
    - 848
  commits: []
---

# The hook gate suite loses a CPU time that bash 5.3 prints as `0.:00`

## Summary
- The suite `aai-hook-gate` still fails now and then on Linux runners with `no CPU time was recorded`, although the gate decided correctly. The CPU time it asks bash for is sometimes printed in a form that is not a number.
- The 17 red main runs that started this item have another cause, which is already fixed.

## Type
- bug

## Impact
- Everybody who waits for CI here: a red suite job on an unrelated change, then a rerun. Projects with AAI installed are not affected; the defect is in a test.
- Severity: P3. One occurrence in 126 suite runs since 2026-12-25.

## Current Behavior
- The 17 failures: between 2026-12-11 and 2026-12-24 `aai-hook-gate` failed in 17 of 91 runs on main. All 17 are TEST-3520 with `no decision within 8000 ms`, a limit on elapsed time. `ISSUE-0175` / `SPEC-0404` (PR 783, merged 2026-12-25) replaced that limit with a comparison of CPU times. Since then the suite passed in 62 of 62 runs on main, 7 of 7 nightly runs and 56 of 57 runs on pull requests.
- The one failure since: run 52187387475, job 161379095361, TEST-3520, `merge, LANG: no CPU time was recorded`, on `ubuntu-26.04`, 6 s into the test, so it is not a slow machine.
- Cause: the helper `runBounded` in `tests/skills/lib/hook-gate.test.mjs` reads bash's `time` with `TIMEFORMAT="%3U %3S"`. Bash 5.3 rounds to three digits in `mkfmt` and does not carry into the seconds. From 999500 to 999999 microseconds it prints `0.:00` instead of `1.000`. The pattern of the helper does not match, the CPU time becomes null and the assertion fails. Ubuntu 26.04 ships bash 5.3.9; bash 5.2 and 3.2 carry correctly.

## Expected Behavior
- The helper reads the CPU time of every healthy run, on bash 3.2, 5.2 and 5.3.

## Steps to Reproduce (if applicable)
1) On Ubuntu 26.04, make `getrusage` report 999700 microseconds of user time for the children (an `LD_PRELOAD` shim).
2) `bash -c 'TIMEFORMAT="%3U %3S"; time /bin/true'` prints `0.:00 0.250`. With `%6U %6S` it prints `0.999700 0.250000`. On Ubuntu 24.04 (bash 5.2.21) both print `1.000 0.250`.

## Verification
- A new test feeds the helper the output of bash 5.3 for a time just below a full second. It fails before the fix and passes after it, on every platform.
- The real suite helper under the shim on Ubuntu 26.04: fails before, passes after.
- `bash tests/skills/test-aai-hook-gate.sh`, then one full sweep.

## Constraints / Risks
- `.aai/scripts/hook-gate.mjs` and `.aai/scripts/claude-hook-gate.sh` are protected (L3) and stay untouched.
- The CPU limits of TEST-3515 to TEST-3520 stay as they are.
- No secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-31

### Will do
- Find the cause or causes of the intermittent `aai-hook-gate` failures and fix them in the suite or in the script under test.
- Add a test that fails without the fix.

### Won't do
- Drop or skip tests, add blind retries, or loosen what the hook gate refuses.
- Change branch protection or the CI job layout.

### Behaviour changes
- None for users.

## Notes
- Bash source: `mkfmt` in `execute_cmd.c` of bash 5.3; none of the upstream patches 001 to 020 changes it.
- Not established: why the elapsed-time failures began on 2026-12-11. The runner image was the same before and after that day.
