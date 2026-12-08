---
id: spec-detached-proof-uninitialized-gitlink
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: 22787e65091c91e4d0c02260593fe8d3d1bba91f8f3ad975ec69c4dfb14b9ffd
ceremony_level: 2
links:
  requirement: detached-proof-uninitialized-gitlink
  intake: docs/issues/ISSUE-DRAFT-detached-proof-uninitialized-gitlink.md
  rfc: null
  pr: []
  commits: []
---

# Detached validation proof accepts clean, uninitialized Git submodules

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-DRAFT-detached-proof-uninitialized-gitlink.md` (GitHub issue #634, `aai-friction`, v2026.12.06).
- Prior art: `docs/specs/SPEC-0327-spec-codex-ship-operator-experience.md` (CHANGE-0274, Spec-AC-06, the detached proof handoff and TEST-5109).
- Code: `.aai/scripts/check-role-output.mjs` `verifyValidationProof` and `readProofInput`.
- Protocol consumer: `.aai/SUBAGENT_PROTOCOL.md` merge protocol (detached full-sweep Validation PASS runs the checker with `--proof-root`, `--proof-head`, `--proof-base`); its text does not enumerate input kinds and does not change.
- Technology contract: `docs/TECHNOLOGY.md`.
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` shows `fu-role-output-import-closure` on the same file, but its subject is the header's trust-boundary claim about the import closure, which this scope does not touch; the `merge-cleanup-submodule-worktree` items concern merge-cleanup, not the proof checker.

## Implementation strategy

- Strategy: tdd
- Rationale: this is a bug fix inside an integrity gate whose job is to refuse. The acceptance case is observable through the real checker against two real Git checkouts and fails today with `unsupported proof input: vendor/sub`, so it is observed RED on the pre-change tree before the production edit. Every refusal row is a guard row: it is already green before the change (today every gitlink refuses), so its proof of bite is its recorded mutation, not a pre-change RED. No intake-sourced strategy choice exists in STATE.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in the dedicated worktree `fix/detached-proof-gitlink`; a nested worktree adds no isolation. Fixture experiments live under the dispatch scratch path only.
- User decision: undecided
- Base ref: main
- Worktree branch/path: `fix/detached-proof-gitlink` at `/Users/ales/Projects/aai-worktrees/detached-proof-gitlink`.
- Inline review scope: `.aai/scripts/check-role-output.mjs`, `tests/skills/test-aai-role-output.sh`, `CHANGELOG.md`, `docs/issues/ISSUE-DRAFT-detached-proof-uninitialized-gitlink.md`, `docs/specs/SPEC-DRAFT-detached-proof-uninitialized-gitlink.md`, against main.
- Code review required: true

Ceremony level 2: `.aai/scripts/check-role-output.mjs` is not in `protected_paths_l3` (docs/ai/docs-audit.yaml), but the change alters what an integrity gate admits, so the full pipeline (full independent validation and review) applies rather than L1.

## Scope

In `verifyValidationProof`, read each checkout's index once with `git ls-files --stage -z` (one subprocess per checkout, not per path). A path is a gitlink input when either checkout's index has any entry with mode `160000` at that path. For a gitlink input the checker accepts the path only when ALL of the following hold, and otherwise throws an `E-VALIDATION-PROOF` error that names the path:

1. In each checkout the path has exactly one index entry, at stage 0, with mode `160000`.
2. The two stage-0 object ids are byte-identical.
3. In each checkout `lstat` reports an ordinary directory (not a symlink, not a regular file, present).
4. In each checkout that directory has no entries at all (including dotfiles such as `.git`).

Every non-gitlink input keeps today's exact comparison through `readProofInput` (regular files by executable bit and bytes, symlinks by target bytes; a directory at a non-gitlink path still refuses with `unsupported proof input`). Nothing else in the proof handoff changes: the clean-status check, the hidden-index-flag check, the ledger-prefix check, the input-set equality, and the report binding keep their current order and text.

Out of scope: initialized submodules (a populated gitlink directory stays refused; accepting one would need a recursive identity check), changes to `.aai/SUBAGENT_PROTOCOL.md` or any prompt, and the ordinary (non-proof) checker path.

Add one `CHANGELOG.md` entry under its own heading `## [unreleased] — fix: detached validation proof accepts clean, uninitialized submodules`, describing the accepted shape and that every other shape still refuses.

