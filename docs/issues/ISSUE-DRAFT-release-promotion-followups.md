---
id: release-promotion-followups
type: issue
number: null
status: draft
links:
  pr: []
  commits: []
---

# Release promotion: the dry-run says skipped when it cannot tell, three paths have no test, and the spec and docs lag the code

## Summary

The review and validation of CHANGE-0289 / SPEC-0353 (PR #644, release promotion to a configurable target branch) left three P3 follow-ups in the registry. This intake closes all three:

1. `fu-promo-preview-skipped-vs-unknown`: the dry-run prints `skipped (no <source>/<target> branch)` for a submodule whose local checkout only lacks a remote-tracking ref. The remote may still have both branches.
2. `fu-promo-untested-paths`: three promotion paths have no committed test: the `promotion-identity` refusal, the GitHub finish without `release.yml` (`promote(false)`), and the dry-run line of a verify-only submodule without local objects.
3. `fu-promo-spec-d7-and-causes`: SPEC-0353 D7 says the dry-run uses local refs only, but since #644 it makes one read-only `git ls-remote` call to see whether the target exists. Four refusal causes (`promotion-identity`, `promotion-verify`, `promotion-git`, `promotion-submodule-config`) are named in neither the product doc nor SKILL_RELEASE.

## Type

- bug

## Impact

- Item 1: the plan the operator approves can differ from what `--confirm` does. A single-branch clone, or a branch created after the last fetch, reads `skipped` in the preview, while `--confirm` sees both branches on the remote and promotes or verifies the submodule. Severity: P3. Promotion is off by default, and `--confirm` decides from the remote, so no wrong push happens.
- Item 2: a refactor of these branches would go unnoticed. Review and validation probed them by hand only. Severity: P3.
- Item 3: a reader of the spec or the docs gets a wrong picture of the dry-run's reads and of the refusals the finish can print. Severity: P3.

## Current Behavior

- Item 1, reproduced 2026-12-10 on `031553fd` with a scratch workspace and submodule remote: the submodule remote has `main` and `master`; the submodule checkout is a `--single-branch` clone, so it has `origin/main` only. `previewPromotion` prints `- Promotion vendor/m: skipped (no main/master branch)`. The `--confirm` path reads the branches with `ls-remote` and treats the submodule as matching.
- Item 2: `.aai/scripts/lib/release-promotion.mjs` `identityEnv` refuses `promotion-identity` when neither `user.name`/`user.email` (any config level) nor `GIT_COMMITTER_NAME`/`GIT_COMMITTER_EMAIL` is set. This is stricter than Git: in the same environment, `git var GIT_COMMITTER_IDENT` and `git commit-tree` exit 0 with a host-derived identity (probed 2026-12-10: `ales@<host>.local`). No test pins the refusal, nor that it fires before any push. `.aai/scripts/release-finish.mjs` calls `promote(false)` on the GitHub path without `release.yml`; no test covers it. The verify-only line for a submodule without local objects has no test either.
- Item 3: SPEC-0353 D7 reads "The block is computed only from objects and refs already available locally". `previewPromotion` runs `git ls-remote --heads origin refs/heads/<target>` and prints `BLOCKED (promotion-target-missing …)` when the target is absent. The refusal lists in `docs/product/release-command-finish.md` and `.aai/SKILL_RELEASE.prompt.md` name six causes; the code can also refuse with `promotion-identity`, `promotion-verify`, `promotion-git` and `promotion-submodule-config`.

## Expected Behavior

- Item 1: the dry-run says `unknown` whenever local data cannot show the mode, including a missing local remote-tracking ref for the source or target branch. The preview never prints `skipped`, because only the remote's branch list, read at `--confirm`, can show that a branch is absent.
- Item 2: each of the three paths has a committed test. The identity refusal is tested in an environment where Git itself would auto-detect an identity, so the test proves AAI's rule, not Git's. Any real defect the tests expose is fixed.
- Item 3: SPEC-0353 D7 describes the one read-only `ls-remote` target probe, through a disclosed amendment (`spec-amend.mjs add`). The product doc and SKILL_RELEASE name all ten refusal causes and the dry-run's reads.

## Steps to Reproduce (if applicable)

1) In a workspace with `promote: on`, `promote_target: master`, pin a submodule whose remote has `main` and `master`.
2) Clone the submodule checkout with `--single-branch -b main`.
3) Run `aai-release --dry-run`: the submodule line reads `skipped (no main/master branch)`.

## Verification

- Command(s) and expected results:
  - `env -u AAI_ROLE bash tests/skills/test-aai-release-finish.sh` passes, including the new cases, well under 900 s.
  - `env -u AAI_ROLE node --test --test-name-pattern <new TEST ids> tests/skills/lib/aai-release.test.mjs` passes with a non-zero pass count.
  - `env -u AAI_ROLE bash tests/skills/test-aai-release.sh` passes, including the new GitHub case.
  - `node .aai/scripts/spec-amend.mjs list --strict` exits 0 after the SPEC-0353 amendment.

## Constraints / Risks

- Known risks or constraints:
  - SPEC-0353 is frozen and done. Its edit is a post-freeze amendment, recorded with `--signoff none`; the owner's merge direction signs it.
  - A SKILL_RELEASE change grows the prompt corpus: it needs a ledger credit, the TEST-012 pin, the dated TEST-3278 credit and the SKILL_RELEASE size caps.
  - The release suites are release dry-run readers with a 900 s per-reader bound.
- Secrets preflight results (if any secret referenced): none referenced.

## Notes

- Sources: `docs/ai/reviews/review-20261209T153100Z.md` (NB-3, INFO-3, deviation list) and the follow-up registry entries named above.
- Assumption (autopilot): the identity rule stays stricter than Git. A promotion merge is pushed to a shared branch, and a host-derived identity such as `user@host.local` should not be written there silently.
