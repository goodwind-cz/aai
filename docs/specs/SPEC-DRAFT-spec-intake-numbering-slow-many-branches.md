---
id: spec-intake-numbering-slow-many-branches
type: spec
number: null
status: implementing
frozen_sha256: fe05e69e221fe4a5bf60b8faf6f47c225eba58c2db52e537079586f96b71906c
ceremony_level: 3
links:
  requirement: intake-numbering-slow-many-branches
  intake: docs/issues/ISSUE-0164-intake-numbering-slow-many-branches.md
  rfc: null
  pr: []
  commits: []
---

# Bounded allocator branch scan, narrow fetches, one page regeneration

SPEC-FROZEN: true

## Links

- Intake: `docs/issues/ISSUE-0164-intake-numbering-slow-many-branches.md` (ref `intake-numbering-slow-many-branches`). Its `## Confirmed Scope` is copied below unchanged.
- Prior contracts: `docs/specs/SPEC-0047-spec-doc-number-origin-reservation.md` (origin reservation), `docs/specs/SPEC-0326-spec-docnum-reservation-timeouts.md` (network deadline). Neither changes.
- Code read: `.aai/scripts/allocate-doc-number.mjs` (`originBranchNumbersAllDirs`, `resolveBaseRef`, `runAllocate`, `parseArgs`), `.aai/scripts/intake-doc-submit.mjs` (`build`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites, git CLI).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about the branch scan cost, allocator fetch flags or duplicate page regeneration; `fu-azure-docnum-release-orphan` and `fu-docnum-inflight-race-not-collision` concern the reservation protocol, which this scope does not change.

## Confirmed Scope

Copied unchanged from the intake.

Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-19

