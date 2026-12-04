---
id: intake-documentation-pr
type: change
number: 286
status: done
capability: intake-documentation-pr
user_visible: true
links:
  pr: []
  commits: []
---

# Submit an intake as a documentation pull request

## Summary

Let an author capture an intake and submit the draft in a documentation pull request based on the latest remote main.

## Motivation / Business Value

Intake authors need to contribute requirements without running implementation or accidentally publishing older submodule pins from their working checkout.

## Scope

Add a submission mode to the regular intake skill. Use the existing document numbering and Git hosting adapters. Validate the submitted branch before push and again before a directed merge.

## Affected Area

AAI intake, pull request creation and directed merge preflight.

## Desired Behavior (To-Be)

One explicit `aai-intake --submit` request captures the usual intake, publishes only its numbered draft and generated documentation companions, and returns a PR URL. The draft stays open for later implementation.

## Acceptance Criteria

- AC-001: Submit from the latest `origin/main` in an isolated checkout while preserving the original checkout and its changes.
- AC-002: Open or recover one documentation PR against `main`, keeping the intake status `draft`.
- AC-003: Refuse publication and directed merge if the intake changes any submodule pin, or if the change is outside the allowed documentation scope. Refuse a stale base at merge preflight.

## Verification

Run the command against disposable Git repositories and a simulated hosting client. Exercise a clean draft, a stale base and real Git gitlink changes.

## Constraints / Risks

The standard local intake stays available. A hosted merge outside `aai-merge` depends on the target repository's configured required checks.

## Notes

The existing local draft contract and numbering rules are defined in `.aai/INTAKE_COMMON.md`. Approved publication scope is the draft and allocator-generated pages.
