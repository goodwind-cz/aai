---
id: spec-promo-target-side-pin
type: spec
number: 355
status: done
mutation_gate: v1
frozen_sha256: da805f9c020c048837c4f9a1ca482c76500773f6d974ba15969411df3ef5f444
ceremony_level: 2
links:
  requirement: promo-target-side-pin
  intake: docs/issues/ISSUE-0144-promo-target-side-pin.md
  rfc: null
  pr: []
  commits: []
---

# Release promotion verifies a target-side submodule pin instead of refusing it

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0144-promo-target-side-pin.md` (follow-up `fu-promo-target-side-pin`, Codex comment on PR #644).
- Prior art: `docs/specs/SPEC-0353-spec-release-promote-target.md` (CHANGE-0289). Its edge-case list (line 210) already says a pin changed only on the target side of the workspace merge is verified, not promoted from source. Its D5 rule ("the pin must be reachable from its remote source branch") is narrowed here: a pin already on the submodule target is verify-only.
- Technology contract: `docs/TECHNOLOGY.md`.

## Implementation strategy

- Strategy: tdd
- Rationale: The fix changes when a release-blocking refusal fires. The behaviour is observable through the real `aai-release --confirm` CLI against local bare repositories (the existing Azure promotion fixture). Each TEST row is observed RED on the pre-change tree before the production edit, and each row carries a mutation that reddens it.

## Isolation and review

- Worktree recommendation: optional
- Worktree rationale: The ride already runs in a dedicated worktree (`fix/promo-target-side-pin`) created from origin/main. A nested worktree adds no isolation.
- User decision: undecided
- Base ref: main
- Worktree branch/path: `fix/promo-target-side-pin` at `/Users/ales/Projects/aai-worktrees/promo-target-side-pin`.
- Inline review scope: `.aai/scripts/lib/release-promotion.mjs`, `tests/skills/lib/aai-release.test.mjs`, `tests/skills/test-aai-release-cut.sh`, `docs/product/release-command-finish.md`, `CHANGELOG.md`, and this ride's intake and spec.

## Acceptance Criteria Mapping

- Intake expected behaviour 1 and 2 (check the target first; a target-side pin is verify-only) map to Spec-AC-01.
- Intake expected behaviour 3 (a pin on neither branch still refuses) maps to Spec-AC-02.
- Intake expected behaviour 4 (leases, push order and resume unchanged) maps to Spec-AC-03.
- The product doc wording of the refusal maps to Spec-AC-04.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the workspace promotion merge keeps a submodule pin that only the target branch introduced, and that pin is an ancestor of the submodule's observed remote target head but not of its source head, the confirmed promotion SHALL exit 0, push no submodule ref, print `- Promotion vendor/module: up-to-date master`, and leave the workspace target containing the release merge; the same SHALL hold with `promote_submodules: off`. | done | `docs/ai/tdd/promo-target-side-pin/red-20261209T172842Z.log`; `docs/ai/tdd/promo-target-side-pin/green-test_6459_target_side_pin-20261209T172916Z.log`; `docs/ai/tdd/spec-promo-target-side-pin/mutation-TEST-6459.txt` | — | Fixture: hotfix on workspace master bumps the pin to a commit only on submodule master. |
| Spec-AC-02 | WHEN the kept pin is reachable from neither the submodule's remote source head nor its remote target head, the confirmed promotion SHALL refuse `promotion-pin-off-source` with exit 20 before any push, and the workspace and submodule target refs SHALL be unchanged. | done | `docs/ai/tdd/promo-target-side-pin/green-test_6460_off_both_refuses-20261209T172916Z.log`; `docs/ai/tdd/spec-promo-target-side-pin/mutation-TEST-6460.txt` | — | Regression guard, green before and after. Covers the target-side hotfix pin on no branch; the release-side case in TEST-6454 stays green. |
| Spec-AC-03 | WHEN the change is complete, the existing promotion cases TEST-6450 to TEST-6456 and TEST-6458 and the suites `tests/skills/test-aai-release.sh` and `tests/skills/test-aai-release-cut.sh` SHALL pass with exit 0. | done | `docs/ai/tdd/promo-target-side-pin/green-test_6461_promotion_regression-20261209T172916Z.log`; `docs/ai/tdd/spec-promo-target-side-pin/mutation-TEST-6461.txt` | — | Lease, push order and resume semantics are pinned by TEST-6455. |
| Spec-AC-04 | WHEN an operator reads `docs/product/release-command-finish.md`, the `promotion-pin-off-source` line SHALL say the pin is on neither the submodule's source nor its target branch. | done | `docs/ai/tdd/promo-target-side-pin/red-TEST-6462-20261209T172912Z.log`; `docs/ai/tdd/promo-target-side-pin/green-test_6462_off_source_doc-20261209T172916Z.log`; `docs/ai/tdd/spec-promo-target-side-pin/mutation-TEST-6462.txt` | — | Docs-only; TEST-6457 still finds the cause name. |

## Implementation plan

- Component: `.aai/scripts/lib/release-promotion.mjs` `promoteRelease()`, the per-submodule loop (currently line 213). After `fetchBranches(cwd, [source, target])`, compute whether the pin is an ancestor of `heads[target]` first. Refuse `promotion-pin-off-source` only when the pin object is missing or is an ancestor of neither head. The refusal text names both branches.
- A pin on the target gets `mode: 'up-to-date'` from the existing `modeFor()`, so it is never pushed, `promote_submodules: off` does not refuse it, and the step-3 check before the workspace push still verifies it against a fresh read of the remote target. Leases, push order and resume code are untouched.
- No bash or PowerShell twin exists for promotion (Node only; `release-finish.mjs` and `aai-release.mjs` call the library).
- Dry-run preview (`previewPromotion`) is unchanged: it reads only local refs and already reports `up-to-date` for a pin on the local target.
- Edge cases: pin on both heads (up-to-date, as before); pin on source only (promoted as before); pin object absent after the fetch (refuses as before).

Registry items closed by this scope: `fu-promo-target-side-pin` (scanned `node .aai/scripts/follow-ups.mjs list`).

Out of scope and left open: the other three follow-ups of the SPEC-0353 ride. They change the dry-run preview, other refusal paths and the SPEC-0353 text, not the source-ancestry check. Amended after freeze (additive, disclosed): the earlier sentence named their ids inside the closure paragraph, which the closure verifier reads as a claim.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6459 | Spec-AC-01 | integration | tests/skills/test-aai-release-cut.sh | Promotion fixture with a submodule; a commit X lands only on submodule master and a hotfix on workspace master bumps the pin to X; release v9 from main and run `--confirm`. Expect exit 0, no push naming the submodule ref, the up-to-date line, and workspace master containing the release merge. Repeat with `promote_submodules: off`. | sed:s/!onTarget && // in .aai/scripts/lib/release-promotion.mjs drops the target containment check | green |
| TEST-6460 | Spec-AC-02 | integration | tests/skills/test-aai-release-cut.sh | Same fixture, but the hotfix pins a commit Y that the submodule remote holds only on a third branch. Expect exit 20, `REFUSED: promotion-pin-off-source` naming vendor/module, and both master refs unchanged. | sed:s/throw promotionError\('promotion-pin-off-source'/void ('promotion-pin-off-source'/ in .aai/scripts/lib/release-promotion.mjs removes the refusal | green |
| TEST-6461 | Spec-AC-03 | integration | tests/skills/test-aai-release-cut.sh | Run the existing promotion node cases TEST-6450 to TEST-6456 and TEST-6458 under their own ids; each passes. | sed:s/mode: modeFor\(cwd, heads\[target\], link.pin\)/mode: 'merge'/ in .aai/scripts/lib/release-promotion.mjs breaks the existing up-to-date resume case | green |
| TEST-6462 | Spec-AC-04 | integration | tests/skills/test-aai-release-cut.sh | Grep the product doc for the `promotion-pin-off-source` line naming both the source and the target branch. | sed:s/on neither its submodule's source nor its target branch/not on its submodule's source branch/ in docs/product/release-command-finish.md restores the old wording | green |

Seams crossed: the workspace merge tree written by `mergeCommit()` feeds `gitlinks()` and the submodule check (TEST-6459 and TEST-6460 build the merge through the real CLI, not a stubbed tree); the submodule remote's branch heads read by `remoteHeads()` and fetched into the scratch repository (real bare repositories); the step-3 re-read of the submodule target before the workspace push (TEST-6459 passes only if that re-read accepts the pin).

Residual risk: a live Azure Repos round trip is not run; the existing Azure fixture's transport stub stands in, as for SPEC-0353. A pin that a concurrent push removes from the submodule target between the first read and the step-3 re-read is still caught by step 3 (`promotion-pin-unreachable`); no test races it.

## Verification

- Per row: `env -u AAI_ROLE bash tests/skills/test-aai-release-cut.sh test_6459_target_side_pin` (and the 6460, 6461, 6462 selectors) exits 0. RED logs for TEST-6459 and TEST-6462 captured on the pre-change tree under `docs/ai/tdd/promo-target-side-pin/`. TEST-6460 and TEST-6461 are regression guards, green before and after; their mutation records are the RED proof.
- Suites: `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-release-cut.sh` and `... bash tests/skills/test-aai-release.sh` exit 0.
- PASS criteria: all TEST rows green and all Spec-AC done.

## Evidence contract

- Implementation: RED and GREEN logs per TEST row under `docs/ai/tdd/promo-target-side-pin/`, mutation records from `mutation-run.mjs`, the changed file list, and reconciled AC and Test Plan tables.
- Validation: independent re-run of all TEST rows and both release suites; confirm a pin on the source only is still promoted and that no lease or push-order code changed.
- Review: AC walk over the inline review scope; the refusal still fires before any push for a pin on neither branch.
