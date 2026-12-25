---
id: spec-load-flaky-tests
type: spec
number: 404
status: done
frozen_sha256: 678dc0f43377c7a6a2e7defcc1699383a54e6c32012a3d22bacd853bc4a8d3aa
ceremony_level: 2
user_visible: false
product_doc: skip — internal, tests only
links:
  requirement: load-flaky-tests
  intake: docs/issues/ISSUE-0175-load-flaky-tests.md
  rfc: null
  pr:
    - 783
  commits: []
---

# Tests that judged the machine instead of the code

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0175-load-flaky-tests.md` (id `load-flaky-tests`).
- Code: tests only, the seven files named under Isolation and review.
- Technology contract: `docs/TECHNOLOGY.md` (Bash 3.2 compatible suites, Node stdlib only).
- Registry items closed by this scope: `fu-test4170-ceiling-margin`, `fu-follow-ups-test021-fifo-eintr`, `fu-test021c-fifo-open-eintr`, `fu-pcc-3454-baseline-sigpipe-flake`, `fu-673-elapsed-threshold-headroom`, `fu-test013-mutation-bite-load-dependent`, `fu-unattended-007-age-days-race`, `fu-unattended-t007-day-boundary-flake`, `fu-unattended-test007-age-flake`.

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

## Implementation strategy

- Strategy: loop
- Rationale: the defects are in existing tests. The proof is the old test failing under a stated condition, the new one passing under the same condition, and one mutation of the guarded code per test; no new behaviour is built test first.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: other rides run on this machine and the main checkout holds foreign uncommitted files.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/load-flaky-tests` in `/Users/ales/Projects/aai-worktrees/load-flaky`
- Inline review scope: `tests/skills/lib/hook-gate.test.mjs`, `tests/skills/test-aai-run-tests.sh`, `tests/skills/test-aai-hygiene-pack.sh`, `tests/skills/test-aai-follow-ups.sh`, `tests/skills/test-aai-pre-commit-checks.sh`, `tests/skills/test-aai-close-work-item.sh`, `tests/skills/test-aai-unattended.sh`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## Measured causes

Machine: Apple M4 Max (16 cores), macOS, bash 3.2, already carrying other work (load average 14 to 60). Two added conditions are used:

- B: the process runs at background priority (`taskpolicy -b`), which keeps it on the efficiency cores.
- B8: B plus eight busy loops at background priority that end by their own deadline and are killed by process group.
- S8 and S4: eight or four copies of the same test side by side, all at background priority. The repetitions use these, because they end by themselves and need no busy loops.

| Test | Cause | Old version | Fix |
|---|---|---|---|
| TEST-3520 (`aai-hook-gate`) | A 32 MiB command must be decided within 8000 ms of elapsed time. An idle machine needs 2 s, a busy one more than 8 s. | B: fails, B8: fails, with the message of CI runs 51548639675 and 51547057131 | CPU time of the case against CPU time of the same launcher and payload under `LC_ALL=C`, run before and after it. Limit 8 times; healthy about 2 times, defect 22 and 32 times. |
| TEST-3518 (`aai-hook-gate`) | Each decision must take less than 2000 ms of elapsed time. | B: fails at 2128 ms; B8: fails at 7900 ms | CPU time against the CPU time of a one-line command measured right before. Limit 40 times, which on an idle machine is the old 2000 ms (one unit is about 50 ms). TEST-3515, TEST-3516 and TEST-3517 use the same helper and change with it. |
| TEST-4170 (`aai-run-tests`) | A command of 1.5 s under a 2 s ceiling leaves 0.5 s for the machine. | B8: not reproduced in 48 runs of the arm and 2 of the test, because the watchdog slows down with the command. With the command held back 0.7 s it returns 124. | The `sleep` shim is the watchdog's clock: its last second lasts until it is stopped, and the command ends only after that second has begun. |
| test_101 (`aai-hygiene-pack`) | The control pipes 41 lines into `grep -q` under pipefail. bash writes them in several calls; grep matches the first line and leaves; the control dies of SIGPIPE, the hazard it must rule out. | 815 of 24000 runs of the control fail with eight copies side by side | The control sends one line, one write. 0 of 24000 fail. |
| TEST-021c (`aai-follow-ups`) | Opening a FIFO blocks; the reader child exits meanwhile; SIGCHLD interrupts the open; bash does not retry and descriptor 4 stays closed. | B8: 3 of 300, "Interrupted system call", "4: Bad file descriptor". A child that exits during the open reproduces it every time. | The reader leaves only after it has read a line that the writer sends once its open returned. 0 of 300. |
| TEST-3454 (`aai-pre-commit-checks`) | The baseline script of 3e6b52d5 pipes `echo` into `grep -q` under pipefail, as test_101 does. | 102 of 24000 runs of the idiom; CI run 45732480470 | For the baseline only, `grep -q` and `head` read their pipe to the end first. |
| TEST-673 (`aai-close-work-item`) | The whole close (git, audit, four page generators) must end within 5 s. | B: fails at 6 s with a working timeout | The hung child records how long it has lived (limit 5 s, bound 300 ms) and leaves a mark if it was never killed. The rest of the close is no longer timed. |
| test_018 (`aai-run-tests`, plan row TEST-013) | With its wait removed the test stays green under load, because the spawns alone age the fixtures. | Wait removed: red when idle, green 2 of 2 under B8 | The wait itself is asserted. |
| TEST-007 (`aai-unattended`) | `age_days` comes from the clock; an item can turn a day older between two listings. | Controlled clock: 3 days at 11:59:59.900, 4 days at 12:00:00.100 | Both listings read one fixed clock, and the test proves that they do. |

