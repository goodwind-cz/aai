---
id: pr-phase-timing
type: change
number: 315
status: done
links:
  rfc: RFC-0016
  spec: null
  pr:
    - 785
  commits: []
---

# CHANGE DRAFT: record how long each step of the PR ceremony takes (RFC-0016, phase E)

## Summary

- The PR ceremony records no start and end of its steps, so a slow pull request cannot be explained from data.

## Current Behaviour (evidence, origin/main, 2026-12-24)

- `.aai/SKILL_PR.prompt.md` has no step for phase timing. RFC-0016 reconstructed a 41:49 ceremony by hand from other timestamps.

## Desired Behaviour

- Each ceremony leaves a record of its steps, their duration and their outcome.

## Acceptance Criteria

- AC-001: Preconditions, numbering, staging, close, push, PR creation and PR stamping each record start, end and outcome, including refused, interrupted and resumed steps.
- AC-002: Each record names the ride, repository, base, head and run, so two attempts are never mixed.
- AC-003: The steps are recorded by the scripts that perform them where such a script exists, not by an agent typing times.
- AC-004: An existing report shows the steps of a ride. Unknown human waiting, tokens and cost are shown as unknown, never as zero.
- AC-005: A failed timing write is reported and does not change the result of the ceremony.
- AC-006: A full sweep passes.

## Verification

- Fixture ceremonies: complete, refused, interrupted and resumed, and one with an unwritable record; one full sweep.

## Notes

- Planning first checks which existing record (`flow` events in EVENTS.jsonl, loop ticks) can carry this, before adding a new one.

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (chat answer "1" to the scope table)

### Will do
- Measure and show how long the steps of a pull request take.

### Won't do
- Block or delay a pull request because of timing.
- Promise or claim a speedup.

### Behaviour changes
- Each PR ceremony adds a timing record.
