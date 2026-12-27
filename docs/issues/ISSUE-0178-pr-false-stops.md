---
id: pr-false-stops
type: issue
number: 178
status: done
user_visible: true
capability: ride-completion
links:
  pr:
    - 800
  commits: []
---

# ISSUE DRAFT: the way to a pull request stops where nothing is wrong

## Summary

- Seven small faults in the checks around a pull request. Most stop the work, or ask the owner for a signature, although nothing is wrong. One can hide findings.

## Type

- bug

## Impact

- Everybody who opens a pull request with AAI. Each wrong stop costs a manual check and teaches people to go around the checks.
- Severity: P3, one item P2.

## Current Behavior

Read in the code of origin/main at 4ad446f1. Each point is reproduced by a test before it is fixed.

1. `fu-shared-page-check-flags-own-pr`: `pr-platform.mjs --check-shared-page-conflicts` compares the push with every open pull request, also with the one of the pushed branch. A second push into your own pull request is reported as a conflict with itself.
2. `fu-restamp-slug-links-unverified`: when a frozen spec cites its intake as `<TYPE>-DRAFT-<slug>` and names it in `links` by the slug only, `spec-amend.mjs restamp` cannot reverse the numbering of the intake. It records an unverified cause and asks for an owner signature. Four closed duplicates describe the same cause: with and without a reference of the spec to itself, and with the intake cited by its path.
3. `fu-gate-audit-base-default-branch`: the audit part of `nothing-left-behind.mjs` takes `main` as the base when none is recorded. In a project with another default branch the base does not resolve and every audit finding blocks.
4. `fu-gate-head-in-base-scopes-empty`: when HEAD is already contained in the base, the audit part compares with an empty difference. Findings in the committed documents of the work read as outside it and do not block.
5. `fu-nlb-stranded-section-report-only`: when other findings block, the same check also lists the entries of the "Stranded intakes" section as findings to fix. That section is for information only.
6. `fu-outcome-check-l0-same-file`: a level 0 change has its spec inside the change document. `validation-outcome-check.mjs` refuses a report that names that one document as both, so no valid report is possible.
7. `fu-closure-none-label-before-list`: `follow-ups.mjs verify-closures` reads `Registry items closed by this scope: none.`, a blank line and a list as a claim that the listed items are closed.

## Expected Behavior

- None of the cases above stops the work or asks for a signature. Every case that is really wrong still does.

## Steps to Reproduce

1) Run the named command in a disposable repository in the state described.
2) Compare its exit code and output with the expected behavior.

## Verification

- For each point one test that fails on origin/main and passes after the fix, and one for the neighbouring case that must still stop.
- The affected suites, one full sweep and CI are green.

## Constraints / Risks

- The checks guard the push. A fix may only remove the described wrong stop.
- Numbering counts as the cause of a changed spec only when undoing exactly that rename gives the frozen hash again.
- The own pull request is recognised by repository, head branch and head repository, never by title or number.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-27, batch chosen by the owner

### Will do
- Fix the seven points, each reproduced first by a failing test. A point that does not reproduce is closed with that proof instead.

### Won't do
- Relax a check that is right to stop.
- Change what needs the owner's signature, beyond a purely mechanical renumbering that is proven by recomputing the frozen hash.
- Add a function or a setting.

### Behaviour changes
- The wrong stops go away.
- Point 4 makes the check see more: until now it could look at an empty scope and pass.
