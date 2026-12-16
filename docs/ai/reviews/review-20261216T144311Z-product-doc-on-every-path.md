```yaml
review:
  scope: "origin/main...HEAD (merge-base ce5ef61f, head 013bd5a0), branch change/product-doc-on-every-path; ledgers docs/ai/*.jsonl and docs/INDEX.md excluded from code-quality judgement"
  spec: docs/specs/SPEC-DRAFT-spec-product-doc-on-every-path.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/lib/product-doc-decision.mjs:298-299 refuse (capability or declared path only); product-doc-check.mjs:86 exit 3; close-work-item.mjs:1962-1966 exit 3 before any write; TEST-7900, TEST-7910, TEST-7912 green (this review's run)" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "product-doc-decision.mjs:31,46-53 skip parse, :279 pass; append-event.mjs:139-141; close-work-item.mjs:2174-2179 flags on plan[0] only; TEST-7901, TEST-7902 green" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "check and close both call scopeFiles+evaluateDecision (product-doc-check.mjs:69-76, close-work-item.mjs:1954-1961); SKILL_PR.prompt.md:190-202 step 3c; SKILL_SHIP.prompt.md:107-110 pointer; TEST-7903, TEST-7904, TEST-7909 green" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "five templates seed user_visible: undecided, SPEC_TEMPLATE also product_doc: undecided; INTAKE_COMMON PRODUCT-DOC DECISION block; PLANNING tail; product-doc-decision.mjs:59-77, :276-277; TEST-7905 green" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "product-doc-decision.mjs:193-211 globs, :268-274 FLAG over the scope file list; project-config.mjs product_docs section (inline and block, unknown key = error); TEST-7906, TEST-7911 green" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "product-doc-decision.mjs:314-358; docs-audit.mjs runProductCoverage; generate-overview.mjs productCoverage + section; TEST-7907 green" }
      - { ac: Spec-AC-07, call: compliant,
          citation: "AGENTS.md:52, PLAYBOOK.md:25, BRIEF_TEMPLATE.md:26 carry 'product-doc obligation'; diet ledger + TEST-012 pin; PROFILES core x2; TEST-7908 green; governance suites per VALIDATION-20261216T134957Z (not re-run here)" }
      - { ac: confirmed-scope, call: compliant,
          citation: "every changed path maps to the spec Surface list: scripts/templates/prompts -> Will do 1-6; test-aai-close-work-item/merge-cleanup/pr-preflight/prompt-diet + pin + diet ledger + suite-map -> Will do 3 / governance rows; docs/INDEX.md, docs/ai/EVENTS.jsonl, docs/ai/decisions.jsonl, the round-1 review report, the spec, CHANGE-0306 frontmatter -> ride-records row. No unannounced extra." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/product-doc-decision.mjs, line: 179,
          issue: "NB1: the scope file list is the union of the sources that happen to be present, so one non-empty source that omits the product doc refuses even when the branch itself changed that doc. A product doc committed earlier on the ride branch is in none of the sources that SKILL_PR's 3c check and 4c close consult: no --commit is passed, links.commits is empty before the first close, and nothing is staged. A STATE code_review.scope written as a path list (the usual form; this ride's own scope is one) then decides alone, and the REFUSE text tells the operator to write a doc that the branch already changed. The same shape applies to a manual close on a checkout with unrelated staged files and no --commit.",
          failure_scenario: "Worktree ride: a wip commit adds docs/product/widget-board.md together with code, a later wip commit adds more code; STATE current_focus.ref_id = widget-board, code_review.scope = 'src/w.js src/w2.js docs/specs/...'; nothing staged. `product-doc-check.mjs --ref widget-board --spec widget-board-spec` (SKILL_PR 3c form) exits 3 REFUSE 'has no docs/product/** change'; `close-work-item.mjs --dry-run` productDocDecision.verdict = refuse. The same tree with code_review.scope = 'origin/main...HEAD' passes. Repro: scratchpad cr2-pdd/run.sh case R2, output repro-output.txt. Fails closed, and the workaround is cheap (re-stage the doc, or pass --commit <sha>). Amendment 2 specifies this behaviour literally, which is why this is not BLOCKING." }
  cannot_verify:
    - { claim: "Behaviour on a scratch downstream install (spec Verification: aai-sync install, coverage + check run there)",
        closes_with: "the validator's downstream-install evidence or a run of both commands on an aai-sync scratch install" }
    - { claim: "Linux/Windows CI behaviour of the git calls (git show -m --first-parent --name-only, diff --cached, quotePath) and of the new fixtures",
        closes_with: "green CI on the PR head" }
    - { claim: "Full-sweep non-regression (this review ran only test-aai-product-docs.sh and test-aai-close-work-item.sh)",
        closes_with: "the pre-PR full sweep with AAI_TEST_TIMEOUT=3600 under a sweep slot" }
    - { claim: "The ride's own product doc (docs/product/product-docs-enforced.md), USER_GUIDE and CHANGELOG entry listed in the Surface list are not in the diff yet",
        closes_with: "SKILL_PR steps 3b/3c output on the PR head, with product-doc-check.mjs PASS for this ref" }
    - { claim: "That agents follow SKILL_PR 3c's stage-and-re-audit instruction (prompt behaviour)",
        closes_with: "a dogfood /aai-pr ride with a user-visible scope and a check that the content commit contains the product doc" }
  overall: pass
```