The 20 fast runs of TEST-4170 are unchanged, so the open item about their blind spot (`fu-test4170-fast-arm-orphan-blind`) stays open.

No limit is only raised. The kill bound of the hook-gate cases goes from 8 and 12 s to 120 s; the CPU limits judge the work, and the kill bound now only limits time spent waiting, 120 s against the 600 s of the host. A gate that merely waits a few seconds no longer fails these tests. SPEC-0283 (Spec-AC-15, Spec-AC-16) describes the same tests with "under 2 s"; this spec replaces that measure.

## Can the merge gate run out of time

Reported to the owner, not changed here.

- Time limit. The repository sets none: the overlay `.aai/templates/hooks/settings-hooks.json` is the only configuration that installs the gate, Claude Code is the only host it installs it for, and its entries have no `timeout`. The Claude Code documentation (code.claude.com/docs/en/hooks) gives 600 s for a command hook, and its changelog says 60 s before v2.1.3. A `PreToolUse` command hook that times out does not block the call.
- Size. CPU and elapsed time grow in proportion to the command: 0.06 s at 256 KiB, 2.0 s at 32 MiB, 4.6 s at 64 MiB. On the CI runner that failed, 32 MiB took more than 8 s, so 600 s would need a command of more than 2 GiB. A model cannot send that. Size alone does not outrun the gate at 600 s.
- Network. The gate starts `gh` without a time limit (`run` in `.aai/scripts/hook-gate.mjs`; also `merge-policy.mjs`). With a `gh` that hangs for 40 s, `gh pr merge <branch name>` with `AAI_OPERATOR_MERGE=1` was decided after 40 s. A `gh` that hangs for 600 s therefore lets the merge through without the review-sweep check, and with a lane marker without the lane check. Without a marker the gate never calls `gh` and denies at once.
- Proposed change: set `"onFailure": "block"` on the merge entry of the overlay (Claude Code v2.1.295 or later; a timeout then blocks the call), and give `run` a limit of about 60 s that ends in a deny.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|---|---|---|---|
| AC-001 | Spec-AC-01 | Read "Measured causes" against the reproduction log | One row per named test with a number or "not reproduced" |
| AC-002 | Spec-AC-02 | Read "Can the merge gate run out of time"; `follow-ups.mjs list` | The numbers, the source of each limit, and an open follow-up with the proposal |
| AC-003 | Spec-AC-03 | The Test Plan commands | Exit 0; no elapsed-time limit is left in a changed assertion, except the lifetime of the hung child in TEST-673 |
| AC-004 | Spec-AC-04 | `mutation-run.mjs --replay` on this spec | One RED record per Test Plan row |
| AC-005 | Spec-AC-05 | At least 20 runs per changed test under S8 or S4, the old versions beside them; one full sweep | No failure and sweep exit 0 |
| AC-006 | Spec-AC-06 | `follow-ups.mjs list --json` | The nine items closed with evidence |

