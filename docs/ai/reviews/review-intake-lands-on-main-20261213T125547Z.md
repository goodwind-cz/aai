# Code review — intake-lands-on-main (round 3, fresh reviewer)

```yaml
review:
  scope: "git diff $(git merge-base HEAD origin/main) (015e130a) + untracked files, limited to STATE code_review.scope (20 paths)"
  spec: docs/specs/SPEC-0377-spec-intake-lands-on-main.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs autoMerge()+main tail; platform-adapter.mjs prAutoMerge; TEST-7330 green (this run)" }
      - { ac: Spec-AC-02, call: compliant, citation: "intake-doc-submit.mjs `outside` + verbatim D2 line; TEST-7331 incl. FILES_MODE companions/absent green; round-2 S1 repro now KILLED" }
      - { ac: Spec-AC-03, call: compliant, citation: "autoMerge host-refusal and azure branches, process.exitCode = 4; TEST-7332 + TEST-006 azure arm green" }
      - { ac: Spec-AC-04, call: compliant, citation: "catch block `if (pendingId) markPending(...)`; TEST-7333 (auth, missing gh) green" }
      - { ac: Spec-AC-05, call: compliant, citation: "`if (local) {` before any platform/network call; TEST-7334 green (no host log, no fetch/push/ls-remote)" }
      - { ac: Spec-AC-06, call: compliant, citation: "`clearPending(cwd, identity.id);` on enabled; TEST-7335 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "lib/stranded-intakes.mjs scanStranded/pendingMarkers (loadOrDegrade, torn marker row); TEST-7336 green" }
      - { ac: Spec-AC-08, call: compliant, citation: "state filter line; intake-stranded.mjs two-query pullRequests(); TEST-7338, TEST-7339 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "docs-audit.mjs full-mode-only scan, summary line + section, try/catch; TEST-7340 incl. torn-marker-alone green" }
      - { ac: Spec-AC-10, call: compliant, citation: "SKILL_INTAKE STEP 2.4/2.6/2.65, INTAKE_COMMON, AGENTS exception, product doc, CHANGELOG heading line 33, PROFILES, suite-map; TEST-7341 + TEST-001 green" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Real GitHub `gh pr merge --auto --squash --match-head-commit` behaviour (immediately-mergeable PR, no required checks, allow_auto_merge off on this repo)", closes_with: "first real default submission after merge (spec residual risk 1/2)" }
    - { claim: "gh pr view --json files completeness on a real host (file list truncation)", closes_with: "not exploitable here: the git-side guardIntake checks the same head and --match-head-commit pins it; a real submission log would close it" }
    - { claim: "aai-live exit-4 handling in live-project-submit.mjs", closes_with: "a test (already filed as fu-live-exit4-handling-untested)" }
  overall: pass
```

security_relevant: true

## Scope and spec

- Worktree `/Users/ales/Projects/aai-worktrees/intake-lands-on-main`, branch `change/intake-lands-on-main`, base `git merge-base HEAD origin/main` = `015e130a`. Diff = cherry-picked intake commit `182ae58f` + uncommitted tree + untracked files, reviewed over the 20 paths of `code_review.scope`.
- Spec: `docs/specs/SPEC-0377-spec-intake-lands-on-main.md` (frozen, Amendments for B1 and S1 read).
- Dispatch prompt did not pre-rate or scope-exclude findings; it asked to confirm B1/S1 and review the whole scope fresh. No coaching recorded.

## Prior findings

- **B1 (round 1, torn/hand-rolled pending marker): resolved.** `markPending` writes with `runtime-file.mjs atomicWrite` (temp `<file>.tmp.<pid>.<seq>` never matches the `.json` filter); `pendingMarkers` reads with `loadOrDegrade` and reports a damaged marker as a `pending` row named by its stem (`stranded-intakes.mjs:62-69`). Pinned by TEST-7336 (torn.json row) and TEST-7340 (torn marker alone reaches the docs-audit section).
- **S1 (round 2, missing-intake arm untested): resolved.** TEST-7331 now runs `FILES_MODE=companions` and `FILES_MODE=absent`. The round-2 repro `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/review2-ilom/repro-ac02-missing-intake-untested.sh` now prints `KILLED`, rc 0.

## Evidence run this round

- `env -u AAI_ROLE bash tests/skills/test-aai-intake-doc-pr.sh` (foreground): every selector test_7330..test_7341 passed, then the remaining SPEC-0344 file 20/20 pass (~2m09s).
- S1 repro: KILLED.
- `scanStranded` against this clone (16 origin refs): 0.18 s, 3 rows, no notes, so the docs-audit cost is negligible here.

## Code quality

No BLOCKING and no new NON-BLOCKING findings. Checked and found sound:
- Host-side guard fails closed: an unreadable/failed `prView`, missing `files`, an entry without `path`, or a list without the numbered intake all refuse (exit 4, no merge call). `--admin` is never passed; `--match-head-commit` pins the head that `guardIntake` checked.
- `--recover` never sets `pendingId` and returns before `autoMerge`, so it stays read-only (D3).
- `--local` returns before `resolvePlatform`/auth/fetch; the marker is still written.
- docs-audit: scan only in full unscoped mode, wrapped in try/catch, nothing printed when nothing is stranded; `scanStranded` itself never throws on non-git/no-main trees (gitRead returns null, notes only).
- Detector is read-only (`symbolic-ref`, `rev-parse`, `ls-tree`, `for-each-ref`, `diff`, file reads, optional `gh pr list`).

INFO (no gate, no disposition needed):
- A marker left by an exit-3/4 run is never removed once the intake later lands by a human merge; it is filtered by `onMain` so it does not show. It would only resurface if main later moves the intake out of the type directory (for example a docs-canon archive). That fits the existing `fu-stranded-intake-acknowledge` follow-up.
- An id added on two origin branches yields two `branch` rows. The D7 text "one row per id and source" reads as per-location here; harmless.

## Warning dispositions (H6)

No open WARNINGs this round. The earlier non-blocking items are already recorded as follow-ups: fu-stranded-intake-acknowledge, fu-live-recover-hides-no-automerge, fu-live-stranded-intakes-panel, fu-live-exit4-handling-untested, fu-nlb-stranded-section-report-only (all open, P3, ref intake-lands-on-main).

## Next steps

Code review PASS. Proceed to PR per SKILL_PR (the scope still needs committing; note `docs/ai/reports/*` are gitignored and must not be force-added).
