---
id: spec-release-promotion-followups
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: 2ac24148bf0912614b3deea91825426f210bb428f8159a2220bc28462d40c6ba
ceremony_level: 2
links:
  requirement: release-promotion-followups
  intake: docs/issues/ISSUE-DRAFT-release-promotion-followups.md
  rfc: null
  pr: []
  commits: []
---

# Release promotion: an honest dry-run, tests for three untested paths, and a spec and docs that match the code

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-DRAFT-release-promotion-followups.md`.
- The spec this scope amends: `docs/specs/SPEC-0353-spec-release-promote-target.md` (D7, and the TEST-6452 row), through `node .aai/scripts/spec-amend.mjs add`.
- Product doc: `docs/product/release-command-finish.md`.
- Technology contract: `docs/TECHNOLOGY.md`.
- Registry items closed by this scope: `fu-promo-preview-skipped-vs-unknown`, `fu-promo-untested-paths` and `fu-promo-spec-d7-and-causes` (all P3, ref `release-promote-target`). `node .aai/scripts/follow-ups.mjs list --status open` holds no other open item on release promotion.

## Implementation strategy

- Strategy: tdd
- Rationale: item 1 has a deterministic reproduction (a `--single-branch` submodule checkout reads `skipped` in the preview), so TEST-6560 is written first and observed failing on the pre-change tree. TEST-6452 changes one assertion with the fix and is rewritten first. TEST-6564 and TEST-6565 (docs and changelog) fail before the edits. TEST-6561, TEST-6562 and TEST-6563 cover paths that already behave as intended. They are guard rows: green before and after. Each one's bite is proven by a recorded mutation run, under `docs/ai/tdd/release-promotion-followups/`, that reddens it.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in the dedicated worktree `/Users/ales/Projects/aai-worktrees/release-promotion-followups` on branch `fix/release-promotion-followups`.
- User decision: undecided
- Base ref: main
- Inline review scope: `origin/main...fix/release-promotion-followups`. In scope:
  - `.aai/scripts/lib/release-promotion.mjs`
  - `.aai/SKILL_RELEASE.prompt.md`
  - `tests/skills/lib/aai-release.test.mjs`, `tests/skills/test-aai-release-finish.sh`, `tests/skills/test-aai-release.sh`
  - `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/test-aai-suite-reuse.sh`, `tests/skills/test-aai-release-cut.sh`
  - `docs/product/release-command-finish.md`, `docs/specs/SPEC-0353-spec-release-promote-target.md`, `CHANGELOG.md`
  - the intake and this spec
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3` (`docs/ai/docs-audit.yaml`). The change alters what the release dry-run prints, which every consumer project reads before a release. The full pipeline applies.

## Decisions

### D1: the preview never prints `skipped`

`previewPromotion` reads local data only for submodules. A missing local `refs/remotes/origin/<source>` or `refs/remotes/origin/<target>` in a submodule checkout does not show that the remote lacks the branch. Single-branch clones and branches created after the last fetch both look like this. Only the remote's branch list, which `--confirm` reads with `ls-remote`, can show that a branch is absent. So the preview reports such a submodule exactly like one whose checkout or pin object is missing:
- the line reads `unknown until --confirm (no fetch in preview)`;
- with `promote_submodules: off`, the suffix ` (verify only; promote_submodules is off)` follows;
- with `promote_submodules: on`, the path is listed in the push order (the existing rule for an unknown submodule).

`skipped` stays a `--confirm` outcome (`- Promotion <path>: skipped (no <source>/<target> branch)`). The preview gains no new network read. A preview that probed every submodule remote was rejected: it would add one network call per submodule to a read-only command, for a line that `--confirm` already decides correctly.

### D2: the identity rule stays stricter than Git

