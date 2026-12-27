# Code review: `pr-false-stops`

```yaml
review:
  scope: "git diff origin/main...HEAD on fix/pr-false-stops (17 files)"
  spec: docs/specs/SPEC-0413-spec-pr-false-stops.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/pr-platform.mjs:171-199,268-273; TEST-9701/9702 pass (test-aai-pr-platform.sh)" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/spec-amend.mjs:1481-1493,1514-1515,1840; TEST-9703 passes" }
      - { ac: Spec-AC-03, call: compliant, citation: "spec-amend.mjs:1520-1550 (hash must still match); TEST-9704 passes" }
      - { ac: Spec-AC-04, call: compliant, citation: "nothing-left-behind.mjs:301-312 (rideBase); TEST-9705 passes" }
      - { ac: Spec-AC-05, call: compliant, citation: "nothing-left-behind.mjs:308-310; TEST-9706 passes. See NB-1 for the dirty-tree gap in the wording." }
      - { ac: Spec-AC-06, call: compliant, citation: "nothing-left-behind.mjs:338; TEST-9707 passes" }
      - { ac: Spec-AC-07, call: compliant, citation: "validation-outcome-check.mjs:226-230,472-486; TEST-9708/9709 pass" }
      - { ac: Spec-AC-08, call: compliant, citation: "follow-ups.mjs:1024-1025; TEST-9710 passes" }
      - { ac: confirmed-scope, call: compliant, citation: "Every changed path maps to a Will do item: the 7 scripts, the 5 suites, and the companions CHANGELOG.md, docs/product/ride-completion.md, docs/INDEX.md, EVENTS.jsonl, which the Implementation plan names. ride-start.mjs is the one comment. See NB-4 on the 'no new function' line." }
    deviations:
      - "Spec Won't do says 'Add a function'. The diff adds helper functions (ownHead, isOwnPr, linkedDocuments, isLevelZero) and one new stdout line (SHARED-PAGE-PUSH NOTE). I read 'function' as a user-facing capability, not an internal helper, so I did not fail on it. See NB-4."
  code_quality:
    verdict: pass
    findings:
      - rank: NON-BLOCKING
        id: NB-1
        file: .aai/scripts/nothing-left-behind.mjs
        line: 308
        issue: "The base-contains-HEAD unscoping ignores uncommitted and untracked changes. The comment at 296-299 and the spec say the difference is then empty. That holds only on a clean tree: docs-audit-core.mjs:1728 diffs from the merge base to the working tree plus untracked files. The unscoping therefore also drops the scope for a ride whose work is still uncommitted."
        failure_scenario: "A fresh branch cut from main with no commit yet and only inherited-dirty files, which files_inherited does not block (CHANGE-0317). Before: audit scoped to those dirty paths, so base findings were outside the diff. After: 'origin/main already contains HEAD; every finding blocks'. Reproduced in a disposable clone (new_base_finding_ride, fix/ride reset to main, one uncommitted spec edit): the gate printed that NOTE and listed the other-ride false-open as a blocking audit finding. A tracked or untracked dirty file already blocks via files_left, so the extra stop shows only for inherited-dirty files. It goes away once the ride commits."
        disposition: "Promote to a follow-up ref, or fix in tree by also requiring a clean `git status --porcelain` before unscoping. Either way correct the comment and the spec wording."
      - rank: NON-BLOCKING
        id: NB-2
        file: .aai/scripts/pr-platform.mjs
        line: 185
        issue: "The own pull request is told by the local branch name (symbolic-ref HEAD), not by the branch actually pushed. The spec says 'head branch is the current branch', so this matches the spec, but the push target can differ."
        failure_scenario: "`git push origin fix/x:other-name` (or push.default=upstream with a differently named upstream) while a PR with head fix/x exists in the same repository. That PR is excluded as 'own' although the push does not update it, so a real shared-page conflict with it is not reported. This is a narrow case. The exclusion is bounded to one PR per matching head."
        disposition: "Promote to a follow-up. Prefer the push destination (upstream branch or remote.pushDefault) when one is set."
      - rank: NON-BLOCKING
        id: NB-3
        file: .aai/scripts/pr-platform.mjs
        line: 136
        issue: "`gh pr list` has the default limit of 30. This was already so on main, but the exclusion now relies on the own PR being in that page. If it is not, the own PR cannot be excluded, and the check that stops on conflict is no more reliable than before. Not a regression; noting it only because D1 depends on completeness."
        failure_scenario: "A repository with more than 30 open PRs. Not worse than before."
        disposition: "No action in this ride."
      - rank: NON-BLOCKING
        id: NB-4
        file: docs/specs/SPEC-0413-spec-pr-false-stops.md
        line: 31
        issue: "'Add a function or a setting' is ambiguous against the new helpers and the new NOTE line on stdout. A reader of the Won't do list could count them as a violation."
        failure_scenario: "A later audit or the validator reads 'no new function' literally."
        disposition: "Clarify in the spec or the close note: no new capability, flag or setting."
    positive_checks:
      - "I looked for a case that stopped correctly on main and passes now. I found none beyond the intended D3 widening, which is stricter."
      - "Restamp: a candidate is used only when its numbered text occurs in the spec and the stored hash is reproduced exactly (spec-amend.mjs:1520-1550), so a wrong number, an unlinked document or a hidden edit stays in the contract lane (TEST-9704)."
      - "Own PR: the exclusion needs both the head branch and the head repository to match. A fork, another repository, a deleted head repository (null becomes 'undefined/undefined'), another case and a detached HEAD all still stop (TEST-9702)."
      - "D3 callers: `--base-ref` that does not resolve still reaches docs-audit unchanged (the ancestor probe returns 128, which is not 0). The recorded-base and HEAD-on-base behaviour is unchanged."
      - "D4: the one-document exception requires equal binding strings, readable level-0 frontmatter and the hash check. Quoted, commented or missing levels are refused, which is conservative (TEST-9709)."
      - "D5: `none` followed by a list is the only changed condition. A label without `none` still claims its list (TEST-9710)."
      - "Callers of the changed functions: githubRepoSlug is re-exported from platform-adapter.mjs, and every importer (merge-cleanup, intake-doc-submit, pr-resume, live-project-platform) still resolves it."
      - "Stranded intakes: docs-audit marks the section 'Report-only' and it does not feed the verdict count, so dropping its rows from the findings list loses no blocking input (docs-audit.mjs:832-838)."
      - "Tests that would stay green with a fix removed: none found. The mutations named in the spec map to assertions that fail without the fix (TEST-9706 asserts exit 1 and a NOTE for branch, detached, behind and --base-ref)."
    docs_claims:
      - "CHANGELOG.md, docs/product/ride-completion.md and the code comments match the code, except NB-1: 'compares with an empty difference' is true on a clean tree only."
      - "EVENTS.jsonl: the docs_audit event (08:30:47) sits after a doc_lifecycle event (08:30:57). Timestamps are out of order. Cosmetic, and the ledger is append-only."
  cannot_verify:
    - { claim: "Red-on-main and mutation evidence for TEST-9701..9710", closes_with: "The validator reading docs/ai/tdd/spec-pr-false-stops/ (gitignored, not in this clone) and running mutation-gate.mjs --spec." }
    - { claim: "The real gh output shape for headRepository and headRepositoryOwner on the author's gh version, including a deleted head repository", closes_with: "One run of `gh pr list --json headRefName,headRepository,headRepositoryOwner` against a real repository. Tests use a stub." }
    - { claim: "The closing of the seven registry follow-ups (TEST-029 in test-aai-follow-ups.sh)", closes_with: "The close ceremony. Known and expected: TEST-029 fails until then." }
    - { claim: "No regression in suites other than the ones I ran", closes_with: "The pre-close full sweep. I ran no full sweep." }
  overall: pass
```

