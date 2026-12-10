# Code Review — tripwire-rc-and-test008-base

```yaml
review:
  scope: "git diff origin/main...HEAD (base 5785b2b7, head 043597fc), branch fix/tripwire-rc-and-test008-base"
  spec: docs/specs/SPEC-0360-spec-tripwire-rc-and-test008-base.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/aai-run-tests.sh:1139-1166; TEST-6530, TEST-007, TEST-303 re-run green; dash matrix flag=0 rc=0/7 WARNING only" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/aai-run-tests.sh:1140-1141,1161-1162; TEST-6531 re-run green; dash matrix flag=1 rc=12 one FAIL line" }
      - { ac: Spec-AC-03, call: compliant,
          citation: ".aai/scripts/lib/repo-tripwire.sh:178 default FAIL; TEST-001 re-run green; library default byte-identical to origin/main under dash/ksh/bash" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "tests/skills/test-aai-spec-amend.sh:132-140 (t008_resolve_base), TEST-6533 re-run green" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "tests/skills/test-aai-spec-amend.sh:143-156,866-876; TEST-6534 and TEST-008 re-run green (PREFIX-OK vs 5785b2b7)" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "CHANGELOG.md:33; TEST-6535 re-run green" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-spec-amend.sh, line: 951,
          issue: "TEST-6533 control accepts SHORTER* or DIVERGES*, while Spec-AC-04 says the moved tip SHALL print a line beginning SHORTER",
          failure_scenario: "A future change to t008_prefix_verdict that reports a moved-tip case as DIVERGES instead of SHORTER would still pass TEST-6533 although it breaks the AC wording. Today the fixture yields SHORTER by 4 (trunk line 3 is 25 bytes and the branch line 3 is 21 bytes), so nothing bites now." }
  cannot_verify:
    - { claim: "The new and rewritten tests pass on the CI legs (Linux, macOS, Windows Git-Bash/WSL).",
        closes_with: "Green skill-suite.yml run on the PR. No PR exists yet." }
    - { claim: "aai-run-tests.ps1 passes the new WARNING stderr and the unchanged exit code through on Windows.",
        closes_with: "Windows CI leg output. Locally only the static zero-occurrence pin (TEST-6530) and the delegation at aai-run-tests.ps1:927 were checked." }
    - { claim: "A real concurrent fetch of origin/main during a real sweep no longer reddens TEST-008.",
        closes_with: "A sweep with a parallel fetch that moves origin/main. The scratch-repo TEST-6533 and the merge-base invariance argument cover it in principle." }
    - { claim: "No downstream project or agent note relies on grepping 'AAI-TRIPWIRE FAIL' for the wrapper's report-only block.",
        closes_with: "Downstream corpus search. In this repo no .mjs/.sh/.ps1 consumer parses the marker (grep across .aai/, tests/, docs/ product docs)." }
  overall: pass
```

security_relevant: false

## Scope and spec

- Scope: `git diff origin/main...HEAD`. The merge-base is `5785b2b7`. There are 6 commits up to `043597fc`. Worktree mode is `worktree` (STATE `worktree.user_decision`). `git status --porcelain` shows only `docs/ai/EVENTS.jsonl` modified, which is append-only telemetry outside the code scope.
- Spec: `docs/specs/SPEC-0360-spec-tripwire-rc-and-test008-base.md`, frozen. `spec-lint` passes, and `mutation-gate` passes with 9 rows satisfied.
- Dispatch note: the dispatch listed focus points (a) to (g) "without assuming the ride's conclusions". It did not pre-rate severity or exclude any scope, so this is not recorded as coaching. The full diff was reviewed, including the ledger, INDEX and telemetry hunks.

## AC table walk

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | Lines 1139-1142 of the wrapper set `AAI_TW_VERB=WARNING` unless the run is ad-hoc and `AAI_SHIPPING_WRITE_FATAL=1`, and both report calls pass it. Re-run green: TEST-6530 (framework ledger append, exit 0, WARNING, no FAIL, ps1 count 0), TEST-007 (rc 0 and 7, WARNING, no FAIL) and TEST-303 (four-line block with only the verb changed). |
| Spec-AC-02 | compliant | TEST-6531 re-run green. An independent dash matrix in the scratch area gave: flag=1, code 0 → rc 12, one FAIL. Flag=1, code 7 → rc 7, one FAIL. Flag=0 → rc 0 or 7, one WARNING. Flag=1 with the watchdog → rc 124, one FAIL. |
| Spec-AC-03 | compliant | `tw_verb="${6:-FAIL}"`. The framework callers (`test-framework.sh:1569` suite block, `:2016` unattributed-wave block) pass 4 arguments, so they print FAIL. The output is byte-identical to `origin/main`'s library under dash, ksh and bash. An empty 5th argument also takes the default sentence. TEST-001 re-run green. |
| Spec-AC-04 | compliant | `t008_resolve_base` uses merge-base and falls back to `ref^{commit}`, else prints nothing. TEST-6533 re-run green. |
| Spec-AC-05 | compliant | TEST-6534 re-run green. TEST-008 re-run green: the live ledger against `5785b2b7` (the merge-base with origin/main) is PREFIX-OK. |
| Spec-AC-06 | compliant | One heading at `CHANGELOG.md:33`. TEST-6535 re-run green. |