Companion obligations: none (no prompt-corpus bytes, no new `.aai/**` file).

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Expected behavior bullet 1 (accept matching empty gitlinks) | Spec-AC-01 | `bash tests/skills/test-aai-role-output.sh TEST-5440` | Checker with proof args exits 0 on the TEST-5109 handoff fixture plus a stage-0 gitlink `vendor/sub` with the same pin and an empty directory in both checkouts; RED log on the pre-change tree shows exit 1 and `unsupported proof input: vendor/sub`. |
| Expected behavior bullet 3 (mismatching pin) | Spec-AC-02 | `bash tests/skills/test-aai-role-output.sh TEST-5441` | Publication index pin rewritten to another 40-hex id while both directories stay empty: exit 1, output contains `E-VALIDATION-PROOF` and `vendor/sub`. |
| Expected behavior bullet 3 (non-empty either side) plus intake risk on Git-hidden content | Spec-AC-03 | `bash tests/skills/test-aai-role-output.sh TEST-5442` | A file inside the proof gitlink directory (premise asserted: proof `git status --porcelain --untracked-files=all --ignore-submodules=none` prints nothing) and, separately, a `.git` file inside the publication gitlink directory: each exits 1 with `E-VALIDATION-PROOF` and `vendor/sub`. |
| Expected behavior bullet 3 (wrong shape or no single stage-0 entry) | Spec-AC-04 | `bash tests/skills/test-aai-role-output.sh TEST-5443` | In publication: path is a symlink to an empty directory, a regular file, missing, or carries unmerged stage-1 and stage-2 gitlink entries; each exits 1 with `E-VALIDATION-PROOF` and `vendor/sub`. |
| Expected behavior bullet 2 (all other inputs unchanged) | Spec-AC-05 | `bash tests/skills/test-aai-role-output.sh` | Whole suite exits 0, including every TEST-5109 assertion unchanged. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN both checkouts hold exactly one stage-0 mode-160000 entry at a path with identical object ids and that path is an empty ordinary directory in both, the checker run from publication with `--proof-root`, `--proof-head` and `--proof-base` SHALL exit 0 on the otherwise valid TEST-5109 handoff fixture. | done | docs/ai/tdd/detached-proof-uninitialized-gitlink/red-20261208T204800Z.log, docs/ai/tdd/detached-proof-uninitialized-gitlink/green-20261208T204900Z.log, docs/ai/tdd/spec-detached-proof-uninitialized-gitlink/mutation-TEST-5440.txt | — | RED first on the pre-change tree. |
| Spec-AC-02 | WHEN the stage-0 gitlink object ids of the two checkouts differ at a path, the checker SHALL exit 1 with `E-VALIDATION-PROOF` naming that path, even though both directories are empty. | done | docs/ai/tdd/detached-proof-uninitialized-gitlink/green-20261208T204900Z.log, docs/ai/tdd/spec-detached-proof-uninitialized-gitlink/mutation-TEST-5441.txt | — | Mismatch is written into the publication index only. |
| Spec-AC-03 | WHEN a gitlink directory holds any entry in either checkout, the checker SHALL exit 1 with `E-VALIDATION-PROOF` naming the path, including when Git status reports the proof clean. | done | docs/ai/tdd/detached-proof-uninitialized-gitlink/green-20261208T204900Z.log, docs/ai/tdd/spec-detached-proof-uninitialized-gitlink/mutation-TEST-5442.txt | — | Git hides content inside an uninitialized gitlink directory, so this check is the only guard. |
| Spec-AC-04 | WHEN the publication path at a gitlink input is a symlink, a regular file, or missing, or has no single stage-0 gitlink entry, the checker SHALL exit 1 with `E-VALIDATION-PROOF` naming the path. | done | docs/ai/tdd/detached-proof-uninitialized-gitlink/green-20261208T204900Z.log, docs/ai/tdd/spec-detached-proof-uninitialized-gitlink/mutation-TEST-5443.txt | — | Symlink variant is skipped where `OS` is `Windows_NT`. |
| Spec-AC-05 | WHEN no gitlink is involved, the proof handoff SHALL behave exactly as before: the full `tests/skills/test-aai-role-output.sh` suite, including all TEST-5109 assertions, SHALL exit 0. | done | docs/ai/tdd/detached-proof-uninitialized-gitlink/green-20261208T204900Z.log, docs/ai/tdd/spec-detached-proof-uninitialized-gitlink/mutation-TEST-5109.txt | — | Regression row. |

