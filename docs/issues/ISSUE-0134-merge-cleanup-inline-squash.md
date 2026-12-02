---
id: merge-cleanup-inline-squash
type: issue
capability: directed-merge-and-post-merge-cleanup
number: 134
status: done
created: 2026-12-02
updated: 2026-12-02
links:
  pr: []
  commits: []
---

# Finish merge cleanup for inline squash merges

## Summary

Directed post-merge cleanup can leave an inline checkout on the merged PR branch and report a completed branch deletion when only the remote branch was deleted.

## Type

- bug

## Impact

- Affects developers who open a PR from a feature branch in the primary checkout without a linked worktree. The reported case is Azure DevOps squash completion on Windows with AAI v2026.11.24.
- Medium severity. The local base stays unsynchronized and the merged feature branch remains checked out.

## Current Behavior

Base synchronization retains the checkout with `origin_not_on_base`. The branch deletion step can skip the checked-out local branch and still say it is done after remote deletion. A squash commit does not include the feature head in its ancestry, so normal ancestry-based branch deletion can refuse.

## Expected Behavior

For a clean primary checkout on the exact merged PR head, return to the base branch, synchronize it, and finish guarded local branch cleanup. Preserve local changes and a branch whose tip has moved. The cleanup report should say explicitly when a local branch remains, independently of the remote outcome.

## Steps to Reproduce

1. Open a PR from a feature branch checked out in the primary checkout.
2. Complete it via squash without switching the local checkout to base.
3. Run directed merge cleanup and inspect the checked-out branch, local feature ref, and cleanup summary.

## Verification

- Use local Git integration fixtures to prove the squash case, retained-path behavior on a dirty checkout or moved feature tip, and accurate branch reporting on retry.
- Run the existing merge-cleanup skill suite through the project test wrapper.

## Constraints / Risks

- Prove PR identity, merged base ancestry, feature tip, and checkout safety before switching branches or deleting refs. Preserve archive and lease semantics.
- Keep bulk cleanup of unrelated pre-existing branches outside this issue.

## Notes

Source: https://github.com/goodwind-cz/aai/issues/614

> [abstraction_leak_recovery] SKILL_MERGE/post-merge-cleanup (medium impact)
>
> SKILL_MERGE cleanup strands inline rides: with the checkout on the PR branch (no worktree), sync-base is retained (origin_not_on_base), deleteBranch skips the current local branch, yet reports "delete-branch: done" (only the remote went).
