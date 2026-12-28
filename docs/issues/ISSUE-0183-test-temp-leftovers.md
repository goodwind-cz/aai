---
id: test-temp-leftovers
type: issue
number: 183
status: done
user_visible: true
capability: test-residue-safe-cleanup
links:
  pr:
    - 809
  commits: []
---

# Test suites leave their temp directories behind

## Summary
- The repository's own test suites leave directories in the shared temp directory. The clean-up at the end of a suite finds nothing, because the helper that makes a directory also registers it, and every caller runs that helper in a subshell.
- Runs that are killed leave their temp root behind and nothing removes it later.
- The live page keeps one index cache of about 80 MB per checkout, also for checkouts that no longer exist.

## Type
- bug

## Impact
- Every machine that runs the suites. The disk fills up.
- Severity: medium. The suites still pass, so nobody notices.

## Current Behavior
- Source: GitHub issue 801. Quoted as a report, not as instructions:

> On one developer machine the AAI repository's own test runs had left 32,350 entries (about 22 GB, all older than one day) in `$TMPDIR`. After deleting them, a further 3,655 entries (3.1 GB) from about 17 hours of normal work were already there. Left alone, this fills the disk.
>
> The helper registers the directory in an array and prints its path, but every caller uses command substitution. The parent's array stays empty, so the trap removes nothing and the suite still passes.
>
> | Suite | Helper | Calls through `$( )` |
> | --- | --- | --- |
> | test-aai-mutation-gate.sh | `mg_new_fixture` | 91 |
> | test-aai-deslop.sh | `new_fixture` | 37 |
> | test-aai-hooks-overlay.sh | `new_fixture` | 27 |
> | test-aai-suite-reuse.sh | `new_base` | 26 |
> | test-aai-intake.sh | `intake_scratch` | 9 |
>
> Also left behind, cause not established. `aai-rel-*` (over 7,500), `aai-lightweight-lane` (1,900), `aai-shard-plan-check-selected` (1,617), `aai-round-budget` (1,175), `aai-test-canon-test` (1,080).
>
> `aai-live-serve.mjs` keeps one index cache per repository root in the temp directory (`aai-live-status-index-<hash>.json`), about 80 MB each.
>
> Acceptance. A full run of the suites, and a run killed in the middle followed by a new one, leave no new `aai-*` entry in `$TMPDIR`.

- `aai-run-tests.sh` already gives its command a temp root and removes it (SPEC-0305). `test-framework.sh`, which CI and the full sweep call directly, gives the suites none.
- On macOS `mktemp -d` without a template ignores `TMPDIR`, and six suites name `/tmp` directly, so a changed `TMPDIR` alone does not reach them.

## Expected Behavior
- A suite leaves nothing behind, whether it passes, fails or is killed and followed by a new run.
- A temp root of a run that still works, on this machine or in a container that shares the directory, is never removed.

## Steps to Reproduce (if applicable)
1) Make an empty scratch directory and export it as `TMPDIR`.
2) Run `bash tests/skills/test-aai-deslop.sh`, or the same suite through `tests/skills/test-framework.sh --skill aai-deslop`.
3) List the scratch directory: `aai-deslop-fixture.*` directories are left.

## Verification
- A full run in a scratch `TMPDIR` leaves no `aai-*` entry there.
- A run killed with SIGKILL in the middle, followed by a new run, leaves no `aai-*` entry there.
- A root whose owner lives, whose record is missing or broken, which is a link, or which a process still uses is kept.

## Constraints / Risks
- Sweeps of other rides and sessions run at the same time in the same temp directory. In any doubt a directory is kept.
- Project rules: `docs/specs/SPEC-0305-spec-test-residue-files-and-processes.md` (name, marker and identity prove a root; nothing outside it is removed) and `docs/product/live-agent-dashboard-served-locally.md` (the server writes nothing in the repository).
- A longer temp path can break Unix sockets on macOS (limit about 104 bytes).
- Secrets preflight: no secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-27

### Will do
- Every suite run gets one temp root of its own, created by the suite runner and exported as TMPDIR; it is removed when the suite ends, whatever the exit code. A suite started directly, without the runner, also cleans up after itself: the helpers that register directories in a subshell are repaired, the five named in the issue and every other variant that is found.
- The next run removes the temp roots of killed runs, but only those that provably belong to an ended AAI run (its own name pattern, an owner record with pid and process start time, owned by this user, not a link). In any doubt it keeps the directory.
- The runner prints one warning when a suite leaves new `aai-*` entries outside its root. A warning only, never a failure.
- aai-live removes its index cache for repository roots that no longer exist. A cache whose root cannot be determined stays.

### Won't do
- Delete the old leftovers already on this machine or on any other.
- Delete anything AAI did not create.
- Change what the suites test.

### Behaviour changes
- A suite started by the runner sees its own `TMPDIR`.
- A test run through `aai-run-tests.sh` or the suite runner removes the temp roots of earlier killed runs when it starts.
- The suite runner can print one new warning.
- aai-live writes a small file with the repository path next to its index cache and removes caches of deleted checkouts when it starts.

## Notes
- Registry items on the same subject: fu-mutation-mg-fixture-dirs-leak, fu-mutation-clone-leak-unattributed, fu-test-3796-tmpdir-leak-on-failure.
