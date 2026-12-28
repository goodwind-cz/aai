---
id: test-residue-safe-cleanup
type: product
capability: test-residue-safe-cleanup
status: current
delivered_by:
  - test-residue-safe-cleanup
  - test-residue-files-and-processes
  - ride-cleanup-running-container-guard
  - test-temp-leftovers
spec: docs/specs/SPEC-0303-spec-test-residue-safe-cleanup.md
updated: 2026-12-27
---

# Tests cannot touch a container daemon unless they opt in, and clean up only what they provably created

## What it does

Tests run through the AAI test wrapper can no longer reach a Docker, podman
(remote) or nerdctl daemon by default: the wrapper points every command at
daemon addresses that do not exist. A project whose tests genuinely need a
daemon sets `AAI_TEST_DOCKER=1`. Its tests then label the containers, volumes
and networks they create with the run id the wrapper hands them, and when the
command ends (normally, on a failure, a timeout or Ctrl-C) the wrapper removes
exactly those objects. Every object is re-checked one by one before it is
removed, so nothing the run did not create, and nothing that existed before
the run, is ever deleted. This replaces an earlier, never-merged draft whose
own mutation test wiped a real daemon.

**Behaviour change for downstream projects:** tests that talk to a daemon
through `aai-run-tests.sh` must now set `AAI_TEST_DOCKER=1`, or they will see
"cannot connect to the daemon".

## How to use it

```sh
AAI_TEST_DOCKER=1 bash .aai/scripts/aai-run-tests.sh npm test
```

In the tests, label everything you create:

```sh
docker run -d --label "aai.test.run=$AAI_TEST_RUN_ID" ...
docker volume create --label "aai.test.run=$AAI_TEST_RUN_ID" my-test-volume
docker network create --label "aai.test.run=$AAI_TEST_RUN_ID" my-test-net
```

Preview what would be removed without removing anything:
`AAI_RESIDUE_DRY_RUN=1 AAI_TEST_DOCKER=1 bash .aai/scripts/aai-run-tests.sh ...`.
Recommended for the first opted-in run on any machine.

## Data model

None. The only state is the label `aai.test.run=<run id>` that tests put on
their own objects; the run id has the form `aai-<epoch>-<pid>-<8 hex>`.

## Interfaces and contracts

- `AAI_TEST_DOCKER=1` (env, opt-in): daemon access for the wrapped command and
  the cleanup afterwards. Unset: `DOCKER_HOST`, `CONTAINER_HOST` =
  `unix:///nonexistent/aai-test-no-docker.sock`, `CONTAINERD_ADDRESS` =
  `/nonexistent/aai-test-no-containerd.sock`, `DOCKER_CONTEXT=default`.
- `AAI_TEST_RUN_ID`, `AAI_TEST_RUN_START` (env, exported to the command when
  opted in): the label value to use and the run start in epoch seconds.
- `AAI_RESIDUE_DRY_RUN=1` (env): report only.
- `AAI_RESIDUE_DOCKER` (env, default `docker`): the container CLI used for the
  cleanup.
- `AAI_RESIDUE_IN_TEST=1` (env, set by the wrapper for every command, by the
  AAI test framework and by the mutation runner): marks a test context; inside
  one, the cleanup refuses any CLI other than the AAI test stub.
- Output: `AAI-RESIDUE:` lines on stderr: one per deleted object, one per
  skipped object with its reason, a summary, or one NOTE when no CLI or daemon
  answers.
- Exit codes: the command's own code is kept (124 for a watchdog kill); a
  refusal of the cleanup itself (malformed run id, a non-stub CLI inside a
  test) turns an exit 0 into 13. More than 25 labelled objects removes
  nothing and is reported.

## Limits and non-goals

- An object a test creates without the label is never removed.
- An object is removed only if its label equals the run id exactly and it was
  created at or after the run start; clock skew between daemon and host can
  make a fresh object look older, and it is then left in place and reported.
- Removal uses only plain `rm <id>` for a stopped container, `rm -f <id>`
  for a running container proven to be the run's own, `volume rm <name>` and
  `network rm <id>`; never a prune, `--all` or compose.
- A running container is never killed unless the run provably started it.
  Containers inherit their image's labels, so a container someone starts by
  hand from an image the run built carries the run label too: while it runs
  its label may be inherited, and it is skipped and reported. A running
  container is removed only when its image does not carry the run label (the
  label was then set when the container was created). A container that starts
  running between its inspection and its removal is refused by the daemon and
  reported as FAILED.
- A tool that ignores `DOCKER_HOST` and opens the default socket itself, and
  rootless podman on Linux, are not stopped by the isolation (the per-object
  check still protects everything they did not label for this run).
- A daemon that hangs (rather than refusing) holds the cleanup until it
  answers.
- Temporary files: every test run gets its own temp root,
  `$TMPDIR/aai-tr-<8 hex>`, as `TMPDIR`, and the root is removed when the
  run ends, only after its exact name and the marker file inside it prove the
  run made it. A file a test writes elsewhere (a hard-coded `/tmp` path) is
  named in a NOTE line and never removed. A root with another filesystem
  mounted inside it (a test killed before it unmounted a disk image) is kept,
  with the reason. `AAI_TEST_TMPDIR=keep` keeps the caller's `TMPDIR` for the
  command (for a cache keyed on it); the cleanup still runs.
- Runs that were killed: the next run removes the temp root of an earlier run,
  but only when the root carries the record of its owner, that owner process is
  gone, the root belongs to the same user and no process has anything in it
  open. In any doubt the root stays. Roots made before 2026-12-27 have no such
  record and stay, and so does everything where `lsof` is missing. The run says
  how many roots it removed. Do not share one temp directory between two Macs: a
  Mac cannot see that the owner still runs on the other one.
- The AAI suite runner gives every suite a `TMPDIR` of its own and removes it
  when the suite ends, whatever the result. When a run leaves new `aai-*` entries
  elsewhere in the shared temp directories, the runner prints one warning with
  their number and paths. It does not remove them, and the result of the run does
  not change. With `KEEP_TEST_DIR` set the runner makes no such directories, so the
  kept fixtures stay where they were before. Through `aai-run-tests.sh` they stay
  only with `AAI_TEST_TMPDIR=keep`, also as before.
- Leftover processes: a process a test leaves running (outside the wrapper's
  process group) is terminated only while it holds the run's marker on
  descriptor 9, re-checked by pid right before each signal. A process that
  closed that descriptor (a Node or Python child with closed descriptors)
  cannot be proven and is left alone. Inside a test the wrapper acts only in
  a sandbox the test names (`AAI_RESIDUE_SANDBOX`). Git Bash on Windows runs
  none of this.
- Windows without WSL or Git Bash is not covered.

## Links

- Request: docs/issues/CHANGE-0259-test-residue-safe-cleanup.md
- Spec: docs/specs/SPEC-0303-spec-test-residue-safe-cleanup.md
- Temp root and leftover processes: test-residue-files-and-processes (change)
  and spec-test-residue-files-and-processes (spec)
- Leftovers of killed runs: docs/issues/ISSUE-0183-test-temp-leftovers.md
- Validation evidence: docs/ai/reports/VALIDATION-test-residue-safe-cleanup-20261119T205353Z.md