`identityEnv` takes the name from `GIT_COMMITTER_NAME`, else `git config --get user.name`, and the email from `GIT_COMMITTER_EMAIL`, else `user.email` (any config level), each field on its own. Without both a name and an email it refuses with `promotion-identity`. Git itself falls back to a host-derived identity in that case. On 2026-12-10, `git var GIT_COMMITTER_IDENT` and `git commit-tree` both exited 0 with `ales@<host>.local` under an empty global config. A promotion merge is pushed to a shared branch, so it must not carry an identity nobody configured. The rule is kept and pinned:
- The test proves the precondition with `git config --get user.name` exiting 1 in the test's own environment. It does not use `git var`, which would report the auto-detected identity.
- The test asserts that the refusal happens before any push, in the workspace and in a submodule that would otherwise be pushed first.
- It also asserts both accepted sources: config, and the `GIT_COMMITTER_*` pair alone.

No code change is planned for this path. If a test exposes a defect, it is fixed in this scope and listed here.

### D3: the dry-run's one read-only remote read is documented, not removed

Since #644, the dry-run runs `git ls-remote --heads origin refs/heads/<target>` once in the workspace. If the target is absent, it prints `- Promotion: BLOCKED (promotion-target-missing — …)`. A failed probe (offline, say) falls back to local data. The probe writes no ref, object or FETCH_HEAD. It is kept, because it is what lets the dry-run show the same refusal `--confirm` would give. SPEC-0353 D7 is amended to say so, and to say that the preview never prints `skipped` (D1). The product doc says the same. The amendment is recorded with `node .aai/scripts/spec-amend.mjs add --signoff none`; the owner's merge direction signs it.

### D4: all ten refusal causes are documented

The product doc and SKILL_RELEASE name the four causes they omit today. Each one is described from the code:
- `promotion-identity`: a promotion merge commit is needed, but no identity is configured (D2). Raised before any push.
- `promotion-submodule-config`: a pinned submodule has a missing or ambiguous `.gitmodules` URL in the promoted tree, or a relative URL climbs above the origin URL. Raised before any push. The dry-run shows a missing or ambiguous URL as a BLOCKED line; the relative-URL climb is found only at `--confirm`, because the preview resolves no submodule URL.
- `promotion-git`: a Git step of the promotion failed, for example `ls-remote` or `fetch` against an unreachable remote. The first error line is printed, with URLs redacted.
- `promotion-verify`: after the pushes, the remote target does not contain the release merge, or the published tag does not peel to it.

## Scope

1. `.aai/scripts/lib/release-promotion.mjs`, `previewPromotion`: the submodule branch with missing tracking refs joins the unknown branch (D1), so `previewPromotion` prints no `skipped` line. The header comment above `previewPromotion` names the one read-only target probe (D3).
2. `tests/skills/lib/aai-release.test.mjs`:
   - TEST-6452: the `vendor/plain` line expects `unknown until --confirm (no fetch in preview)`, and the push order expects `vendor/module, vendor/plain, workspace`.
   - New TEST-6560, TEST-6561 and TEST-6562.
3. `tests/skills/test-aai-release.sh`: new GitHub check TEST-6563 in the `test_700_one_command_finish` harness, next to TEST-6456.
4. `tests/skills/test-aai-release-finish.sh`:
   - wrappers `test_6560_preview_unknown_not_skipped`, `test_6561_verify_only_without_objects` and `test_6562_identity_refusal`;
   - `test_6564_promotion_docs_reconciled`, registered in `main()` after `test_6462_off_source_doc`. `test_6565_changelog_entry` reads the changelog, so it lives in `tests/skills/test-aai-release-cut.sh`, an existing release dry-run reader; the finish suite stays a non-reader (TEST-6482). The pinned case partition of TEST-6481 lists all five new case names;
   - the header names this spec.
5. `docs/product/release-command-finish.md`: the dry-run paragraph (D1, D3) and the four refusals (D4).
6. `.aai/SKILL_RELEASE.prompt.md`: the four cause names are added to the Promotion refusal list. Companion obligations for the growth, each credited 1:1 with the measured bytes:
   - a `JUSTIFIED_ADDITIONS` entry in `tests/skills/lib/prompt-diet-ledger.sh` and the bumped TEST-012 `want_growth` in `tests/skills/test-aai-prompt-diet.sh`;
   - a dated TEST-3278 credit in `tests/skills/test-aai-suite-reuse.sh`;
   - the SKILL_RELEASE size caps: TEST-3534 in `tests/skills/test-aai-release-cut.sh`, and TEST-084 and TEST-109 in `tests/skills/test-aai-release.sh`.