## Implementation plan

Components: `.aai/scripts/check-role-output.mjs` only, plus tests and the changelog entry.

Data flow: after the input-set equality (unchanged) and before `readProofInput`, build a per-checkout map from path to its index entries (mode, object id, stage) by parsing `git ls-files --stage -z` records of the form `<mode> <oid> <stage>TAB<path>`. In the existing comparison loop, branch on "any mode-160000 entry for this path on either side": apply the four conditions in Scope, otherwise fall through to `readProofInput` unchanged. Use `lstatSync` for the shape and `readdirSync` for emptiness; never follow a symlink for the shape decision. Errors use the existing thrown-`Error` path so the caller reports `E-VALIDATION-PROOF`.

Binding source fragments (the Test Plan mutations match them verbatim):
- a module constant `const GITLINK_MODE = '160000';`, and gitlink detection compares index modes against `GITLINK_MODE` only;
- the shape test is written `stat.isDirectory() && !stat.isSymbolicLink()` on the `lstatSync` result named `stat`, and a missing path (`ENOENT`) is rethrown as a refusal that names the path;
- the emptiness test is written `readdirSync(file).length === 0`, where `file` is the joined absolute path of the gitlink input;
- the per-side stage-0 object ids are named `testedPin` (proof) and `candidatePin` (publication) and compared with `testedPin !== candidatePin`.

Edge cases decided here:
- A path listed twice by `ls-files --cached` (unmerged stages) is already deduplicated by the input `Set`; the stage map, not the set, decides condition 1.
- An unmerged or missing gitlink in the proof is already refused by the proof clean-status check (` D` and `U` lines); the new conditions still apply on both sides so publication-side shapes are covered.
- A gitlink on one side and a regular-file entry on the other is a gitlink input and fails condition 1.
- Windows: a gitlink directory is a directory on every platform; no platform branch is added.

Test fixture: extract the TEST-5109 candidate/proof construction into a reusable helper (or parametrize it) so TEST-5440..5443 add `git update-index --add --cacheinfo 160000,<40-hex>,vendor/sub` and `mkdir -p vendor/sub` in the candidate before the base commit; the clone then creates the same empty directory in the proof. TEST-5109's assertions and messages stay byte-identical. Wire every new function into `main()` and add `TEST-5440`..`TEST-5443` selector aliases next to the existing `TEST-5109` alias. Each variant restores the fixture before the next one (copy from the other side or recreate the directory; never a restoring Git command on the shipping tree).

Seams:
- Git index written by `git update-index` and `git clone` (producer) to the checker's stage reader (consumer): every new test uses real Git checkouts and the real checker CLI, no mocks.
- Proof clean-status check to the new emptiness check: TEST-5442 first asserts that Git status hides the planted file, then that the checker refuses, so the test fails if either side of that hand-off changes.
- Checker exit code to the orchestrator merge protocol in `.aai/SUBAGENT_PROTOCOL.md` (a nonzero result stops the merge): unchanged contract; no automated test drives the orchestrator itself, recorded as residual risk below.

## Test Plan

Every row names a directly executable command. Run suites with `env -u AAI_ROLE`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-5440 | Spec-AC-01 | integration | tests/skills/test-aai-role-output.sh | `bash tests/skills/test-aai-role-output.sh TEST-5440`; handoff fixture plus stage-0 gitlink `vendor/sub`, same pin, empty directory both sides; checker with proof args exits 0 and publication status is unchanged. RED on the pre-change tree: exit 1 with `unsupported proof input: vendor/sub`. | sed:s/const GITLINK_MODE = '160000'/const GITLINK_MODE = '160001'/ in check-role-output.mjs stops detecting the gitlink, so the path falls back to readProofInput and refuses | green |
| TEST-5441 | Spec-AC-02 | integration | tests/skills/test-aai-role-output.sh | `bash tests/skills/test-aai-role-output.sh TEST-5441`; publication index pin replaced with a different 40-hex id, both directories empty; exit 1 with `E-VALIDATION-PROOF` and `vendor/sub`. | sed:s/testedPin !== candidatePin/false/ in check-role-output.mjs accepts mismatching pins | green |
| TEST-5442 | Spec-AC-03 | integration | tests/skills/test-aai-role-output.sh | `bash tests/skills/test-aai-role-output.sh TEST-5442`; (a) a regular file inside the proof gitlink directory, with the premise that proof Git status prints nothing asserted first; (b) a `.git` file inside the publication gitlink directory; each exits 1 with `E-VALIDATION-PROOF` and `vendor/sub`. | sed:s/readdirSync\(file\)\.length === 0/true/ in check-role-output.mjs accepts populated gitlink directories | green |
| TEST-5443 | Spec-AC-04 | integration | tests/skills/test-aai-role-output.sh | `bash tests/skills/test-aai-role-output.sh TEST-5443`; publication variants: symlink to an empty directory (skipped where `OS` is `Windows_NT`), regular file, missing path, unmerged stage-1 and stage-2 gitlink entries written with `git update-index --index-info`; each exits 1 with `E-VALIDATION-PROOF` and `vendor/sub`. | sed:s/stat\.isDirectory\(\) && !stat\.isSymbolicLink\(\)/true/ in check-role-output.mjs accepts the symlink to an empty directory | green |
| TEST-5109 | Spec-AC-05 | integration | tests/skills/test-aai-role-output.sh | `bash tests/skills/test-aai-role-output.sh`; whole suite exits 0 with every existing TEST-5109 assertion unchanged (stale suite bytes, hidden index flags, hidden mode drift, report and evidence binding, ledger prefix, exact sweep, moved HEAD). | sed:s/!tested\.bytes\.equals\(candidate\.bytes\)/false/ in check-role-output.mjs accepts the stale publication suite | green |

