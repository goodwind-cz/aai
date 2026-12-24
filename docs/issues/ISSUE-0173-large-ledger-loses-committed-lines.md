---
id: large-ledger-loses-committed-lines
type: issue
number: 173
status: done
links:
  spec: null
  pr:
    - 779
  commits: []
---

# ISSUE DRAFT: the PR ceremony deletes committed event lines from other worktrees once the ledger passes 1 MiB

## Summary

- `reconcile-telemetry.mjs` moves uncommitted telemetry of a ride from sibling worktrees and then removes it there. When `docs/ai/EVENTS.jsonl` is larger than 1 MiB it takes committed lines for uncommitted ones and removes those too.
- This hits any project whose ledger grows past that size, not only this repository.

## Current Behaviour (evidence, origin/main at a3fd3f8a, 2026-12-24)

- `headBlobOrNull` in `.aai/scripts/reconcile-telemetry.mjs` (lines 136-139) runs `git show HEAD:<path>` with the default 1 MiB output buffer and returns null on any failure. The caller treats null as "nothing committed", so every line counts as added.
- The ledger here is about 1.24 MB. On 2026-12-24 two rides ran the step. Their intake events disappeared from eight worktrees, and PR #772 committed and pushed one deletion before restoring it. No deleted line reached main.
- The comment in the script calls this fail-safe. It is not: the lines that match the ride are deleted from the source.
- Follow-ups for the same defect: `fu-reconcile-telemetry-1mib-head`, `fu-reconcile-deletes-committed-lines`, `fu-ledger-show-default-maxbuffer`.

## Expected Behaviour

- A committed line is never removed from another worktree. A ledger that cannot be read stops the step for that worktree with a message.

## Acceptance Criteria

- AC-001: With a committed ledger over 1 MiB, the step moves only uncommitted lines of the ride and leaves every committed line in place, in the source and in the destination.
- AC-002: "The file does not exist at HEAD" and "the file could not be read" are told apart. The second changes nothing in that worktree and names it in the output and the exit result.
- AC-003: Before a source ledger is rewritten, the step checks that the committed content stays an exact prefix; otherwise it refuses.
- AC-004: Other scripts that read a ledger or another growing file through git without a sufficient buffer are listed in the spec with their effect. Those that can lose or misjudge data are fixed here with a test each; harmless ones are only listed.
- AC-005: The tests are RED on the current code. A full sweep passes.

## Verification

- Disposable repositories with a ledger over 1 MiB and sibling worktrees; one full sweep.

## Notes

- Until this ships, run the step with `--no-source-cleanup`.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-24

### Will do
- Stop the step from removing committed lines, and refuse when it cannot read the ledger.
- Fix the same unread-means-empty mistake in other scripts where it can lose or misjudge data.

### Won't do
- Shrink, rotate or change the format of the ledgers.
- Repair other projects.

### Behaviour changes
- The PR ceremony can report a worktree it could not read, where it silently changed it before.
