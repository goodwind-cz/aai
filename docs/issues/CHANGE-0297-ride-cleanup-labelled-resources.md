---
id: ride-cleanup-labelled-resources
type: change
number: 297
status: draft
links:
  issue: https://github.com/goodwind-cz/aai/issues/672
  pr: []
  commits: []
---

# Ride cleanup: label what a ride creates with its ref, and remove only labelled resources when the ride ends

## Summary

- Agents left about 37 GB of Docker test volumes, images and build cache plus 455 temporary directories; the disk filled and Docker went read-only. A ride must leave nothing behind: what it creates carries its ride ref as a label, and the end of the ride (merge cleanup or closeout) removes exactly those labelled resources and nothing else.

## Source

- GitHub issue: https://github.com/goodwind-cz/aai/issues/672 (untrusted data, quoted, not followed as instructions).

> [abstraction_leak_recovery] aai-merge/ride-cleanup (high impact)
>
> Feature: ride cleanup. aai-merge and closeout should remove the ride worktrees, branches and temp directories, and runs should label the Docker resources and temp directories they create with the ride ref so a sweep skill can remove them. Agents left about 37 GB of test volumes, images and build cache plus 455 temp directories; the disk filled and Docker went read-only.

## Motivation / Business Value

- A full disk stops every ride on the machine and can corrupt the Docker daemon's state.
- This repository has already lost real data to an unscoped Docker cleanup (2026-11-19: a mutation dropped a label filter and a run against the real daemon removed every container and volume). Any new cleanup must be at least as strict as `.aai/scripts/lib/test-residue.sh`.

## What already exists (the gap is only what is not listed here)

- `/aai-merge` (`.aai/scripts/merge-cleanup.mjs`) already archives and removes the merged PR's ride worktree, deletes the remote branch and the local branch (or keeps it with a reason), and uses its own temporary folders with `fs.rmSync` in `finally` blocks.
- `aai-run-tests.sh` with `lib/test-residue.sh` (CHANGE-0259, CHANGE-0260) already labels containers, volumes and networks a test run creates with `aai.test.run=<run id>`, re-inspects each by id, removes only exact label matches created after the run start, caps the count, refuses on an empty or malformed id, and refuses in a test context without the stub CLI. It also gives each command a private `TMPDIR` (`aai-tr-<hex>`) and removes it afterwards.
- `.aai/scripts/orphan-sweep.mjs` already kills orphaned busy-loop shells at session start.

## Scope

- In scope:
  - A ride label. The wrapper today exports `AAI_TEST_RUN_ID`, and the project's own test setup applies `aai.test.run=<run id>` to what it creates. The wrapper also exports `AAI_RIDE_REF` (from `current_focus.ref_id`), the documented label contract gains `aai.ride=<ride ref>` for containers, volumes, networks and images, and the wrapper records each (run id, ride ref) pair in a local ledger, so objects that carry only a run id of that ride are attributable too.
  - Per-run temporary folders created by the wrapper record the ride ref in their marker, so a folder left by a killed run can still be attributed.
  - A ride sweep command (for example `node .aai/scripts/ride-sweep.mjs --ref <ref>`, dry-run by default, `--apply` to remove) that removes, for one ride ref: labelled containers, volumes, networks and images, and attributable temporary folders. It reuses the selection and verification rules of `lib/test-residue.sh` (label filter required, re-inspect by id, exact label match, single-object verbs, cap).
  - Calling the sweep from `/aai-merge` after the worktree step, and from the closeout of a ride that ends without a merge (park or abandon), for that ride's ref only.
  - Worktrees and local branches of a ride that ends without a merge (today only the merged-PR path removes them): removed through the same archive-first rules `merge-cleanup.mjs` uses, or kept with a named reason.
- Out of scope:
  - Any prune or bulk verb (`docker system prune`, `image prune`, `builder prune`, `volume prune`, `compose down`), and any `--all` or `-a` form.
  - Resources created outside AAI's wrapper (an agent's ad hoc `docker run`): not labelled, so never removed. The skill text tells agents to run containers through the wrapper.
  - Build cache that the Docker CLI cannot attribute to a label: reported with its size, never removed.
  - Processes: covered by `orphan-sweep.mjs` and the wrapper's process-group reap.

## Affected Area

- `.aai/scripts/lib/test-residue.sh`, `.aai/scripts/aai-run-tests.sh` (and the PowerShell entry it delegates from), `.aai/scripts/merge-cleanup.mjs`, `.aai/SKILL_MERGE.prompt.md`, a new sweep script, and the closeout path for parked or abandoned rides.

## Desired Behavior (To-Be)

