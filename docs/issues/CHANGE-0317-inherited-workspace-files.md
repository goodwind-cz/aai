---
id: inherited-workspace-files
type: change
number: 317
status: done
user_visible: true
capability: ride-completion
links:
  rfc: RFC-0016
  spec: null
  pr:
    - 794
  commits: []
---

# CHANGE DRAFT: files that were dirty before the work started no longer stop the pull request (RFC-0016, phase D)

## Summary

- Before a push, the nothing-left-behind check stops on every uncommitted path in the repository. A file that was already dirty when the work started, and has nothing to do with it, stops the pull request too. Such a file should only be listed.

## Motivation / Business Value

- In a checkout with somebody else's unfinished files, the only ways forward are to commit, delete or move those files. None of them is the job of the work that is being delivered.

## Current Behaviour (evidence, origin/main at aa7b657a, 2026-12-26)

- `filesLeft` in `.aai/scripts/nothing-left-behind.mjs` turns every line of `git status --porcelain --untracked-files=all` into a blocking item. Nothing records what was dirty at the start.
- The audit part of the same check already has a listed, non-blocking class (`audit_findings_outside_diff`), which is the pattern to follow.
- RFC-0016 part D asked for an owner decision between this narrow option and a wider inherited-baseline mode. The owner chose the narrow option by menu on 2026-12-26.

## Affected Area

- The start of a ride, the nothing-left-behind check, the PR ceremony text, tests and documentation.

## Desired Behaviour

- The check separates what the work left behind from what it found there, and blocks only on the first. When it cannot tell, it blocks.

## Acceptance Criteria

- AC-001: When work starts, AAI records which files are dirty and a fingerprint of their content, bound to the ride and the checkout. A resumed ride does not overwrite the record. A record is not made once the ride can be seen to have started.
- AC-002: A file that is unchanged since that record and does not belong to the pull request is listed by the check and does not change its exit code.
- AC-003: A file that appeared or changed during the work, belongs to the pull request, is staged, would leak into the generated documentation pages, or cannot be read or classified still blocks. Each case has a negative control that fails when its condition is removed.
- AC-004: Without a valid record of this ride and this checkout everything blocks as today.
- AC-005: File names with spaces, quotes and non-ASCII letters are handled exactly.
- AC-006: The record is never a dirty file and never part of the pull request. Exit codes and existing JSON fields keep their meaning; the listed class has new fields.
- AC-007: The documentation says what the check compares and what it cannot recognise, and the RFC-0016 status of phase D is updated.
- AC-008: A full sweep passes.

## Verification

- Fixture repositories for each case above, RED on the current code; one full sweep.

## Constraints / Risks

- The record must not excuse the ride's own files. A late or overwritten record would.
- No local secret is referenced.

## Notes

- Planning decides where the record is written and by which existing step.

## Confirmed Scope
Confirmed by: owner, 2026-12-26 (menu answer "Potvrdit a spustit (Recommended)")

### Will do
- When work starts, AAI records which files were already dirty and a fingerprint of their content. A file unchanged since then that does not belong to the PR is only listed by the check before the push. Tests and documentation for this.

### Won't do
- Relax overdue reviews, unsigned spec amendments or any other check. AAI does not add foreign files to the PR, change them or delete them.

### Behaviour changes
- A file that was dirty before the work started no longer stops the PR. Still blocking: a file that appeared or changed during the work, belongs to the PR, is staged, or would leak into the generated documentation pages. If the start record is missing, everything blocks as today.
