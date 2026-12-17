---
id: intake-identity-refusal-names-field
type: issue
number: 162
status: draft
user_visible: false
links:
  pr: []
  commits: []
---

# Intake submit refusal does not say which frontmatter field is wrong, and leaves a stranded marker

## Summary
- `intake-doc-submit.mjs` refused a hand-written draft with `INTAKE SUBMIT REFUSE intake must retain matching identity, confirmed number and status: draft`. The cause was a missing `number: null` line, but the message names none of the six checks it combines.
- The refusal also wrote a pending marker (`.git/aai/intake-pending/<id>.json`), so the stranded-intake detector reports a "stranded" intake for what is only a malformed header.

## Steps to reproduce
1. Write `docs/issues/CHANGE-DRAFT-<slug>.md` from scratch with `id`, `type: change`, `status: draft` but without `number: null`.
2. Run `node .aai/scripts/intake-doc-submit.mjs --path <draft>`.
3. Observe the generic refusal and a new pending marker.

## Expected
- The refusal names the failing check and the expected value (for example `draft must declare 'number: null'`, `frontmatter id 'x' does not match file name slug 'y'`, `status must be draft, found 'accepted'`, `type 'issue' does not match path type 'change'`, `number_reserved: false is not allowed`).
- A refusal caused by the draft's own header (identity validation before any network or allocation) leaves no pending marker; a refusal after allocation/push keeps today's marker behaviour.

## Project rules (context)
- The check: `.aai/scripts/lib/intake-doc.mjs:60-67` (`documentIdentity`).
- Pending markers and their surfacing: `.aai/SKILL_INTAKE.prompt.md` STEP 2.65 (exits 3 and 4 leave a marker), `intake-stranded.mjs`.

## Acceptance Criteria
- AC-001: Each of the combined conditions (id mismatch, type mismatch, status not draft, draft number not null, numbered number mismatch, number_reserved false) yields a distinct message naming the field and the expected value; the exit code is unchanged.
- AC-002: A header-validation refusal before allocation writes no pending marker and removes none it did not write; existing marker behaviour for later failures is unchanged.
- AC-003: Existing intake-doc-pr suites stay green; message changes are pinned by tests.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-17

### Will do
- Split the combined identity refusal into per-field messages with the expected value.
- No pending marker for a refusal of the draft's own header before allocation.
- Tests.
- Scope extension (retry after a landed direct push reports the intake already on main; aai-live recovers): delivered by PR #736, not by this ride.

### Won't do
- Relaxing any check (a draft without `number: null` is still refused).
- Changing the allocator, the submit flow or exit codes.

### Behaviour changes
- Clearer refusal text; no stranded-intake report for a malformed draft header.