# Code review: product-doc-on-every-path (round 2)

security_relevant: false

- Scope: `git diff origin/main...HEAD` in `/Users/ales/Projects/aai-worktrees/product-doc-on-every-path`. HEAD is 013bd5a0 and the merge base is ce5ef61f. Worktree mode (STATE `worktree.user_decision: worktree`). `git status --porcelain` showed only `docs/ai/EVENTS.jsonl` modified. I excluded the ledgers and `docs/INDEX.md` from the code-quality judgement.
- Spec: `docs/specs/SPEC-DRAFT-spec-product-doc-on-every-path.md`, frozen, including Amendment 2. Intake: `docs/issues/CHANGE-0306-product-doc-on-every-path.md`. Its Confirmed Scope is present and unchanged.
- Dispatch note (anti-gaming record): the dispatch named validation NBs V5-NB1..4 as already filed and asked that they not be raised as BLOCKING unless worse than described. I reviewed the full scope anyway. NB1 below is a separate path, not one of those four.

## Round-1 B1: resolved

Amendment 2 removed the git-wide inference. `scopeFiles` (product-doc-decision.mjs:163-189) unions only these sources:
- the delivery commits' own file lists
- both docs' `links.commits`
- the STATE `code_review.scope` for this ref
- the staged index

No source lists unstaged or untracked files, so working-tree noise no longer decides the verdict.

Checked by repro case R1, a merged main with an untracked file and a modified tracked file:
- With `--commit <merge sha>`, the check passes through the commit's file list.
- Without `--commit`, the check passes through the existence fallback and prints the NOTE.

`close-reconcile.mjs:850` always passes `--commit <deliverySha>`. The stray-doc false pass is closed too: only the capability path or the declared path counts (`:298`, TEST-7912).

Prior NBs:
- NB1 (3c staging): fixed. SKILL_PR.prompt.md:196-199 now stages the doc and re-runs the audit.
- NB2 (SHIP wording): fixed. SKILL_SHIP.prompt.md:107-110 now says the decision is made at Planning.
- NB3 (`--base` typo): superseded. `--base` is gone and is now an unknown-argument usage error (exit 2).
- NB4: filed as `fu-pdd-declared-path-vs-capability`.

## AC table walk

| AC | Call | Citation |
|----|------|----------|
| Spec-AC-01 | compliant | Refuse at product-doc-decision.mjs:298-299. The check exits 3. The close exits 3 before any write (close-work-item.mjs:1962). TEST-7900/7910/7912 green. |
| Spec-AC-02 | compliant | Skip parse at :31/:46. Event flags are set on the primary doc only (close-work-item.mjs:2174-2179). TEST-7901/7902 green. |
| Spec-AC-03 | compliant | One shared evaluator and one shared `scopeFiles`. SKILL_PR 3c and the SKILL_SHIP pointer. TEST-7903/7904/7909 green. |
| Spec-AC-04 | compliant | Templates are seeded, INTAKE_COMMON and PLANNING text added, and legacy means no `user_visible` key on either doc. TEST-7905 green. |
| Spec-AC-05 | compliant | Globs and the FLAG run over the same scope list. The parser accepts the inline and block forms and rejects an unknown key. TEST-7906/7911 green. |
| Spec-AC-06 | compliant | Coverage module, the docs-audit flag and the overview section. TEST-7907 green. |
| Spec-AC-07 | compliant | AGENTS, PLAYBOOK and BRIEF_TEMPLATE carry the phrase. Ledger, pin and PROFILES updated. TEST-7908 green. |
| confirmed-scope | compliant | Every changed path maps to the Surface list (see YAML). |