All claimed TEST rows exist, and the ones re-run here pass: 6530, 6531, 6535, 007, 001, 303, 6533, 6534 and 008. RED logs for each AC-gating row are present under `docs/ai/tdd/tripwire-rc-and-test008-base/`. Deviation from the frozen spec: TEST-6533's control is looser than the Spec-AC-04 wording (NB-1 below). The behaviour itself conforms: the verdict is SHORTER.

## Focus points checked

- (a) FAIL only where the exit is non-zero. `aai_tripwire_report` has four callers:
  - Wrapper, ad-hoc: FAIL only with the flag set. The status is then 12, or the command's own non-zero code, or 124 on timeout.
  - Wrapper, non-ad-hoc: always WARNING.
  - Framework suite block: `FAILED_TESTS++` leads to `exit 1` at `test-framework.sh:2329`.
  - Framework unattributed-wave block: `TRIPWIRE_WAVE_UNATTRIBUTED++` leads to the same `exit 1` (`:2329`).
  - The framework's hand-written `AAI-TRIPWIRE FAIL` lines (`:1565` lost snapshot, `:2012` wave header) sit on the same non-zero paths.
  - No other emitter exists. The `unavailable` branch says `NOTE`.
- (b) Framework output is byte-identical (see AC-03).
- (c) No exit code changed. The verb is computed apart from `STATUS`, and the exit-12 predicate at :1161 is untouched (dash matrix above).
- (d) The fail-closed path still works. `AAI_SPEC_AMEND_BASE_REF=no-such-ref-xyz` gives rc 1 with "FAILING CLOSED ... resolved: 'unresolvable'". A tree-object ref (`4b825dc6…`) also gives rc 1, fail-closed.
- (e) Merge-base is the right base in each case:
  - CI PR merge checkout: HEAD is the merge commit M with parent B = origin/main, and `fetch-depth: 0` is set on every suite job. merge-base(M, origin/main) = B, which equals the old behaviour when main has not moved.
  - Detached validation proof: HEAD is the proof commit, and the merge-base is the fork point.
  - Push to main: merge-base = HEAD = origin/main.
  - A local main behind origin/main: compares the working-tree ledger against HEAD, which is correct where the old code gave a false red.
  - A branch that merged main in: merge-base becomes the merged main commit, which is correct.
- (f) Portability:
  - `sh -n` passes on both files.
  - `${6:-FAIL}` and `[ ] && [ ]` are POSIX, and the new code has no `local` and no bashisms.
  - The matrix and byte-identity checks ran under dash.
  - The test-side `/usr/bin/grep` has precedent in 40 suites.
- (g) ps1 parity: `aai-run-tests.ps1` has zero `AAI-TRIPWIRE` occurrences and delegates to the sh wrapper (`:927`). This is pinned by TEST-6530.

## Findings

### NB-1 (NON-BLOCKING, P3): TEST-6533 control is looser than Spec-AC-04

`tests/skills/test-aai-spec-amend.sh:951` accepts `SHORTER*` or `DIVERGES*` for the moved tip. Spec-AC-04 says that verdict "SHALL print a line beginning `SHORTER`". If a future verdict change reports the moved-tip case as DIVERGES, it would pass this control while breaking the AC wording. Today the fixture deterministically yields `SHORTER by 4`, so there is no bite and no false record.

Recommended disposition: (d) `accepted residual: P3 assurance-strength — TEST-6533's control also accepts DIVERGES while the fixture deterministically yields SHORTER; no bite, no false record`. Alternatively, (a) tighten it to `[[ "$v_moved" == SHORTER* ]]` in-tree. That is a one-line test change, but it would need another validation pass.

### INFO (does not gate)

- The FAIL-means-non-zero invariant depends on two predicates that are written separately and are identical today: the verb at `aai-run-tests.sh:1140` and the exit-12 condition at `:1161`. If someone widens only one of them (for example, to accept `true`), the marker and the exit code split. TEST-6531 pins only the value `1`. No current failure.
- In `repo-tripwire.sh:167`, the parameter comment lists `$6` before `$5`. This is cosmetic.

## Warning dispositions (H6)

- NB-1: recommended (d) accepted residual. The orchestrator records it, or chooses (a).

## Next steps

- Record the NB-1 disposition and run `set-code-review --status pass`.
- Open the PR. Check the CI legs and the bot review comments (closes cannot_verify 1-2).
