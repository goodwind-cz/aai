---
id: live-codex-ship-reaches-pr
type: issue
number: 172
status: draft
links:
  spec: null
  pr: []
  commits: []
---

# ISSUE DRAFT: a Codex ship started from AAI Live cannot commit, push or open a pull request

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
| plus `objects`, `refs`, `logs`, `worktrees/<name>` and network | linked worktree | works | works | denied | denied |

- With the last set `git fetch` returned 0. `git push` was tried only against a local remote that was itself made writable; it returned 0, but a `packed-refs.lock` error was printed during the run and the upstream was not set.
- A Live ship always runs in a linked worktree (`prepareShipWorktree`, `runsInPlace`), so the last set fits it.

## Expected Behaviour

- A Codex ship from AAI Live reaches an open pull request, with no more access than that needs.

## Acceptance Criteria

- AC-001: A Codex ship turn gets write access to the needed parts of the shared git directory and to the network, as command options for that run only. The hooks directory and the config of the repository stay read-only.
- AC-002: If the ship is not in a linked worktree, or the git paths cannot be resolved, the extra access is not given and the run says why.
- AC-003: Codex intake turns keep their current options.
- AC-004: The upstream and `packed-refs` behaviour is resolved or shown to be harmless for commit, push and PR creation.
- AC-005: One live Codex ship started from a private AAI Live instance opens a pull request. The evidence names the commit, the PR and the options used; the PR is then closed and its branch deleted.
- AC-006: The product doc states what a Codex ship may reach, and that Live cannot deny it single commands such as `gh pr merge` the way it does for Claude Code.
- AC-007: On platforms where the sandbox was not tried, the doc says so.

## Verification

- Fixture tests on the built command line, RED on the current code; `codex sandbox` probes in a disposable repository; one live run; one full sweep.

## Notes

- Starts after `worktree-decision-bound-to-ride`, which touches the same file.

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (chat answer "1" to the scope table)

### Will do
- Give Codex ship runs from AAI Live write access to the needed parts of `.git` and to the network.
- Prove it by one live run up to a pull request.

### Won't do
- Turn the sandbox off, or write to the user's Codex configuration.
- Change intake turns or Claude Code runs.
- Merge anything from the live run.

### Behaviour changes
- An autonomous Codex ship can reach the whole internet and can change other branches of the repository.
