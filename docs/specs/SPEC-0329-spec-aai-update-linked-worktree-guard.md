---
id: spec-aai-update-linked-worktree-guard
type: spec
number: 329
status: done
frozen_sha256: 232b17f0c91ece5af365629f2202ad679daf3a29401aad1e085737ede998c368
ceremony_level: 1
capability: update-on-node
links:
  requirement: aai-update-linked-worktree-guard
  intake: docs/issues/CHANGE-0275-aai-update-linked-worktree-guard.md
  rfc: null
  pr: []
  commits: []
---

# Refuse aai-update from a linked Git worktree

SPEC-FROZEN: true

Ceremony justification: One preflight decision in the existing shared updater. The launchers, sync engine, and hooks retain their interfaces.

## Links

- Requirement: docs/issues/CHANGE-0275-aai-update-linked-worktree-guard.md
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy

- Strategy: loop
- Rationale: A focused implementation with an observed pre-change failure and real Git regression fixtures covers one guard shared by both launchers.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The ride already uses a standalone clone on a dedicated branch with a known review base.
- User decision: undecided
- Base ref: origin/main
- Inline review scope: the Implementation plan paths relative to origin/main.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01. Verify TEST-5121 on both shipped launchers against linked Git worktrees with clean and dirty states.
- Intake AC-002 maps to Spec-AC-02. Verify TEST-5122 on the shared updater with dry-run, force, and an instrumented source-resolution boundary.
- Intake AC-003 maps to Spec-AC-03. Verify TEST-5123 and rerun the existing updater suites.
- Intake AC-004 maps to Spec-AC-04. Verify TEST-5124 by allowing linked-worktree detection and failing only the primary checkout lookup.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | When either shipped launcher runs from a clean or dirty linked Git worktree, the updater exits 2 and identifies the linked worktree and the primary checkout path when known. | done | TEST-5121 (docs/ai/validation/aai-update-linked-worktree-guard-r2/focused.log) | — | Direct the operator to the primary checkout on the project's default branch. |
| Spec-AC-02 | When the linked-worktree guard refuses, including with dry-run or force, the updater performs no upstream fetch, clone, sync, or hook installation and preserves both checkouts. | done | TEST-5122 (docs/ai/validation/aai-update-linked-worktree-guard-r2/focused.log) | — | No branch or checkout switch. |
| Spec-AC-03 | When invoked from a primary checkout or a directory without a detected Git worktree, the updater retains its established update, dry-run, and canonical repository behavior. | done | TEST-5123 (docs/ai/validation/aai-update-linked-worktree-guard-r2/focused.log) | — | No requirement on the current primary-checkout branch. |
| Spec-AC-04 | When a linked checkout is identified and the primary path cannot be resolved, the updater exits 2 and gives the operator the git worktree list command. | done | TEST-5124 (docs/ai/validation/aai-update-linked-worktree-guard-r2/focused.log) | — | No source resolution on the fallback path. |

## Implementation plan

- In `.aai/scripts/aai-update.mjs`, inspect Git metadata for the resolved target before the canonical repository guard and source resolution. Distinguish the target's per-worktree Git directory from the common directory. Resolve the primary checkout through Git's worktree listing if the checkout is linked. Use the existing synchronous child-runner seam, and preserve behavior when Git does not detect a worktree.
- Leave both launchers unchanged. Exercise the real launcher-to-Node seam against a local Git fixture, including paths with spaces and a primary checkout whose default branch need not be named main. Exercise the Git metadata-to-diagnostic and refusal-before-source seams under the Node runner.
- Add tests to the existing updater suites under `tests/skills/`, preferably `tests/skills/lib/aai-update.test.mjs` with its existing fixture helpers. Keep the existing frozen-reference corpus authoritative for unaffected contexts. Update shared test expectations for any new read-only metadata calls without obscuring checks for forbidden upstream calls.
- Update `.aai/SKILL_WORKTREE.prompt.md` to replace the outdated instruction to run the updater inside each worktree. Keep the replacement within the original byte count. Update `docs/product/update-on-node.md` and add a release note under `CHANGELOG.md` [unreleased]. Include the intake, this spec, and generated work-item close metadata in the PR.
- Registry items closed by this scope: none. Existing update-on-node follow-ups, including source-side branch switching through a local `--repo`, concern different behavior and remain open.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
| --- | --- | --- | --- | --- | --- |
| TEST-5121 | Spec-AC-01 | integration | tests/skills/lib/aai-update.test.mjs | Run `bash .aai/scripts/aai-run-tests.sh node --test --test-name-pattern=TEST-5121 tests/skills/lib/aai-update.test.mjs`. Build a real primary-plus-linked Git fixture and run the installed shell and PowerShell launchers. Assert exit 2 and both paths on the linked target, including clean and dirty states. | done |
| TEST-5122 | Spec-AC-02 | integration | tests/skills/lib/aai-update.test.mjs | Run `bash .aai/scripts/aai-run-tests.sh node --test --test-name-pattern=TEST-5122 tests/skills/lib/aai-update.test.mjs`. Exercise dry-run and force. Assert the child trace contains only read-only target metadata calls and compare branch, HEAD, index, working bytes, and hook markers before and after the refused operation. | done |
| TEST-5123 | Spec-AC-03 | regression | tests/skills/lib/aai-update.test.mjs | Run `bash .aai/scripts/aai-run-tests.sh node --test --test-name-pattern=TEST-5123 tests/skills/lib/aai-update.test.mjs`. Use a primary Git fixture and an ordinary non-repo directory. Assert successful local-source dry-run and preserve the canonical repository refusal in the primary checkout. Run the existing updater suites as the broader parity regression. | done |
| TEST-5124 | Spec-AC-04 | integration | tests/skills/lib/aai-update.test.mjs | Run `bash .aai/scripts/aai-run-tests.sh node --test --test-name-pattern=TEST-5124 tests/skills/lib/aai-update.test.mjs`. Return real linked metadata but make the primary checkout lookup unavailable. Assert exit 2, the git worktree list hint, and no upstream calls. | done |

## Verification

- Observe the new linked-worktree assertion fail on the pre-change implementation. Run the four tests from the Test Plan after the change. Record the observed failure and passing commands under `docs/ai/tdd/aai-update-linked-worktree-guard/`.
- Run `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-update-node.sh` and the existing update smoke or contract suites used by the changed code. Verify that PowerShell was actually available before claiming that launcher passed.
- PASS requires the four passing targeted tests, the updater parity regression, terminal evidence for all four Spec-AC rows, and review of the declared scope.

## Evidence contract

Record scope, test and AC IDs, command, exit code, tested tree, and evidence path. Local PowerShell execution establishes the shared launcher behavior on its host. Hosted Windows coverage establishes native Windows execution separately.
