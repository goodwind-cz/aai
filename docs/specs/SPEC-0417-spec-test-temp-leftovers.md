---
id: spec-test-temp-leftovers
type: spec
number: 417
status: done
mutation_gate: v1
frozen_sha256: c234b3e74e7cbbd9e8d9b935e2d996198078a2281aaa2bb79f0f6f9e00020bde
ceremony_level: 2
user_visible: true
product_doc: docs/product/test-residue-safe-cleanup.md
links:
  requirement: test-temp-leftovers
  rfc: null
  pr:
    - 809
  commits: []
---

# Test runs leave nothing in the shared temp directory

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0183-test-temp-leftovers.md` (id `test-temp-leftovers`).
- Builds on: `docs/specs/SPEC-0305-spec-test-residue-files-and-processes.md` (temp root, marker, pinned removal).
- Technology contract: `docs/TECHNOLOGY.md` (POSIX sh wrapper, Bash 3.2 suites, Node stdlib only).
- Registry items closed by this scope: `fu-mutation-mg-fixture-dirs-leak`, `fu-test-3796-tmpdir-leak-on-failure`.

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

## Implementation strategy

- Strategy: tdd
- Rationale: the change removes directories while other runs work beside it. Each rule that keeps a directory needs a test that is red without it.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: delivered as a pull request beside other rides.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/test-temp-leftovers`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

## Design

### D1. One temp root per run, one directory per suite

`test-framework.sh` makes a root `aai-tr-<8 hex>` with the functions of
`lib/test-residue.sh` that `aai-run-tests.sh` already uses, and points its own
`TMPDIR` at it, so the disposable checkouts land in it too. Each suite gets
`aai-s.XXXXXX` in it as `TMPDIR`, by its physical path (`/private/var`, not
`/var`, on macOS), beside its checkout and so outside any repository. It is
removed when the suite ends, whatever its exit code; the root goes when the run
ends. On INT, TERM and HUP the framework first ends its running suites, then
removes the root.

- Under `aai-run-tests.sh` the run already has a root: the suite directories go
  into it and no second one is made. This keeps the path short. The longest
  suite `TMPDIR` on macOS is 85 bytes; a Unix socket path may have 104.
- Inside a test (`AAI_RESIDUE_IN_TEST` without a sandbox) no root is made and
  nothing is swept; the suites still get their directories.
- When no directory can be made the suite keeps the caller's `TMPDIR`.
- With `KEEP_TEST_DIR` set the framework makes no root and no directories, so the
  fixtures a developer asked to keep stay where they were before.
- `aai-run-tests.sh` makes its root before the disposable checkout of a suite and
  puts the checkout in it. Until now the checkout lay beside the root and a killed
  run left it.
- On Windows (Git Bash) the wrapper makes no root, as before.

### D2. The owner record

The marker gets one more line, `owner=<pid> <process start> <pid space>`. The pid
space is the host name and pid namespace on Linux and the system name elsewhere,
so a container that shares the directory is not judged by the pids of the host.
When the record cannot be read the root is made without it and no later run
removes it.

### D3. Roots of killed runs

`aai_residue_stale_sweep` runs when the wrapper or the framework starts, before it
makes its own root. A root is removed only when all of these hold:

1. its name is exactly `aai-tr-<8 hex>`, or that name with `.removing.<pid>` (a
   removal that was cut short) and that pid is gone;
2. it is a directory, not a link, owned by this user, with a regular marker file;
3. the marker has exactly one well-formed owner record of this pid space whose pid
   is the one in the owner id;
4. that process is gone, or the pid belongs to a process that started more than
   120 seconds after the recorded start;
5. no process of this user has an open file or its working directory in it
   (`lsof`, 20 seconds at most). A listing counts only when it names the process
   that asked, so a failed or partial one keeps everything;
6. the existing checks of `aai_residue_tmp_cleanup` pass (mounts, identity).

At most 25 roots per run. Roots made before this change have no record and stay.
`aai_residue_tmp_cleanup` removes the marker last, so a removal that is killed can
be finished by the next run, and it opens directories a test closed to itself.

### D4. Suites started directly

`tests/skills/lib/suite-tmp.sh` gives a suite one directory in the suite's own
shell and points `TMPDIR` at it; the EXIT trap removes it. Nothing is registered,
so a subshell cannot lose it. Suites that were measured to leave entries source it.
Calls that go past `TMPDIR` (`mktemp` without a template on macOS, a literal `/tmp`)
get a template. One stays: the base of the install parity suite is in `/tmp` on
purpose (SPEC-0284).

### D5. The warning

After the summary the framework compares the `aai-*` names of this user in the
shared temp directories (the given `TMPDIR`, `/tmp`, the macOS user directory) with
those at the start and prints one warning with the count and up to five paths.

### D6. Index caches of the live page

