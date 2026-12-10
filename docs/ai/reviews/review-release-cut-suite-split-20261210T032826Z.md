# Code Review — release-cut-suite-split

```yaml
review:
  scope: "uncommitted diff against origin/main c7d2736e (git diff origin/main + intent-to-add/untracked): tests/skills/test-aai-release-cut.sh, tests/skills/test-aai-release-finish.sh, tests/skills/suite-map.yaml, tests/skills/suite-weights.tsv, tests/skills/lib/cd-subshell-leak-baseline.tsv, tests/skills/test-aai-hygiene-pack.sh, tests/skills/test-aai-suite-select.sh, docs/issues/ISSUE-0147-release-cut-suite-split.md, docs/specs/SPEC-0359-spec-release-cut-suite-split.md"
  spec: docs/specs/SPEC-0359-spec-release-cut-suite-split.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: "TEST-6480 in docs/ai/reports/VALIDATION-20261210T032312Z-release-cut-suite-split.md (cut 292 s, finish 234 s, both <= 400 s); not re-timed by the reviewer" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "TEST-6481 tests/skills/test-aai-release-cut.sh:909-967 rc 0 (reviewer run); reviewer's independent body diff: all 17 moved functions and run_ar_tests byte-identical to origin/main; pinned list = 55 origin/main defs + 2 guards" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "TEST-6482 tests/skills/test-aai-release-finish.sh:116-139 rc 0; test_090 rc 0 (pin 149); TEST-4037 rc 0; TEST-3475 rc 0; TEST-3533 rc 0; TEST-4039 bound recomputed by reviewer: all-suites w2=1190 + 300 = 1490 <= 1500" }
      - { ac: Spec-AC-04, call: cannot-verify,
          citation: "TEST-6483 needs the PR head CI job 'release dry-run (complete tracked changelog readers)'; no PR exists yet" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/suite-map.yaml, line: 1317,
          issue: "aai-release-finish globs omit inputs that the moved TEST-6457 reads: .aai/scripts/aai-release.sh, .aai/scripts/aai-release.ps1, .aai/system/PROFILES.yaml (all three were in the aai-release-cut row that used to run TEST-6457)",
          failure_scenario: "a PR that only adds a promotion flag to aai-release.sh (the exact regression TEST-6457 guards) or drops the release-promotion.mjs line from PROFILES.yaml selects aai-release-cut but not aai-release-finish, so TEST-6457 does not run in selected-mode PR CI; caught only by the push-to-main/nightly full run. Repro: /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/reviewer/repro-finish-selection-gap.sh prints GAP for all three paths" }
      - { rank: NON-BLOCKING, file: tests/skills/suite-weights.tsv, line: 287,
          issue: "the fallback weight 512 for aai-release-finish is added while aai-release-cut keeps 353 measured on the whole pre-split suite, so the split suite is modelled at 865 against a real ~526; the TEST-4039 modelled headroom drops from 74 s (w2 1126) to 10 s (w2 1190, bound 1500)",
          failure_scenario: "any weight growth of about 20 s on the larger shard, or the next new suite at fallback weight, fails TEST-4039 (or forces a timeout-minutes raise) on an unrelated PR; re-measuring both rows after the first hosted runs restores the margin" }
  cannot_verify:
    - { claim: "Both halves stay under the 900 s per-reader bound on hosted CI (the whole suite ranged 341-601 s on main and hit 900 s on PR runs; release-cut half is ~55 %)",
        closes_with: "release-dry-run job log at the PR head showing no reader timeout (TEST-6483), ideally on more than one attempt" }
    - { claim: "Hosted CI pass of the new suite and of the selected shards with the new weight row",
        closes_with: "gh pr checks <pr> green at the PR head" }
    - { claim: "Spec-AC-01 wall times (292 s / 234 s) — taken from the validation report, not re-measured in this review",
        closes_with: "docs/ai/validation/release-cut-suite-split/test-6480-timing.log already cited by validation" }
  overall: pass
```

security_relevant: false

## Scope and method

Reviewed the uncommitted diff of branch `fix/split-release-cut-suite` against `origin/main` (`c7d2736e`), in tree `/Users/ales/Projects/aai-worktrees/split-release-cut-suite`, HEAD == origin/main. Ledger lines (EVENTS, decisions, test-runs) were read for the amendment record only. The dispatch named topics "worth independent judgement" without asserting conclusions; no coaching recorded. Full scope reviewed.

## AC table walk

