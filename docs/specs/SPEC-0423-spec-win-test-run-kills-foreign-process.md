---
id: spec-win-test-run-kills-foreign-process
type: spec
number: 423
status: done
mutation_gate: v1
frozen_sha256: 3c02be6e0d4afc879c694870a86cfa378b28aa22aba1d9f842493aa91643eb0b
ceremony_level: 2
user_visible: true
product_doc: docs/product/windows-test-wrapper.md
links:
  requirement: win-test-run-kills-foreign-process
  rfc: null
  pr:
    - 823
  commits: []
---

# A Windows test run ends only its own processes

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `win-test-run-kills-foreign-process` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md` (platform matrix, unchanged).
- Changes one clause of `spec-ci-windows-leg-waits-and-ps1-path-filter` (Spec-AC-01, D1, TEST-003): "SHALL fall back to the MSYS pid itself when no winpid entry is readable". That clause is the defect. The rest of that spec stays in force.
- Registry items closed by this scope: `fu-win-real-wrapper-smoke-hang` and `fu-msys-reap-fallback-foreign-pid`.

## Root cause

Under Git Bash `$!` is an MSYS pid. `taskkill` needs a Windows pid, which MSYS shows in `/proc/<pid>/winpid` while the process exists. `aai_reap_group` runs after `wait` on every exit path, so the command has ended and the entry is gone. `aai_msys_winpid` then printed the MSYS pid, and the wrapper ran `taskkill //PID <msys pid> //T //F`.

On the measured runners the MSYS pids lay below 2100. In that range Windows has the processes started at boot: `csrss`, `services`, `lsass`, `conhost`, many `svchost`. When the number matches one, that process and its children are ended by force. An account without administrator rights can only hit its own processes; a hosted runner is an administrator.

Before SPEC-0214 the call used the MSYS pid on every path, so the defect is older than that spec, which kept it as the fallback.

Evidence, all on `windows-latest`, 2026-12-29:

| Run | Measured | Result |
|---|---|---|
| 52593702803 job `aim` | the pid handed to `taskkill` by the old wrapper, 40 runs that exit 3 | 40 of 40 calls carried an MSYS pid. The doctor (2 calls) and the install-path parity driver (6 calls) reach the same line. |
| 52595205180 `old` | 4 jobs of 100 runs, real `taskkill`, each call logged | 400 stray calls. 3 hit a live process: `svchost.exe`, `backgroundTaskHost.exe`, and a `bash.exe`. In that third case the run returned 1 instead of 3 and the result line of the call is missing, so it was most likely the run's own. |
| 52595205180 `new` | the same with the fixed wrapper | 0 calls in 400 runs, no wrong exit code. |
| 52593702803 `loop` | 3 jobs of 60 runs each, no logging | `old`: one of three jobs hung, its 9-minute step limit never fired, it ended 17 minutes after its start with "exceeded the maximum execution time of 12m0s", and its log is gone (404). `new`: none of three. |
| 52606048760 | one process of the reachable range ended on purpose with the same `taskkill` call, step limit 2 minutes, job limit 4 | `lsass`: every step finished and the job did not. `services` and the `svchost` of DcomLaunch: the step never ended, its limit did not fire, no log. The `svchost` of Dnscache, and nothing ended: the job finished normally. |

The hang counts alone (1 of 3 against 0 of 3) would be weak evidence. The last row shows that the loss of such a process is enough. Both pictures match the first attempts of the lost jobs: every step finished and the job did not (52284896213), a step that never ended (the others), a console handle that became invalid and `lsa_open_policy(NULL) failed` (52284896213), exit 1 instead of 124 (52202988724), a step limit that did not fire (52112699018, 51789463690) and missing logs. The parity job is the same class: `/aai-update` runs the doctor, whose CAT-14 self-test runs the wrapper.

Not proven: which process was ended in each lost job. Those logs do not exist.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-29

### Will do
- Find the root cause and fix it at that cause.
- A hang of this kind ends in a bounded time with a message that names where it was.
- The affected CI steps get their own short time limit and diagnostics where that helps to find or limit a recurrence.

### Won't do
- Rewrite the wrapper or add options.
- A longer job limit.
- Automatic reruns that hide the hang.

### Behaviour changes
- A test run on Windows no longer hangs in this way. Exit codes and WSL routing do not change.
- The affected steps of `ps1-quality` stop earlier when they hang.

## Implementation strategy

- Strategy: tdd
- Rationale: the wrong call is visible in the log of a stubbed `taskkill`. The tests failed on the unchanged tree first. Disclosure: the fix was drafted before this spec was frozen, because the measurement on Windows compared both versions.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: other rides are in flight and every suite runs through this wrapper.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/win-test-run-kills-foreign-process`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3`.

## Decisions

