---
id: spec-merge-gate-hanging-call
type: spec
number: 406
status: done
frozen_sha256: 207f41611c80e45ff243c57c2722967e8764a6459a9ddcbf61405ea4729f894a
ceremony_level: 3
user_visible: true
product_doc: docs/product/configurable-merge-policy-lanes.md
links:
  requirement: merge-gate-hanging-call
  intake: docs/issues/ISSUE-0176-merge-gate-hanging-call.md
  rfc: null
  pr:
    - 786
  commits: []
---

# The merge gate decides inside one time budget

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0176-merge-gate-hanging-call.md` (id `merge-gate-hanging-call`).
- Measurements that led here: `docs/specs/SPEC-0404-spec-load-flaky-tests.md`, section "Can the merge gate run out of time".
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only).
- Registry items closed by this scope: `fu-merge-gate-gh-call-unbounded`. Its `onFailure` proposal is excluded by the intake.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-25

### Will do
- Limit the time of the merge gate and deny the merge when a check does not finish.

### Won't do
- Change who may merge, the lanes, the sweep record or the other gates.
- Change the hook settings of projects or turn hooks on anywhere.

### Behaviour changes
- A merge is denied with a clear message when GitHub does not answer in time; until now it waited and could pass unchecked.

## Implementation strategy

- Strategy: loop
- Rationale: one small change in one module. Every new test is shown failing with the limit removed, by a recorded mutation run.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: `.aai/scripts/hook-gate.mjs` is a protected (L3) surface and other rides use this machine.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/merge-gate-hanging-call` in `/Users/ales/Projects/aai-worktrees/gate-timeout`
- Inline review scope: `.aai/scripts/hook-gate.mjs`, `.github/workflows/skill-suite.yml`, `tests/skills/lib/hook-gate-budget.test.mjs`, `tests/skills/test-aai-hook-gate.sh`, `tests/skills/suite-map.yaml`, `docs/product/configurable-merge-policy-lanes.md`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## The host limit and the normal times

