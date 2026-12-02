---
id: aai-update-linked-worktree-guard
type: change
number: 275
status: done
capability: update-on-node
links:
  pr: []
  commits: []
---

# Guard aai-update in linked Git worktrees

## Summary

When an operator runs `aai-update` from a linked Git worktree, identify the checkout and stop with a clear message that shows where to run the update. Prefer an actionable refusal over an automatic branch switch.

## Motivation / Business Value

An operator can invoke the skill while Codex is working in a feature worktree. The current update command resolves the current checkout as its target and has no separate linked-worktree check. A sync can therefore mix vendored AAI changes into the feature branch when the operator intended to update the project's primary checkout.

## Scope

- In scope: classify the Git checkout before a sync, report the current checkout and the primary checkout path when known, and document the supported update command.
- Out of scope: switching branches, saving or moving changes, updating the primary checkout automatically, or changing the canonical repository guard.

## Affected Area

The shared `aai-update` engine used by the shell and PowerShell launchers. Update the operator guidance and reconcile the existing worktree guidance with the new behavior.

## Desired Behavior (To-Be)

- From a linked worktree, stop before fetching the upstream, syncing files, or installing hooks. Tell the operator to run the update from the project's primary checkout on its default branch, usually `main`.
- If the primary checkout path cannot be resolved, name the linked-worktree restriction and tell the operator how to locate the primary checkout with `git worktree list`.
- From the primary checkout, retain the current update and dry-run behavior, including the canonical repository guard.

## Acceptance Criteria

- AC-001: Running either launcher from a linked worktree returns a clear refusal and the primary checkout path when available. Run this case from both a clean and a dirty linked worktree.
- AC-002: A linked-worktree refusal leaves the branches, index, working files, and installed hooks in both checkouts unchanged and performs no upstream fetch or sync. The same restriction is visible with `--dry-run`.
- AC-003: A primary checkout still supports the existing update and dry-run paths. The current canonical repository guard is still applied.
- AC-004: If a linked worktree is identified but the primary checkout path cannot be resolved, the diagnostic gives a usable way to locate it.

## Verification

Use a temporary Git repository with a primary checkout and a linked feature worktree. Run the existing update tests plus focused cases for the two launchers, a dirty worktree, `--dry-run`, and the unresolved primary checkout path. Assert the exit status, diagnostic, Git state, and absence of upstream calls on refusal.

## Constraints / Risks

Git normally prevents checking out a branch in a second worktree while it is checked out in the first. The update must preserve in-progress changes and respect custom default branch names. No secrets are referenced.

## Notes

The operator requested either switching to `main` or clearly reporting that the update cannot run from a worktree. This intake records the clear-refusal option to preserve the operator's current checkout.