Under S8 the old TEST-021 failed 13 of 24 runs and the old TEST-673 24 of 24. The old test_101 and TEST-3454 failed 0 of 24 there; their failures were measured on the idiom alone, 24000 runs. The old TEST-4170 and TEST-007 fail under a controlled delay and a controlled clock, the old test_018 only with its wait removed.

AC-005 names the changed suites. The 20 runs cover each changed test through its suite's own selector, not all other tests of the seven suites: whole suites 20 times over would take many hours of added load on a machine shared with other rides. Whole suites run in the full sweep. The final report names this difference.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | For every test named in the intake the spec SHALL state the measured cause and its reproduction, or that it was not reproduced. | done | Section Measured causes; docs/ai/reports/VALIDATION-load-flaky-tests-validator-round2.md | — | — |
| Spec-AC-02 | The spec SHALL say whether the launcher can outlast the limit of its host, with numbers and the source of each limit, and a follow-up SHALL carry the proposed change. | done | Section Can the merge gate run out of time; open follow-up fu-merge-gate-gh-call-unbounded | — | — |
| Spec-AC-03 | WHEN the machine is slow or a clock ticks over THEN each changed test SHALL still pass, because it compares with a reference of the same moment, waits for a condition, or reads a fixed clock. | done | docs/ai/reports/load-flaky-validator2-testplan.log: 12 selectors exit 0 | — | — |
| Spec-AC-04 | WHEN the guarded code is broken by the mutation of its Test Plan row THEN the changed test SHALL fail. | done | docs/ai/reports/load-flaky-validator2-replay.log: 12 of 12 RED; records in docs/ai/tdd/spec-load-flaky-tests/ | — | — |
| Spec-AC-05 | Each changed test SHALL pass at least 20 times without a failure under S8 (the hook-gate tests under S4), and one full sweep SHALL pass. | done | docs/ai/tdd/spec-load-flaky-tests/repeat-side-by-side.log, repeat-hook-gate.log, repeat-673-lifetime.log: 0 failures; full sweep test-20261224-225734, 155 passed, 1 skipped, 0 failed | — | — |
| Spec-AC-06 | The nine follow-ups solved here SHALL be closed with evidence. | done | docs/ai/decisions.jsonl: nine follow-ups done, resolved_by load-flaky-tests | — | — |

## Implementation plan