Contract lines: every exact line in D2, Amendment 2, D4 and D7 is present verbatim (checked with grep -F). The Amendment 1 line `if (mb === head) …` is absent. That is expected, because Amendment 2 supersedes Amendment 1's merge-base rule.

Deviations from the frozen spec: none. Validation V5-NB4 (`fu-pdd-spec-risks-amendment-2`) already records that the Residual risks text is stale after Amendment 2.

Tests run in this review:
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-product-docs.sh`: ALL TESTS PASSED, rc=0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-close-work-item.sh`: ALL TESTS PASSED, rc=0, 83 PASS.

## Findings

### BLOCKING

None.

### NON-BLOCKING

**NB1 (P2): a product doc committed earlier on the ride branch is invisible to the 3c check and the 4c close.**

Where: product-doc-decision.mjs:179 and the SKILL_PR 3c/4c invocations, which pass no `--commit`.

Cause: the file list is the union of whichever sources are present. When a STATE `code_review.scope` path list for the focused ref is the only non-empty source and it does not name the doc, the verdict is REFUSE. The text then reads "has no docs/product/** change", even though the branch did change the doc.

Repro: case R2 in `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/cr2-pdd/run.sh`, output in `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/cr2-pdd/repro-output.txt`. Results: check rc=3, close `--dry-run` verdict refuse. The same tree with the scope token `origin/main...HEAD` passes.

Why it is not BLOCKING:
- It fails closed and leaves no false record.
- The canonical flow writes the doc at 3c and stages it, so the common path passes.
- Amendment 2, an owner decision, specifies these exact sources.

It is still a realistic path: this spec's own Surface list lets the ride change its product doc, and worktree rides commit wip.

How it differs from V5-NB3: that item is a re-close; this is a first close.

Recommended disposition: promote to a follow-up (suggested: `fu-pdd-branch-committed-doc-unseen`, P2). Two possible fixes:
- Name the remedy in the REFUSE text ("or pass --commit <sha> of the commit that changed it / stage it").
- Have SKILL_PR 3c pass `--commit` for each branch commit.

Either one needs a spec-level decision because it touches Amendment 2's source list. An interim alternative is remediate-in-tree on the prompt only: 3c says "if the doc was already committed on this branch, pass `--commit <that sha>`".

Not re-raised (already filed): `fu-pdd-inline-links-commits`, `fu-pdd-state-scope-not-touched`, `fu-pdd-reclose-without-commit`, `fu-pdd-spec-risks-amendment-2`, `fu-pdd-declared-path-vs-capability`, `fu-pdd-explicit-base-unresolved`, `fu-pcov-capability-from-spec`. None turned out worse than described.

Checked and found sound:
- `--stamp-pr` returns before the decision block (close-work-item.mjs:1891).
- Commit sha shape is validated before git runs (`:91`). An unresolvable sha is skipped with a NOTE.
- STATE scope: a `..` / `.` path segment is rejected, an option-like token is skipped, a range that does not resolve becomes a NOTE, and the folded `>-` scope parses.
- A deleted doc is filtered out by the existence check.
- The dry-run JSON `productDocDecision` does not change the exit code.
- A skip silences the SPEC-0092 section gate.
- project-config strictness holds and existing configs parse unchanged.
- The pin re-entry text matches the diff (exit contract unchanged, decision evaluated before the snapshot).

## cannot_verify

See the YAML block:
- the downstream scratch install
- CI on Linux and Windows
- the full sweep
- the ride's own product doc, USER_GUIDE and CHANGELOG, which SKILL_PR 3b/3c has not written yet
- whether agents follow the 3c staging instruction

## Warning dispositions (H6)

- NB1: promote to a follow-up (suggested `fu-pdd-branch-committed-doc-unseen`, P2), filed by the orchestrator. The alternative is remediate-in-tree with the one-sentence SKILL_PR 3c note above, plus its diet-ledger credit.

## Next steps

1. The orchestrator files NB1's follow-up, or folds the prompt sentence in.
2. Run the pre-PR full sweep. Then in SKILL_PR, write `docs/product/product-docs-enforced.md`, the USER_GUIDE text and the CHANGELOG heading at 3b/3c, and confirm `product-doc-check.mjs --ref product-doc-on-every-path --spec spec-product-doc-on-every-path` prints PASS.
