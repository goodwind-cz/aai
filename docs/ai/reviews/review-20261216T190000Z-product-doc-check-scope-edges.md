```yaml
review:
  scope: "git diff origin/main -- .aai/scripts/lib/product-doc-decision.mjs tests/skills/lib/product-doc-decision-cases.sh tests/skills/test-aai-product-docs.sh CHANGELOG.md docs/issues/ISSUE-DRAFT-product-doc-check-scope-edges.md (intake commit 7dc0c5b4) + untracked docs/specs/SPEC-DRAFT-spec-product-doc-check-scope-edges.md"
  spec: docs/specs/SPEC-DRAFT-spec-product-doc-check-scope-edges.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/lib/product-doc-decision.mjs:353-356 (D1 contract lines verbatim); TEST-7930 arms a-e (tests/skills/lib/product-doc-decision-cases.sh pdd_case_7930) re-run PASS by reviewer; stored RED/GREEN logs + mutation-TEST-7930.txt RED" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/lib/product-doc-decision.mjs:160-181,214 (pathList, branchFiles, D2 contract line verbatim); TEST-7931 arms a-d re-run PASS by reviewer; mutation-TEST-7931.txt RED" }
      - { ac: confirmed-scope, call: compliant,
          citation: "decision.mjs -> Will do 1+2; both test files -> Will do 3; CHANGELOG.md -> Behaviour changes (D3); intake/spec/INDEX.md/EVENTS.jsonl -> supporting ride records. No unmapped path. Will do 4 (close follow-ups) is a close-time step (D3), not yet due." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/product-doc-decision.mjs, line: 172,
          issue: "D2 'since the fork point' counts doc commits of an earlier ride that was already squash-merged into main when the same branch is reused for a later ride of the same capability",
          failure_scenario: "branch: ride A commits docs/product/widget-board.md; A is squash-merged to origin/main; ride B on the same branch stages only src/widget.js, STATE scope 'src/widget.js': product-doc-check exits 0 PASS on A's doc (pre-change tree: exit 3). Repro: scratch test_r1_squash_reused_branch" }
      - { rank: NON-BLOCKING, file: tests/skills/lib/product-doc-decision-cases.sh, line: 875,
          issue: "No test pins D2's pathList gate: mutating `const branch = fromState.pathList ? branchFiles(root, notes) : [];` to `const branch = branchFiles(root, notes);` leaves all 25 TEST-79xx green",
          failure_scenario: "a later edit drops the gate; with no STATE (or STATE focused on another ref) an uncommitted ride whose branch carries an older doc commit passes - the Amendment 2 merge-base inference returns unnoticed. Reviewer verified the current code refuses (scratch test_r2_no_state_branch_doc: exit 3)" }
  cannot_verify:
    - { claim: "the NOTE 'the git index could not be read; a deleted product doc still on disk is not detected' is emitted when ls-files fails",
        closes_with: "a fixture with an unreadable/corrupt .git/index after the scope list is computed (no test exercises this branch)" }
    - { claim: "the NOTEs for 'no main ref' and 'no merge base' are emitted and do not change the verdict",
        closes_with: "a path-list STATE fixture without origin and without a main branch, and one with an orphan HEAD" }
    - { claim: "Windows behaviour of the new git calls (ls-files --cached, merge-base, diff base HEAD)",
        closes_with: "the Windows CI leg of tests/skills/test-aai-product-docs.sh" }
    - { claim: "both follow-ups closed with follow-ups.mjs close --resolved-by (Will do 4)",
        closes_with: "the close ceremony; not due at review time" }
  overall: pass
```

# Code review: product-doc-check-scope-edges

security_relevant: false

- Scope: `git diff origin/main` over the five inline-review paths (uncommitted working tree) plus the intake commit 7dc0c5b4 on `fix/product-doc-check-scope-edges`; the untracked frozen spec read directly. `docs/INDEX.md` and `docs/ai/EVENTS.jsonl` changes are ride bookkeeping (index regen, telemetry).
- Spec: `docs/specs/SPEC-DRAFT-spec-product-doc-check-scope-edges.md` (frozen, spec-lint PASS).
- Dispatch note: the dispatch brief named areas to probe (the Amendment 2 hole, TEST-7909, close-after-merge, existence fallback, translation check). It did not pre-rate severity or exclude any area; the full scope was reviewed regardless.

## Verdict 1: spec_compliance = pass

| AC | Call | Citation |
|----|------|----------|
| Spec-AC-01 | compliant | D1 contract lines present verbatim at `product-doc-decision.mjs:354-355`; only applied when the scope list is known (`unavailable` guard), so D2's existence fallback is unchanged. TEST-7930 arms: (a) staged deletion on a branch, (c) dirty main, (d) `--commit HEAD` committed deletion with an untracked copy: check and close exit 3 with REFUSE; (b) skip passes check and close; (e) a staged-deleted sibling is reported `missing translation`. Reviewer re-ran: PASS. Mutation `indexed.has(f)` -> `true` turns TEST-7930 red (see below). |
| Spec-AC-02 | compliant | `stateScopeFiles` returns `{ files, pathList }` (path tokens > 0, ranges == 0); `branchFiles` = `git diff --name-only $(git merge-base <mainRef> HEAD) HEAD`, NOTE on missing ref / merge base; contract line verbatim at `:214`. TEST-7931 arms a/b (nothing staged / staged work) PASS, c (dirty main, local doc commit) PASS, d (dirty main, unstaged doc edit) exit 3. Reviewer re-ran: PASS. Mutation "diff base against the working tree" turns TEST-7931 red. |
| confirmed-scope | compliant | every changed path maps to a Will do item or the Behaviour changes line (see YAML). |

