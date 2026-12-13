# Code Review — intake-lands-on-main (round 1)

```yaml
review:
  scope: "working tree + untracked vs origin/main (merge-base 015e130a), code_review.scope path list in docs/ai/STATE.yaml"
  spec: docs/specs/SPEC-0377-spec-intake-lands-on-main.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:146-167,357-363; platform-adapter.mjs:321; TEST-7330 green (re-run)" }
      - { ac: Spec-AC-02, call: compliant, citation: "intake-doc-submit.mjs:157-160 (D2 contract line verbatim); TEST-7331 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "intake-doc-submit.mjs:148-150,161-164,364-367; TEST-7332 + amended TEST-006 Azure arm green" }
      - { ac: Spec-AC-04, call: compliant, citation: "intake-doc-submit.mjs:130-141,185,369-374; TEST-7333 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "intake-doc-submit.mjs:174-175,197-201; TEST-7334 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "intake-doc-submit.mjs:359-360; TEST-7335 green" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/scripts/lib/stranded-intakes.mjs:73-121; TEST-7336 green (read-only snapshot)" }
      - { ac: Spec-AC-08, call: compliant, citation: "stranded-intakes.mjs:103-114; intake-stranded.mjs:44-66; TEST-7338, TEST-7339 green" }
      - { ac: Spec-AC-09, call: compliant, citation: ".aai/scripts/docs-audit.mjs:518-525,547-548,776-784; TEST-7340 green" }
      - { ac: Spec-AC-10, call: compliant, citation: "SKILL_INTAKE STEP 2.4/2.6/2.65, INTAKE_COMMON, AGENTS rule 4 tail, product doc, CHANGELOG, PROFILES, suite-map; TEST-7341 + TEST-001 green" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/intake-doc-submit.mjs, line: 130,
          issue: "new runtime sidecar (pending marker) hand-rolls write (plain fs.writeFileSync) and its reader (stranded-intakes.mjs:48-67) hand-rolls load with a catch-all readdir swallow, instead of runtime-file.mjs atomicWrite/loadOrDegrade; docs-audit drops the reader's NOTE when no item is stranded",
          failure_scenario: "submission killed mid-write (Ctrl-C, timeout, crash) leaves a torn marker; intake-stranded.mjs only NOTEs it on stderr and the full docs-audit prints nothing at all, so a never-submitted intake becomes invisible. backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/review-ilom/repro-pending-marker-sidecar.sh exit 1" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/stranded-intakes.mjs, line: 93,
          issue: "no way to acknowledge a stranded intake other than deleting the remote branch; superseded decisions (PR #702 decisions.jsonl, verdict superseded, branch_kept true) are not consulted",
          failure_scenario: "on the owner's checkout the detector (and every full docs-audit) lists content-only-ci-lane and singleton-reservation-portability forever, though #702 recorded both as superseded and kept their branches; the report trains readers to ignore the section" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-submit.mjs, line: 43,
          issue: "aai-live's recovery retry runs the helper with --recover, which never requests auto-merge (D3), but records state submitted with error null",
          failure_scenario: "host PR list lags after create -> initial helper exits 3 'PR creation outcome unconfirmed' -> --recover confirms the PR -> aai-live shows a clean 'submitted' while the PR has no auto-merge and waits for a human; only the pending marker (detector) reveals it" }
      - { rank: NON-BLOCKING, file: docs/ai/STATE.yaml, line: 54,
          issue: "code_review.scope / spec inline review scope omit tests/skills/test-aai-merge-cleanup.sh, which this ride modifies (TEST-2923 +5 B INTAKE_COMMON credit)",
          failure_scenario: "aai-pr stages only scope-derived paths; without that file the PR carries the +5 B ledger credit but not the TEST-2923 pin, so the governance test goes red in CI" }
  cannot_verify:
    - { claim: "real GitHub `gh pr merge --auto --squash --match-head-commit` behaviour (immediate merge when CLEAN, no required check, head pinning with --auto)",
        closes_with: "first real submission after merge on a repo with allow_auto_merge=true (spec residual risk)" }
    - { claim: "an auto-merged intake PR actually lands in a busy repo: the PR carries a regenerated docs/INDEX.md and overview pages, and main moves often; a stale/conflicting companion or a strict up-to-date branch rule keeps the PR blocked with auto-merge enabled (exit 0, marker cleared)",
        closes_with: "branch-protection settings of main (strict status checks?) plus one observed intake PR merging after main moved; the branch scan (codex/intake/<id> after fetch) is the only remaining signal" }
    - { claim: "`gh pr view --json files` returns repo-relative forward-slash paths identical to `numbered` on GitHub Enterprise hosts",
        closes_with: "one run against a GHES host" }
    - { claim: "Windows behaviour of marker paths and the `where` column (path.relative backslashes) beyond the path.join-based assertions",
        closes_with: "the Windows CI leg of test-aai-intake-doc-pr.sh" }
  overall: fail
```

