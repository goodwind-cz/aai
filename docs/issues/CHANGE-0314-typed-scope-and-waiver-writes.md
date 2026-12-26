---
id: typed-scope-and-waiver-writes
type: change
number: 314
status: done
links:
  rfc: RFC-0016
  spec: null
  pr:
    - 788
  commits: []
---

# CHANGE DRAFT: reliable writes of the review scope and the validation waiver (RFC-0016, phase C)

## Summary

- The review scope is stored as free text and split on whitespace or commas, so a path with a space or comma is lost and a semicolon list is read as one path.
- A validation waiver must be typed as a quoted sentinel inside `--notes`, which a downstream PowerShell session reportedly corrupted twice (RFC-0016).

## Current Behaviour (evidence, origin/main, 2026-12-24)

- `cmdSetCodeReview` in `.aai/scripts/state.mjs` writes `--scope` as given. `check-committed-scope.mjs` splits it on whitespace or commas; `lib/product-doc-decision.mjs` reads it separately.
- `validation-waiver.mjs` exports `formatWaiver`, which is used only by itself and `metrics-flush.mjs`; its command line only reads.
- RFC-0016 lists phase B as not started, but `allocate-doc-number.mjs` already pushes a single reservation without `--atomic`, handles Azure separately and has a network timeout.

## Desired Behaviour

- What a writer stores is what each reader gets, on every shell; anything ambiguous is refused when it is written.

## Acceptance Criteria

- AC-001: The scope can be written as a structured path list. Paths with spaces, commas, semicolons and non-ASCII letters come back unchanged in every reader.
- AC-002: Existing text scopes and diff ranges keep working. Input that cannot be read one way only is refused with a remedy.
- AC-003: A waiver can be written by a typed command using `formatWaiver` and the state writer, with the reason passed by file or standard input. Actor, owner authority, ride, time and reason are required as today.
- AC-004: Both writes round-trip under Windows PowerShell 5.1 and PowerShell 7 in the existing Windows job.
- AC-005: The RFC-0016 row for phase B names the changes that delivered it, checked against the RFC text; any part not delivered is listed as open.
- AC-006: A full sweep passes.

## Verification

- Writer-to-reader round trips, RED on the current code; the Windows job; one full sweep.

## Notes

- `state.mjs` is a protected surface: L3 ceremony. Starts after `worktree-decision-bound-to-ride`.

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (chat answer "1" to the scope table)

### Will do
- Typed writes for the review scope and the validation waiver, with matching readers.
- Correct the RFC-0016 status of phase B.

### Won't do
- Weaken the uniqueness of document numbers, or change who may waive what.
- Migrate existing STATE files.
- Change which findings block a pull request (RFC-0016 phase D).

### Behaviour changes
- An ambiguous scope is refused when it is written instead of failing later.