Deviations from the frozen spec (non-gating):
- D2 says `sources` gains `branch commits since <main ref>`; the code pushes `'branch commits since the fork point'` (`product-doc-decision.mjs:217`). `sources` has no consumer in `product-doc-check.mjs` or `close-work-item.mjs`, so nothing observable changes. INFO; align the string or the spec text at the next touch.
- The NOTE wordings for no main ref / no merge base are not fixed by the spec; the implemented ones name the reason as required.

TEST evidence: `docs/ai/tdd/product-doc-check-scope-edges/{red,green}-793{0,1}.log` and `docs/ai/tdd/spec-product-doc-check-scope-edges/mutation-TEST-793{0,1}.txt` exist (RED records). The reviewer re-ran TEST-7909..7912 and TEST-7930/7931 in the worktree: all PASS.

## Verdict 2: code_quality = pass

Reviewer probes (scratch copy of the worktree; the worktree itself untouched):

| Probe | Result |
|-------|--------|
| M1: drop the pathList gate (always add branch commits) | all 25 TEST-79xx green: gate unpinned (NB-2) |
| M2: branch diff against the working tree (`diff base --`) | TEST-7931 red: the "committed content only" rule is pinned |
| M3: `pathList` ignores range tokens | all green: unpinned, but a range plus a path token only adds the branch's own commits, which the range already names in practice; INFO |
| M4: D1 filter disabled (`indexed.has(f)` -> `true`) | TEST-7930 red only: D1 pinned |
| R1: squash-merged branch reused for a second ride of the same capability | false PASS (NB-1) |
| R2: no STATE, doc committed earlier on the branch, staged code | exit 3 (gate holds today) |

Amendment 2 hole check (D2): a main checkout at origin/main (merge base = HEAD, empty branch list: TEST-7931 d), a branch at origin/main with uncommitted work (empty list), unstaged/untracked doc edits (never listed: TEST-7931 d, M2), and a merge-commit checkout as in TEST-7909 (HEAD contains origin/main after push: empty list; no STATE in that fixture anyway) all still refuse an untouched doc. The one reopening is NB-1 (squash merges do not make the branch an ancestor of main).

D1 check: close-after-merge (doc present in the index after merge) passes unchanged (TEST-7909 a, TEST-7921 green); the existence fallback skips D1 (`unavailable` guard, no NOTE); the translation check is untouched and reads `opts.diff.files` unfiltered plus the index itself (TEST-7920..7929 green, TEST-7930 e).

Bash 3.2 / `set -uo pipefail` in the new test code: no `set -e` in the suite; `"$@"` empty under `-u` is safe in 3.2; every fixture step is checked with `|| { log_fail ...; return; }`; exit codes are captured via `pdd_run_check`'s `|| code=$?`; no pipes into early-closing readers. Paths: forward-slash git output vs forward-slash `capabilityPath`; `core.quotePath=false` on every call. No defects found.

### NB-1 (NON-BLOCKING, P3): squash-merged branch reuse counts an earlier ride's doc commit
- `product-doc-decision.mjs:172` (`merge-base <mainRef> HEAD`). After a squash merge the branch's commits are not ancestors of main, so a later ride on the same branch and same capability inherits the earlier ride's doc change. Repro (scratch, appended to a copy of the cases lib): commit ride A + doc, push a squash of the tree to origin/main, stage a code-only ride B, STATE scope `src/widget.js` -> `product-doc-check` exit 0 `PASS widget-board docs/product/widget-board.md`; pre-change tree refuses. Requires branch reuse after merge and the same capability, which AAI's merge cleanup (branch and worktree removed) normally prevents; this is the frozen spec's own design ("branch commits since the fork point"), not an implementation slip.
- Recommended disposition: (b) promote to a follow-up `fu-pdd-squash-reused-branch` (P3), e.g. restrict to commits not patch-equivalent in main or to commits after the ride's intake commit.

### NB-2 (NON-BLOCKING, P3): the D2 pathList gate is not pinned by any test
- `tests/skills/lib/product-doc-decision-cases.sh:875` (TEST-7931 has only path-list arms). Mutation M1 survives all TEST-79xx. Failure scenario: a future refactor drops the gate and git-wide merge-base inference returns for rides without a path-list STATE (Amendment 2's forbidden rule), unseen by the suite.
- Recommended disposition: (a) remediate in tree: add a TEST-7931 arm with the doc committed on the branch and no STATE (or STATE focused on another ref) expecting exit 3; it is RED under M1.

### Mutation M4
M4 (D1 filter disabled) turns only TEST-7930 red; every other TEST-79xx stays green, so D1 is pinned and close-after-merge, fallback and translation tests do not depend on it.

## cannot_verify

See the YAML block: the index-unreadable NOTE, the no-main-ref / no-merge-base NOTEs, Windows behaviour of the new git calls, and the close-time follow-up closure.

## Warning dispositions (H6)

- NB-1: recommended (b) follow-up `fu-pdd-squash-reused-branch` P3 (orchestrator records it).
- NB-2: recommended (a) remediate in tree (one test arm), else (b) follow-up.
- INFO (sources string, M3): no disposition required.

## Next steps

Orchestrator records NB-1/NB-2 dispositions, then PR per SKILL_PR; close both registry follow-ups at close (D3).