## Suites run

I ran each suite alone with `env -u AAI_ROLE`:

| Suite | Result |
|---|---|
| `test-aai-pr-platform.sh` | pass |
| `test-aai-outcome-backcheck.sh` | pass |
| `test-aai-spec-amend.sh` | pass |
| `test-aai-follow-ups.sh` | fails only at TEST-029, which is known and expected; TEST-9710 passes |
| `test-aai-golden-flow.sh` (TEST-9705/9706/9707, selected) | pass |

I changed no tracked file.

## NON-BLOCKING dispositions

- NB-1: promote to a follow-up, or fix in tree.
- NB-2: promote to a follow-up.
- NB-3: no action.
- NB-4: fix the wording in the spec or the close note.

Model: claude-sonnet-5-5

## Delta review (head judged: `a0f00447`)

Overall verdict: **pass**. The head is "test(pr): run the new checks without a cd inside a substitution".

**What I checked**, limited to the branch's own commits `48cfb8bd` and `a0f00447`. I left out the content that came from origin/main in merge `9b377fc3`.

- **`?? ''` in `.aai/scripts/pr-platform.mjs` (`isOwnPr`)**: this is a hardening, not a behaviour change.
  - A deleted head repository now builds "/" or "/name", where it built "undefined/undefined" before.
  - Neither can equal the own slug. `githubRepoSlug` only returns a two-part `owner/repo`, so the missing-repository case still stops.
  - TEST-9701 and TEST-9702 pass at this head, including the deleted-head-repository arm.
- **`.aai/scripts/nothing-left-behind.mjs` comment and the `CHANGELOG.md` sentence**: the comment now says the difference has uncommitted files only, and the CHANGELOG adds that this also applies to a branch with no commit of its own yet. Both match what I reproduced for NB-1. The NB-1 wording is therefore closed. The behaviour I reproduced (an inherited-dirty file on a branch with no commit stays unscoped) is now disclosed and still stricter than before, so I take it as intended.
- **The two rewritten test lines**: `tests/skills/test-aai-pr-platform.sh` (`own_pr_check`) and `tests/skills/test-aai-golden-flow.sh` (TEST-9707 precondition) now run the `cd` in a subshell with output to a file. Assertions and inputs are unchanged. TEST-9701, TEST-9702 and TEST-9707 pass.
- **Ledger lines**: `docs/ai/decisions.jsonl` gains two follow-ups, `fu-shared-page-own-pr-push-target` (NB-2, NB-3) and `fu-restamp-flow-style-links`. Both are well-formed single lines. `docs/ai/EVENTS.jsonl` has no branch-side change in the delta. A one-line difference showed in my first comparison, but it came from the other side of the merge, not from the branch.
- **Known-failure check**: `test-aai-follow-ups.sh` printed no FAIL at this head, so TEST-029 now passes with the registry closed. I did not re-run the other suites, and I ran no full sweep.

**New findings:** none. My NB-1 is closed by the comment and CHANGELOG correction. NB-2 and NB-3 are tracked as `fu-shared-page-own-pr-push-target`. NB-4 (the "no new function" wording) is unchanged.

Model: claude-sonnet-5-5