7. `docs/specs/SPEC-0353-spec-release-promote-target.md`:
   - D7 gets the read-only target probe and the no-`skipped`-in-preview rule;
   - the TEST-6452 row description matches the changed assertion;
   - recorded via `spec-amend.mjs add --spec docs/specs/SPEC-0353-spec-release-promote-target.md --ref release-promotion-followups --signoff none`.
8. `CHANGELOG.md`: one entry `## [unreleased] — fix: the release promotion dry-run says unknown, not skipped, when it cannot tell`, with a short body that also names the documented causes.

Out of scope:
- Probing submodule remotes in the preview (rejected in D1).
- Loosening the identity rule to Git's auto-detection (rejected in D2).
- Any change to the `--confirm` promotion path, unless a new test exposes a defect.

## Acceptance Criteria Mapping

- Intake item 1 maps to Spec-AC-01.
- Intake item 2 maps to Spec-AC-02, Spec-AC-03 and Spec-AC-04.
- Intake item 3 maps to Spec-AC-05.
- The consumer-visible record maps to Spec-AC-06.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN promotion is on and a pinned submodule checkout has the pin object but lacks a local remote-tracking ref for the source or the target branch THEN the dry-run SHALL print `- Promotion <path>: unknown until --confirm (no fetch in preview)` for it and list it in the push order, no dry-run line SHALL contain `skipped`, the dry-run SHALL leave refs, objects and FETCH_HEAD unchanged, AND a confirmed run of the same fixture whose submodule remote has both branches SHALL promote that submodule (`fast-forward`). | done | docs/ai/tdd/release-promotion-followups/red-6560.log, docs/ai/tdd/release-promotion-followups/red-6452.log, docs/ai/tdd/release-promotion-followups/green-6560.log, docs/ai/tdd/release-promotion-followups/green-6461.log, docs/ai/tdd/spec-release-promotion-followups/mutation-TEST-6560.txt, docs/ai/tdd/spec-release-promotion-followups/mutation-TEST-6452.txt | — | D1. |
| Spec-AC-02 | WHEN `promote_submodules: off` and a pinned submodule has no local checkout or pin object THEN the dry-run SHALL print `- Promotion <path>: unknown until --confirm (no fetch in preview) (verify only; promote_submodules is off)` and a push order of `workspace` alone. | done | docs/ai/tdd/release-promotion-followups/guard-prechange-6561.log, docs/ai/tdd/release-promotion-followups/green-6561.log, docs/ai/tdd/spec-release-promotion-followups/mutation-TEST-6561.txt | — | Guard row. |
| Spec-AC-03 | WHEN a confirmed promotion needs a merge commit and neither `user.name` with `user.email` (at any config level) nor `GIT_COMMITTER_NAME` with `GIT_COMMITTER_EMAIL` is set THEN the run SHALL refuse `promotion-identity` with exit 20, and no promotion ref SHALL move in the workspace or in a submodule that would otherwise be pushed first, AND a resume with the identity set in config or only through the `GIT_COMMITTER_*` pair SHALL finish with exit 0 and a merge commit whose committer is that identity. | done | docs/ai/tdd/release-promotion-followups/guard-prechange-6562.log, docs/ai/tdd/release-promotion-followups/green-6562.log, docs/ai/tdd/spec-release-promotion-followups/mutation-TEST-6562.txt | — | D2. Guard row. |
| Spec-AC-04 | WHEN a GitHub release without `.github/workflows/release.yml` finishes with promotion on THEN it SHALL print the manual-tagging skip, promote the target to the release merge, print `- Promotion tag: manual (no published tag to verify); <target> contains the release merge`, exit 0, publish no release, and record journal stage `promoted` with one promotion entry. | done | docs/ai/tdd/release-promotion-followups/green-6563.log, docs/ai/tdd/spec-release-promotion-followups/mutation-TEST-6563.txt | — | Guard row. |
| Spec-AC-05 | The product doc SHALL name all ten promotion refusal causes, state that a missing Git identity refuses rather than using an auto-detected one, and describe the dry-run's one read-only `ls-remote` target probe and its `unknown` lines. SKILL_RELEASE SHALL name all ten causes. SPEC-0353 D7 SHALL name the read-only target probe. `spec-amend.mjs list --strict` SHALL exit 0. The prompt-diet ledger, TEST-012, TEST-3278 and the SKILL_RELEASE size caps SHALL be credited with the measured SKILL_RELEASE growth. | done | docs/ai/tdd/release-promotion-followups/red-6564.log, docs/ai/tdd/release-promotion-followups/green-6564.log, docs/ai/tdd/spec-release-promotion-followups/mutation-TEST-6564.txt | — | D3, D4. |
| Spec-AC-06 | `CHANGELOG.md` SHALL contain exactly one line `## [unreleased] — fix: the release promotion dry-run says unknown, not skipped, when it cannot tell`, or, after a release rollup, the same title under a dated `## [vYYYY.MM.DD]` heading. | done | docs/ai/tdd/release-promotion-followups/red-6565.log, docs/ai/tdd/release-promotion-followups/green-6565.log, docs/ai/tdd/spec-release-promotion-followups/mutation-TEST-6565.txt | — | Accepts the rolled form. |

