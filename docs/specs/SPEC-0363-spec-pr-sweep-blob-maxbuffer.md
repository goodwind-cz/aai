---
id: spec-pr-sweep-blob-maxbuffer
type: spec
number: 363
status: done
mutation_gate: v1
frozen_sha256: 0044a16104c8b7898fe259c61b5f59faf8bacdee92e208aa6082b5e1be6b4aeb
ceremony_level: 1
links:
  requirement: pr-sweep-blob-maxbuffer
  intake: docs/issues/ISSUE-0150-pr-sweep-blob-maxbuffer.md
  rfc: null
  pr: []
  commits: []
---

# The merge gates read a ledger blob over 1 MiB in full, and a failed read never means an absent file

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0150-pr-sweep-blob-maxbuffer.md` (reproduced in this worktree on `0bcc21ef`).
- Code: `.aai/scripts/lib/pr-sweep.mjs` (`readGitBlob`, `isStaleHeadSafeDelta`), `.aai/scripts/merge-policy.mjs` (`readAtBase`, `getChangedFiles`).
- Sibling buffers: `.aai/scripts/suite-reuse.mjs` (`1 << 28`), `.aai/scripts/lib/check-binding.mjs` (64 MiB), `.aai/scripts/lib/docs-audit-core.mjs` (`1 << 30`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: `fu-pr-sweep-blob-maxbuffer` (P2). It is recorded on the branch of PR #654, not yet on main; `node .aai/scripts/follow-ups.mjs list` on main holds no other item on the merge-gate blob reads.

Ceremony justification: level 1. One surface, the git blob and name-list reads of two merge-gate modules; an explicit buffer plus one error-classification line per reader. No `protected_paths_l3` path changes: `hook-gate.mjs` imports `lib/pr-sweep.mjs` and needs no edit. Independent validation and one code review stay required.

## Implementation strategy

- Strategy: tdd
- Rationale: both defects reproduce deterministically on a scratch repository with a ledger over 1 MiB. TEST-6580 and TEST-6581 are written first and observed failing on the pre-change tree.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/pr-sweep-blob-maxbuffer` on branch `fix/pr-sweep-blob-maxbuffer`.
- User decision: undecided
- Base ref: main
- Inline review scope: `.aai/scripts/lib/pr-sweep.mjs`, `.aai/scripts/merge-policy.mjs`, `tests/skills/test-aai-merge-policy.sh`, `tests/skills/suite-map.yaml`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (buffer). One module constant per file, `GIT_READ_MAX_BUFFER = 1 << 28` (256 MiB). `readGitBlob` (`git show`) and the `git diff --name-only` read in `lib/pr-sweep.mjs`, and `readAtBase` (`git show`) and `getChangedFiles` (`git diff -z --name-only`) in `merge-policy.mjs`, pass it as `maxBuffer`.

D2 (a failed read is not an absent path). A `git show` that fails with an error code (`err.code` set: `ENOBUFS`, `ENOENT`, `ETIMEDOUT`) or without a numeric exit status is a read failure. The code check is required: when git exits before Node kills it on overflow, the error carries code `ENOBUFS` and status 0 (amended after review B-1 and validation B1, round 1). `readGitBlob` rethrows it, so `isStaleHeadSafeDelta` returns `false`. `readAtBase` throws it, so `merge-policy.mjs --check` denies with its existing `base_unavailable` reason. Only a git exit with a numeric status keeps today's classification (absent path, or bad ref). `readAtBase` also confirms the commit with `git cat-file -e <oid>^{commit}` before it returns null, as `readGitBlob` already does: git reports an unknown full 40-hex oid as a missing path, so without the check an unfetched base read as "no policy".

D3 (test seam). `isStaleHeadSafeDelta(repoRoot, recordHead, currentHead, opts)` and `readAtBase(root, oid, relPath, opts)` take an optional last argument `{ maxBuffer }`, defaulting to `GIT_READ_MAX_BUFFER`. Every production caller omits it. It exists so a test can force an overflow without a 256 MiB fixture.

D4 (suite wiring). `tests/skills/suite-map.yaml` row `aai-merge-policy` gains the glob `.aai/scripts/lib/pr-sweep.mjs`. Today no suite row names it.