- Host limit: a command hook of Claude Code may run 600 s by default, and a `PreToolUse` command hook that reaches its limit does not block the call (https://code.claude.com/docs/en/hooks, sections "Timeouts" and "PreToolUse", read 2026-12-25). Before v2.1.3 the default was 60 s (Claude Code changelog, as recorded in SPEC-0404). The overlay of this repository sets no `timeout`. Claude Code is the only host the gate is installed for.
- Budget: 45 s for the whole decision, all its calls together. That is a thirteenth of today's limit and still under the 60 s of old versions.

Times measured on 2026-12-25 with the real `gh` (read-only calls, Apple M4 Max). The slow connections are a local proxy that delays every packet and limits the rate.

| Check | direct | 1 s round trip, 256 kbit/s | 2 s round trip, 128 kbit/s |
|---|---|---|---|
| `gh pr view <pr> --json number` or `headRefOid` | 0.34 to 0.41 s | 3.1 to 3.2 s | 5.8 s |
| PR data read by `merge-policy.mjs --check` | 0.60 to 0.72 s | 3.7 s | 6.9 s |
| merge-queue read by `merge-policy.mjs --check` | 0.35 to 0.41 s | 3.1 to 3.2 s | 5.8 s |
| `lane-gate.mjs --sweep-check` (no network) | 0.09 s | 0.10 s | 0.10 s |
| `merge-policy.mjs --check` on a PR it denies after the first read | 0.72 to 0.82 s | 3.8 s | 6.9 s |
| Sum, operator path with a branch name | 0.5 s | 3.3 s | 5.9 s |
| Sum, full lane path | about 1.7 s | about 10 s | about 19 s |

The sums add the rows a path uses; no open PR passed the lane at the time, so the full lane path was not timed as one run. A command that names 16 different branches needs 16 reads: 6 s on a direct connection, but more than 45 s at a 2 s round trip. It is then denied. Naming the PRs by number needs no read.

## Design

- `mergeGate` starts one deadline when it begins and gives every external call the time that is left. A call that has not ended by then, or that would start after it, raises one dedicated error; `mergeGate` alone catches it and denies. No path between the call and the verdict can read the call as "absent" or "failed", because it never gets a result.
- The deny names the check, says that no decision was possible in 45 seconds and says to try again.
- A call that ran out of time gets SIGKILL, not SIGTERM. On POSIX each budgeted call runs in a process group of its own, and the whole group is killed.
- Measured on Node 24: `spawnSync` with `timeout` and the default signal waits for a child that ignores SIGTERM until that child ends (6 s instead of 1 s). With SIGKILL it returns on time. When the timer fires, Node closes its pipes, so a grandchild that holds one does not keep it waiting, also when the child itself has already ended.
- The other gates call `run` as before: no limit, no process group.
- The clock is monotonic. The launcher and `onFailure` are not changed.

### Each merge path when a call does not end

| Path | Call | Before (after 600 s the host allows) | After |
|---|---|---|---|
| Operator marker, branch name, URL or no target | `gh pr view` | waits, then allowed unchecked | denied, names the check |
| Operator marker, any `gh pr merge` or Azure completion with a number | `lane-gate.mjs --sweep-check` | waits, then allowed unchecked | denied, names the check |
| Lane marker | `git rev-parse`, `gh pr view` (number, head), `merge-policy.mjs --check`, then the sweep check | waits, then allowed unchecked | denied, names the check |
| Operator marker, `git merge` | none | allowed | allowed |
| No marker | none | denied at once | denied at once |

Without the dedicated result a killed `lane-gate.mjs` would be an allow at once, because `sweepDeny` allows on every exit code other than 5.

### What stays behind after a check is killed

- macOS and Linux: nothing that stayed in the process group of the check. A process that moved itself into a new session or group keeps running; it cannot hold the gate.
- Windows: the process the gate started is ended. Programs that it started can stay until they end by themselves; they cannot hold the gate. Node has no process groups on Windows, and a tree cannot be listed once its parent is gone.
- All platforms: every check only reads, so a killed one leaves no half-written state.
- A process that the kernel cannot end (for example one blocked on a dead network drive) can still hold the gate; SIGKILL does not reach it.
- If the user interrupts Claude Code while a check runs, the check is in its own group on POSIX and may outlive the hook.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification |
|---|---|---|
| AC-001 | Spec-AC-01 | TEST-8902 and the section "The host limit and the normal times" |
| AC-002 | Spec-AC-02 | TEST-8901, TEST-8903 |
| AC-003 | Spec-AC-03 | TEST-8903, on Windows TEST-8906, and the section "What stays behind after a check is killed" |
| AC-004 | Spec-AC-04 | TEST-8904 |
| AC-005 | Spec-AC-05 | TEST-8905 |
| AC-006 | Spec-AC-06 | mutation records, TEST-8907 |

All of them belong to the one Will do item.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | The merge gate SHALL give all external calls of one decision together 45 s, and this spec SHALL name the host limit, its source and the normal times. | done | docs/ai/tdd/spec-merge-gate-hanging-call/green-suite.log (TEST-8902); section The host limit and the normal times | — | — |
| Spec-AC-02 | WHEN any external call of the operator path or the lane path runs out of the budget THEN the merge SHALL be denied with a message that names that check and says to try again. | done | docs/ai/tdd/spec-merge-gate-hanging-call/green-suite.log (TEST-8901, TEST-8903) | — | — |
| Spec-AC-03 | WHEN a check runs out of time THEN the gate SHALL return without waiting for it or its children, also when they ignore SIGTERM or hold a pipe, and on POSIX no process of its group SHALL be left. | done | docs/ai/tdd/spec-merge-gate-hanging-call/green-suite.log (TEST-8903, TEST-8906); section What stays behind after a check is killed | — | — |
| Spec-AC-04 | WHEN gh is missing or answers with an error THEN the decision and its text SHALL equal those of the module at f43c5984. | done | docs/ai/tdd/spec-merge-gate-hanging-call/green-suite.log (TEST-8904) | — | — |
| Spec-AC-05 | The commit, state-dump and stop-nudge gates SHALL run their calls without a limit and decide as before. | done | docs/ai/tdd/spec-merge-gate-hanging-call/green-suite.log (TEST-8905) | — | — |
| Spec-AC-06 | Each new test SHALL fail when the limit is removed, SHALL not judge by elapsed time, and one full sweep SHALL pass. | done | docs/ai/tdd/spec-merge-gate-hanging-call/: mutation-TEST-8901.txt to mutation-TEST-8906.txt, limit-removed-TEST-8901.log to -8906.log; final full sweep test-20261225-074035, 155 passed, 1 skipped, 0 failed (sweep-test-20261225-074035.log) | — | — |

## Implementation plan

- `.aai/scripts/hook-gate.mjs` (L3): the budget, the dedicated error, the deny text, the kill.
- `tests/skills/lib/hook-gate-budget.test.mjs`: new, runs on macOS, Linux and Windows. The stand-in `gh` is a copy of or link to node that runs a script of the fixture; it ends by itself after 60 s.
- The Windows job of `.github/workflows/skill-suite.yml` runs TEST-8906 when the hook gate suite is selected or the run is full.
- Seams: launcher and module (exit code and stderr), gate and the real `merge-policy.mjs` and `lane-gate.mjs` with a hanging `gh` or `git` below them, module and operating system (process groups).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-8901 | Spec-AC-02 | unit | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_8901_every_call_denies`: record the calls of an allowed decision on each path, then let each call in turn run out of time, also one that had exited 0; every one denies and is named | sed:s/if \(r\.timedOut\) throw/if (false) throw/ in .aai/scripts/hook-gate.mjs | green |
| TEST-8902 | Spec-AC-01 | unit | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_8902_one_budget`: on a simulated clock the calls share 45 s, no call starts after it, and the decision that needs 16 slow reads is denied inside it | sed:s/const left = Math\.ceil\(end - now\(\)\);/const left = budgetMs;/ in .aai/scripts/hook-gate.mjs | green |
| TEST-8903 | Spec-AC-02, Spec-AC-03 | integration | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_8903_hung_process`: through the launcher, a gh that hangs, ignores SIGTERM, leaves a child on its pipe, or hangs below merge-policy.mjs, and a git that hangs below lane-gate.mjs; each is denied and every recorded process is gone | sed:s/process\.kill\(-r\.pid, 'SIGKILL'\)/void 0/ in .aai/scripts/hook-gate.mjs | green |
| TEST-8904 | Spec-AC-04 | integration | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_8904_answers_decide_as_before`: a missing gh, a failing gh, a gh with a useless answer and a gh that answers give the exit code and bytes of the module at f43c5984 on every path; the same gh hanging is denied | sed:s/const timedOut = .*;/const timedOut = r.status !== 0;/ in .aai/scripts/hook-gate.mjs | green |
| TEST-8905 | Spec-AC-05 | integration | tests/skills/test-aai-hook-gate.sh | `bash tests/skills/test-aai-hook-gate.sh test_8905_other_gates_unlimited`: with a budget of 1 ms the commit gate still waits for its check and follows its exit code, state-dump and stop-nudge decide as before, and only the merge gate denies | sed:s/commit: commitGate/commit: (i, d) => commitGate(i, withBudget(d, i.budgetMs ?? MERGE_BUDGET_MS))/ in .aai/scripts/hook-gate.mjs | green |
| TEST-8906 | Spec-AC-03 | integration | tests/skills/lib/hook-gate-budget.test.mjs | `node --test --test-name-pattern TEST-8906 tests/skills/lib/hook-gate-budget.test.mjs`: the module alone against a hanging gh with a child on its pipe, on Windows in CI and on POSIX in the suite; denied, and the process the gate started is gone | sed:s/timeout: opts\.timeoutMs, // in .aai/scripts/hook-gate.mjs | green |
| TEST-8907 | Spec-AC-06 | integration | tests/skills/test-framework.sh | `AAI_TEST_TIMEOUT=3600 AAI_TEST_PARALLEL=3 bash tests/skills/test-framework.sh`: one full sweep, exit 0 | none, sweep | green |

In addition every test of TEST-8901 to TEST-8906 is run once with the limit removed (`MERGE_BUDGET_MS` and the timeout gone) and must fail.

Material untested risk: a real GitHub outage, a run of 600 s under Claude Code itself, a process the kernel cannot end, and the full launcher under Git Bash on Windows.

## Verification

- Each Test Plan command exits 0, locally and in CI; TEST-8906 on the Windows job.
- `mutation-run.mjs --replay` on this spec: every record RED.
- One full sweep with `AAI_TEST_TIMEOUT=3600`.

## Evidence contract

Loop strategy: green run and mutation record per test under `docs/ai/tdd/spec-merge-gate-hanging-call/`, one independent `VALIDATION-*.md` report, one code review over the inline review scope.