Mutation cells for TEST-5440..5443 target code that does not exist yet, so the Implementation plan fixes the exact source fragments they match (`const GITLINK_MODE = '160000'`, `testedPin !== candidatePin`, `readdirSync(file).length === 0`, `stat.isDirectory() && !stat.isSymbolicLink()`). Implementation writes those fragments verbatim, runs each declared `--sed` through `mutation-run.mjs` with the row's `test_*` function as selector, and stores the records under `docs/ai/tdd/spec-detached-proof-uninitialized-gitlink/`. If a fragment must change, amend the spec before recording; never record a different sed than the one declared.

Coverage reasoning: one representative per refusal class (pin, content on each side, each wrong shape, non-stage-0 index state). A proof-side wrong shape (missing, unmerged) is already refused by the unchanged proof clean-status check, so those variants are exercised on the publication side where only the new conditions can refuse. Data-loss direction: the only harmful outcome is a false accept; every refusal row targets one.

Residual risks:
- The orchestrator's merge step that consumes the checker exit code is not driven by a test; its contract (nonzero stops the merge) is unchanged.
- The symlink variant does not run on native Windows (Git Bash `ln -s` does not create a real symlink by default); the shape condition is platform-independent code.
- Initialized submodules remain refused by design; a downstream project that initializes submodules in the proof checkout still needs a non-detached validation.

## Verification

- RED: on the pre-change tree, `env -u AAI_ROLE bash tests/skills/test-aai-role-output.sh TEST-5440` exits nonzero with `unsupported proof input: vendor/sub`; log stored under `docs/ai/tdd/detached-proof-uninitialized-gitlink/`.
- GREEN: each of `TEST-5440`, `TEST-5441`, `TEST-5442`, `TEST-5443` run by selector exits 0; then the whole suite `env -u AAI_ROLE bash tests/skills/test-aai-role-output.sh` exits 0.
- Mutation: one `node .aai/scripts/mutation-run.mjs` record per Test Plan row with verdict RED; `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- Changelog: `grep -c '^## \[unreleased\] — fix: detached validation proof accepts clean, uninitialized submodules$' CHANGELOG.md` prints 1.
- Spec: `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- PASS criteria: all TEST rows green with RED or mutation evidence, all Spec-AC rows in a terminal status with evidence.

## Evidence contract

- Implementation: RED log for TEST-5440 and GREEN logs for all rows under `docs/ai/tdd/detached-proof-uninitialized-gitlink/`, mutation records under `docs/ai/tdd/spec-detached-proof-uninitialized-gitlink/`, the changed file list, and reconciled AC Status and Test Plan tables.
- Validation: independent re-run of the whole suite plus each selector; an independent probe that a populated gitlink directory hidden from Git status still refuses; one `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.
- Review: AC walk over the inline review scope; confirm every non-gitlink path still goes through `readProofInput` unchanged and that no new code path can accept a path without all four conditions.

### Evidence by strategy

| Strategy | Evidence this spec may demand |
|----------|-------------------------------|
| tdd | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the verification above; guard rows prove bite through mutation records |
