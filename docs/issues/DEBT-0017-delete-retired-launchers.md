---
id: delete-retired-launchers
type: techdebt
number: 17
status: done
user_visible: true
capability: node-first-phase5-closeout
links:
  pr:
    - 815
  commits: []
---

# Delete the launchers retired in v2026.11.11

## Debt Summary
- Seven retired scripts, one retired prompt and its skill wrappers are still shipped. Each only prints a notice that promises its deletion in the next release.

## Root Cause
- RFC-0017 phase 5 kept them for one release so a caller would see a named refusal. Nothing enforced the deletion, and many releases have shipped since.

## Current Cost / Risk
- Every install carries nine dead entries, and `/aai-canonicalize` is offered in the skill list of every harness.
- Three protected-path lists, the profile manifest, the skill catalogue and three test suites have to keep naming them.

## Target State
- The files are gone from the source and from a new install. No living file names them.
- An update removes the prompt and the skill wrappers from a target. It leaves the old scripts there, as it does with every script the source no longer has.

## Scope
- In scope: the files listed in Confirmed Scope, their references and the tests that only cover them.
- Out of scope: everything under Won't do.

## Plan / Migration
- Prove first that nothing living calls any of the files. A file with a living caller stays and is reported.
- Delete the files, then the references, then the tests that only cover them.
- Update a scratch project from the last release to the branch in both profiles.
- Rollback: revert the commit; no data is changed.

## Verification
- A search of the tracked living files finds no reference to a deleted file.
- An update of a scratch project from the last release ends without an error in the core and the extended profile and leaves no skill wrapper that points to a missing prompt.
- The full test sweep passes.

## Constraints / Risks
- `.aai/workflow/WORKFLOW.md` is a protected surface, so the spec is ceremony level 3.
- Rule: the notices themselves promise the deletion (`.aai/SKILL_CANONICALIZE.prompt.md`, line 7).
- The protected-path list in a target's `docs/ai/docs-audit.yaml` is owned by the project. A target that names `pre-commit-checks.ps1` there keeps the entry.
- Secrets preflight: no secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-28

### Will do
- Delete `.aai/scripts/autonomous-loop.sh` and `.ps1`, `aai-canonicalize.sh` and `.ps1`, `migrate-yaml-to-jsonl.sh` and `.ps1`, and `pre-commit-checks.ps1`.
- Delete `.aai/SKILL_CANONICALIZE.prompt.md` and the `aai-canonicalize` skill wrappers in all harness trees.
- Remove the tests that only cover them and their references: PROFILES, WORKFLOW, the docs-audit config and template, AGENTS, SKILLS, the skill catalogue, USER_GUIDE, the suite map and weights, the diet ledger. Tests that also cover living behaviour keep that part.

### Won't do
- Any other skill or script, including `/aai-auto-trigger`, `migrate-state-to-local` and the bash `pre-commit-checks.sh`.
- Edits to historical documents (finished specs, old changelog entries).

### Behaviour changes
- A user who runs one of these gets "file not found" instead of the retirement notice.

## Notes
- Registry items: fu-delete-retired-legacy-migrations, fu-delete-retired-shell-loop-runner, fu-delete-retired-pre-commit-checks-ps1, fu-test3410-live-size-compare.
