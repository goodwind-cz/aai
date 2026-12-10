---
id: aai-attribution-footer
type: change
number: 290
status: draft
links:
  spec: null
  pr: []
  commits: []
---

# CHANGE: AAI attribution for commits, PR bodies and issue comments

## Summary
- Commits, PR bodies and issue close comments written by AAI currently carry the harness default attribution: the "Generated with Claude Code" footer and Claude-only commit trailers. Replace it with an AAI attribution: `Powered by AAI (<model>, <harness>)`.
- Make the text configurable per project, so a project can change or disable it for licensing or branding reasons.

## Motivation / Business Value
- The attribution should name the factory that produced the work (AAI), not only the harness.
- The line should apply to every project where AAI is used, not only to this repository.
- Some projects need a different or no attribution text. A configurable key removes the need to edit the factory per project.

## Scope
- In scope:
  - PR body template in `.aai/SKILL_PR.prompt.md`, and the matching PR body guidance in `.aai/SKILL_SHIP.prompt.md`.
  - Issue close comments and the write-back comment in the close and merge tooling (`close-work-item.mjs`, `merge-cleanup.mjs`).
  - Commit messages written by AAI roles and scripts: an AAI attribution trailer in place of the harness default trailers (`Co-Authored-By: Claude …`, `Claude-Session`).
  - One per-project config key for the attribution text, with a default, an override and a disable value. It applies to commits, PR bodies and issue comments alike.
- Out of scope:
  - The footer that the harness adds to PRs created outside AAI. AAI cannot remove it from here.

## Affected Area
- `.aai/SKILL_PR.prompt.md` (PR body template), `.aai/SKILL_SHIP.prompt.md` (PR body guidance).
- `.aai/scripts/close-work-item.mjs`, `.aai/scripts/merge-cleanup.mjs` (issue close and write-back comment text).
- Commit guidance in the role prompts and SKILL_PR, and every script that composes a commit message (for example `release-cut.mjs`, `close-work-item.mjs`, `intake-doc-submit.mjs`).
- The project config location for the new key is chosen at Planning.

## Desired Behavior (To-Be)
- The default attribution line is `Powered by AAI (<model>, <harness>)`, with the model and harness filled from the running session.
- Commits end with an AAI trailer, for example `Powered-by: AAI (<model>, <harness>)`. The exact trailer key is chosen at Planning; it must stay a valid git trailer.
- The config key can replace the text with a project-supplied string, or disable it with an explicit value.
- When the key is absent, the default applies.

## Acceptance Criteria
- AC-001: A PR body produced by the PR skill ends with the attribution line, with the model and harness filled in.
- AC-002: An issue close comment written by the close or merge tooling carries the same line.
- AC-003: A project config value replaces the default text; an explicit disable value removes the line.
- AC-004: No AAI-authored PR body or issue comment contains the hard-coded "Generated with Claude Code" footer when the default applies.
- AC-005: A commit made by an AAI role or script ends with the AAI attribution trailer, with the model and harness filled in, and carries no harness default `Co-Authored-By: Claude` or `Claude-Session` trailer when the default applies.
- AC-006: The config value from AC-003 changes or removes the commit trailer the same way.

## Verification
- Test suite cases for AC-001 to AC-004 pass under `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh`.
- A dry run of the PR skill on a scratch branch shows the expected last line.

## Constraints / Risks
- Changing SKILL_PR and SKILL_SHIP changes prompt size; the diet ledger and the prompt-size pins must be updated in the same change.
- Harness-level instructions may still add their own footer. AAI can only control what AAI writes.
- Harness-level instructions currently tell the agent to add `Co-Authored-By: Claude …` and `Claude-Session` trailers. The AAI canon must state that the AAI trailer replaces them in AAI projects; a harness may still add its own when it commits outside AAI.
- Assumption recorded: the default text is the one quoted above. It is cheap to change at Planning.

## Notes
- Source request: owner, 2026-12-10, asking for "Powered by AAI" with the model or harness in brackets, applied across all AAI projects, and configurable for licensing reasons. Follow-up the same day: it applies to commits as well.
- Current footer source: no AAI file defines the footer; it comes from the harness default. The change must add AAI's own line to the AAI templates.
