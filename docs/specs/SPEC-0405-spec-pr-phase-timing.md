---
id: spec-pr-phase-timing
type: spec
number: 405
status: done
frozen_sha256: 437f6afd87f3a3ff5e2d50870f0b3fc6bd73e27a6cbdc5c29eac11e8a2da8a25
ceremony_level: 3
user_visible: true
product_doc: docs/product/telemetry.md
links:
  requirement: pr-phase-timing
  intake: docs/issues/CHANGE-0315-pr-phase-timing.md
  rfc: RFC-0016
  pr:
    - 785
  commits: []
---

# The PR ceremony records how long each of its steps takes

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0315-pr-phase-timing.md` (id `pr-phase-timing`), RFC-0016 phase E.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none.

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (chat answer "1" to the scope table)

### Will do
- Measure and show how long the steps of a pull request take.

### Won't do
- Block or delay a pull request because of timing.
- Promise or claim a speedup.

### Behaviour changes
- Each PR ceremony adds a timing record.

## Implementation strategy

- Strategy: loop
- Rationale: one small recorder with one call in each of seven scripts; the new suite is written first and observed failing, then the whole Test Plan is implemented in one pass.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: the scope edits `.aai/scripts/allocate-doc-number.mjs`, a protected (L3) surface.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `feat/pr-phase-timing`, `/Users/ales/Projects/aai-worktrees/pr-timing`
- Inline review scope: the files named in the implementation plan, against main.
- Code review required: true

## Design

### D1. Where the record goes

| Candidate | Verdict | Reason |
|---|---|---|
| `docs/ai/EVENTS.jsonl` (`flow` events) | rejected | Tracked. A line written by the close, the push, the create or the stamp dirties the tree after staging. Committing it moves the head, which makes `pr_sweep` stale, and the last push can never be committed by itself. |
| `docs/ai/LOOP_TICKS.jsonl` (loop ticks) | rejected | Ignored by git in new projects, but still tracked in a project that never ran the state migration, where it has the same defect. It is one file per worktree and the post-merge cleanup deletes it with the worktree, so the record of a merged ride would be gone. |
| `<git common dir>/aai/pr-steps.jsonl` | chosen | Git can never stage or report it, so no gate, tree hash or sweep record sees it. One file serves every worktree of the clone and it survives the removal of a worktree. `lib/pr-resume.mjs` already keeps the create attempts of the ceremony in that directory. |

It is never committed. It is local to one clone: another machine or a fresh
clone does not have it.

### D2. The record

One JSON line when a step starts and one when it ends, appended by
`.aai/scripts/lib/pr-timing.mjs`. Both lines carry `run`, `attempt`, `step`,
`tool`, `ref`, `repo`, `base`, `branch`, `head` and `ts`. The end line adds
`outcome` (`ok`, `refused`, `failed`, `interrupted`, `unknown`), `exit_code` and
`duration_ms`. `repo` is the owner/name of `origin` without credentials, else
the path of the main checkout. `head` is the commit at the start of the step.

- The end line is written when the process of the script exits, with its real exit code. A killed process writes no end line.
- `duration_ms` comes from the monotonic clock, so a wall clock that moves cannot make it negative.
- For staging and push the start line also holds the monotonic clock (`mono_ms`) and the id of the shell (`shell`), because start and end are two processes. An end is written only for an unfinished start of the same shell (on Windows the id is not compared). A clock that went backwards, for example after a reboot, gives no duration.
- Each script names the exit codes that are refusals; every other nonzero code is `failed`.

### D3. Runs

`branch-guard.mjs --base <base> --pr-run`, the first command of the ceremony,
opens a run. It takes the ride from `current_focus.ref_id` when the branch name
carries that slug. Otherwise it takes the ride of the newest run on the same
branch, and when there is none the run names no ride and the digest on that
branch shows it as `ride unknown`. Every other script
looks up the newest run of the current branch and records only when that run
was opened and its opening guard passed. So the same scripts used outside a
ceremony, and every ceremony that never opened a run, record nothing and print
nothing. A run marked as a test records nothing either, see D7. A resumed ceremony starts again at the preconditions and is a new run.
An agent passes no time and no run id.

### D4. Who records

| Step | Recorded by |
|---|---|
| preconditions | `branch-guard.mjs --pr-run`, `validation-waiver.mjs`, `pr-preflight.mjs`, one attempt each |
| numbering | `allocate-doc-number.mjs` (allocation and `--reserve`) |
| staging | new `pr-step.mjs start staging` and `pr-step.mjs end staging --exit <code>` |
| close | `close-work-item.mjs` |
| push | new `pr-step.mjs start push` and `pr-step.mjs end push --exit <code>` |
| PR creation | `platform.mjs pr-create` |
| PR stamping | `close-work-item.mjs --stamp-pr` |

Staging and push are bare git commands without a script. They stay literal
commands in `SKILL_PR`, so a permission rule or hook of a project that matches
`git push` or `git add` still sees them:

`node .aai/scripts/pr-step.mjs start push; <pin-guard> && git push -u origin <branch>; node .aai/scripts/pr-step.mjs end push --exit $?`

`pr-step.mjs` runs no git command that changes anything. `start` always exits 0.
`end` exits with the code it was given, also when the timing library cannot be
loaded, so the whole command returns the code of git. A refusal of the pin guard
is recorded as `refused` and git does not run.

In PowerShell `$?` is `True` or `False`, so `SKILL_PR` says to pass
`$LASTEXITCODE` there. A value that is no exit code is recorded as `unknown` with
no exit code, and a NOTE names it. `end` then exits 0 for `True` and 1 for
`False`. An empty or missing value, or any other that is no exit code, also exits
1, even if git succeeded, because `end` cannot know. Windows PowerShell 5.1 has no `&&`: every
guarded command of the ceremony, with or without the timer, is a parse error
there and runs nothing. The ceremony needs a POSIX shell or PowerShell 7.

Not recorded: the session lock, the stale-work-items menu, the commit, staging
of resolved merge conflicts, the staging inside an amend repair, the
gates between close and push, CI and the review sweep. Their time, the agent's
own time and the time spent waiting for a person fall between the recorded
steps and are shown there as one figure that is not split.

### D5. Failure

A record that cannot be written prints one `NOTE pr-timing: ...` line on stderr.
Output on stdout, exit code and effect of the step stay the same. No lock is
taken and nothing waits for the record; each git lookup is bounded to 5 seconds.

### D6. The report

`loop-digest.mjs`, the digest that `/aai-profile` uses, gets a section "PR
ceremony". `--ref <slug>` shows every run of that ride, from any worktree of the
clone and after the worktree is gone. Without `--ref` the section shows the ride
of the newest run on the current branch, if there is one. The section shows per
attempt the step, the tool, the start, the duration and the outcome, and per run:

- the time inside recorded steps, the elapsed time from the first to the last record, and the difference as time outside recorded steps;
- a step with no record as `no record`, and an attempt with a start and no end as `unknown`, `no end recorded (interrupted or still running)`;
- an attempt that follows an unsuccessful attempt of the same step in the ride with the note `again after <outcome>`;
- any total that includes an unknown part, or a clock that went backwards, as `unknown`;
- human waiting, tokens and cost as `unknown`, because nothing in the ceremony measures them.

With `--json` the data is added as `prCeremony` only when `--ref` is given, so
the digest the loop reads each tick does not grow. Lines that cannot be read are
counted and named.

### D7. Tests

A suite started in the checkout of a ride must not add steps to that ride. The
recorder writes nothing when `AAI_RESIDUE_IN_TEST` is set or `node --test` runs the
file (`NODE_TEST_CONTEXT`). A test file started with plain `node` sets neither. `test-framework.sh`, `aai-run-tests.sh` and
`mutation-run.mjs` already export the first for everything they start, and every
suite that names one of the scripts of D4 sets it itself, so it also holds for a
suite started directly.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Will do item | Verification |
|---|---|---|---|
| AC-001 | Spec-AC-01, Spec-AC-02 | measure | TEST-8101, TEST-8102, TEST-8103 |
| AC-002 | Spec-AC-03 | measure | TEST-8101, TEST-8104 |
| AC-003 | Spec-AC-04 | measure | TEST-8101, TEST-8107, TEST-8109 |
| AC-004 | Spec-AC-05 | show | TEST-8105 |
| AC-005 | Spec-AC-06 | measure | TEST-8106 |
| AC-006 | Spec-AC-07 | measure | one full sweep |

Each TEST runs as `bash tests/skills/test-aai-pr-timing.sh <function>`; exit 0 is the observable.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a ceremony runs from preconditions to PR stamping THEN each of the seven steps SHALL have a start, an end, a duration and an outcome, and the ceremony SHALL end with a clean tree, an unchanged `docs/ai` ledger apart from the close events, and nothing left to commit. | done | docs/ai/tdd/spec-pr-phase-timing/red-origin-main.log, docs/ai/tdd/spec-pr-phase-timing/green.log | — | — |
| Spec-AC-02 | WHEN a step is refused, fails, is killed or runs again in a resumed ceremony THEN the record SHALL show the refusal, the failure, a start without an end, and the later attempt. | done | docs/ai/tdd/spec-pr-phase-timing/red-origin-main.log, docs/ai/tdd/spec-pr-phase-timing/green.log | — | — |
| Spec-AC-03 | Every line SHALL name ride (null when the branch belongs to no known ride), repository, base, head and run; two attempts of a ceremony SHALL have different runs, and a run SHALL never receive steps of another branch or steps after a refused opening. | done | docs/ai/tdd/spec-pr-phase-timing/red-origin-main.log, docs/ai/tdd/spec-pr-phase-timing/green.log | — | — |
| Spec-AC-04 | The scripts of D4 SHALL record themselves and `SKILL_PR` SHALL name `--pr-run` and `pr-step.mjs`; outside an open run and in a test they SHALL write and print nothing about timing; the prompt SHALL keep `git add` and `git push` as commands of their own. | done | docs/ai/tdd/spec-pr-phase-timing/red-origin-main.log, docs/ai/tdd/spec-pr-phase-timing/green.log | — | — |
| Spec-AC-05 | `loop-digest.mjs --ref` SHALL show the steps of the ride; an attempt without an end, a clock that went backwards, human waiting, tokens and cost SHALL read unknown and never zero or negative. | done | docs/ai/tdd/spec-pr-phase-timing/red-origin-main.log, docs/ai/tdd/spec-pr-phase-timing/green.log | — | — |
| Spec-AC-06 | WHEN the record cannot be written THEN the step SHALL print a NOTE on stderr and keep its stdout, exit code and effect. | done | docs/ai/tdd/spec-pr-phase-timing/red-origin-main.log, docs/ai/tdd/spec-pr-phase-timing/green.log | — | — |
| Spec-AC-07 | One full sweep SHALL pass. | done | docs/ai/tdd/spec-pr-phase-timing/full-sweep.log | — | — |

## Implementation plan

- New: `.aai/scripts/lib/pr-timing.mjs` (recorder and reader), `.aai/scripts/pr-step.mjs`, `tests/skills/test-aai-pr-timing.sh`, `tests/skills/lib/pr-timing.test.mjs`, `tests/skills/aai-pr-timing.Tests.ps1`.
- One call each: `branch-guard.mjs`, `validation-waiver.mjs`, `pr-preflight.mjs`, `allocate-doc-number.mjs` (L3), `platform.mjs`, `close-work-item.mjs` (hash pin, re-pinned last).
- Report: `loop-digest.mjs`; prompts `SKILL_PR.prompt.md`, `SKILL_PROFILE.prompt.md`.
- Companions: `PROFILES.yaml`, `suite-map.yaml`, prompt-diet ledger and its two checkpoints, `close-work-item-pin.sh`, the SKILL_PR command reader in `test-aai-branch-guard.sh`, `docs/product/telemetry.md`, `CHANGELOG.md`, `docs/ai/roadmap.yaml`, the rollout table of RFC-0016.

Seams: each real script to the record (the complete fixture ceremony runs the
real scripts against a local bare remote and a stub `gh`), the record to the
digest, the record to git status and the pushed branch, and the prompt text to
the commands the suite runs.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-8101 | Spec-AC-01, Spec-AC-03, Spec-AC-04 | e2e | tests/skills/lib/pr-timing.test.mjs | Complete ceremony with the real scripts, a local bare remote and a stub gh: all seven steps have start, end and ok; every line carries the identity; status is clean, the remote head equals HEAD. | — | green |
| TEST-8102 | Spec-AC-02 | integration | tests/skills/lib/pr-timing.test.mjs | A closed validation gate, a preflight refusal and a failed push are recorded as refused, refused and failed with the exit code; the pin guard refuses before git runs; an end without its own start is not recorded. | — | green |
| TEST-8103 | Spec-AC-02 | integration | tests/skills/lib/pr-timing.test.mjs | A push killed while running leaves a start without an end; the resumed ceremony is a new run whose push is ok and is reported as again after the interrupted one. | — | green |
| TEST-8104 | Spec-AC-03 | integration | tests/skills/lib/pr-timing.test.mjs | Runs of two branches in two worktrees stay apart; after a refused opening nothing is added; credentials of origin never reach the record. | — | green |
| TEST-8105 | Spec-AC-05 | unit | tests/skills/lib/pr-timing.test.mjs | Digest over fixture records: missing end, backward clock, bad duration, unreadable line, ride without a run; markdown and JSON say unknown or null, never 0 or a negative number; default JSON has no prCeremony. | — | green |
| TEST-8106 | Spec-AC-06 | integration | tests/skills/lib/pr-timing.test.mjs | With a directory in place of the record file, a guard, a stage and a push keep stdout, exit code and effect and print a NOTE; so do they when the timing library does not load. | — | green |
| TEST-8107 | Spec-AC-04 | integration | tests/skills/lib/pr-timing.test.mjs | Without an open run no record file appears and stderr has no pr-timing text; SKILL_PR names `--pr-run` on the first guard and the timed staging and push with literal git commands; `pr-step.mjs` accepts no command to run. | — | green |
| TEST-8109 | Spec-AC-04 | integration | tests/skills/lib/pr-timing.test.mjs | With an open run, every recording script started by the test runner or from a node test file, and the preflight and waiver suites started directly, leave the record byte-identical; the same commands in the ceremony are recorded, a refused preflight included; every suite that names a recording script sets the marker. | — | green |
| TEST-8110 | Spec-AC-04, Spec-AC-06 | integration | tests/skills/lib/pr-timing.test.mjs | The timed form of the prompt in pwsh 7 with `$LASTEXITCODE`: ok, a git failure and a guard refusal keep the code; with `$?`, success exits 0 and failure not 0, both recorded unknown with a NOTE; values that are no exit code. | — | green |
| TEST-8111 | Spec-AC-04, Spec-AC-06 | integration | tests/skills/aai-pr-timing.Tests.ps1 | The timed form in the running engine, Windows PowerShell 5.1 and pwsh 7 in the existing Windows job; in 5.1 the guarded form runs nothing. | — | green |
| TEST-8108 | Spec-AC-07 | e2e | tests/skills/test-framework.sh | One full sweep. | — | green |

Residual risks: the record is local to one clone. Two ceremonies on the same
branch at the same time would share the newest run. A step script that is used
by hand on the branch after its ceremony is counted in the last run. When the
opening of a run cannot be written but later lines can, those steps join the
previous run of the branch; a NOTE names the lost opening. A probe of a step
script by hand during a ceremony, outside any test, is recorded as a step.

## Verification

- `bash tests/skills/test-aai-pr-timing.sh` exits 0.
- `env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 AAI_TEST_PARALLEL=3 bash tests/skills/test-framework.sh` passes.

## Evidence contract

Per test: command, exit code and the red and green output under `docs/ai/tdd/spec-pr-phase-timing/`.