## Implementation plan

Components: one branch of `previewPromotion`, four new test cases plus one changed one, two doc tests, two docs, one prompt, one spec amendment and the changelog.

Test design:
- TEST-6560 builds `promotionFixture({ module: true, plain: true })` (both submodules fast-forward-capable) and fetches the workspace `master` tracking ref. It clones `vendor/module` with `--single-branch -b main`, so the checkout has the pin but no `origin/master`. It also clones `vendor/plain` normally; its remote has `main` only. The dry-run must print the unknown line for both, list both in the push order before `workspace`, contain no `skipped`, and leave refs, objects and FETCH_HEAD unchanged. A confirmed run of the same fixture must then print `- Promotion vendor/module: fast-forward master -> <pin>` and `- Promotion vendor/plain: skipped (no main/master branch)`. That shows the preview's former `skipped` for `vendor/module` was wrong, and that `skipped` remains a `--confirm` outcome. RED on the pre-change tree: `vendor/module` reads `skipped`.
- TEST-6561 runs the dry-run of `promotionFixture({ module: true, config: [... 'promote_submodules: off'] })` with no submodule checkout. It asserts the exact verify-only unknown line and `- Promotion push order: workspace`.
- TEST-6562 uses `promotionFixture({ module: true, target: 'merge' })`:
  - The first confirmed run uses `AAI_RELEASE_TEST_STOP_AFTER=verified`, so the release is merged and tagged with the fixture identity; it exits 20 with the interruption.
  - The fixture's local `user.name` and `user.email` are then unset. The resume runs with `GIT_CONFIG_GLOBAL` pointing at an empty file, `GIT_CONFIG_NOSYSTEM=1`, and empty `GIT_COMMITTER_NAME`, `GIT_COMMITTER_EMAIL`, `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL` and `EMAIL`.
  - The case first asserts that `git config --get user.name` exits non-zero in that environment.
  - The resume must exit 20 with `REFUSED: promotion-identity`. The workspace `master` and the submodule `master` must be unchanged, and the journal must hold no promotion entry.
  - A second resume, with only `GIT_COMMITTER_NAME=Env Promoter` and `GIT_COMMITTER_EMAIL=env@example.invalid` set, must exit 0. The new workspace `master` is a two-parent merge whose committer email is `env@example.invalid`.
  - A separate fixture, resumed with `user.name` and `user.email` restored in its config, must exit 0 with the config identity as committer.
- TEST-6563 (GitHub harness): the `fixture()` with `.github/workflows/release.yml` removed and committed with a `no-notes:` line. `stable` is pushed at `main`, and `docs/ai/release-config.yaml` holds `promote: on` and `promote_target: stable`. The run must:
  - exit 0;
  - print `Publication: SKIPPED`, `- Promotion workspace: fast-forward stable -> <merge>` and `- Promotion tag: manual (no published tag to verify); stable contains the release merge`;
  - leave `stable` on origin equal to the merge, with no release published;
  - leave a journal under `.git/aai/releases/` with stage `promoted` and exactly one promotion entry.