The server writes the path of its checkout to `<cache>.root` and at start removes a
cache whose record matches the hash in its name and names a path that does not
exist while its parent directory exists and is not empty (an empty one can be the
mount point of a volume that is not mounted). Without a record the cache stays, so the
caches that exist today stay.

### Causes found

Each of the 160 suites was started directly on `5fb13356` in an empty `TMPDIR` of
its own. 30 of them left entries. The last column says whether the issue named it.

| Cause | Suite (entries left) | Issue |
|---|---|---|
| Helper registers the directory in a subshell, `d="$(helper)"` | mutation-gate (100), deslop (37), intake (26), suite-reuse (27); hooks-overlay under `/tmp` | named |
| One variable remembers only the last directory | lightweight-lane (38), round-budget (25), test-canon (32), suite-select (58), delta-stage3 (5), bootstrap (1, `/tmp`) | first three named, cause not known there |
| Root `after()` hook of `node:test` runs before the later tests when an `await` stands between two tests | release-cut (26), release-finish (80), both from `lib/aai-release.test.mjs` | `aai-rel-*` named, cause not known there |
| Directory removed only on success | suite-select (21), from `lib/shard-plan-check.sh` | `aai-shard-plan-check-selected` named, cause not known there |
| Removal comes after an exit | merge-cleanup and worktree-seed, seen through hygiene-corpus (2) | new |
| Nothing removes it | pr-preflight (1, also through hook-installer-docs, model-effort, platform-adapter, pr-timing, ps1-quality, round-budget, update-docs), ci-carry-forward (1), docs-hub (1), merge-policy (1), close-work-item (2), update-check (3, also through sync-node), validate-skills (1), live-serve (1), suite-select (6) | new |
| A command under test ended without its own removal | intake-doc-pr (2), merge-cleanup (16) | new |
| `mktemp` without a template on macOS, or a literal `/tmp` | orchestration-mode, pr-waiver, repo-tripwire, spec-amend, worktree, share, tdd, bootstrap | new |

repo-tripwire (37) left what deslop leaves, because it runs that suite. A
`node-compile-cache` directory, made by Node itself, is left by seven suites when
they are started directly; under the runner it goes with the suite's directory.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification |
|---|---|---|
| Will do 1 | Spec-AC-01, Spec-AC-02 | TEST-9761, TEST-9762, TEST-9766, TEST-9767 |
| Will do 2 | Spec-AC-03, Spec-AC-04 | TEST-9763, TEST-9765, TEST-9766 |
| Will do 3 | Spec-AC-05 | TEST-9764 |
| Will do 4 | Spec-AC-06 | TEST-9768 |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN the framework runs a suite THEN the suite SHALL have a physical `TMPDIR` of its own outside any repository, and after a pass, a failure or a SIGTERM no `aai-*` entry of the run SHALL be left. | done | docs/ai/tdd/spec-test-temp-leftovers/green-TEST-9761.log, docs/ai/tdd/spec-test-temp-leftovers/green-TEST-9762.log | — | — |
| Spec-AC-02 | WHEN a suite is started directly THEN it SHALL leave no entry in `TMPDIR`; no suite SHALL register a new directory in a subshell or make one past `TMPDIR`. | done | docs/ai/tdd/spec-test-temp-leftovers/green-TEST-9767.log | — | — |
| Spec-AC-03 | WHEN a run was killed and nothing uses its root any more THEN the next run of the framework or of the wrapper SHALL remove the root and say so in one line. | done | docs/ai/tdd/spec-test-temp-leftovers/green-TEST-9763.log, docs/ai/tdd/spec-test-temp-leftovers/green-TEST-9766.log | — | — |
| Spec-AC-04 | WHEN any point of D3 is not proven THEN the root SHALL stay unchanged. | done | docs/ai/tdd/spec-test-temp-leftovers/green-TEST-9765.log | — | — |
| Spec-AC-05 | WHEN new `aai-*` entries exist outside the suites' directories after a run THEN the framework SHALL print exactly one warning, SHALL not remove them and SHALL not change its exit code. | done | docs/ai/tdd/spec-test-temp-leftovers/green-TEST-9764.log | — | — |
| Spec-AC-06 | WHEN the live server starts THEN it SHALL remove the index cache and record of a checkout that is gone, and SHALL keep every cache whose checkout exists or cannot be determined. | done | docs/ai/tdd/spec-test-temp-leftovers/green-TEST-9768.log | — | — |

## Implementation plan