D5 (changelog). One entry `## [unreleased] — fix: the merge gates read a ledger over 1 MiB instead of refusing every PR that carries its sweep record`.

Out of scope: `metrics-flush.mjs` `eventsAppendOnlyWarning` and `reconcile-telemetry.mjs` `headBlobOrNull` read a growing ledger with the default buffer and degrade silently. Neither is a merge gate. Follow-up `fu-ledger-show-default-maxbuffer` (P3) records them. `hook-gate.mjs`, `claude-hook-gate.sh` and `lane-gate.mjs` are not edited.

Companion obligations: none. No `.aai/*.prompt.md` bytes and no new `.aai/**` file.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Expected behavior: stale-head check reads a large ledger | Spec-AC-01 | `bash tests/skills/test-aai-merge-policy.sh test_6580_stale_head_reads_ledger_over_1mib` | Exit 0. An append to an EVENTS ledger over 1 MiB is safe; a rewrite that shrinks it below 1 MiB is not; a forced overflow is not. RED on the pre-change tree. |
| Expected behavior: base read returns a large ledger | Spec-AC-02 | `bash tests/skills/test-aai-merge-policy.sh test_6581_read_at_base_reads_ledger_over_1mib` | Exit 0. The full decisions ledger over 1 MiB is returned; a forced overflow throws; an absent path is still null and a bad commit still throws `base_unavailable`. RED on the pre-change tree. |
| Constraint: the suite runs when the reader changes; consumer-visible change recorded | Spec-AC-03 | `bash tests/skills/test-aai-merge-policy.sh test_6582_wiring_and_changelog` | Exit 0. The `aai-merge-policy` row names `lib/pr-sweep.mjs`, every git read in both readers carries the buffer constant, and the changelog heading exists once. RED on the pre-change tree. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `isStaleHeadSafeDelta` compares two commits whose only change is `docs/ai/EVENTS.jsonl` and the ledger at the record commit is over 1 MiB THEN it SHALL return true for a byte-exact append and false for a rewrite that leaves the ledger under 1 MiB, AND with `{ maxBuffer: 1024 }` over an append to a 4 KiB ledger it SHALL return false. | done | docs/ai/reports/VALIDATION-20261210T111700Z-pr-sweep-blob-maxbuffer.md, docs/ai/tdd/pr-sweep-blob-maxbuffer/red-6580.log, docs/ai/tdd/pr-sweep-blob-maxbuffer/green-6580.log, docs/ai/tdd/pr-sweep-blob-maxbuffer/red-r2-6580.log, docs/ai/tdd/pr-sweep-blob-maxbuffer/green-r2-6580-1.log, docs/ai/tdd/spec-pr-sweep-blob-maxbuffer/mutation-TEST-6580.txt, docs/ai/tdd/pr-sweep-blob-maxbuffer/live-after.log | — | |
| Spec-AC-02 | WHEN `readAtBase` reads `docs/ai/decisions.jsonl` over 1 MiB at a commit THEN it SHALL return the full content, AND with `{ maxBuffer: 1024 }` over a 4 KiB file it SHALL throw, AND it SHALL still return null for a path absent at the commit and throw code `base_unavailable` for an unknown commit. | done | docs/ai/reports/VALIDATION-20261210T111700Z-pr-sweep-blob-maxbuffer.md, docs/ai/tdd/pr-sweep-blob-maxbuffer/red-6581.log, docs/ai/tdd/pr-sweep-blob-maxbuffer/green-6581.log, docs/ai/tdd/pr-sweep-blob-maxbuffer/red-r2-6581.log, docs/ai/tdd/pr-sweep-blob-maxbuffer/green-r2-6581-1.log, docs/ai/tdd/spec-pr-sweep-blob-maxbuffer/mutation-TEST-6581.txt, docs/ai/tdd/pr-sweep-blob-maxbuffer/live-after.log | — | |
| Spec-AC-03 | `tests/skills/suite-map.yaml` row `aai-merge-policy` SHALL list `.aai/scripts/lib/pr-sweep.mjs`; each `execFileSync('git', ...)` call in `readGitBlob`, `isStaleHeadSafeDelta`, `readAtBase` and `getChangedFiles` that captures stdout SHALL pass a `maxBuffer`; AND `CHANGELOG.md` SHALL contain exactly one line `## [unreleased] — fix: the merge gates read a ledger over 1 MiB instead of refusing every PR that carries its sweep record`, or after a release rollup the same title under its dated heading. | done | docs/ai/reports/VALIDATION-20261210T111700Z-pr-sweep-blob-maxbuffer.md, docs/ai/tdd/pr-sweep-blob-maxbuffer/red-6582.log, docs/ai/tdd/pr-sweep-blob-maxbuffer/green-6582.log, docs/ai/tdd/pr-sweep-blob-maxbuffer/green-r2-6582-1.log, docs/ai/tdd/spec-pr-sweep-blob-maxbuffer/mutation-TEST-6582.txt | — | One-world: accepts the rolled form. |