- TEST-6564 greps the product doc for each of the ten causes, for `ls-remote`, for `unknown until --confirm` and for `auto-detected`. It greps SKILL_RELEASE for the ten causes, and SPEC-0353 for `ls-remote`.
- TEST-6565 counts the changelog title with the regex `^## (\[unreleased\]|\[v?[0-9]{4}\.[0-9]{2}\.[0-9]{2}\]) — fix: the release promotion dry-run says unknown, not skipped, when it cannot tell$` and expects 1.

Edge cases decided here:
- A submodule checkout whose remote-tracking refs are stale but present still gets a mode from local data, as today. Only missing data reads unknown.
- An unknown submodule with `promote_submodules: on` is listed in the push order, because `--confirm` may push it. That is the existing rule for unknown, kept.

Seams:
- The preview (producer) to the operator who approves a plan, and to `--confirm` (consumer): TEST-6560 runs both over one fixture.
- `release-finish.mjs` `promote(false)` (producer) to `promoteRelease` and the journal (consumers): TEST-6563 runs the real GitHub finish.
- The workspace's Git config and environment (producer) to `identityEnv` (consumer): TEST-6562 drives the real finish under a controlled config.

## Test Plan

Every row names a directly executable command. Run suites with `env -u AAI_ROLE`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6560 | Spec-AC-01 | integration | tests/skills/test-aai-release-finish.sh | `bash tests/skills/test-aai-release-finish.sh test_6560_preview_unknown_not_skipped`; a single-branch submodule checkout reads unknown in the preview, no preview line says skipped, and the confirmed run promotes it. RED on the pre-change tree: skipped printed. | sed:s/: \$\{unknown\}\$\{p\.submodules/: skipped (no ${source}\/${target} branch)${p.submodules/ in .aai/scripts/lib/release-promotion.mjs makes the cannot-tell line claim skipped again | green |
| TEST-6452 | Spec-AC-01 | integration | tests/skills/test-aai-release-finish.sh | `env -u AAI_ROLE node --test --test-name-pattern TEST-6452 tests/skills/lib/aai-release.test.mjs`; the existing dry-run case expects unknown for the submodule whose remote lacks the target, and it in the push order. RED on the pre-change tree: skipped printed. Mutation selector: `test_6461_promotion_regression`. | sed:s/: \$\{unknown\}\$\{p\.submodules/: skipped (no ${source}\/${target} branch)${p.submodules/ in .aai/scripts/lib/release-promotion.mjs makes the cannot-tell line claim skipped again | green |
| TEST-6561 | Spec-AC-02 | integration | tests/skills/test-aai-release-finish.sh | `bash tests/skills/test-aai-release-finish.sh test_6561_verify_only_without_objects`; verify-only unknown line and a workspace-only push order. Guard row: green before and after; bite by its mutation record. | sed:s/' \(verify only; promote_submodules is off\)'\}/''}/ in .aai/scripts/lib/release-promotion.mjs drops the verify-only note from the unknown line | green |
| TEST-6562 | Spec-AC-03 | integration | tests/skills/test-aai-release-finish.sh | `bash tests/skills/test-aai-release-finish.sh test_6562_identity_refusal`; no identity refuses promotion-identity before any push; config or the committer pair alone then succeed. Guard row: green before and after; bite by its mutation record. | sed:s/throw promotionError\('promotion-identity', /return { GIT_AUTHOR_NAME: name }; promotionError('promotion-identity', / in .aai/scripts/lib/release-promotion.mjs lets an empty identity through to the merge commit | green |
| TEST-6563 | Spec-AC-04 | integration | tests/skills/test-aai-release.sh | `bash tests/skills/test-aai-release.sh test_6563_manual_tagging_promotion`; GitHub finish without release.yml promotes, prints the manual tag line and journals promoted. Guard row: green before and after; bite by its mutation record. | sed:s/manual tagging retained\)'\);promote\(false\);/manual tagging retained)');/ in .aai/scripts/release-finish.mjs drops the promotion from the manual-tagging path | green |
| TEST-6564 | Spec-AC-05 | integration | tests/skills/test-aai-release-finish.sh | `bash tests/skills/test-aai-release-finish.sh test_6564_promotion_docs_reconciled`; ten causes in the product doc and SKILL_RELEASE, the probe and unknown wording, SPEC-0353 D7 names ls-remote. RED on the pre-change tree: causes missing. | sed:s/auto-detected host identity/host identity/ in docs/product/release-command-finish.md drops the auto-detection statement | green |
| TEST-6565 | Spec-AC-06 | integration | tests/skills/test-aai-release-cut.sh | `bash tests/skills/test-aai-release-cut.sh test_6565_changelog_entry`; exactly one matching heading, unreleased or dated. RED on the pre-change tree: no heading. | sed:s/says unknown, not skipped, when it cannot tell/says unknown when it cannot tell/ in CHANGELOG.md breaks the heading | green |

Coverage reasoning: one representative per failure class.
- The preview claims an absence it cannot know: TEST-6560 and TEST-6452.
- The verify-only unknown line drifts: TEST-6561.
- A merge commit is written with an unconfigured identity, or after a push: TEST-6562.
- The GitHub manual-tagging path loses promotion or its journal stage: TEST-6563.
- The docs and the spec fall behind the code again: TEST-6564. The prompt growth is pinned by the existing TEST-012, TEST-3278, TEST-3534, TEST-084 and TEST-109 (companion checks in Verification).
- The changelog record: TEST-6565.

Residual risks:
- A stale but present remote-tracking ref still yields a confident preview mode. The preview never fetches, by design.
- TEST-6562 controls Git's config through `GIT_CONFIG_GLOBAL` and `GIT_CONFIG_NOSYSTEM`. A credential or identity injected by a wrapper the test cannot see is not covered.

## Verification

- RED: TEST-6560, TEST-6452, TEST-6564 and TEST-6565 fail on the pre-change tree. Logs go under `docs/ai/tdd/release-promotion-followups/`.
- Mutation: one `node .aai/scripts/mutation-run.mjs` record per Test Plan row with verdict RED, and `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0. For the guard rows TEST-6561, TEST-6562 and TEST-6563 this is the bite proof.
- Companion checks for the SKILL_RELEASE growth: `bash tests/skills/test-aai-prompt-diet.sh test_012_growth_sum_matches_ledger`, `bash tests/skills/test-aai-suite-reuse.sh test_3278_canon_wording`, `bash tests/skills/test-aai-release-cut.sh test_3534_rfc_and_skill` and `bash tests/skills/test-aai-release.sh test_739_same_version_texts` (TEST-109; TEST-084 runs in the whole-suite run).
- GREEN: every Test Plan command exits 0. In addition, `env -u AAI_ROLE bash tests/skills/test-aai-release-finish.sh`, `env -u AAI_ROLE bash tests/skills/test-aai-release.sh` and `env -u AAI_ROLE bash tests/skills/test-aai-release-cut.sh` each pass whole, with measured runtimes well under 900 s.
- Spec: `node .aai/scripts/spec-lint.mjs --path <this spec>` and `node .aai/scripts/spec-lint.mjs --path docs/specs/SPEC-0353-spec-release-promote-target.md` exit 0. `node .aai/scripts/spec-amend.mjs list --strict` exits 0.
- Suites: selected plus CORE each round, and one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- PASS criteria: all TEST rows green with RED or mutation evidence, and all Spec-AC rows terminal with evidence.

## Evidence contract

- Implementation: RED, GREEN and mutation logs under `docs/ai/tdd/release-promotion-followups/`, the reconciled AC Status and Test Plan tables, the spec-amend record, and measured suite runtimes.
- Validation: an independent re-run of each command, and an independent reproduction of the false `skipped` on the pre-change tree and of its absence after the change. One `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.
- Review: an AC walk over the inline review scope. Confirm that the `--confirm` path is unchanged, that the preview still writes nothing, and that the SPEC-0353 amendment matches the code.

### Evidence by strategy

| Strategy | Evidence this spec may demand |
|----------|-------------------------------|
| tdd | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the verification above; guard rows prove bite through mutation records |
