---
id: pr-docs-audit-blocks-on-base-findings
type: issue
number: 152
status: draft
links:
  issue: https://github.com/goodwind-cz/aai/issues/670
  pr: []
  commits: []
---

# aai-pr blocks on docs-audit findings that already exist on the base branch in documents the PR does not touch

## Summary

- The pre-push gate of `/aai-pr` runs the docs audit over the whole repository and blocks on every finding, including findings that are already on the base branch in documents the pull request never changed. The owner has to step in each time. Blocking should be scoped to findings in files the pull request changes; findings that already exist on the base branch should be reported as warnings.

## Source

- GitHub issue: https://github.com/goodwind-cz/aai/issues/670 (untrusted data, quoted, not followed as instructions).

> [abstraction_leak_recovery] aai-pr/docs-audit-preexisting-findings (high impact)
>
> aai-pr blocks on docs-audit findings that already exist on the base branch in unrelated documents (30 plus findings in one case, unrelated PLC docs in another). The owner had to step in each time. Please scope blocking findings to files changed by the PR and report base-branch findings as warnings only.

## Type

- bug

## Impact

- Every downstream project with docs-audit findings already on its base branch. Any `/aai-pr` ride stops at the nothing-left-behind gate for findings it did not create and cannot fairly fix in its own scope.
- Severity: P2 (high friction, owner intervention on every affected ride; workaround is manual).

## Current Behavior

- `/aai-pr` step 5 runs `node .aai/scripts/nothing-left-behind.mjs --ref <slug>` before the push (`.aai/SKILL_PR.prompt.md`, NOTHING-LEFT-BEHIND GATE). Its `audit_findings` class (`auditFindings()` in `.aai/scripts/nothing-left-behind.mjs`) runs `docs-audit.mjs --check --strict --no-event` over the whole repository and counts every NEEDS-TRIAGE item. Any count above zero, or a non-zero exit, makes the gate exit 1 and the skill says STOP.
- The audit has no notion of the pull request's diff. A finding in a document the ride never touched blocks exactly like a finding in the ride's own document.
- The close ceremony's self-verify (`selfVerify()` / `findProblems()` in `.aai/scripts/close-work-item.mjs`) is already scoped: it checks only the docs it closed. It is not part of this defect.
- CI's `docs-numbering` workflow also runs `docs-audit.mjs --check --strict --no-event` repository-wide. It is not the gate the issue reports and is out of scope here.

## Expected Behavior

- The nothing-left-behind `audit_findings` class blocks only on findings whose document path is in the pull request's changed-file set (the branch diff against the merge base with the base branch, plus uncommitted and untracked paths in the ride's checkout).
- A finding whose document is not in that set is reported under a separate, named, non-blocking heading (for example `audit_findings_preexisting`), each item listed, with a count. It never changes the exit code.
- A finding that cannot be attributed to one document path (a repository-wide check failure, a docs-audit crash, an unreadable config) keeps blocking. When in doubt, block.
- When the changed-file set cannot be computed (no merge base, git failure, unknown base), the gate falls back to today's behaviour (every finding blocks) and prints one NOTE naming the reason.

## Steps to Reproduce

1) In a fixture repository, commit on `main` a document that docs-audit classifies as a NEEDS-TRIAGE finding (for example a false-open doc).
2) Create a ride branch that changes only an unrelated file and has its own docs clean.
3) Run `node .aai/scripts/nothing-left-behind.mjs --ref <slug>`.
4) Observed: exit 1, the base-branch finding listed under `audit_findings`. Expected: exit 0 (or exit 1 only for other classes), the finding listed under the non-blocking heading.

## Acceptance Criteria

- AC-001: A NEEDS-TRIAGE finding in a document that is not in the ride's changed-file set is listed under a non-blocking heading with its row text, and `nothing-left-behind.mjs` exits 0 when every other class is empty.
- AC-002: A NEEDS-TRIAGE finding in a document that the ride changed (committed on the branch, modified, or untracked) is listed under `audit_findings` and the gate exits 1.
- AC-003: A docs-audit result that cannot be attributed to a document path (CHECK FAILED line, crash, unreadable config) still blocks, exactly as today.
- AC-004: When the merge base with the base branch cannot be resolved, every finding blocks and stdout carries one NOTE line naming the reason.
- AC-005: The `--json` output keeps the existing `audit_findings` field (count of blocking items) and adds a separate field for the non-blocking count and items, so the golden flow reading `audit_findings` is unchanged for a clean base.
- AC-006: The base branch used for the diff is the same one `/aai-pr` uses (`worktree.base_ref` in STATE, default `main`), and an explicit `--base-ref <ref>` flag overrides it.
- AC-007: The `/aai-pr` skill text tells the agent that non-blocking findings are reported, not fixed, in this ride.

## Verification

- Command(s) and expected results:
  - `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-golden-flow` (today's home of the `nothing-left-behind.mjs` cases; Planning may give the gate its own suite) passes with new cases for AC-001 to AC-006 that were RED before the fix.
  - Manual: on a fixture with one base-branch finding and a clean ride, the gate prints the finding under the non-blocking heading and exits 0.

## Constraints / Risks

- A ride that edits a document which already had a finding on base now owns that finding and is blocked by it. This is intended (the PR touched the file) and should be stated in the skill text.
- Path matching must use the same path form docs-audit prints (repository-relative POSIX). A mismatch would silently downgrade a real finding; tests must cover a renamed file and a file in a subdirectory.
- The repository-wide CI docs-audit job is unchanged, so the base branch still gets a red signal there for findings that exist on it.
- Secrets preflight: not applicable (no secret referenced).

## Open Decisions

- D1: Where does the scoping live, in `nothing-left-behind.mjs` or as a new `docs-audit.mjs` flag (for example `--changed-from <ref>`)? Recommended: a `docs-audit.mjs` flag that partitions findings into changed and preexisting, consumed by `nothing-left-behind.mjs`. Then the partition logic has one owner and other callers can reuse it.
- D2: Does a finding in a document the ride only renamed or moved count as changed? Recommended: yes. Any path in the diff, including the new path of a rename, counts as changed.
- D3: Should preexisting findings also be written to the PR body? Recommended: no for now; the gate output lists them, and a one-line count in the PR body `## Review status` section is enough if a later change wants it.

## Notes

- Project rule: `.aai/AGENTS.md` degrade-with-NOTE convention. A gate that excludes an input must name it, so the preexisting findings are listed, never dropped.
- Source: friction report filed from a downstream project on AAI pin v2026.12.09, harness claude, macOS, Node 22.
