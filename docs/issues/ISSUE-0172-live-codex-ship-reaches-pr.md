---
id: live-codex-ship-reaches-pr
type: issue
number: 172
status: done
user_visible: true
capability: live-agent-dashboard-served-locally
links:
  spec: docs/specs/SPEC-0402-spec-live-codex-ship-reaches-pr.md
  pr:
    - 780
  commits: []
---

# ISSUE: a Codex ship started from AAI Live cannot commit, push or open a pull request

## Summary

- AAI Live starts Codex with `-s workspace-write`. That sandbox keeps `.git` read-only and blocks the network, so the ride ends **blocked** before its pull request.
- Follow-up: `fu-live-codex-ship-reaches-pr` (P1, 2026-12-09).

## Current Behaviour (evidence, 2026-12-24, codex-cli 0.172.0 on macOS)

- `agentTurn` in `.aai/scripts/lib/live-project-runs.mjs` passes `-a never -s workspace-write` for ship and edit turns and nothing else.
- Measured with `codex sandbox` in a disposable repository:

| Options | Checkout | Commit | Network | Hooks and config of git | Write to home |
|---|---|---|---|---|---|
| workspace-write | main or linked | denied | denied | denied | denied |
| plus the whole `.git` and network | main | works | works | writable | denied |
| plus the whole `.git` and network | linked worktree | denied | works | writable | denied |
| plus `objects`, `refs`, `logs`, `worktrees/<name>` and network | linked worktree | works | works | denied, but see the correction | denied |

- The last set was first taken to be the fix. Correction, measured 2026-12-24 (codex-cli 0.172.0, macOS, git 2.54.0): it is neither safe nor sufficient.

### Correction: why the narrow set of a linked worktree is refused

| Path the run could write | What an operator's plain git then did outside the sandbox |
|---|---|
| `worktrees/<name>/config.worktree` | `git status` executed a command planted as `core.fsmonitor` (this repository has `extensions.worktreeConfig=true`) |
| `worktrees/<name>/commondir` | redirected to a planted git directory; `git status` executed its `core.fsmonitor` command |
| `logs/**` | a log replaced by a symlink to a hook; `git commit` appended its reflog line to that hook |

- The first two can be closed by listing files. The third cannot: without write access to `logs` a commit fails (exit 128).
- `platform.mjs pr-create --resume-ref` records its attempt in `<common git dir>/aai/pr-create-attempts/`, outside the set, so a ride could not open its pull request.
- The `packed-refs.lock` message is not automatic maintenance. Git tries that lock on every ref deletion, ordinary commits included. Commit, fetch, push, merge and `checkout -b` still exit 0; `git branch -D` and `git gc` fail.

## Expected Behaviour

- Every Codex ship from AAI Live runs in its own clone and reaches an open pull request. It cannot write the main repository's git directory, its other local branches or any other checkout.

## Acceptance Criteria

- AC-001: A Codex ship runs in its own clone: no shared or hardlinked objects, no alternates, `origin` is the real remote. The run can write the clone and its `.git` and use the network, by options for that run only; the main repository's git directory and working tree stay unwritable.
- AC-002: Live never runs git, hooks or project scripts inside the clone after the agent has started. What Live reads there is read as bounded plain files. The three attacks above execute nothing through Live.
- AC-003: Codex intake turns and all Claude Code runs keep their current options and checkout rules.
- AC-004: The clone is ready for the ride: intake file, installed AAI layer, STATE with focus and ride-bound worktree decision, hooks or a stated absence, and a writable create-attempt record. A clone that cannot be prepared starts no agent and says why.
- AC-005: Pause, resume, a parked question, cancel, hand over, name collision and a finished run behave as specified. Live never deletes a clone an agent has worked in.
- AC-006: One live Codex ship started from a private AAI Live instance opens a pull request. The evidence names the commit, the PR and the options used; the PR is then closed and its branch deleted.
- AC-007: The product doc states what a Codex ship may reach (the whole internet, reading the user's files, whatever the signed-in GitHub account allows, merging included), that Live cannot deny it single commands, how to continue its work by hand safely, and that platforms where the sandbox was not tried are unproven.

## Verification

- Fixture tests, RED on the current code; `codex sandbox` probes in a disposable repository; one live run; one full sweep.

## Notes

- Starts after `worktree-decision-bound-to-ride`, which touches the same file.

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (chat answer "1" to the first scope table; then the menu option "Vlastní kopie repa", relayed by the coordinating agent, which replaces the linked-worktree part. The lists below restate that decision.)

### Will do
- Give each Codex ship run from AAI Live its own clone, with write access to that clone and to the network.
- Prepare, resume, end and explain that clone in AAI Live, treating everything the run wrote as untrusted.
- Prove it by one live run up to a pull request.
- Say plainly in the product doc what such a run can reach.

### Won't do
- Turn the sandbox off, or write to the user's Codex configuration.
- Change intake turns or Claude Code runs.
- Give a run write access to the main repository's git directory.
- Merge anything from the live run.
- Delete a clone that may hold unpushed work.

### Behaviour changes
- An autonomous Codex ship can reach the whole internet and use the signed-in GitHub account, so it can change other remote branches.
- A Codex ship no longer runs in a linked worktree. A ride that already has its own worktree is not continued by a Codex ship.
- Each Codex ship leaves a clone beside the project until the operator deletes it.
