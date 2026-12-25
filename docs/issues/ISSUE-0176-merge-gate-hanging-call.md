---
id: merge-gate-hanging-call
type: issue
number: 176
status: done
links:
  spec: null
  pr:
    - 786
  commits: []
---

# ISSUE DRAFT: a hanging `gh` lets a merge through the hook gate unchecked

## Summary

- The merge gate starts other programs with no time limit. Claude Code stops a command hook after its own limit and then runs the command, so a program that hangs long enough turns a check into an allow.

## Current Behaviour (evidence, origin/main at 07063b82)

- `.aai/scripts/hook-gate.mjs`, `realDeps().run`: `spawnSync` is called without `timeout`. The merge gate uses it for `gh`, `git`, `merge-policy.mjs` and `lane-gate.mjs`.
- `.aai/templates/hooks/settings-hooks.json` sets no `timeout`, so the default of Claude Code applies (600 s according to ISSUE-0175).
- Measured in ISSUE-0175 / SPEC-0404: with `AAI_OPERATOR_MERGE=1` and a `gh` that hung for 40 s, the gate decided only after 40 s. The 600 s case follows from the documented host behaviour and was not run.
- Without the operator marker or a lane marker the gate denies at once and is not affected. Command size is not a way around the gate either.
- Follow-up: `fu-merge-gate-gh-call-unbounded`.

## Expected Behaviour

- When a check of the merge gate does not finish in time, the merge is denied with a message that names the check and says to try again.

## Acceptance Criteria

- AC-001: The whole decision of the merge gate, all its calls together, ends well below the time limit of the host. The spec names the limit, its source and the time a normal check needs, including `lane-gate.mjs` and `merge-policy.mjs` on a slow connection.
- AC-002: A merge whose check ran out of time is denied, on the operator path and on the lane path. The message names the check that did not finish.
- AC-003: Child processes of a check that ran out of time are ended too, or the spec says on which platform that is not possible and what stays behind. A child that keeps a pipe open or ignores the first signal cannot hold the gate past its limit.
- AC-004: A missing `gh` and a `gh` that answers with an error lead to the same decision as today. Only running out of time changes to a deny.
- AC-005: The commit, state-dump and stop-nudge gates decide as today.
- AC-006: Each new test fails when the limit is removed, and none of them depends on a busy or idle machine. A full sweep passes.

## Verification

- Fixtures with a stand-in `gh` that hangs, ignores signals, leaves a child behind, fails or is missing; no real merge and no network. One full sweep; CI.

## Notes

- The setting `"onFailure": "block"` was proposed as a second layer. It is not part of this item: it needs a recent Claude Code, and it may block unrelated shell commands when the hook itself fails, because the merge hook runs before every one.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-25

### Will do
- Limit the time of the merge gate and deny the merge when a check does not finish.

### Won't do
- Change who may merge, the lanes, the sweep record or the other gates.
- Change the hook settings of projects or turn hooks on anywhere.

### Behaviour changes
- A merge is denied with a clear message when GitHub does not answer in time; until now it waited and could pass unchecked.
