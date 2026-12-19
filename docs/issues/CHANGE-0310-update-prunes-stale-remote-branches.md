---
id: update-prunes-stale-remote-branches
type: change
number: 310
status: draft
capability: aai-update
user_visible: true
links:
  pr: []
  commits: []
---

# /aai-update removes local copies of deleted remote branches and lists gone local branches

## Summary
- Downstream repositories gather hundreds of stale `refs/remotes/origin/*` copies of branches that were merged and deleted on the host (fh-workspace had 493 remote branches, 481 with a merged PR, before the owner's 2026-12-19 cleanup). Every clone keeps the local copies until it fetches with `--prune`.
- These stale copies slow down tools that walk `origin/*` (the doc-number allocator scans every one) and make `git branch -r` unreadable.
- The owner enabled "automatically delete head branches" on the managed GitHub repositories on 2026-12-19, so from now on merged branches disappear from the host. Local clones still need a prune to drop their copies.

## Proposed change
- `/aai-update` (`.aai/scripts/aai-update.mjs` and its `.sh` / `.ps1` launchers) runs `git fetch --prune origin` in the target repository once per real (non-preview) run. This removes only the remote-tracking refs `refs/remotes/origin/*` whose branch no longer exists on origin.
- It reports how many stale remote-tracking refs it removed.
- It lists local branches whose upstream is gone (`[gone]`), with the command to delete each one (`git branch -d <name>`). It deletes none of them.

## Acceptance Criteria
- AC-001: A real update run in a repository whose origin lost branches removes the matching `refs/remotes/origin/*` refs and prints the count; refs of branches still on origin are kept.
- AC-002: Local branches, `refs/aai/*`, tags and anything on the remote are never deleted or changed; branches with a gone upstream are only listed, with the delete command.
- AC-003: Preview / dry-run mode prunes nothing (it may say what would be pruned).
- AC-004: No origin remote, no network, or a failing fetch: the update result is unchanged, with one note line; the step never fails the update.
- AC-005: Behaviour is the same through `aai-update.sh` and `aai-update.ps1`; existing update suites and the install-path parity harness stay green; the new behaviour is pinned by tests.

## Confirmed Scope
Confirmed by: owner, 2026-12-19 (menu answer "Prune + report")

### Will do
- `git fetch --prune origin` during a real `/aai-update` run, with a count of removed stale remote-tracking refs.
- A list of local branches with a gone upstream, plus the delete command for each; nothing deleted.
- Tests, CHANGELOG, USER_GUIDE.

### Won't do
- Deleting local branches.
- Setting `fetch.prune` or any other persistent git configuration.
- Deleting or changing anything on the remote host, or changing repository settings.
- Azure DevOps branch policies or settings.

### Behaviour changes
- `/aai-update` performs one extra network fetch with `--prune` and prints a short cleanup section. Local remote-tracking refs of deleted branches disappear.