security_relevant: true

## Scope and spec

- Scope: `git diff origin/main` plus untracked files in `/Users/ales/Projects/aai-worktrees/intake-lands-on-main`, restricted to `code_review.scope` (worktree mode, base origin/main). The branch is based on 015e130a; origin/main has since gained #702 (10 decisions.jsonl lines), so the raw `git diff origin/main` shows those lines as removed. Compared against the merge base, decisions.jsonl only appends 2 lines. This is base drift, not a ledger rewrite.
- Spec: `docs/specs/SPEC-0377-spec-intake-lands-on-main.md` (frozen, one unsigned-tracked amendment `fu-amend-spec-intake-lands-on-main`, disclosed in-spec).
- Dispatch note (anti-gaming): the dispatch listed focus areas. It did not pre-rate severity, predict findings or exclude any area. The full scope was reviewed.

## Evidence run by the reviewer

- `env -u AAI_ROLE node --test --test-name-pattern TEST-73 tests/skills/lib/intake-doc-pr.test.mjs tests/skills/lib/intake-stranded.test.mjs`: 11 pass, 0 fail.
- `env -u AAI_ROLE bash tests/skills/test-aai-intake-doc-pr.sh`: every selector PASS, then 20 pass and 0 fail for the rest of the SPEC-0344 file.
- `node .aai/scripts/mutation-gate.mjs --spec docs/specs/SPEC-0377-spec-intake-lands-on-main.md`: GATE PASS, 11 rows.
- All nine contract lines (D2, D3 x2, D4, D5, D7 x3, D7 docs-audit) are present verbatim, once each.
- `node .aai/scripts/intake-stranded.mjs` on the worktree (read-only) lists 3 items in 0.2 s across 16 remote refs.

## AC table walk

All ten Spec-AC rows are compliant (citations in the YAML block). No deviation from the frozen spec beyond the disclosed amendment. Checked items:
- `--recover` returns before `autoMerge` (intake-doc-submit.mjs:226-230) and never sets `pendingId`, so it stays read-only.
- `--local` returns before `resolvePlatform`, fetch, push or gh; only the local docs-audit helpers run.
- docs-audit stays byte-compatible when nothing is stranded. Every new line is guarded by `stranded.items.length` or `stranded.failed`. Scoped modes skip the scan.
- The on-main id match is slug-based across the INTAKE_COMMON type table, direct children only. A spec draft is excluded.

## Merge-exception analysis (operator-only rule)

Auto-merge is reachable only through this chain:
1. `confirmedPR` (non-recover) for an OPEN PR. It checks head branch `codex/intake/<id>`, base `main`, `headRefOid === head`, same repo, not cross-repo, and a body line `AAI intake: <id>`.
2. `head` was git-side scope-checked by `guardIntake` (built or fetched path).
3. A host-side file list must be exactly the numbered intake plus COMPANIONS. A missing or empty `files` list refuses.
4. `gh pr merge --auto --squash --match-head-commit <head>`, with no `--admin`.

No other script calls `prAutoMerge`. Conclusion: no path auto-merges a non-intake PR.

## Findings

### B1 (BLOCKING): the pending marker is a hand-rolled sidecar, and a damaged one is silent in docs-audit
- `.aai/scripts/intake-doc-submit.mjs:130` writes the marker with a plain `fs.writeFileSync`. This is the class-E torn-write window that `runtime-file.mjs` `atomicWrite` exists to close: "so no sidecar ships a plain writeFileSync again".
- `.aai/scripts/lib/stranded-intakes.mjs:53-54` swallows every readdir error as "no markers", including EACCES (class B). Lines 59-65 hand-roll a parse that `loadOrDegrade` provides.
- `.aai/scripts/docs-audit.mjs:776-784` prints `stranded.notes` only inside `if (stranded.items.length)`. When an unreadable marker is the only stranded intake, docs-audit says nothing.
- The convention pin in `runtime-file.mjs` and the code-review canon (SIDECAR LIFECYCLE) rank a new runtime sidecar that hand-rolls its lifecycle as BLOCKING. The marker sits in the git common dir: untracked runtime state beside the receipts, which already use `claimExclusive`.
- backed-by: repro `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/review-ilom/repro-pending-marker-sidecar.sh`, exit 1 (DEFECT-1 static and DEFECT-2 dynamic: a torn marker for `never-submitted` leaves no trace in the full docs-audit output).
- Fix:
  - write the marker with `atomicWrite`;
  - read it with `loadOrDegrade`, and treat a non-ENOENT readdir error as a NOTE;
  - print docs-audit's stranded NOTEs (or a one-line summary NOTE) even when no item is stranded. That last change breaks byte-identity only when a damaged marker exists, which is the point.
  - Add a RED-first case to TEST-7336/7340.
