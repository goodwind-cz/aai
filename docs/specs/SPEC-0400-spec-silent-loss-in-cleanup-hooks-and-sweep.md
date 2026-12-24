---
id: spec-silent-loss-in-cleanup-hooks-and-sweep
type: spec
number: 400
status: done
frozen_sha256: 0908bd83d4996814b43e6f297823229c5d03938ac934a85366fbfd5390ac0536
mutation_gate: v1
ceremony_level: 2
user_visible: false
product_doc: skip — internal fix of three existing checks; the existing merge cleanup product doc is updated in place
links:
  requirement: silent-loss-in-cleanup-hooks-and-sweep
  intake: docs/issues/ISSUE-0171-silent-loss-in-cleanup-hooks-and-sweep.md
  rfc: null
  pr:
    - 773
  commits: []
---

# Merge cleanup, the hooks merge and the review-sweep check report a file they could not prove safe

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0171-silent-loss-in-cleanup-hooks-and-sweep.md` (id `silent-loss-in-cleanup-hooks-and-sweep`).
- Code: `.aai/scripts/merge-cleanup.mjs` (`worktreeVerdict`), new `.aai/scripts/lib/hidden-edits.mjs`, `.aai/scripts/lib/merge-hooks-json.mjs` (rule 3), `.aai/scripts/lib/pr-sweep.mjs` (`readGitBlob`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: `fu-merge-skip-worktree-hidden-edit`, `fu-hooks-merge-group-level-keys`, `fu-pr-sweep-missing-blob-absent` (all P2).

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-24; the owner approved these fixes in chat on 2026-12-24

### Will do
- Fix the three checks above, each with its regression test.

### Won't do
- Change what cleanup removes, what the hooks merge ships, or what the sweep check requires, in any other case.
- Recover data lost earlier, or clear skip-worktree flags in user checkouts.

### Behaviour changes
- Cleanup can stop with a named file where it removed the worktree before.
- An AAI update can report one more hook conflict instead of moving the hook.
- The review-sweep check can fail on a damaged or partial clone where it passed before.

## Implementation strategy

- Strategy: tdd
- Rationale: each defect reproduces deterministically in a disposable repository; every test is observed failing on origin/main before the fix counts.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree on branch `fix/silent-loss-in-cleanup-hooks-and-sweep`.
- User decision: worktree
- Base ref: main
- Inline review scope: `.aai/scripts/merge-cleanup.mjs`, `.aai/scripts/lib/hidden-edits.mjs`, `.aai/scripts/lib/merge-hooks-json.mjs`, `.aai/scripts/lib/pr-sweep.mjs`, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-merge-cleanup.sh`, `tests/skills/test-aai-sync-seed.sh`, `tests/skills/test-aai-merge-policy.sh`, `tests/skills/suite-map.yaml`, `CHANGELOG.md`, `docs/product/directed-merge-and-post-merge-cleanup.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (hidden edits, `lib/hidden-edits.mjs`, called by `worktreeVerdict`). `worktreeVerdict` runs in the plan, before the removal step and again as the last check before the removal; each run includes this check.

- Candidates: the paths `git ls-files -v` marks `S` (skip-worktree) or with a lowercase letter (assume-unchanged), in the ride worktree and in each of its initialized submodules.
- Comparison: the working copy against the index entry, by `git diff-files` over a private temporary index that holds the same entries without flags and without stat data. Git compares content through the path's own filters, the file mode as `core.fileMode` says, and the type. A marked submodule entry is compared by the submodule's HEAD commit. A marked file that is missing counts as a difference, except as below.
- Accepted without comparison: a skip-worktree path that is absent from disk while `core.sparseCheckout` is true. The flag does not tell a path the sparse patterns left out from a marked file someone deleted, so in a sparse checkout that deletion is not reported. A present file outside the sparse patterns is compared like any other marked file.
- Refusal: reason `worktree_dirty`, detail `<worktree>: <path>, <path> (differs from the index, hidden by skip-worktree or assume-unchanged)`; a submodule path carries the submodule prefix. A git or temporary-directory failure during the check is also refused as `worktree_dirty`, with the failed step named.
- The check writes only its temporary directory; the checkout's index and flags stay as they are.
- `merge-cleanup.mjs` stays within its line ceiling (1493, TEST-058).

D2 (hooks merge, rule 3). When a proven hook would move to another matcher group and it is the last entry of its group, the merge also compares every key of that group except `matcher` and `hooks` with the group of the last-shipped snapshot, by canonical JSON value. A key that the snapshot group does not have, or has with another value, makes the case a conflict: the group and its entry stay, the source's version is not added, and the `LEFT-AS-IS` line names the keys. A key the snapshot group has and the target group lacks is not a conflict, because the deletion loses nothing of it. A move that leaves other entries in the group deletes no group and is unchanged; so is an update inside the same matcher group.

D3 (`readGitBlob`). When `git show <ref>:<path>` exits non-zero, the reader asks `git ls-tree --full-tree <ref> -- <path>`. Exit 0 with no entry is "path not in this commit" and returns null. A listed entry, or a failing `ls-tree` (unknown ref, unreadable tree), rethrows the read error, and `isStaleHeadSafeDelta` answers false as for its other read errors. In a partial clone git fetches the missing blob during `git show`; the read fails only when that fetch fails.

Out of scope: the inline-branch gate of `merge-cleanup.mjs` (`syncGate`), which removes no worktree; `readAtBase` in `merge-policy.mjs`.

Companion obligations: `.aai/scripts/lib/hidden-edits.mjs` is a new vendored file and gets its `PROFILES.yaml` core entry and its suite-map row. No prompt bytes are added.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| AC-001 | Spec-AC-01 | `bash tests/skills/test-aai-merge-cleanup.sh TEST-7801`, `TEST-7802`, `TEST-7803` | Exit 0; TEST-7801, TEST-7802 and the edited-file arm of TEST-7803 fail on origin/main. |
| AC-002 | Spec-AC-02 | `bash tests/skills/test-aai-sync-seed.sh test_7804_hook_json_unshipped_group_key_blocks_emptying_move` | Exit 0; fails on origin/main. |
| AC-003 | Spec-AC-03 | `bash tests/skills/test-aai-merge-policy.sh test_7805_unreadable_record_blob_or_tree_denies` | Exit 0; fails on origin/main. |
| AC-004 | Spec-AC-04 | `bash tests/skills/test-aai-merge-cleanup.sh TEST-7806`; one full sweep | Exit 0; the RED logs of the three defects exist; the sweep passes. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a tracked file of the ride worktree or of one of its initialized submodules is marked skip-worktree or assume-unchanged and differs from the index as D1 compares it THEN cleanup SHALL keep the worktree with reason `worktree_dirty` naming the path, in the plan, in the removal step and in the last check before the removal; a marked file without a difference, and the absent files of a sparse checkout, SHALL NOT block. | done | TEST-7801, TEST-7802, TEST-7803 pass; docs/ai/reports/VALIDATION-20261224T0521Z-silent-loss-in-cleanup-hooks-and-sweep.md; docs/ai/tdd/silent-loss-in-cleanup-hooks-and-sweep/red-7801-ignorestat.log | — | |
| Spec-AC-02 | WHEN relocating a proven hook would empty a matcher group that has a key, other than `matcher` and `hooks`, which the last-shipped snapshot's group does not carry with the same value THEN the merge SHALL leave the group and its entry in place and report the conflict naming the key; otherwise the relocation SHALL work as before. | done | TEST-7804 passes; docs/ai/reports/VALIDATION-20261224T0521Z-silent-loss-in-cleanup-hooks-and-sweep.md | — | |
| Spec-AC-03 | WHEN the ledger entry exists in the commit's tree but its blob, or a tree on the way to it, cannot be read THEN `isStaleHeadSafeDelta` SHALL return false; WHEN the readable tree has no entry for the path THEN the record side SHALL still read as an empty ledger; a partial clone with a reachable remote SHALL answer as a full clone. | done | TEST-7805 passes; docs/ai/reports/VALIDATION-20261224T0521Z-silent-loss-in-cleanup-hooks-and-sweep.md | — | |
| Spec-AC-04 | Each of the three defects SHALL have a test that fails on origin/main and passes on this branch; the new module SHALL be listed in `PROFILES.yaml` and in the `aai-merge-cleanup` suite-map row; one full sweep SHALL pass. | done | TEST-7806 passes; full sweep test-20261224-042034 rc 0; docs/ai/reports/VALIDATION-20261224T0521Z-silent-loss-in-cleanup-hooks-and-sweep.md | — | |

## Implementation plan

Add the module and call it from `worktreeVerdict`; add the group-key proof to rule 3; replace the commit probe in `readGitBlob` with `ls-tree`; wire the suite map and profile; update the product doc and the changelog.

Seams: git index flags to the cleanup verdict (TEST-7801 to TEST-7803 run the real engine on disposable repositories), the merge library to the sync advisory (TEST-7804 arm a runs the real sync), and the object store to the sweep predicate (TEST-7805).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-7801 | Spec-AC-01 | integration | tests/skills/test-aai-merge-cleanup.sh | `bash tests/skills/test-aai-merge-cleanup.sh TEST-7801`: skip-worktree edit, assume-unchanged edit, the same edit with `core.ignoreStat` true, assume-unchanged deletion, mode change, submodule edit, and an edit beside a ledger tail each keep the worktree, name the path and leave every file as it was. | sed:s/\[Sa-z\] /[S] / in .aai/scripts/lib/hidden-edits.mjs ignores assume-unchanged | green |
| TEST-7802 | Spec-AC-01 | integration | tests/skills/test-aai-merge-cleanup.sh | `bash tests/skills/test-aai-merge-cleanup.sh TEST-7802`: an edit made after the first check stops the removal with exit 4; the re-run finishes once the edit is gone and the flag stays. | sed:s/const late = worktreeVerdict\(ctx, wt, \{ allowTails: false \}\);/const late = null;/ in .aai/scripts/merge-cleanup.mjs drops the last check | green |
| TEST-7803 | Spec-AC-01 | integration | tests/skills/test-aai-merge-cleanup.sh | `bash tests/skills/test-aai-merge-cleanup.sh TEST-7803`: marked files without a difference and a real sparse checkout are removed; an edited present file outside the cone keeps the worktree. | sed:s/=== 'true'/=== 'never'/ in .aai/scripts/lib/hidden-edits.mjs reads absent sparse files as deletions | green |
| TEST-7804 | Spec-AC-02 | integration | tests/skills/test-aai-sync-seed.sh | `bash tests/skills/test-aai-sync-seed.sh test_7804_hook_json_unshipped_group_key_blocks_emptying_move`: user key through the real sync, changed shipped key, unchanged shipped key, and a group with another entry. | sed:s/extra\.length > 0/extra.length > 99/ in .aai/scripts/lib/merge-hooks-json.mjs drops the group-key proof | green |
| TEST-7805 | Spec-AC-03 | integration | tests/skills/test-aai-merge-policy.sh | `bash tests/skills/test-aai-merge-policy.sh test_7805_unreadable_record_blob_or_tree_denies`: complete store, partial clone with and without its remote, missing blob, missing tree. | sed:s/if \(listed !== ''\) throw err;/if (listed === 'x') throw err;/ in .aai/scripts/lib/pr-sweep.mjs reads a listed but unreadable blob as absent | green |
| TEST-7806 | Spec-AC-04 | inspection | tests/skills/test-aai-merge-cleanup.sh | `bash tests/skills/test-aai-merge-cleanup.sh TEST-7806`: suite-map row and profile entry. | sed:s/lib\/hidden-edits\.mjs/lib\/hidden-gone.mjs/ in .aai/system/PROFILES.yaml drops the profile entry | green |

Material untested risk: an edit made between the last check and `git worktree remove` is not seen; that window existed before for visible edits. Checkouts on other file systems (Windows modes and links) are covered only by git's own comparison.

## Verification

- RED: each defect's test exits non-zero on origin/main with only the test files added. Logs under `docs/ai/tdd/silent-loss-in-cleanup-hooks-and-sweep/`.
- GREEN: every Test Plan command exits 0; the three suites pass whole.
- Selected suites plus CORE between rounds; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.

## Evidence contract

TDD: stored RED and GREEN logs per test, one mutation record per Test Plan row, one independent `VALIDATION-*.md` report, one code review over the inline review scope.
