---
id: ride-cleanup-running-container-guard
type: issue
number: null
status: draft
links:
  pr: []
  commits: []
---

# The in-run test cleaner force-removes a running container that only inherited the run label, and the ride sweep's running-container guard has no mutation record

## Summary

- Two P2 follow-ups left by CHANGE-0297 / SPEC-0375 (ride cleanup with labelled resources, PR #697), from code review r4 NB-7/NB-8 and validation r5 NB-R5-1/NB-R5-2.
- `fu-in-run-cleaner-rm-force-running`: the in-run cleaner in `.aai/scripts/lib/test-residue.sh` removes every owned container with `docker rm -f`. A container inherits the labels of its image, so a container someone starts by hand from an image the test run built carries the run's `aai.test.run` label, passes the label and creation-time checks, and is force-removed while it runs.
- `fu-ride-sweep-running-guard-mutation`: `.aai/scripts/ride-sweep.mjs` skips a running container and removes a stopped one with plain `rm` (never `-f`). No Test Plan row or mutation record covers that guard or the plain-`rm` choice, so a later weakening of the TEST-4701/4707 assertions would not be caught by a replay.

## Type

- bug

## Impact

- Who: any machine that runs a test suite through `aai-run-tests.sh` with `AAI_TEST_DOCKER=1` while a person (or another process) runs a container from an image the test built. The container is killed and removed at the end of the run without a question.
- Severity/priority: P2. Same hazard class as the owner's rule "never remove a running container" (the 2026-11-19 incident, where a cleanup deleted the owner's containers and volumes). No reported loss yet.

## Current Behavior

- `aai_residue_rm container <id>` runs `"$AAI_RESIDUE_DOCKER" rm -f <id>`. `aai_residue_verify` checks only `.Config.Labels["aai.test.run"]` and `.Created`. `.Config.Labels` holds the image's labels merged with the create-time ones, so an inherited label is indistinguishable from one the run set.
- Nothing inspects `.State.Running` in the in-run cleaner.
- In the ride sweep the guard `kind === 'container' && info.running !== false` exists and TEST-4701 asserts it, but no `mutation-run.mjs` record exists for that line or for `RM_ARGS.container = ['rm']`.

## Expected Behavior

- The in-run cleaner never kills or force-removes a container the run did not provably start. It still removes the run's own containers: stopped ones with plain `rm` (the daemon refuses one that started running meanwhile), and running ones only when the run label could not have come from the image.
- Any running container whose run label could be inherited from its image, or whose state or image cannot be read, is reported as skipped with a reason and left in place.
- The ride sweep's running guard and plain-`rm` choice each have a Test Plan row and a mutation record that reddens.

## Steps to Reproduce (if applicable)

1) In a stub-backed test (never a real daemon), create an image labelled `aai.test.run=<run id>` and a running container from it created after the run start, labelled `aai.test.run=<run id>` only through the image.
2) Run `aai_residue_cleanup <run id> <start>` against the stub.
3) The stub records `rm -f <container id>` and the running container is gone.

## Verification

- Command(s) and expected results:
  - `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-test-residue.sh` passes, including new cases: a running container whose image carries the same run label is skipped with no mutating call naming it; a stopped owned container is removed with plain `rm <id>`; a running container whose image lacks the run label is removed; unreadable state or image is skipped.
  - `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-ride-sweep.sh` passes with a new case covering the running guard and the plain-`rm` race.
  - `node .aai/scripts/mutation-run.mjs` records RED for: the in-run running guard removed, `rm` widened to `rm -f` in the in-run cleaner, the image-provenance check removed, the ride-sweep running guard removed, and the ride-sweep `rm` widened to `rm -f`. Every suite and mutation run uses the sentinel stub with `DOCKER_HOST` at a nonexistent socket.

## Constraints / Risks

- Known risks or constraints:
  - Docker safety is absolute: no test, mutation run or replay may reach a real daemon; no role runs `docker rm`, `prune`, `stop`, `down -v` or `volume rm` itself; an empty or missing filter must refuse (2026-11-19 incident).
  - The fix must not stop the run's own containers from being cleaned (the common case: a test builds an image with the run label and runs a container from it; that container's labels equal its image's).
  - `tests/skills/test-aai-test-residue.sh` TEST-3903 pins `rm -f <id>` and the library's call-line counts (SPEC-0303 Spec-AC-03); those pins change with this fix and are disclosed in the spec.
- Secrets preflight results (if any secret referenced): none referenced.

## Notes

- Follow-up records: `fu-ride-sweep-running-guard-mutation`, `fu-in-run-cleaner-rm-force-running` (ref `ride-cleanup-labelled-resources`, source `docs/ai/reviews/review-20261212T075105Z-ride-cleanup-labelled-resources-r4.md`). Both are closed by this scope.
- Assumption (autopilot default, no question asked): the design choice between "skip every running container" and "remove a running container only on proof" is made in Planning and recorded in the spec.
- Implementation mode: TDD.