### Will do
- Batch the origin/* branch scan through `git cat-file`, cached per run, with an `ls-tree` fallback.
- `--no-tags --no-recurse-submodules` on allocator fetches; WARNING on a failed origin fetch.
- `--no-page-regen` allocator flag, used by `intake-doc-submit.mjs`.
- Tests, CHANGELOG and USER_GUIDE.

### Won't do
- Changing which numbers are chosen, the reservation protocol or the network deadline.
- A sparse or no-checkout isolated worktree in `intake-doc-submit.mjs` (needs a Windows measurement first).
- Running the submission in the background by default (prompt change; recommended as an operator workaround).

### Behaviour changes
- New WARNING line when the allocator's origin fetch fails; new `--no-page-regen` flag. Same numbers, far fewer Git processes.

## Scope extension (disclosed)

Agent-harness rm wrapper on PATH: TEST-3880 message attribution and TEST-3885 low-ulimit arm not applicable; confirmed by the orchestrator 2026-12-19.

- Why: the ride's full sweep could not go green on the agent host. Claude Code puts an `rm` shell-script wrapper first on PATH. Under `ulimit -n 8` that wrapper prints `cannot duplicate fd`, which TEST-3880 and TEST-3919 read as the script's own builtin failing. Under `ulimit -n 4` the wrapper cannot start at all, so the EXIT trap's cleanup in TEST-3885's lowest arm measures the wrapper, not `pre-commit-checks.sh`. The same failures reproduce on clean origin/main; CI has no wrapper.
- Change (test only, `tests/skills/test-aai-pre-commit-checks.sh`): the `cannot duplicate fd` assertions of TEST-3880 and TEST-3919 count only errors of the script itself (`<path>pre-commit-checks.sh: [line <N>: ]...cannot duplicate fd`, in OUT and ERR; bash 3.2 prints a redirection error without the line part, found by validation round 2). TEST-3885's `ulimit -n 4` arm does not run when the `rm` resolved on PATH is a script (first two bytes `#!`); the suite prints an INFO NOT APPLICABLE line naming that class, and CI and a native shell run the full arm. `pre-commit-checks.sh` itself is unchanged; making its low-ulimit cleanup independent of the `rm` on PATH is follow-up `fu-precommit-lowfd-native-rm`.

## Scope extension 2 (disclosed)

aai-run-tests watchdog kill race (TEST-007e red on clean main, bash 3.2); confirmed by the orchestrator 2026-12-19.

- Why: the round 3 full sweep was red on `aai-repo-tripwire` TEST-007(e), also on clean origin/main. When the wrapped command exits at once, `aai-run-tests.sh` sent TERM to its watchdog subshell, which can land before bash 3.2 has reset the TERM trap the subshell inherited; bash then prints `run_pending_traps: bad value in trap_list[15]` and `resending 15 (SIGTERM) to myself` on the wrapper's stderr.
- Change (`.aai/scripts/aai-run-tests.sh`, not an L3 path): the watchdog subshell first installs its own TERM trap (kill its background `sleep` by its recorded pid, exit 0) and then creates a ready file with `true >` (a failed redirection on `:` would end a POSIX-mode subshell and its timeout); the wrapper sends TERM only once that file exists, waiting at most about 2.5 s; the INT, TERM and HUP traps remove the ready file. The watchdog sleeps as `sleep 1 & wd_sleep=$!; wait "$wd_sleep"`. Code review found that a `kill $(jobs -p)` trap kills nothing under dash (the Linux /bin/sh). A first attempt that killed the watchdog's sleep with `pkill` (c0510fd0) was rejected in validation: it printed `Killed: 9` and turned a command ending in the last second of the ceiling into a false timeout (exit 124). New test TEST-4170 in `tests/skills/test-aai-run-tests.sh`.

## Surface list

Every path this scope may change. Anything else is an unannounced extra.

| Path | Will do item | Why |
|------|--------------|-----|
| `.aai/scripts/allocate-doc-number.mjs` | 1, 2, 3 | Batched `cat-file` scan with per-run cache and `ls-tree` fallback; fetch flags and WARNING; `--no-page-regen`. L3 protected path. |
| `.aai/scripts/intake-doc-submit.mjs` | 3 | Passes `--no-page-regen` to the allocator (it regenerates the pages itself afterwards). |
| `tests/skills/test-aai-doc-number-reservation.sh` | 4 | TEST-401..405. |
| `tests/skills/test-aai-pre-commit-checks.sh` | scope extension | TEST-3880/3919 message attribution; TEST-3885 ulimit -n 4 arm not applicable under a script rm. |
| `.aai/scripts/aai-run-tests.sh`, `tests/skills/test-aai-run-tests.sh` | scope extension 2 | Watchdog stopped by ending its sleep; TEST-4170. |
| `CHANGELOG.md`, `docs/USER_GUIDE.md` | 4 | One `## [unreleased] — <title>` entry; user guide paragraph. |
| Ride records (this spec, the intake, `docs/ai/` ledgers, generated index and overview pages, `docs/product/`) | — | Factory bookkeeping written by its scripts. |

Not changed: the number chosen for any draft, the reservation refs and protocol, `AAI_DOCNUM_NETWORK_TIMEOUT_MS`, every `.aai/*.prompt.md`, the intake submission's isolated worktree.

## Implementation strategy

- Strategy: loop
- Rationale: one focused pass over one script plus a one-line caller change. Every new test was first observed on the unchanged allocator: TEST-401, 403, 404 and 405 fail there; TEST-402 is an equivalence guard for the fallback path and passes on both trees by design (the fallback is the old listing). RED and GREEN runs are stored under `docs/ai/tdd/intake-numbering-slow-many-branches/`.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: the allocator is an L3 protected surface and the tests build disposable Git fixtures.
- User decision: worktree. Recorded from the orchestrator's ride brief under the owner's standing grant (worktree `/Users/ales/Projects/aai-worktrees/intake-numbering-slow`, branch `fix/intake-numbering-slow-many-branches`).
- Base ref: origin/main at `4e40416b` (intake PR #746 merged).
- Review required: true
- Inline review scope if isolation is overridden: `.aai/scripts/allocate-doc-number.mjs`, `.aai/scripts/intake-doc-submit.mjs`, `tests/skills/test-aai-doc-number-reservation.sh`, `CHANGELOG.md`, `docs/USER_GUIDE.md`; compare against `origin/main`.

## Decisions and boundaries

1. The batched scan must return the same basename set as `git ls-tree -r --name-only <ref> -- docs/<dir>` for every `refs/remotes/origin/*` ref and governed directory: every non-tree entry, recursively. Tree entries are recognised by the octal type bits of their mode, so a zero-padded `040000` mode is recursed as `ls-tree -r` does. A gitlink (mode 160000) and a symlink are non-tree entries and are collected by name, as `ls-tree` lists them.
2. Any `cat-file` failure or unparseable batch output falls back to the per-ref `ls-tree` listing. The result is cached per repository root for one process; origin refs do not move between the per-prefix calls of one run.
3. Every allocator fetch (base-ref fetch and the widened `git fetch origin`) carries `--no-tags --no-recurse-submodules`. A failed or timed-out `git fetch origin` prints one `WARNING:` line naming the deadline and continues on locally known refs; reservation refs are still queried live. Exit code unchanged.
4. `--no-page-regen` skips only the index, overview and user-guide regeneration after a successful allocation; numbering, rename, reference rewrite and reservation are unchanged. Without the flag the allocator regenerates as before.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification command and decisive observable |
|-------------|---------|----------------------------------------------|
| AC-001 | Spec-AC-01 | `bash tests/skills/test-aai-doc-number-reservation.sh test_401_branch_scan_batched` exits 0; the draft becomes RFC-0031; zero `ls-tree` calls on origin refs and 1..6 `cat-file` calls in the shim log. |
| AC-002 | Spec-AC-02 | `bash tests/skills/test-aai-doc-number-reservation.sh test_402_branch_scan_fallback` exits 0; with `cat-file` failing the draft becomes RFC-0008 and the log shows the per-ref `ls-tree`. |
| AC-003 | Spec-AC-03 | `bash tests/skills/test-aai-doc-number-reservation.sh test_403_fetch_flags` and `test_404_fetch_failure_named` exit 0; both fetches carry both flags; a failing fetch prints the WARNING and RFC-0001 is still allocated. |
| AC-004 | Spec-AC-04 | `bash tests/skills/test-aai-doc-number-reservation.sh test_405_no_page_regen` exits 0; no `docs/INDEX.md` with the flag, one without it, and `intake-doc-submit.mjs` passes the flag. |
| AC-005 | Spec-AC-05 | Suites `test-aai-doc-numbering.sh`, `test-aai-doc-number-reservation.sh`, `test-aai-intake.sh` and `test-aai-intake-doc-pr.sh` each exit 0 with zero failures. |
| Scope extension | Spec-AC-06 | `bash tests/skills/test-aai-pre-commit-checks.sh` exits 0 under the agent PATH with one `INFO: TEST-3885: NOT APPLICABLE` line; TEST-3880 and TEST-3919 PASS. |
| Scope extension 2 | Spec-AC-07 | `bash tests/skills/test-aai-run-tests.sh 4170_watchdog_stop_clean` exits 0; `test-aai-repo-tripwire.sh` exits 0. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN 30 origin branches hold numbered docs (one nested two levels deep) the allocator SHALL skip every branch-only number using no per-branch ls-tree and at most 6 cat-file calls. | done | docs/ai/tdd/intake-numbering-slow-many-branches/green-test_401_branch_scan_batched.log | — | — |
| Spec-AC-02 | WHEN the cat-file batch read fails the allocator SHALL fall back to the per-ref ls-tree listing and choose the same number. | done | docs/ai/tdd/intake-numbering-slow-many-branches/green-test_402_branch_scan_fallback.log | — | — |
| Spec-AC-03 | WHEN the allocator fetches it SHALL pass --no-tags --no-recurse-submodules, and WHEN git fetch origin fails it SHALL print a WARNING and still exit 0. | done | docs/ai/tdd/intake-numbering-slow-many-branches/green-test_404_fetch_failure_named.log | — | — |
| Spec-AC-04 | WHEN --no-page-regen is passed the allocator SHALL number the draft without regenerating pages; intake-doc-submit SHALL pass it; the default SHALL still regenerate. | done | docs/ai/tdd/intake-numbering-slow-many-branches/green-test_405_no_page_regen.log | — | — |
| Spec-AC-05 | The existing doc-numbering, reservation, intake and intake-doc-pr suites SHALL stay green. | done | docs/ai/tdd/intake-numbering-slow-many-branches/green-suite-test-aai-doc-numbering.log | — | — |
| Spec-AC-06 | WHEN the rm on PATH is a script wrapper the pre-commit-checks suite SHALL count only cannot-duplicate-fd builtin errors of pre-commit-checks.sh itself and SHALL report the ulimit -n 4 arm of TEST-3885 as not applicable, still exiting 0; a native rm SHALL run that arm. | done | docs/ai/tdd/intake-numbering-slow-many-branches/green-suite-test-aai-pre-commit-checks.log | — | Scope extension, disclosed. |
| Spec-AC-07 | WHEN a wrapped command ends the test wrapper SHALL stop its watchdog without any output, SHALL keep the command's own exit code (no false timeout) and SHALL leave no watchdog sleep running after it returns. | done | docs/ai/tdd/intake-numbering-slow-many-branches/green-test_4170_watchdog_stop_clean.log | — | Scope extension 2, disclosed. |

## Implementation plan

- `originBranchBasenames(root)`: list `refs/remotes/origin/*`, build `<ref>:docs/<dir>` specs, one `cat-file --batch-check` to resolve the tree ids, then `cat-file --batch` per tree depth (chunks of 400 ids) to read tree objects and collect non-tree entry names; memoised per root. `originBranchNumbersAllDirs` filters that set by prefix.
- `FETCH_FLAGS` applied in `resolveBaseRef` and the widened fetch in `runAllocate`; the widened fetch's null result prints the WARNING when origin exists.
- `--no-page-regen` returns after the rename loop with a one-line completion message.
- Seam: `intake-doc-submit.mjs` calls the allocator, then regenerates the pages itself. TEST-405 pins the call; the intake-doc-pr suite (TEST-406) crosses the real submit path and checks the pages the submission commits.

## Test Plan

Each new case was run on the unchanged allocator (origin/main `4e40416b`) and on the changed tree; logs under `docs/ai/tdd/intake-numbering-slow-many-branches/`. Process counts come from a logging `git` shim on PATH, never wall-clock time.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-401 | Spec-AC-01 | int | tests/skills/test-aai-doc-number-reservation.sh | 29 side branches plus one nested doc; draft numbered 31; zero per-branch ls-tree; 1..6 cat-file calls. | Make batchTreeBasenames return null (always fall back); test fails on the ls-tree count. | green |
| TEST-402 | Spec-AC-02 | int | tests/skills/test-aai-doc-number-reservation.sh | cat-file fails in the shim; per-ref ls-tree lists the nested branch doc; draft numbered 8. | Drop the ls-tree fallback (empty set on failure); draft becomes RFC-0001 and the test fails. | green |
| TEST-403 | Spec-AC-03 | int | tests/skills/test-aai-doc-number-reservation.sh | Exactly 2 fetches, both with --no-tags --no-recurse-submodules. | Remove FETCH_FLAGS from the origin fetch; test fails. | green |
| TEST-404 | Spec-AC-03 | int | tests/skills/test-aai-doc-number-reservation.sh | fetch fails in the shim; WARNING printed; RFC-0001 allocated; exit 0. | Delete the WARNING line; test fails. | green |
| TEST-405 | Spec-AC-04 | int | tests/skills/test-aai-doc-number-reservation.sh | --no-page-regen writes no INDEX; default writes it; submit passes the flag. | Ignore opts.noPageRegen; test fails on the INDEX check. | green |
| TEST-406 | Spec-AC-05 | int | tests/skills/test-aai-doc-numbering.sh | Regression suites doc-numbering, doc-number-reservation, intake and intake-doc-pr (tests/skills/test-aai-intake-doc-pr.sh) all exit 0. | Change the number chosen for a branch-only doc; doc-numbering fails. | green |
| TEST-407 | Spec-AC-06 | int | tests/skills/test-aai-pre-commit-checks.sh | TEST-3880 and TEST-3919 under the agent PATH pass; an own-script line is still counted in both bash formats (`x/pre-commit-checks.sh: line 12: cannot duplicate fd: ...` and the bash 3.2 `.aai/scripts/pre-commit-checks.sh: redirection error: cannot duplicate fd: ...`), the wrapper line is not; an injected own-script redirection still fails TEST-3880. | Revert own_fd_errors to a plain grep for the text (TEST-3880 fails under the agent PATH); require the line part (the injected-redirection repro passes wrongly). | green |
| TEST-408 | Spec-AC-06 | int | tests/skills/test-aai-pre-commit-checks.sh | Under the agent PATH TEST-3885 prints NOT APPLICABLE for the ulimit -n 4 arm and the suite exits 0; rm_is_script answers native for PATH=/bin:/usr/bin. | Drop the rm_is_script check; TEST-3885 fails at ulimit -n 4 under the agent PATH. | green |
| TEST-409 | Spec-AC-07 | int | tests/skills/test-aai-run-tests.sh | TEST-4170: 20 runs of `sh -c exit 0` through the wrapper with a marker-tagged sleep shim: zero runs with `run_pending_traps` or `resending 15`, zero marker sleeps left (pgrep); and, under sh and dash, 3 runs each of `sleep 1.5; exit 3` under a 2s ceiling keep exit 3 with empty output, the watchdog's sleep is signalled and none finishes after the wrapper returned (recording sleep shim). | Base wrapper: 7 to 14 of 20 runs print the warning; the pkill variant: exit 124 with `Killed: 9`; the `kill $(jobs -p)` trap: under dash the sleep is never signalled. | green |

Residual risks and why the cases suffice:
- TEST-401 and TEST-402 pin counts and the chosen number, not a full name-set comparison between the batched scan and `ls-tree` on symlinks, gitlinks and non-ASCII names; Decision 1 states the equivalence and the review read the parser against it. Filed as a follow-up.
- TEST-403 pins exactly 2 fetches; a later legitimate extra fetch will need the count updated.
- Windows timing is not measured here; the improvement is argued from process count (2491 to 20 on a 493-branch fixture), which is the cost driver on Windows.

## Verification

- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh` and the single-case commands above.
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-numbering.sh`, `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake.sh`, `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh`.
- One full sweep before the PR.
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-pre-commit-checks.sh` (scope extension).
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-run-tests.sh` and `tests/skills/test-aai-repo-tripwire.sh` (scope extension 2).
- PASS criteria: TEST-401..409 green, every Spec-AC terminal with a `docs/ai/tdd/` evidence path, independent L3 Validation and Code Review pass.

## Evidence contract

- Per test: ref id, Spec-AC, TEST id, unchanged-tree command, output and exit, changed-tree command, output and exit, under `docs/ai/tdd/intake-numbering-slow-many-branches/`.
- Validation: independent report under `docs/ai/reports/` with the verdict. Review: dual-verdict report under `docs/ai/reviews/` against the same diff.