- Changed: `.aai/scripts/lib/test-residue.sh`, `.aai/scripts/aai-run-tests.sh`, `.aai/scripts/aai-live-serve.mjs`, `tests/skills/test-framework.sh`.
- New: `tests/skills/lib/suite-tmp.sh`, `tests/skills/fixtures/suite-temp-helper-forms.sh`.
- Suites: `tests/skills/test-aai-suite-isolation.sh`, `tests/skills/test-aai-test-residue.sh`, `tests/skills/test-aai-live-serve.sh` (new tests), and the suites of the table above (temp directory only).
- Companions: `docs/product/test-residue-safe-cleanup.md`, `docs/product/live-agent-dashboard-served-locally.md`, `docs/TECHNOLOGY.md`, `CHANGELOG.md`, the generated pages and the ledgers.

Seams: the wrapper writes the marker that `ride-sweep.mjs` reads (its own suite runs
over the new marker); the framework under the wrapper shares its root (the full
sweep runs both ways); the live server writes the record that the next server reads
(TEST-9768).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-9761 | Spec-AC-01 | integration | tests/skills/test-aai-suite-isolation.sh | A passing and a failing suite, with and without isolation, each see their own TMPDIR; nothing is left, not even a directory closed with mode 000. | sed:s/TMPDIR="\$sx_tmpdir" //g in tests/skills/test-framework.sh drops the suite's own directory | green |
| TEST-9762 | Spec-AC-01 | integration | tests/skills/test-aai-suite-isolation.sh | SIGTERM ends both running suites and their children and leaves no root. | sed:s/suite_children_stop; iso_cleanup_all; exit 143/iso_cleanup_all; exit 143/ in tests/skills/test-framework.sh leaves the suites running | green |
| TEST-9763 | Spec-AC-03 | integration | tests/skills/test-aai-suite-isolation.sh | After SIGKILL the root stays while a run or a suite works in it; the next framework run then removes it. | sed:s/suite_temp_lib aai_residue_stale_sweep/true/ in tests/skills/test-framework.sh sweeps nothing | green |
| TEST-9764 | Spec-AC-05 | integration | tests/skills/test-aai-suite-isolation.sh | Two stray entries give one warning with both names, stay, and the run exits 0. | sed:s/^  suite_temp_warn$/  true/m in tests/skills/test-framework.sh is silent | green |
| TEST-9765 | Spec-AC-04 | integration | tests/skills/test-aai-test-residue.sh | Four proven roots go; eleven roots with one doubt each stay; nothing goes without a complete list of open files, for another user, or in a test without a sandbox. | sed:s/\{ f = 1 \} END \{ exit !f \}'; then/{ f = 0 } END { exit !f }'; then/ in .aai/scripts/lib/test-residue.sh misses every process that uses a root | green |
| TEST-9766 | Spec-AC-03 | integration | tests/skills/test-aai-test-residue.sh | The wrapper has its checkout in its root; the next wrapper keeps the root while the suite runs and removes it afterwards. | sed:s/^      aai_residue_stale_sweep "\$AAI_TREE_BASE"$/      true/m in .aai/scripts/aai-run-tests.sh sweeps nothing | green |
| TEST-9767 | Spec-AC-02 | unit | tests/skills/test-aai-suite-isolation.sh | A scan of every suite finds no helper that registers in a subshell and no temp path past TMPDIR; it finds each form in a control file. | sed:s/^\. "\$SCRIPT_DIR\/lib\/suite-tmp\.sh"$/new_fixture() { D+=("$(mktemp -d "$TMPDIR\/x.XXXXXX")"); }; : $(new_fixture)/m in tests/skills/test-aai-deslop.sh brings the lost registration back | green |
| TEST-9768 | Spec-AC-06 | integration | tests/skills/test-aai-live-serve.sh | The cache of a deleted checkout goes; an existing one, a missing parent, a record that does not match, no record and a linked record keep it. | sed:s/if \(!isGone\(root\)/if (false/ in .aai/scripts/aai-live-serve.mjs removes caches of live checkouts | green |

Runs outside the test plan, recorded in the validation report: every suite started
directly in an empty `TMPDIR` before and after the change; one full sweep; one sweep
killed in the middle with SIGKILL, followed by a new run.

Residual risks: a process that closed its descriptors, works elsewhere and only
remembers a path in the root of a killed run is not seen, and its files go; the same
holds for a container of a killed run that has a directory of the root mounted. A suite
that is started directly and killed with SIGKILL leaves its directory: it has no
owner record. A killed install parity run leaves its base in `/tmp`. Without `lsof`
the roots of killed runs stay.

## Verification

- `env -u AAI_ROLE bash tests/skills/test-aai-suite-isolation.sh`, `test-aai-test-residue.sh`, `test-aai-run-tests.sh`, `test-aai-ride-sweep.sh`, `test-aai-live-serve.sh` and each changed suite exit 0.
- One full sweep and CI.
- PASS criteria: all TEST rows green and all Spec-AC in a terminal status.

## Evidence contract

RED, GREEN and mutation records per TEST row under `docs/ai/tdd/spec-test-temp-leftovers/`
(not committed), the validation report, the review verdict and the diff range.