## Implementation plan

Add the constant, pass it in the four reads, classify a status-less failure as a read failure in both catch blocks, add the optional `opts` argument, wire the suite row, write the changelog entry.

Test design: each test builds a scratch repository with `new_repo`, writes a ledger of the stated size with `node -e` (lines of fixed width), commits, and calls the exported function through `node --input-type=module -e` with the real module path. Sizes: "over 1 MiB" is 1,200,000 bytes; "under 1 MiB" is 4 KiB.

Seams: the real git blob read to the prefix predicate (TEST-6580), the real git blob read to the policy validator's input (TEST-6581), and the changed module to suite selection (TEST-6582). The `lane-gate.mjs --sweep-check` and `hook-gate.mjs` consumers call `isStaleHeadSafeDelta` unchanged; their existing suites cover the call.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6580 | Spec-AC-01 | integration | tests/skills/test-aai-merge-policy.sh | `bash tests/skills/test-aai-merge-policy.sh test_6580_stale_head_reads_ledger_over_1mib`: append over 1 MiB true; shrink to 4 KiB false; forced overflow (60 calls) false. RED pre-change: the append reads false and the shrink reads true. | sed:s/if \(err\?\.code .. typeof err\?\.status !== 'number'\) throw err; \/\/ pr-sweep/if (typeof err?.status !== 'number') throw err; \/\/ pr-sweep/ in .aai/scripts/lib/pr-sweep.mjs reads an overflow that carries status 0 as an absent ledger | green |
| TEST-6581 | Spec-AC-02 | integration | tests/skills/test-aai-merge-policy.sh | `bash tests/skills/test-aai-merge-policy.sh test_6581_read_at_base_reads_ledger_over_1mib`: full content over 1 MiB; forced overflow (60 calls) throws every time; absent path null; unknown commit throws `base_unavailable`. RED pre-change: null over 1 MiB. | sed:s/if \(err\?\.code .. typeof err\?\.status !== 'number'\) throw err; \/\/ merge-policy/if (typeof err?.status !== 'number') throw err; \/\/ merge-policy/ in .aai/scripts/merge-policy.mjs reads an overflow that carries status 0 as an absent file | green |
| TEST-6582 | Spec-AC-03 | inspection | tests/skills/test-aai-merge-policy.sh | `bash tests/skills/test-aai-merge-policy.sh test_6582_wiring_and_changelog`: suite row, buffer in each read, one changelog heading. RED pre-change: no row entry, no buffer, no heading. | sed:s/instead of refusing every PR that carries its sweep record/instead of refusing PRs/ in CHANGELOG.md breaks the heading | green |

Material untested risk: a blob over 256 MiB still fails, and now fails closed. The live ledgers are under 3 MiB.

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree. Logs go under `docs/ai/tdd/pr-sweep-blob-maxbuffer/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-merge-policy.sh` passes whole.
- The intake reproductions on the live repository: `isStaleHeadSafeDelta(repo, '773e68de', 'ce743f22')` returns true, and `readAtBase(repo, 'origin/main', 'docs/ai/decisions.jsonl')` returns the full ledger.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/pr-sweep-blob-maxbuffer/`, the before and after live reproductions, one independent `VALIDATION-*.md` report, and one code review over the inline review scope that confirms no failed read becomes an allow.
