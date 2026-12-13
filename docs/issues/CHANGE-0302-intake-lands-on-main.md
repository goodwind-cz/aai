---
id: intake-lands-on-main
type: change
number: 302
status: draft
links:
  pr: []
  commits: []
---

# Every intake lands on main at once

## Summary
- Every intake reaches `main` and `docs/INDEX.md` as soon as it is saved. `/aai-intake` submits it by default as an intake-only documentation pull request with GitHub auto-merge enabled. Planning and implementation happen afterwards, in a separate branch or worktree.
- A read-only detector reports intake documents that exist only on side branches or in unmerged pull requests.

## Motivation / Business Value
- Intakes written in a side branch or worktree (including by downstream users in their own feature branches) are often pushed with the branch and never reach `main`. They are missing from `docs/INDEX.md`, so the owner never finds them. Approved by the owner on 2026-12-13 as a new framework rule.
- Current rule (context): `.aai/SKILL_INTAKE.prompt.md` STEP 2.4 says "Without `--submit`, intake stays fully local and offline". Submission is opt-in through STEP 2.65 (`intake-doc-submit.mjs`, SPEC-0344), and the PR it opens waits for an operator merge.

## Scope
- In scope:
  - `/aai-intake` submits by default. The submission PR contains only the intake document and the regenerated index and overview pages, and is set to merge itself (`gh pr merge --auto --squash`) once the checks of `main`'s branch protection pass.
  - Honest degradation: with no remote, no `gh`, no authentication, offline, or a repository that does not allow auto-merge, the run says so and leaves a pending marker for the detector.
  - An explicit opt-out for offline work, which still leaves the pending marker.
  - The narrow exception to the operator-only merge rule, written into the spec. Auto-merge is refused when the PR diff contains anything besides the intake document and the generated index or overview files.
  - A read-only detector for stranded intakes (on remote branches, in open PRs, or in closed-unmerged PRs, but not on `main`), surfaced where the owner already looks.
  - Canon wording (`.aai/AGENTS.md`, `.aai/SKILL_INTAKE.prompt.md`, `.aai/INTAKE_COMMON.md`, and the `INTAKE_*` prompts where they describe local-only behaviour), the user docs, and an `## [unreleased]` CHANGELOG entry.
- Out of scope:
  - Rescuing the intakes that are stranded today. A separate ride does that.
  - Auto-merging any PR other than an intake-only documentation PR.

## Affected Area
- `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/lib/intake-doc.mjs`, `.aai/scripts/lib/platform-adapter.mjs` (GitHub release adapter).
- A new detector script, wired into the existing docs hygiene surface.
- `.aai/SKILL_INTAKE.prompt.md`, `.aai/INTAKE_COMMON.md`, `.aai/AGENTS.md`, `docs/product/intake-documentation-pr.md`, `CHANGELOG.md`.

## Desired Behavior (To-Be)
- `/aai-intake` saves and checks the draft, then submits it by default. The user gets the PR URL and either "auto-merge enabled" or the exact reason it was not enabled.
- The follow-up ride works from `main` once the numbered intake is there. The retained local DRAFT copy is never committed on a work branch.
- The detector lists every intake whose durable `id` is on a remote branch or in an unmerged PR but not on `main`, and every local pending marker. It writes nothing.

## Acceptance Criteria
- AC-001: A default submission opens the intake-only PR and enables auto-merge with squash, pinned to the submitted head commit. Verified with a stubbed `gh`; the test never calls real GitHub.
- AC-002: Auto-merge is refused, and the PR is left for a human, when the PR head's diff against `main` contains any path besides the intake document and the generated companion pages.
- AC-003: When the repository does not allow auto-merge, or the host refuses it, the run prints the PR URL and the reason, exits with a distinct non-zero code, and writes a pending marker.
- AC-004: With no remote, no `gh`, no authentication or no network, the run refuses clearly and writes a pending marker. It never silently stays local.
- AC-005: The opt-out writes a pending marker and reports that the intake is local only.
- AC-006: The detector reports intakes found on remote branches and in open or closed-unmerged PRs that are not on `main` (matched by durable id), plus pending markers. It degrades with a stated reason when `gh` is unavailable, and changes no file, ref or remote.
- AC-007: The detector's findings appear on the chosen owner-facing surface, and the canon, user docs and CHANGELOG describe the new default and the opt-out.

## Verification
- Command(s) and expected results: `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/lib/intake-doc-pr.test.mjs` plus the new detector suite pass, and the full skills sweep passes.

## Constraints / Risks
- Merging is otherwise an operator action (`.aai/AGENTS.md`). The exception must stay narrow and be enforced by the script, not by prose.
- Tests stub `gh`. They never create, merge or auto-merge a real PR.
- Secrets preflight: no secret is referenced.

## Notes
- Owner decision (2026-12-13): delivery is "PR + auto-merge", the default for every `/aai-intake`, not an opt-in `--submit` flag.
- Assumption: Azure Repos has no auto-merge path in this helper yet. There the PR stays open and the run degrades honestly (AC-003).
