---
id: open-work-age
type: change
number: 291
status: draft
links:
  spec: null
  pr: []
  commits: []
---

# CHANGE DRAFT: show how long open work has been open

## Summary
- Show, for every open draft and open document, when it was created and, once realized, when it was realized. Then the owner can see how long open work has been sitting before choosing what to work on next.

## Motivation / Business Value
- Choosing among open drafts is harder when none of them shows its age. Some drafts have sat for weeks, others were created today.
- Owner request, 2026-12-10: "Chybí mi v draftech a pak v dokumentech vlastně, kdy se ten draft založil a kdy se skutečně zrealizoval" (the drafts and documents lack the creation date and the realization date).

## Scope
- In scope:
  - Creation date and realization date for each draft and document, derived from git history, not from hand-edited frontmatter.
  - Age of each still-open item, in days, shown in the generated index and the overview where open work is listed.
  - Creation date from the first commit that added the file. Realization date from the commit or merge that set the status to `done` or merged the realizing PR, whichever comes first.
  - A creation event in `docs/ai/EVENTS.jsonl` at intake time (`doc_lifecycle` `none→draft`), including drafts submitted with `intake-doc-submit.mjs`. Today only 43 of about 900 docs have one, and submitted intakes emit none.
  - Lead time per work item in `docs/ai/METRICS.jsonl`, split into three phases: waiting (created → planning started), work (planning started → PR opened), and merge wait (PR opened → merged).
- Out of scope:
  - Writing dates into frontmatter by hand. The dates come from git, so they cannot drift.
  - Changing how drafts are numbered or submitted.

## Affected Area
- The index generator (`generate-docs-index.mjs`) and the overview generator (`generate-overview.mjs`), which list open work.
- The git-history helper they call (to be chosen at Planning; it must be deterministic and cheap enough for the generators).

## Desired Behavior (To-Be)
- Each open draft or document row shows `created` (date) and `open for` (days).
- Each realized item shows `created` and `realized` dates, and the time between them.
- Every new intake, local or submitted, appends one creation event with its ref and timestamp.
- The metrics flush records the three lead-time phases for each closed item; a phase whose boundary is unknown is recorded as unknown, never guessed.
- The dates are reproducible from git history alone: the same repository state gives the same output.

## Acceptance Criteria
- AC-001: For a draft with a known first commit, the index row shows that commit's date as `created`.
- AC-002: For a realized change, the row shows the realization date and the number of days between creation and realization.
- AC-003: An open item shows `open for` in whole days, computed from the creation date to the generation date.
- AC-004: A file with no git history (untracked) shows `created` as unknown, not today's date.
- AC-005: Output is identical across two runs on the same commit.
- AC-006: Running intake, and running `intake-doc-submit.mjs`, each append exactly one `doc_lifecycle` `none→draft` event for the new ref.
- AC-007: A closed item's METRICS record carries `lead_time` with `waiting`, `work` and `merge_wait` durations, each derived from recorded timestamps, or `unknown` when a boundary is missing.

## Verification
- Test cases for AC-001 to AC-005 pass in the docs generator suites.
- Run the index generator on this repository and confirm the open drafts list shows creation dates for the current drafts.

## Constraints / Risks
- git history can be shallow in CI clones; the generators must degrade to `unknown`, not fail.
- Rename or move of a draft loses its history unless git follows the rename; document that limit.
- The generated pages grow; check the page-size pins.

## Notes
- Source: owner intake request, 2026-12-10, via /aai-intake. Extended the same day on the owner's approval with the creation event and the lead-time split. Flow metrics (HITL wait, stalled rides, CI time) are a separate intake.
- Current open drafts in docs/issues, docs/specs and docs/rfc: 29 files with `status: draft` at the time of this draft.
