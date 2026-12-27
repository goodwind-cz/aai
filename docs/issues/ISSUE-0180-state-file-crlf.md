---
id: state-file-crlf
type: issue
number: 180
status: done
user_visible: true
capability: ride-status-and-resume
links:
  pr:
    - 807
  commits: []
---

# A STATE file with CRLF line endings is not read like one with LF

## Summary
- Some readers of `docs/ai/STATE.yaml` find no ride, no question or no record in a file with CRLF line endings, and say nothing. `state.mjs` therefore turns the file into LF on a normal write.
- A test of the live page opens the receipt database without a wait and failed on main.

## Type
- bug

## Impact
- Windows: a fresh STATE has CRLF there until the first normal write. In that time the live page can miss a question that waits for the owner.
- Severity: medium. Many scripts read STATE.

## Current Behavior
- `fu-state-crlf-not-kept-nor-read` names five readers: `live-waiting.mjs` focusRef, `validation-outcome-check.mjs` readStateFocus, `test-residue.sh` aai_residue_ride_ref, `close-work-item.mjs` scanAgentRuns notes, `generate-overview.mjs` readState. There can be more.
- A successful `state.mjs` write stores a CRLF file with LF, except the scope and waiver writes.
- CI run 52120183397, job 161163177906: `tests/skills/live-project-update.test.mjs` TEST-005/006 failed with "database is locked" (SQLite errcode 5) at line 331.

## Expected Behavior
- Every reader gives the same answer for a CRLF file as for the same file with LF.
- After that, a successful write keeps the CRLF line endings.
- The test waits for a short lock like the product code does.

## Steps to Reproduce (if applicable)
1) Convert a STATE file that has a ride in focus and a waiting question to CRLF.
2) Run each reader on both forms and compare the answers.

## Verification
- One shared test runs every reader on the same STATE with LF and with CRLF and compares the answers. It fails on origin/main for each broken reader.
- The database test passes while another process holds the lock for a short time.
- One full sweep and CI, the native Windows jobs included.

## Constraints / Risks
- Project rule: SPEC-0412 D8 and Spec-AC-08 (`docs/specs/SPEC-0412-spec-state-commands-silent-harm.md`) say that a normal write stores LF. This ride replaces that clause.
- That ride built CRLF keeping and took it back, because the readers failed silently. The readers come first; the writes change only when the shared test passes for all of them.
- `state.mjs` is a protected path, so ceremony level 3. `close-work-item.mjs` is pinned by its content hash.
- A file with mixed line endings needs a defined and tested behaviour.
- Secrets preflight: no secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-27

### Will do
- Every reader of `docs/ai/STATE.yaml` gives the same answer for a CRLF file as for the same file with LF. All readers are searched for and listed in the spec with their result; one shared test runs them on both forms.
- After that, a successful `state.mjs` write keeps the CRLF line endings of the file.
- The test of the live page that failed on main with "database is locked" no longer fails on a short lock. If the product code is the cause, the fix is made there.

### Won't do
- CRLF support for other files.
- A change of the STATE format.
- Conversion of existing files.

### Behaviour changes
- A STATE file with CRLF keeps CRLF after a write. Before, a normal write turned it into LF.
- Readers that found nothing in a CRLF file now find the ride, the question and the record.

## Notes
- Registry item: fu-state-crlf-not-kept-nor-read.