- D1: `aai_msys_winpid` prints a Windows pid or nothing (return 1). A missing, unreadable, non-numeric or `0` entry is "none". `aai_msys_tree_kill` calls `taskkill` only with a pid that the function returned.
- D2: without a Windows pid only the existing `kill -KILL` on the MSYS pid runs. It acts inside MSYS and does nothing when the process has ended. Descendants of a command that has ended were never reached by the old call either; behind the ps1 dispatcher the Job Object ends them, and a direct Git Bash run stays best effort as documented.
- D3: `aai-run-tests.ps1` is not changed. Its waits on the Git Bash path are bounded and its kills use a process handle it holds.
- D4: the CI smoke counts the wrapper's `taskkill` calls on real Windows through a logging `taskkill` in front of the real one: none after a command that ended, exactly one for the timeout. The one call proves that the log works.
- D5: the two smoke steps and the doctored-child step get `timeout-minutes: 5`; the doctored child, so far waited for without a limit, gets a 180 s bound that prints its output and the process list. These bound other hangs. They do not bound this one: when the runner's own processes die, no step limit fires, as measured. Only D1 removes it.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the wrapped command has ended under Git Bash, the wrapper SHALL make no `taskkill` call and SHALL return the command's own exit code; WHEN the time limit is reached it SHALL make exactly one, on the Windows pid of the live command. | done | docs/ai/tdd/spec-win-test-run-kills-foreign-process/green-test_029.txt; ps1-quality run 52601173706 (success=0, timeout=1) | — | D1 |
| Spec-AC-02 | WHEN the time limit is reached and no Windows pid can be read, the wrapper SHALL make no `taskkill` call, SHALL end the command through its MSYS pid and SHALL exit 124. | done | docs/ai/tdd/spec-win-test-run-kills-foreign-process/green-test_031.txt | — | D2 |
| Spec-AC-03 | On `windows-latest`, under Windows PowerShell 5.1 and pwsh 7, the smoke steps SHALL fail unless the real wrapper makes no `taskkill` call for a command that ended and exactly one for the timeout. | done | docs/ai/tdd/spec-win-test-run-kills-foreign-process/green-test_043.txt; ps1-quality runs 52601112108 (old wrapper, red) and 52601173706 (green) | — | D4 |
| Spec-AC-04 | The two smoke steps and the doctored-child step SHALL have a step limit of at most 10 minutes, and the doctored child SHALL be waited for within a bound that names it and lists the processes. | done | docs/ai/tdd/spec-win-test-run-kills-foreign-process/green-test_044.txt; the limits were not triggered by a real hang | — | D5 |
| Spec-AC-05 | The product doc and the changelog SHALL say that earlier versions could end other programs and that a run now ends only its own processes. | done | docs/ai/tdd/spec-win-test-run-kills-foreign-process/green-test_045.txt | — | — |

Spec-AC-01 and 02 map to Will do item 1, Spec-AC-03 to items 1 and 3, Spec-AC-04 to items 2 and 3. Spec-AC-05 documents item 1.

## Implementation plan

- `.aai/scripts/aai-run-tests.sh`: the two MSYS functions.
- `.github/workflows/ps1-quality.yml`: the fixture step, the two smoke steps, the doctored-child step.
- `tests/skills/test-aai-win-fallback.sh`: `test_029` and `test_031` changed, `test_043` and `test_044` new. The `taskkill` stub now removes the `/proc` entry of what it ends, as MSYS does; that alone makes the old `test_029` fail on the old wrapper.
- `docs/product/windows-test-wrapper.md`, `CHANGELOG.md`, `docs/ai/decisions.jsonl`.

Seams: the wrapper and the ps1 dispatcher (exit 3, 124, 125) are crossed by the smoke steps; the wrapper and the doctor's CAT-14 by the doctored-child step and the Pester suite.

## Test Plan

Command: `bash tests/skills/test-aai-win-fallback.sh <number>`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9951 | Spec-AC-01 | integration | tests/skills/test-aai-win-fallback.sh | test_029: a timeout makes one call on the mapped pid and none after it; a command that exits 3 gets no call and 3 passes through | sed:s/return 1 ;;(?=\n  esac\n  printf)/aai_wp="$$1" ;;/ in .aai/scripts/aai-run-tests.sh restores the MSYS pid as fallback | green |
| TEST-9952 | Spec-AC-02 | integration | tests/skills/test-aai-win-fallback.sh | test_031: no winpid entry at all: no call, the hung leader is ended, exit 124 | sed:s/return 1 ;;(?=\n  esac\n  printf)/aai_wp="$$1" ;;/ in .aai/scripts/aai-run-tests.sh restores the MSYS pid as fallback | green |
| TEST-9953 | Spec-AC-03 | static | tests/skills/test-aai-win-fallback.sh | test_043: the logging taskkill and both count checks are wired in both smoke steps; the behaviour itself is proven by the workflow run | sed:s/successCalls -ne 0/successCalls -lt 0/ in .github/workflows/ps1-quality.yml disarms the check | green |
| TEST-9954 | Spec-AC-04 | static | tests/skills/test-aai-win-fallback.sh | test_044: the three step limits, the bounded wait and its message | sed:s/WaitForExit\(\$childCeilingSeconds \* 1000\)/WaitForExit()/ in .github/workflows/ps1-quality.yml removes the bound | green |
| TEST-9955 | Spec-AC-05 | static | tests/skills/test-aai-win-fallback.sh | test_045: the product doc section and one changelog heading | sed:s/ends only the processes it started/ends processes/ in docs/product/windows-test-wrapper.md removes the statement | green |

Residual risks:

- A process that starts between the read of `winpid` and the `taskkill` call with the same Windows pid would be hit. The command must end within those milliseconds and Windows must reuse its pid at once.
- `taskkill //T` follows parent pids, which Windows may reuse. The timeout call keeps that known limit.

## Verification

- `env -u AAI_ROLE bash tests/skills/test-aai-win-fallback.sh`, `test-aai-win-fallback-corpus.sh`, `test-aai-suite-reuse.sh`, `test-aai-run-tests.sh`; the `ps1-quality` workflow on the branch, once with the old wrapper (red) and once with the fix (green); one full sweep before close.
- PASS: every TEST green, every Spec-AC terminal, mutation gate clean.