- If the orchestrator holds that the `.git/aai` marker is not a "gitignored sidecar" in the pin's sense, DEFECT-2 (silent loss in docs-audit) still stands as at least a P2 NON-BLOCKING.

### NB1: superseded stranded intakes cannot be acknowledged
`stranded-intakes.mjs:93-101` reports every intake-adding remote branch whose slug is not on main. PR #702 recorded the stranded intakes as `superseded` decisions with `branch_kept: true`. On this clone the detector still lists `content-only-ci-lane` and `singleton-reservation-portability`, and every full docs-audit will repeat them until someone deletes the branches. Recommended disposition: (b) typed follow-up, P3, for example `suggested: fu-stranded-intake-acknowledge` (honour a `superseded` decision record per source_path/branch, or document "delete the branch" as the only acknowledgement in the footer and product doc).

### NB2: aai-live's `--recover` retry hides that auto-merge was never requested
`live-project-submit.mjs:43,58-66`: the retry path records `submitted` with `error: null` after `--recover`, which by design never requests auto-merge. The PR then waits for a human with no hint in the UI; only the pending marker from the first exit-3 run shows it. Recommended disposition: (a) remediate in tree (set an error or note `Auto-merge not requested (recovered PR); rerun submission without --recover` when the result came from the recover run), or (b) P3 follow-up.

### NB3: review/PR scope omits a modified file
`tests/skills/test-aai-merge-cleanup.sh` (TEST-2923 `+5` INTAKE_COMMON credit) is changed by this ride but is absent from `code_review.scope` and from the spec's inline review scope. If SKILL_PR stages only scope-derived paths, CI's TEST-2923 goes red. Recommended disposition: (a) add it to the scope before `/aai-pr`.

### INFO (non-gating)
- Merge-time ledger: origin/main's #702 appended 10 lines to `docs/ai/decisions.jsonl` at the same position as this branch's 2 lines. The merge must keep the base as a byte-exact prefix (HAZ-LEDGER, base lines first).
- The branch carries the intake commit `182ae58f` (`docs: submit intake intake-lands-on-main`, PR #701). The ride's own new canon says to rebase onto main once #701 lands.
- Product doc frontmatter `updated: 2026-12-04` is not bumped. The product doc links the spec by its SPEC-DRAFT path; allocation renames it.
- CHANGELOG and the product doc list exit-4 reasons without the D2 scope refusal ("PR holds other paths"). SKILL_INTAKE and AGENTS do name it.
- Intakes archived out of the type directories on main (for example by docs-canon into `docs/_archive/`) would count as "not on main" if an old branch still holds them.
- The docs-audit full-mode cost grows linearly with remote refs (one `git diff A...B` per ref). It is negligible here at 16 refs.

## Canon wording consistency

SKILL_INTAKE STEP 2.65, AGENTS rule 4 tail, INTAKE_COMMON, the product doc and CHANGELOG agree on:
- the default submission;
- `gh pr merge --auto --squash` pinned to the head;
- exits 0/3/4 and the pending marker;
- the `--local` opt-out;
- the narrow exception that refuses any other path;
- the follow-up-from-main rule.

There are no contradictions. Wording gaps are listed under INFO.

## Warning dispositions (H6), recommended. The orchestrator records them.
- B1: (a) remediate in tree. It blocks.
- NB1: (b) typed follow-up, P3 (`suggested: fu-stranded-intake-acknowledge`).
- NB2: (a) remediate in tree (small), else (b) P3.
- NB3: (a) remediate in tree (scope list).

## Next steps
1. Remediate B1 RED-first, plus NB2 and NB3 if taken in tree.
2. Re-review (delta).
3. `/aai-pr` with the corrected scope and a base-first ledger merge against current origin/main.