Change the seven test files as the table says. No shipped file changes. Seams: the launcher and bash's `time` (the CPU numbers must include node, proven by the mutation rows), the wrapper and the `sleep` shim, and the baseline script and its drained tools (the test fails if the baseline never used them).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-3520 | Spec-AC-03, Spec-AC-04 | integration | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_3520_bytewise_prefilter`: 32 MiB under two UTF-8 settings costs at most 8 times the `LC_ALL=C` run | sed:s/LC_ALL=C(?=\n\n# Pre-filter)/:/ in .aai/scripts/claude-hook-gate.sh | green |
| TEST-3518 | Spec-AC-03, Spec-AC-04 | integration | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_3518_ceiling`: every size is decided inside 40 units | sed:s/const p = parseRaw\(input\.payload\);/const p = parseRaw(input.payload); \/\n{1,20000}$\/.test(p.command);/ in .aai/scripts/hook-gate.mjs | green |
| TEST-3515 | Spec-AC-03, Spec-AC-04 | integration | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_3515_linear_scan`: every shape at the ceiling is decided inside 40 units | sed:s/const p = parseRaw\(input\.payload\);/const p = parseRaw(input.payload); \/\n{1,20000}$\/.test(p.command);/ in .aai/scripts/hook-gate.mjs | green |
| TEST-3516 | Spec-AC-03, Spec-AC-04 | unit | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_3516_azure_number_scan`: the module alone, inside 40 units | sed:s/while \(st\.cur < st\.list\.length/st.cur = 0; while (st.cur < st.list.length/ in .aai/scripts/hook-gate.mjs | green |
| TEST-3517 | Spec-AC-03, Spec-AC-04 | unit | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_3517_git_scan`: the module alone, inside 40 units | sed:s/if \(k === j .. seen\[state\]\[j\]\) break;/if (k === j) break;/ in .aai/scripts/hook-gate.mjs | green |
| TEST-4170 | Spec-AC-03, Spec-AC-04 | integration | tests/skills/test-aai-run-tests.sh | `bash tests/skills/test-aai-run-tests.sh test_4170_watchdog_stop_clean`: a command that ends in the last second keeps its exit code and the watchdog's sleep is stopped | sed:s/kill "\$wd_sleep" 2>\/dev\/null; exit 0' TERM/kill "$wd_sleep" 2>\/dev\/null' TERM/ in .aai/scripts/aai-run-tests.sh | green |
| TEST-101 | Spec-AC-03, Spec-AC-04 | unit | tests/skills/test-aai-hygiene-pack.sh | `bash tests/skills/test-aai-hygiene-pack.sh test_101_helper_survives_the_pipe_buffer`: the control passes, the old idiom fails, the helper passes | sed:s/\*"\$_ap_needle"\*\) return 0 ;;/"$_ap_needle") return 0 ;;/ in tests/skills/lib/assert-payload.sh | green |
| TEST-021 | Spec-AC-03, Spec-AC-04 | integration | tests/skills/test-aai-follow-ups.sh | `bash tests/skills/test-aai-follow-ups.sh test_021_early_close_is_not_a_failure`: a usage error into a FIFO whose reader is gone exits 2 | sed:s/  installPipeGuard\(process\.stderr\);// in .aai/scripts/lib/cli-pipe-guard.mjs | green |
| TEST-3454 | Spec-AC-03, Spec-AC-04 | integration | tests/skills/test-aai-pre-commit-checks.sh | `bash tests/skills/test-aai-pre-commit-checks.sh test_3454_small_input_parity`: seven fixtures equal the baseline | sed:s/No active implementation phase/No active implementation/ in .aai/scripts/pre-commit-checks.sh | green |
| TEST-673 | Spec-AC-03, Spec-AC-04 | integration | tests/skills/test-aai-close-work-item.sh | `bash tests/skills/test-aai-close-work-item.sh test_673_hung_backlog_step_never_blocks_close`: the child is killed at the configured bound | sed:s/timeout: backlogTimeoutMs,/timeout: 0,/ in .aai/scripts/close-work-item.mjs | green |
| TEST-018 | Spec-AC-03, Spec-AC-04 | integration | tests/skills/test-aai-run-tests.sh | `bash tests/skills/test-aai-run-tests.sh test_018`: the fixtures are aged by the wait | sed:s/sleep 3   # AGE-WAIT min=3/sleep 0   # AGE-WAIT min=3/ in tests/skills/test-aai-run-tests.sh | green |
| TEST-007 | Spec-AC-03, Spec-AC-04 | integration | tests/skills/test-aai-unattended.sh | `bash tests/skills/test-aai-unattended.sh test_007_readers_seam`: the listing does not change when unattended lines are added | sed:s/if \(rec\.type === 'follow_up'\)/if (rec.type !== 'follow_up_status')/ in .aai/scripts/follow-ups.mjs | green |
| TEST-7973 | Spec-AC-01, Spec-AC-02, Spec-AC-06 | inspection | docs/specs/SPEC-0404-spec-load-flaky-tests.md | `node .aai/scripts/follow-ups.mjs list --json`: the nine items are closed, the gate finding is open; "Measured causes" has one row per named test | none, inspection | green |
| TEST-7974 | Spec-AC-05 | integration | tests/skills/test-framework.sh | `AAI_TEST_TIMEOUT=3600 AAI_TEST_PARALLEL=3 bash tests/skills/test-framework.sh`: one full sweep, exit 0 | none, sweep | green |

Material untested risk: the UTF-8 defect of TEST-3520 exists only on macOS bash 3.2, so on Linux CI that test passes with or without the guarded line, as before. A CPU time can still vary with the kind of core; the limits leave a factor of about 4 on the healthy side.

## Verification

- Each Test Plan command exits 0.
- At least 20 runs per changed test under S8 or S4, logs under `docs/ai/tdd/spec-load-flaky-tests/`.
- One full sweep with `AAI_TEST_TIMEOUT=3600`.

## Evidence contract

Loop strategy: green runs per test, the repetition logs, one mutation record per Test Plan row, one independent `VALIDATION-*.md` report, one code review over the inline review scope.