- **Spec-AC-01 — compliant.** Validation report records cut 292 s and finish 234 s, each <= 400 s. Not re-timed here (listed under cannot_verify as reviewer-unverified).
- **Spec-AC-02 — compliant.** Reviewer ran `bash tests/skills/test-aai-release-cut.sh test_6481_split_partition` (rc 0). Independently: extracted each of the 17 moved functions plus `run_ar_tests` from `git show origin/main:tests/skills/test-aai-release-cut.sh` and from the new file and compared hashes — all identical. `diff` of origin/main's 55 `test_*` definitions against `SPLIT_CASES` shows only the two new guards added. The forward (`declare -F "$1"` then `exec bash .../test-aai-release-finish.sh "$@"`) sits after all definitions, is bash 3.2 safe, and an undefined name still fails (127 from the finish suite; it has no reverse forward, so no loop).
- **Spec-AC-03 — compliant.** Ran TEST-6482, test_090, TEST-4037, TEST-3475, TEST-3533: all rc 0. TEST-4039 run as a single case fails with `/t4039-all.txt: Read-only file system` because `test-aai-suite-select.sh`'s single-case selector never calls setup (pre-existing; this diff does not touch it; the full suite run in validation passed it). Reviewer recomputed the TEST-4039 arithmetic directly: all-suites plan w2=1190, bound 25 min = 1500 s, 1190 + 300 = 1490 holds. On origin/main weights it was w2=1126. `release-dry-run.mjs discover()` selects readers by `/CHANGELOG/i` in tracked `tests/**` text; the finish suite contains no such text (count 0), and `aai-release.test.mjs` is run whole (`node --test`) as its own reader, so every node case behind the moved wrappers still runs in the dry-run. TEST-6457 and TEST-6462 read product docs/prompts/launchers, not CHANGELOG, so the dry-run loses no CHANGELOG-dependent coverage. The post-freeze amendment is recorded (`spec-amend list --strict` rc 0; bucket `unsigned-tracked`, `fu-amend-spec-release-cut-suite-split` open).
- **Spec-AC-04 — cannot-verify.** No PR yet.

Spec deviations noted (none non-compliant):
- D4's enumerated glob list is implemented exactly; the selection gap below is therefore a spec-level omission, not an implementation drift.
- TEST-6480 and TEST-6483 name `tests/skills/test-aai-release-finish.sh` as their file but have no function there; they are a timing procedure and a CI check. INFO only.
- `ceremony_level: 1` is honest: no `protected_paths_l3` path, no `.aai/**`, no workflow or production script changes; the PR's own selection triggers no FULL_RUN.

## Findings

### NB-1 (NON-BLOCKING, P2) — finish row under-selects TEST-6457's inputs
`tests/skills/suite-map.yaml:1317-1333`. TEST-6457 (moved verbatim, `tests/skills/test-aai-release-finish.sh:81-96`) reads `.aai/system/PROFILES.yaml`, `.aai/scripts/aai-release.sh` and `.aai/scripts/aai-release.ps1`. On origin/main those three paths select `aai-release-cut`, which ran TEST-6457. After the split they still select `aai-release-cut`, which no longer holds it, and do not select `aai-release-finish`. Failure scenario: a PR that adds a promotion flag to a launcher passes selected-mode PR CI and fails only on the push-to-main full run. Repro: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/reviewer/repro-finish-selection-gap.sh` (prints `GAP` three times). Not BLOCKING because the map contract's fail-open backstop (full run on push-to-main and nightly) still runs the case.
Recommended disposition: **remediate-in-tree** — add the three globs to the `aai-release-finish` row, disclose as an additive D4 amendment, and optionally extend TEST-6482's selection loop with `.aai/scripts/aai-release.sh`.

### NB-2 (NON-BLOCKING, P3) — sharded-bound headroom shrinks to 10 s
`tests/skills/suite-weights.tsv:286-287`. The 512 fallback matches the measured maximum, as `auditWeights` requires, but `aai-release-cut` keeps 353, which was measured on the whole pre-split suite. The modelled cost of the pair is 865 against about 526 measured locally. TEST-4039's all-suites margin drops from 74 s to 10 s. Failure scenario: a later weight refresh that raises the heaviest shard by about 20 s, or any next new suite, fails TEST-4039 on an unrelated PR.
Recommended disposition: **promote-to-follow-up-ref** (re-measure `aai-release-cut` and `aai-release-finish` from the first hosted runs after merge), or `accepted residual` if the owner prefers to wait for the routine weight refresh.

### INFO (not gating)
- TEST-6482 asserts that the finish suite is **not** a dry-run reader (`test-aai-release-finish.sh:134`), and the comment at line 130 avoids the word that would trigger discovery. This is a reasonable pin for the bound today. But it fails if a future finish case legitimately reads the changelog, and becoming a reader would then be correct. The failure message would also be misleading in that case. Consider dropping the negative assertion and keeping only the positive READER checks.
- TEST-6481 calls `bash "${BASH_SOURCE[0]}"`, which may be a relative path. Every `cd` in the suite is inside a subshell, so this is safe today. `"$SCRIPT_DIR/test-aai-release-cut.sh"` would remove the dependency on the working directory.
- `SPLIT_CASES` pins the exact union, so every future case added to either suite must also edit the pin. This is a deliberate, loud maintenance cost.
- Out-of-scope, pre-existing: running `test-aai-suite-select.sh test_4039_selected_sharded_bound` alone cannot pass, because nothing sets `TEST_DIR`. The spec's Spec-AC-03 Verification command names that invocation.

## Warning dispositions (H6)
- NB-1: remediate-in-tree (recommended).
- NB-2: promote to a follow-up (recommended `fu-release-split-weights-remeasure`, suggested, not filed) or accepted residual (P3 cost/assurance, no observed bite).

## Next steps
1. Orchestrator records the NB-1/NB-2 dispositions.
2. Open the PR and verify TEST-6483 (release dry-run job, no reader `timeout`) at the head.
