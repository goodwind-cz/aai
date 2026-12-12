---
id: ride-cleanup-labelled-resources
type: product
capability: ride-cleanup-labelled-resources
status: current
delivered_by:
  - ride-cleanup-labelled-resources
spec: docs/specs/SPEC-0375-spec-ride-cleanup-labelled-resources.md
updated: 2026-12-12
---

# Ride cleanup: remove only what a ride labelled

## What it does

A ride now leaves nothing behind on the machine. The test wrapper tags every run with the ride's ref, tests label the Docker containers, volumes, networks and images they create with `aai.ride=<ref>`, and temporary test folders carry the ref in their marker. When the ride ends (`/aai-merge` after a merge, or `/aai-worktree cleanup` for an abandoned ride) a sweep removes exactly those labelled resources and nothing else. An empty or malformed ref refuses before any Docker call, so a sweep can never mean "everything". A running container is never removed.

## How to use it

- Nothing to run by hand: `/aai-merge` runs the sweep as its `ride-sweep` step after the worktree step, and `/aai-worktree cleanup` runs it as sub-step 3b (a dry run, then `--apply`).
- Manual use: `node .aai/scripts/ride-sweep.mjs --ref <ref>` prints what would be removed (dry run, the default); add `--apply` to remove; add `--json` for one JSON object.
- In tests that create Docker objects, add `--label aai.ride=$AAI_RIDE_REF` next to the existing `aai.test.run` label. `AAI_RIDE_REF` is exported by `.aai/scripts/aai-run-tests.sh`.

## Data model

- Ride ledger `aai-ride/runs.jsonl` under the git common dir (under `AAI_RESIDUE_SANDBOX` in a test): one JSON line per wrapper run with ride, run id, start, owner and temp root. Append-only, not rotated.
- Temp-root marker `.aai-test-run` gains a second line `ride=<ref>`.

## Interfaces and contracts

- `ride-sweep.mjs --ref <ref> [--apply] [--json] [--origin <name>]`. Exit 0 done, dry run or no-op; 2 refused (empty or malformed ref or filter, usage), nothing called; 3 refused (test context without the AAI test stub), nothing called; 4 refused (more than 50 candidates), nothing deleted.
- Ownership: an object whose inspected `aai.ride` label equals the ref, or (not images) whose `aai.test.run` label is a recorded run of the ref and was created at or after that run's start. Labels inherited from an image count.
- Removal: one object at a time, re-inspected by id; containers with plain `docker rm` (no `-f`); a running container is skipped with the reason `running`; an unreadable running state skips it.
- Env var `AAI_RIDE_REF` exported by the wrapper; label `aai.ride=<ref>`.
- A listing the container CLI does not answer (daemon down) is named in a NOTE and counted in the JSON field `list_failed`; it is never reported as a clean sweep.
- `/aai-merge` engine step `ride-sweep` between `delete-branch` and `report`; a refusal or a failed listing is reported as retained and never changes the engine's exit code.

## Limits and non-goals

- No prune or bulk verb is ever used; unlabelled objects, build cache and other projects' objects are never touched. Build cache is reported without a size.
- A container started by hand from a ride-built image carries the ride label and is removed once it is stopped.
- Native Windows without WSL runs only the temp-root part; Docker calls are not time-bounded; the ride ledger is not rotated.

## Links

- Request: docs/issues/CHANGE-0297-ride-cleanup-labelled-resources.md
- Spec: docs/specs/SPEC-0375-spec-ride-cleanup-labelled-resources.md
- Validation evidence: docs/ai/reports/VALIDATION-20261212T073940Z-ride-cleanup-labelled-resources.md (local evidence)
