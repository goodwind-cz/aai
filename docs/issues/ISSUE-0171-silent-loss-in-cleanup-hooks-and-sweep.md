---
id: silent-loss-in-cleanup-hooks-and-sweep
type: issue
number: 171
status: done
links:
  spec: null
  pr:
    - 773
  commits: []
---

# ISSUE DRAFT: merge cleanup, the hooks merge and the review-sweep check miss a lost or changed file

## Summary

- Three checks answer "nothing to protect" when they did not see it. Each can lose a local edit or accept a rewritten record without a message.
- Follow-ups: `fu-merge-skip-worktree-hidden-edit`, `fu-hooks-merge-group-level-keys`, `fu-pr-sweep-missing-blob-absent` (all P2).

## Current Behaviour (evidence, origin/main at e5a1222a, 2026-12-24)

- `.aai/scripts/merge-cleanup.mjs` (around line 828) decides from `git status` whether a ride worktree is clean. Git status does not show an edit hidden with `git update-index --skip-worktree` or `--assume-unchanged`. No AAI script looks for those flags, so the worktree is removed with the edit.
- `.aai/scripts/lib/merge-hooks-json.mjs` (rule 3) proves the hook object and the group's matcher before it moves a hook to another matcher group. It does not compare the group's other keys. When the move empties the group, a key the user added there is deleted and reported as a normal update.
- `readGitBlob` in `.aai/scripts/lib/pr-sweep.mjs` returns "file absent" for every git failure when the commit itself resolves. A ledger blob missing from the object store therefore reads as absent, and a rewritten ledger passes as an append.

## Expected Behaviour

- Each check refuses or reports what it could not prove, and keeps the user's data.

## Acceptance Criteria

- AC-001: Cleanup refuses with `worktree_dirty`, naming the path, when a file marked skip-worktree or assume-unchanged differs from the index. A marked file with no difference does not block. Sparse checkouts, whose files are absent by design, do not block.
- AC-002: A matcher group with keys the engine did not ship is never deleted by the hooks merge; the entry is left in place and reported as a conflict, as for the other unproven cases.
- AC-003: The sweep check separates "path not in this commit" from "blob unreadable"; the second is an error, not an empty file.
- AC-004: Each defect has a test that is RED on the current code. A full sweep passes.

## Verification

- Disposable repositories for each case; one full sweep.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-24; the owner approved these fixes in chat on 2026-12-24

### Will do
- Fix the three checks above, each with its regression test.

### Won't do
- Change what cleanup removes, what the hooks merge ships, or what the sweep check requires, in any other case.
- Recover data lost earlier, or clear skip-worktree flags in user checkouts.

### Behaviour changes
- Cleanup can stop with a named file where it removed the worktree before.
- An AAI update can report one more hook conflict instead of moving the hook.
- The review-sweep check can fail on a damaged or partial clone where it passed before.
