---
id: intake-crash-check
type: change
number: 279
status: done
links:
  pr:
    - TBD
  commits:
    - 1293c00f679f9f2beb9119c319587b7f4dced3bf
---

# Verify intake crash recovery with one command

## Summary
Ship a local AAI command for verifying both form intake crash boundaries from a downstream project.

## Motivation / Business Value
A project user can exercise the recovery path without copying custom scripts or touching the project's active specifications.

## Scope
Add a core profile diagnostic and a short Codex Desktop and Claude Code guide. Reuse the shipped intake, writer, and Planning dispatcher.

## Acceptance Criteria
- AC-001: One command proves a real worker crash after accepting a choice and after publishing a spec, the same binding, one write, and a byte-identical replay.
- AC-002: An optional interactive run accepts one chat or panel decision, carries it through both checks and hands the original task to Planning in the fixture.
- AC-003: The diagnostic is available after syncing the core layer and isolates its state and writes from the caller's project.

## Verification
Run the focused intake regression tests and exercise the command from a project synced with the core profile.