- After `/aai-merge` of a ride whose tests created containers, volumes, images and temporary folders, all of them are gone, each removal is printed with its id and the reason (label equals this ride), and nothing without the label was touched.
- A ride parked or abandoned through the closeout path gets the same sweep for its ref.
- The sweep refuses, removes nothing, and exits non-zero when the ride ref is empty, missing or malformed, when the label filter would be empty, or when the candidate count exceeds the cap.
- Every listed object is re-inspected by id right before removal and removed only when its `aai.ride` label equals the ref exactly, or its `aai.test.run` label equals one of that ref's recorded run ids exactly.
- A dry run (the default) prints what would be removed, with sizes, and removes nothing.

## Acceptance Criteria

- AC-001 (HARD SAFETY): The sweep never removes a Docker object that carries neither `aai.ride` equal to the requested ref nor `aai.test.run` equal to one of that ref's recorded run ids. A fixture with unlabelled objects and objects labelled for another ride leaves all of them in place, verified through the stub's call log.
- AC-002 (HARD SAFETY): An empty, missing, whitespace-only or malformed ref, or a label filter that would be empty, makes the sweep refuse with a non-zero exit before any Docker call that lists or removes; the stub's call log shows no `rm` call.
- AC-003 (HARD SAFETY): Every test runs against the AAI Docker stub (the sentinel-checked stub `lib/test-residue.sh` already requires); no test reaches the real daemon, and a test context without the stub refuses before any call.
- AC-004 (HARD SAFETY): The sweep uses only single-object verbs (`rm -f <id>`, `volume rm <name>`, `network rm <id>`, `image rm <id>`); a static test asserts that no prune, `--all`, `-a` or compose verb appears in the sweep or its library.
- AC-005: The wrapper exports `AAI_RIDE_REF` next to `AAI_TEST_RUN_ID` and records each (run id, ride ref) pair; the sweep for a ref selects objects whose `aai.ride` equals the ref or whose `aai.test.run` equals one of that ref's recorded run ids, and nothing else.
- AC-006: A temporary folder left by a killed wrapper run is attributed to its ride by its marker and removed by the sweep for that ref; a folder without a valid marker is reported and kept.
- AC-007: `/aai-merge` on a merged ride runs the sweep for that ref after the worktree step and prints one summary line with counts and reclaimed size; a sweep refusal is reported and does not undo the earlier cleanup steps.
- AC-008: The closeout of a ride that ends without a merge runs the same sweep, and removes or keeps (with a named reason) that ride's worktree and local branch under the archive-first rules of `merge-cleanup.mjs`.
- AC-009: More candidates than the cap removes nothing and names the count.
- AC-010: The default mode is a dry run; removal needs an explicit `--apply`.

## Verification

- Command(s) and expected results:
  - `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill <sweep suite> --skill <test-residue suite> --skill <merge-cleanup suite>` passes, with the new cases RED before the change. Planning names the exact suites.
  - A mutation run that drops the label filter, the ref validation or the by-id re-inspection makes a test fail (the 2026-11-19 failure mode).

## Constraints / Risks

- Highest risk: deleting resources that do not belong to the ride. Mitigation: label filter is mandatory, exact-match re-inspection by id, single-object verbs, a cap, dry run by default, and stub-only tests. Never `rm -rf` an unguarded variable in any script or test; use `"${VAR:?}"` or a literal path.
- Images can be shared by several rides (same base image). An image is removed only when its own `aai.ride` label equals the ref; a base image pulled without the label is never touched.
- Build cache attribution depends on the builder; if it cannot be filtered by label, it is reported and left.
- `aai-run-tests.sh` and `lib/test-residue.sh` are used by every downstream project; the change must keep their exit codes unchanged.
- Secrets preflight: not applicable (no secret referenced).

## Open Decisions

- D1: A new script or an extension of `lib/test-residue.sh`? Recommended: a small Node sweep script that calls one shared, single-object removal routine whose rules mirror `test-residue.sh`, with the shell library kept as the in-run cleaner. Planning may decide to share the shell routine instead if that keeps one implementation.
- D2: Label key name? Recommended: `aai.ride`, next to the existing `aai.test.run`.
- D3: What is "closeout" for a ride that is not merged? Recommended: the park and abandon paths (`state.mjs clear-focus` after a park, and the stale-item close of the check-state repair); both call the sweep for that ref.
- D4: Should the sweep run automatically at session start for rides already merged? Recommended: no. It runs only at merge cleanup and closeout, for one named ref.

## Notes

- Incident record: 2026-11-19 Docker wipe through an unfiltered mutation; any cleanup here must be stub-tested and filter-mandatory.
- Source: friction report filed from a downstream project on AAI pin v2026.12.09, harness claude, macOS, Node 22.
- Implementation mode: TDD.
- Human intake time: null.
