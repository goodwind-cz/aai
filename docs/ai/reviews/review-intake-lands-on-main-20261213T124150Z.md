# Code Review — intake-lands-on-main (round 2, fresh reviewer)

```yaml
review:
  scope: "working tree + untracked vs merge-base 015e130a (git merge-base HEAD origin/main), restricted to code_review.scope in docs/ai/STATE.yaml; branch carries cherry-picked intake commit 182ae58f (PR #701)"
  spec: docs/specs/SPEC-0377-spec-intake-lands-on-main.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "intake-doc-submit.mjs:144-166,357-366; platform-adapter.mjs:321; TEST-7330 green (re-run)" }
      - { ac: Spec-AC-02, call: non-compliant, citation: "code compliant at intake-doc-submit.mjs:158-160, but the '(or lacks the intake)' arm has no test: mutation ['the intake is missing'] -> [] survives all TEST-73xx; repro scratchpad/review2-ilom/repro-ac02-missing-intake-untested.sh exit 1" }
      - { ac: Spec-AC-03, call: compliant, citation: "intake-doc-submit.mjs:148-150,161-165,364-366; TEST-7332 + TEST-006 Azure arm green" }
      - { ac: Spec-AC-04, call: compliant, citation: "intake-doc-submit.mjs:185,368-373 (catch -> markPending); TEST-7333 green (auth + missing gh)" }
      - { ac: Spec-AC-05, call: compliant, citation: "intake-doc-submit.mjs:174-175,196-201 (returns before resolvePlatform/fetch); TEST-7334 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "intake-doc-submit.mjs:359-360; TEST-7335 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "lib/stranded-intakes.mjs:50-74 (loadOrDegrade, damaged -> row),79-127; TEST-7336 green incl. torn marker" }
      - { ac: Spec-AC-08, call: compliant, citation: "stranded-intakes.mjs:109-120; intake-stranded.mjs:44-66; TEST-7338, TEST-7339 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "docs-audit.mjs:518-525,547-548,776-784; TEST-7340 green incl. torn-marker-alone case" }
      - { ac: Spec-AC-10, call: compliant, citation: "SKILL_INTAKE STEP 2.4/2.6/2.65/3, INTAKE_COMMON, AGENTS rule tail, product doc, CHANGELOG, PROFILES, suite-map; TEST-7341 + TEST-001 green" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-submit.mjs, line: 46,
          issue: "D3's aai-live clause (exit 4 + INTAKE PR = submitted, keep reason) has no test; no test sets AUTO_MERGE_FAIL/FILES_EXTRA through the aai-live path (grep 'Auto-merge not enabled' in tests/: no hit)",
          failure_scenario: "a later edit drops or reorders line 46; aai-live then shows a real open intake PR as 'Intake submission did not return a confirmed PR.' and the owner retries; every suite stays green" }
      - { rank: NON-BLOCKING, file: .aai/scripts/nothing-left-behind.mjs, line: 342,
          issue: "the new '### Stranded intakes (not on main): N' heading is not in nothing-left-behind's reportOnly regex, so its table rows are collected as counted audit items when the gate runs docs-audit in full mode",
          failure_scenario: "base ref unresolvable (base.ref null -> no --changed-from) and the audit is NEEDS-TRIAGE for another reason: the gate prints stranded-intake rows as findings to fix, misdirecting the operator (count unaffected)" }
  cannot_verify:
    - { claim: "GitHub keeps the --match-head-commit pin after auto-merge is enabled, i.e. a later push by a write-access user to codex/intake/<id> cannot be merged by this request (spec D1 states it)",
        closes_with: "GitHub docs/behaviour of enablePullRequestAutoMerge expectedHeadOid at merge time, or one observed push-after-enable on a scratch repo; GitHub keeps auto-merge enabled on pushes by users with write access" }
    - { claim: "real gh pr merge --auto --squash --match-head-commit behaviour (immediate merge when CLEAN without required checks)",
        closes_with: "first real submission on a repo with allow_auto_merge=true" }
    - { claim: "an auto-merged intake PR lands in a busy repo (regenerated docs/INDEX.md and overview pages conflict when main moves; strict up-to-date rule keeps it blocked with exit 0 and marker cleared)",
        closes_with: "branch-protection settings of main plus one observed intake PR merging after main moved" }
    - { claim: "gh pr view --json files paths equal repo-relative numbered path on GHES",
        closes_with: "one run against a GHES host" }
    - { claim: "Windows marker paths / where column",
        closes_with: "Windows CI leg of test-aai-intake-doc-pr.sh" }
    - { claim: "test-aai-prompt-diet.sh TEST-012/2824/4134 and test-aai-merge-cleanup.sh TEST-2923 pins green with the +977/+5 B credits",
        closes_with: "not re-run by this reviewer (rule: targeted tests only); validation round 3 report docs/ai/reports/VALIDATION-val-20261213-1219-intake-lands-on-main.md" }
  overall: fail
```

