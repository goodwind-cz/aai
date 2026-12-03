---
id: spec-aai-update-ignored-changes
type: spec
number: 338
status: done
frozen_sha256: 39aed2dc09207b58b750ebaa27fb13a7e562e5741465657e697ecb1be6e19508
ceremony_level: 1
created: 2026-12-03
updated: 2026-12-03
links:
  requirement: aai-update-ignored-changes
  rfc: null
  pr: []
  commits: []
---

# Report changes to ignored AAI files after update

SPEC-FROZEN: true

Ceremony justification: This small fix changes only post-sync evidence in the shared Node updater. Download, synchronization, and both platform launchers keep their existing contracts.

## Links

- Intake: docs/issues/ISSUE-0135-aai-update-ignored-changes.md
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy

- Strategy: loop
- Rationale: One implementation pass can cover filesystem inventory and the updater output contract with fixture-based regression tests.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The dedicated branch is already in a separate clone and the code change is limited to the updater.
- User decision: inline (autopilot default)
- Base ref: main
- Inline review scope: .aai/scripts/aai-update.mjs, tests/skills/lib/aai-update.test.mjs, docs/product/aai-update.md, and this ride's intake/spec lifecycle files and generated indexes.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a successful update adds, modifies, or removes files under ignored `.aai/`, the summary SHALL name those paths with their respective change types and list each path once. | done | `docs/ai/reports/VALIDATION-20261203T162832Z-aai-update-ignored-changes.md` | — | Inventory the target before and after the sync. |
| Spec-AC-02 | WHEN the sync leaves the vendored content unchanged, the summary SHALL report no update changes if Git also reports a clean target. Run-specific source path and timestamp changes in an otherwise identical pin SHALL leave that verdict intact. | done | `docs/ai/reports/VALIDATION-20261203T162832Z-aai-update-ignored-changes.md` | — | A real pin revision change still counts. |
| Spec-AC-03 | WHEN the updater cannot verify the before or after snapshot, it SHALL report evidence as unavailable for the affected scope and avoid claiming the project is already up to date. Git status remains available for paths outside `.aai/` when Git can read it. | done | `docs/ai/reports/VALIDATION-20261203T162832Z-aai-update-ignored-changes.md` | — | A reporting problem does not change a successful sync exit. |

## Constitution deviations

None.

## Implementation plan

- Compare file fingerprints captured before and after the sync in the target `.aai/`, independently of Git ignore rules. Treat a symbolic link as its own entry without traversing its destination.
- Ignore the generated timestamp and local source path when comparing otherwise identical AAI pin records. Keep ordinary Git status for other project paths and report comparison errors explicitly.
- Keep the existing public download and sync flow. Verify it by installing an older AAI snapshot in a temporary Git project, running the candidate updater against public `main` with isolated credentials, and independently comparing the actual changes with the post-sync summary.

Registry items closed by this scope: none. Existing updater follow-ups address signal handling, platform drift, and PowerShell compatibility outside this reporting fix.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/lib/aai-update.test.mjs | Run `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/lib/aai-update.test.mjs`. Git ignores the fixture's vendored layer while the report names its additions, modifications, and removals. | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/lib/aai-update.test.mjs | Run `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/lib/aai-update.test.mjs`. Repeat with equivalent pin content and different run metadata, then verify the clean verdict and ordinary Git status coverage. | green |
| TEST-003 | Spec-AC-03 | integration | tests/skills/lib/aai-update.test.mjs | Run `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/lib/aai-update.test.mjs`. Force an unavailable inventory and check the warning and the successful exit. | green |

## Verification

Run the Test Plan suite, then carry out a live anonymous HTTPS update in a fresh temporary Git project whose `.aai/` is ignored. Compare reported vendored paths against a separate filesystem inventory, verify the pin against the downloaded public ref, and record the updater exit status and GitHub authentication check.

## Evidence contract

Record test commands, exit codes, and the live probe log in the validation report. Review the updater and regression diff, including failure handling and the distinction between changes under `.aai/` and ordinary Git status outside it.
