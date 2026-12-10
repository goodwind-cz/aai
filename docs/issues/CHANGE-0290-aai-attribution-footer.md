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

# CHANGE DRAFT: AAI attribution footer for PR bodies and issue comments

## Summary
- PR bodies and issue close comments written by AAI currently carry the harness default footer "Generated with Claude Code". Replace it with an AAI attribution line: `Powered by AAI (<model>, <harness>)`.
- Make the text configurable per project, so a project can change or disable it for licensing or branding reasons.

## Motivation / Business Value
- The attribution should name the factory that produced the work (AAI), not only the harness.
- The line should apply to every project where AAI is used, not only to this repository.
- Some projects need a different or no attribution text. A configurable key removes the need to edit the factory per project.

## Scope
- In scope:
  - PR body template in `.aai/SKILL_PR.prompt.md`, and the matching PR body guidance in `.aai/SKILL_SHIP.prompt.md`.
  - Issue close comments and the write-back comment in the close and merge tooling (`close-work-item.mjs`, `merge-cleanup.mjs`).
  - One per-project config key for the attribution text, with a default, an override and a disable value.
- Out of scope:
  - Commit trailers (`Co-Authored-By`, `Claude-Session`). They stay as they are unless the owner decides otherwise.
  - The footer that the harness adds to PRs created outside AAI. AAI cannot remove it from here.

## Affected Area
- `.aai/SKILL_PR.prompt.md` (PR body template), `.aai/SKILL_SHIP.prompt.md` (PR body guidance).
- `.aai/scripts/close-work-item.mjs`, `.aai/scripts/merge-cleanup.mjs` (issue close and write-back comment text).
- The project config location for the new key is chosen at Planning.

## Desired Behavior (To-Be)
- The default attribution line is `Powered by AAI (<model>, <harness>)`, with the model and harness filled from the running session.
- The config key can replace the text with a project-supplied string, or disable it with an explicit value.
- When the key is absent, the default applies.

## Acceptance Criteria
- AC-001: A PR body produced by the PR skill ends with the attribution line, with the model and harness filled in.
- AC-002: An issue close comment written by the close or merge tooling carries the same line.
- AC-003: A project config value replaces the default text; an explicit disable value removes the line.
- AC-004: No AAI-authored PR body or issue comment contains the hard-coded "Generated with Claude Code" footer when the default applies.

## Verification
- Test suite cases for AC-001 to AC-004 pass under `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh`.
- A dry run of the PR skill on a scratch branch shows the expected last line.

## Constraints / Risks
- Changing SKILL_PR and SKILL_SHIP changes prompt size; the diet ledger and the prompt-size pins must be updated in the same change.
- Harness-level instructions may still add their own footer. AAI can only control what AAI writes.
- Assumption recorded: commit trailers stay unchanged, and the default text is the one quoted above. Both are cheap to change at Planning.

## Notes
- Source request: owner, 2026-12-10, asking for "Powered by AAI" with the model or harness in brackets, applied across all AAI projects, and configurable for licensing reasons.
- Current footer source: no AAI file defines the footer; it comes from the harness default. The change must add AAI's own line to the AAI templates.