security_relevant: true

## Scope and spec

- Scope: `git diff 015e130a` (the merge base with origin/main) plus untracked files, restricted to `code_review.scope`. The branch base is behind origin/main (#702), so raw `git diff origin/main` would show #702's ledger lines as removed; that is base drift. The branch carries the intake commit 182ae58f (PR #701).
- Spec: `docs/specs/SPEC-0377-spec-intake-lands-on-main.md`, frozen, Amendments section (two unsigned-tracked amendments under `fu-amend-spec-intake-lands-on-main`; `spec-amend list --strict` classifies them, nothing unclassified).
- Dispatch note (anti-gaming): the dispatch named round-1 history and an "overriding concern" focus area (auto-merge reach). It did not pre-rate severity or exclude areas. The full scope was reviewed.

## Evidence run by the reviewer

- `env -u AAI_ROLE bash tests/skills/test-aai-intake-doc-pr.sh`: TEST-7330..7341, TEST-006, TEST-001 PASS; SPEC-0344 node file 20/20 pass.
- `node .aai/scripts/mutation-gate.mjs --spec docs/specs/SPEC-0377-spec-intake-lands-on-main.md`: GATE PASS, 11 rows, rc 0.
- `node .aai/scripts/docs-audit.mjs --check --strict --no-event --path <spec>`: CLEAN.
- B1 probe on a scratch repo: a torn marker is listed as `torn pending ... (marker unreadable (corrupt))`; a chmod-000 marker directory is listed as `(pending markers unreadable) ... (marker directory unreadable (EACCES))`.
- Extra mutation in a scratch copy (`/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/review2-ilom/repro-ac02-missing-intake-untested.sh`): survived, exit 1.

## B1 (round 1) re-check: resolved

- `markPending` writes through `runtime-file.mjs` `atomicWrite` (intake-doc-submit.mjs:136). The temp name `<id>.json.tmp.<pid>.<n>` does not end in `.json`, so the reader never picks up a half-written temp.
- `pendingMarkers` reads each marker with `loadOrDegrade` and an `isShape` check (stranded-intakes.mjs:64). `corrupt` becomes a row named by the file stem. A non-ENOENT `readdir` failure becomes one row. ENOENT is the only silent case, and it means no marker exists.
- docs-audit prints the section whenever `items.length > 0`, and damaged markers are items, so a torn marker alone reaches the full report (TEST-7340 torn-alone case).
- Residual, not a defect: a run killed before the rename leaves no marker. That is the same state as a run killed before `markPending`, and the local draft remains.

## Merge-exception analysis (the overriding concern)

`prAutoMerge` is defined only in `platform-adapter.mjs:321` and called only from `intake-doc-submit.mjs:161`. No other script requests `--auto` or `enablePullRequestAutoMerge`; `merge-policy.mjs:1680` mentions the mutation in a comment only and is unchanged. The chain to that call:
1. Not `--recover` (that branch returns at line 224-227 before any merge) and not `--local` (it returns at lines 197-201).
2. `head` is guarded on the git side by `guardIntake` on both the built and the fetched-existing branch paths.
3. `confirmedPR` (states `['OPEN']` only) checks branch `codex/intake/<id>`, base `main`, `headRefOid === head`, same repository, not cross-repo, and the `AAI intake: <id>` body line.
4. The host file list must be a non-empty subset of {numbered, COMPANIONS} that contains `numbered`. A missing or non-array `files` field gives `[]`, which is refused through the "intake is missing" arm.
5. `gh pr merge --auto --squash --match-head-commit <head>`, with no `--admin`.

Conclusion: in the current code, no path auto-merges a non-intake PR. The one gap is test evidence. The arm of step 4 that refuses a list *without* the intake (an empty or absent host list, or companions only) is not exercised by any test, and the mutation that removes it survives. That arm is a merge-safety guard and an explicit Spec-AC-02 clause, so it gates this round (S1 below). Whether GitHub enforces the head pin after enable is in cannot_verify.

## Findings

### S1 — spec compliance (blocks): Spec-AC-02 "(or lacks the intake)" has no test evidence
- Where: `.aai/scripts/intake-doc-submit.mjs:158-159`; Test Plan TEST-7331 only covers an extra path (`FILES_EXTRA=src/app.js`).
- Failure scenario: someone simplifies line 159 to `const outside = extra;` (or `[]`). Then a host that answers `files: []`, omits `files`, or lists only companion pages gets auto-merge requested for a PR whose host-side content was not confirmed to be the intake. The whole suite stays green. backed-by: repro `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/review2-ilom/repro-ac02-missing-intake-untested.sh` exit 1.
- Fix (in tree): add a TEST-7331 case where the stub's `pr view --json files` returns no intake. For example, a `FILES_ONLY` env value that replaces the list with `[{path:'docs/INDEX.md'}]`, plus one with `files` absent. Assert exit 4, no `pr merge` call, the reason `the intake is missing`, and that the marker is present. Then the repro exits 0. Optionally record a second mutation row for this arm.

### NB1 — live-project-submit exit-4 clause untested (NON-BLOCKING, P3)
- `.aai/scripts/lib/live-project-submit.mjs:46`. Scenario as in the YAML block. Recommended disposition: remediate-in-tree together with S1, with one aai-live case using `AUTO_MERGE_FAIL=1` that expects `state: submitted` and the reason. Otherwise promote it to a follow-up.

### NB2 — nothing-left-behind counts stranded rows as findings in full mode (NON-BLOCKING, P3)
- `.aai/scripts/nothing-left-behind.mjs:342` (outside this scope) reads every `### X: N` section not in its `reportOnly` list as counted. Scenario as in the YAML block. Recommended disposition: promote to follow-up (suggested id `fu-nlb-stranded-section-report-only`), or remediate in tree by adding `Stranded intakes` to the `reportOnly` regex if scope is widened.

### INFO
- `tests/skills/lib/intake-doc-pr.test.mjs:451` is named "WIRING PASS fixture suite wired and submit is explicit", but submission is now the default. The name is stale but the assertions are still true.
- `docs/product/intake-documentation-pr.md` frontmatter `updated: 2026-12-04` was not bumped to the date of this change.

## Prior follow-ups (round 1) confirmed filed
`fu-stranded-intake-acknowledge`, `fu-live-recover-hides-no-automerge` and `fu-live-stranded-intakes-panel` are present in `docs/ai/decisions.jsonl` (lines 3966-3968). Round 1 NB3: `tests/skills/test-aai-merge-cleanup.sh` is now in the scope and spec review list.

## Warning dispositions (H6)
- S1: remediate in tree (blocks).
- NB1: remediate in tree (recommended) or follow-up.
- NB2: follow-up `suggested: fu-nlb-stranded-section-report-only` (not filed by this reviewer).

## Next steps
Implementation adds the missing-intake test case(s) for TEST-7331 (and optionally NB1's aai-live case). Re-run `repro-ac02-missing-intake-untested.sh` (expect exit 0) and the targeted suite. Then run a re-review, which can be a delta recheck.
