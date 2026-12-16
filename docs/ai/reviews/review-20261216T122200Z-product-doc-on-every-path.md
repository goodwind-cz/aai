```yaml
review:
  scope: "origin/main...HEAD (merge-base ce5ef61f, head 26916c88), branch change/product-doc-on-every-path; paths = STATE code_review.scope"
  spec: docs/specs/SPEC-DRAFT-spec-product-doc-on-every-path.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/lib/product-doc-decision.mjs:222 refuse; product-doc-check.mjs:82 exit 3; close-work-item.mjs:1962-1966 exit 3 before any write; TEST-7900 green (this review's run)" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "product-doc-decision.mjs:28,47 skip parse, :207 pass; append-event.mjs:139-141; close-work-item.mjs:2174-2179 flags on plan[0] only; TEST-7901, TEST-7902 green" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "check and close both call changedFiles+evaluateDecision; SKILL_PR.prompt.md step 3c; SKILL_SHIP.prompt.md step 4 pointer; TEST-7903, TEST-7904 green. Note: the verdict agrees only for the same tree state, see B1 for a tree state where both agree on the wrong verdict" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "templates seed user_visible/product_doc undecided; INTAKE_COMMON PRODUCT-DOC DECISION block; PLANNING tail; product-doc-decision.mjs:62-68 legacy/undecided, :204-205; TEST-7905 green" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "product-doc-decision.mjs:123-141 globs, :196-202 FLAG; project-config.mjs product_docs section (inline+block, unknown key = error); TEST-7906 green" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "product-doc-decision.mjs:240-284; docs-audit.mjs runProductCoverage; generate-overview.mjs productCoverage + section; TEST-7907 green; real repo run: 72 capabilities, 53 documented, 0 skipped, 19 missing, exit 0" }
      - { ac: Spec-AC-07, call: compliant,
          citation: "AGENTS.md:52, PLAYBOOK.md:25, BRIEF_TEMPLATE.md:26 carry 'product-doc obligation'; ledger entry + TEST-012 pin 93488; PROFILES core x2; TEST-7908 green; governance suites green per VALIDATION-20261216T121456Z (not re-run here)" }
      - { ac: confirmed-scope, call: compliant,
          citation: "every changed path maps to the spec Surface list: scripts/templates/prompts -> Will do 1-6; test-aai-close-work-item/merge-cleanup/pr-preflight/prompt-diet + pin + diet ledger -> Will do 3 / governance rows; docs/INDEX.md, docs/ai/EVENTS.jsonl, docs/ai/decisions.jsonl, the spec, CHANGE-0306 frontmatter -> ride-records row. No unannounced extra." }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/lib/product-doc-decision.mjs, line: 108,
          issue: "B1: on a checkout whose HEAD is already contained in the base (post-merge close on main, close-reconcile --apply, a manual close after merge, an idempotent re-run), the diff is computed against merge-base == HEAD, so it is just the working tree's unrelated dirty/untracked files. Any such file makes files non-empty, the existence fallback is skipped, and a scope whose product doc was merged (and whose spec even declares that path) is refused with exit 3 and a message telling the operator to write a doc that exists.",
          failure_scenario: "Merge a user-visible scope with docs/product/widget-board.md and spec product_doc: docs/product/widget-board.md; on main (HEAD == origin/main) leave any untracked or modified file (this repo's main checkout normally has EVENTS.jsonl/INDEX.md modified); product-doc-check.mjs exits 3 and close-work-item.mjs --ref widget --spec spec-widget exits 3 REFUSED (product-doc decision). Clean tree: both pass. Repro: scratchpad cr-pdd/run.sh, output repro-output.txt. Same root cause can also false-PASS: an unrelated untracked docs/product/<other>.md is taken as the scope's doc and recorded as product_doc_path." }
      - { rank: NON-BLOCKING, file: .aai/SKILL_PR.prompt.md, line: 190,
          issue: "NB1: step 3c runs after step 2 STAGE and step 3 AUDIT yet only says 'add it to the in-scope list and step 3's audit'; the check and the close count UNTRACKED files as touched (D3, TEST-7902 relies on it), so a product doc written at 3c but never staged passes both gates while the content commit (step 4) lacks it.",
          failure_scenario: "Agent follows steps in order: stages at 2, audits at 3, writes docs/product/x.md at 3c, check PASS, close PASS (4c stages 'the mutated doc(s) + EVENTS'), commit omits the product doc; worktree removed after merge -> the doc is lost and the close event records product_doc_path for a file that never shipped." }
      - { rank: NON-BLOCKING, file: .aai/SKILL_SHIP.prompt.md, line: 107,
          issue: "NB2: the pointer says SKILL_PR 3c 'writes the product doc or records the skip'; 3c only reads a skip, which Planning records in the frozen spec. The old ceremony-L0 / pure-internal carve was dropped without a replacement sentence.",
          failure_scenario: "A ship ride whose spec still reads product_doc: undecided for an internal scope reaches 3c expecting to record a skip there; 3c gives no instruction to do so, so the agent either edits the frozen spec mid-PR (undisclosed amendment) or writes a placeholder product doc." }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/product-doc-decision.mjs, line: 85,
          issue: "NB3: an explicit --base that does not resolve degrades to the existence fallback with a NOTE instead of a usage error.",
          failure_scenario: "product-doc-check.mjs --ref x --base origin/mian (typo) on a branch that did not touch an existing docs/product/x.md: prints NOTE + PASS instead of REFUSE." }
      - { rank: NON-BLOCKING, file: .aai/scripts/close-work-item.mjs, line: 1972,
          issue: "NB4: the decision may pass on a declared product_doc path different from docs/product/<capability>.md, while the SPEC-0092 section gate and the delivered_by stamp still key on the capability path.",
          failure_scenario: "spec product_doc: docs/product/board.md, capability widget-board, board.md in the diff: decision passes and records board.md; under product_doc_gate: enforce the section gate refuses 'no product doc at docs/product/widget-board.md' (exit 3), under report-only it warns falsely." }
  cannot_verify:
    - { claim: "Behaviour on a scratch downstream install (spec Verification: aai-sync install, coverage + check run there)",
        closes_with: "the validator's downstream-install evidence or a run of both commands on an aai-sync scratch install" }
    - { claim: "Linux/Windows CI behaviour of the git calls (quotePath, ls-files --others, symbolic-ref origin/HEAD) and of the new fixtures",
        closes_with: "green CI on the PR head" }
    - { claim: "Full-sweep non-regression (only test-aai-product-docs.sh was run in this review)",
        closes_with: "the pre-PR full sweep with AAI_TEST_TIMEOUT=3600" }
    - { claim: "That the 19 'missing' capabilities in this repo's coverage report are real gaps, not labelling artefacts (NB6 of validation)",
        closes_with: "a manual read of the 19 rows against docs/product/" }
    - { claim: "That agents follow SKILL_PR 3c's staging instruction (prompt behaviour, NB1)",
        closes_with: "a dogfood ride through /aai-pr with a user-visible scope and a check that the commit contains the product doc" }
  overall: fail
```

# Code review: product-doc-on-every-path (round 1)

security_relevant: false

- Scope: `git diff origin/main...HEAD` in `/Users/ales/Projects/aai-worktrees/product-doc-on-every-path` (HEAD 26916c88, merge-base ce5ef61f). Worktree mode (STATE `worktree.user_decision: worktree`). `git status --porcelain` showed only `docs/ai/EVENTS.jsonl` modified.
- Spec: `docs/specs/SPEC-DRAFT-spec-product-doc-on-every-path.md` (frozen). Intake: `docs/issues/CHANGE-0306-product-doc-on-every-path.md` (Confirmed Scope present).
- Dispatch note: the dispatch pre-listed known validation NBs (NB2, NB3, NB4, NB6) and asked not to re-raise them. Recorded per the anti-gaming contract; the full scope was reviewed anyway. None of the findings below duplicates them.

## AC table walk

| AC | Call | Citation |
|----|------|----------|
| Spec-AC-01 | compliant | decision refuse at product-doc-decision.mjs:222; check exit 3; close exit 3 before any write (close-work-item.mjs:1962). TEST-7900 green. |
| Spec-AC-02 | compliant | skip parse :28/:47; event flags on the primary only (close-work-item.mjs:2174-2179); append-event payload fields. TEST-7901/7902 green. |
| Spec-AC-03 | compliant | one shared evaluator; SKILL_PR 3c; SKILL_SHIP pointer. TEST-7903/7904 green. |
| Spec-AC-04 | compliant | seeded templates, INTAKE_COMMON/PLANNING text, legacy = no key on either doc. TEST-7905 green. |
| Spec-AC-05 | compliant | globs + FLAG; parser accepts inline/block, rejects unknown key; existing configs without `product_docs:` parse identically (additive return field only). TEST-7906 green. |
| Spec-AC-06 | compliant | coverage module, docs-audit flag, overview section. TEST-7907 green; real-repo run exits 0. |
| Spec-AC-07 | compliant | AGENTS/PLAYBOOK/BRIEF_TEMPLATE phrase; ledger + pin + PROFILES. TEST-7908 green; governance suites per validation round 3. |
| confirmed-scope | compliant | every changed path maps to the Surface list (see YAML). |

All seven D-section contract lines are present verbatim. `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-product-docs.sh` = ALL TESTS PASSED (this review).

Deviations from the frozen spec: none found. B1 is a defect in a behaviour D3 itself specifies (it treats only an EMPTY list as "already merged"); fixing it needs a disclosed spec amendment to D3.

## Findings

### BLOCKING

**B1 — false refusal (and possible false pass) when HEAD is already inside the base.**
`changedFiles` (product-doc-decision.mjs:103-115) takes `git merge-base HEAD <base>` and lists `git diff --name-only <mb>` plus untracked files. When HEAD is already contained in the base, mb == HEAD, and the list is only the working tree's unrelated dirty and untracked files. The existence fallback runs only when that list is empty. Any stray file therefore turns the post-merge path into "the diff shows no docs/product change": REFUSE with exit 3, telling the operator to write a doc that already exists and is even declared in the spec.
Paths affected: a manual close after merge (intake AC-003 names the manual close as an entrypoint), `close-reconcile.mjs --apply` (runs close-work-item on main for delivered-but-open items), and idempotent re-runs of close-work-item on main (before this change these returned "nothing to do", exit 0; now they exit 3). This repo's main checkout normally carries modified EVENTS.jsonl/INDEX.md, so the dirty state is the usual one.
Same root cause, opposite direction: an unrelated untracked `docs/product/<other>.md` in that checkout is accepted as the scope's doc and recorded as `product_doc_path`.
backed-by: repro `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/cr-pdd/run.sh` (output in `repro-output.txt` beside it). The fixture is the suite's own `pdd_make_base` with a merged documented scope. Clean main: check PASS. One untracked file: check rc=3, close rc=3 REFUSED (product-doc decision).
Fix direction (fixer's call, D3 amendment): treat "HEAD is an ancestor of the base" as the already-merged case regardless of working-tree noise, and keep inline rides (uncommitted work on main) gated some other way. Or, in close-work-item, when `--commit` is already on the upstream default ref (the predicate `emitPostMergeCloseWarning` already computes), take the delivery commit's own file list (`git diff-tree --no-commit-id --name-only -r <commit>`) instead of the working tree. A regression case should pin both the dirty-main refuse and the stray-doc false pass.

### NON-BLOCKING (recommended dispositions)

- **NB1 (P2): SKILL_PR 3c order vs staging.** 3c comes after STAGE (2) and AUDIT (3). The check and the close count untracked files, so a product doc written at 3c but never staged passes both gates and is missing from the commit. Disposition: remediate in tree. 3c should say to stage the doc (pin-guarded `git add`) and re-run step 3's audit, or move before step 2. If the prompt edit is deferred, promote to a follow-up (`fu-pr-3c-stage-product-doc`).
- **NB2 (P3): SKILL_SHIP step 4 text.** It says 3c "records the skip", but the skip is recorded at Planning. The old L0/internal carve is gone without a replacement sentence. Disposition: remediate in tree together with NB1, since the same diet-ledger bump covers both.
- **NB3 (P3): unresolvable explicit `--base` falls back silently.** Disposition: accepted residual: "an explicit --base typo degrades to the NOTE-marked existence fallback; P3 assurance strength, no observed bite, no false record". Or fold into the B1 fix by making an explicit unresolvable `--base` exit 2.
- **NB4 (P3): a declared path other than `docs/product/<capability>.md` passes the decision, but the SPEC-0092 gate and the delivered_by stamp still key on the capability path.** D1 defines the declared path as `docs/product/<capability>.md`, so other values are off-contract. Disposition: promote to a follow-up (`fu-pdd-declared-path-vs-capability`). Or reject a declared path that does not equal the capability path.

Not re-raised (validation NB2/NB3/NB4/NB6): carried as the validator recorded them.

Checked and found sound: legacy safety (no `user_visible` key on either doc means no finding and no event field; a hand-set `user_visible: true` doc is gated, and that is disclosed in Residual risks and the test_016/017/029 edits); deleted docs (the `exists` filter); renamed docs (`git diff` reports the new name); quotePath; no origin and empty diff (both fall back with a NOTE); event flags on `plan[0]` (the primary) only; dry-run JSON `productDocDecision` with an unchanged exit code; skip silences the SPEC-0092 gate; glob escaping and the `**`, `**/` and `*` semantics; config parser strictness (repeated section/key, item outside the key, empty glob, unknown key all error; existing configs unchanged); the capability slug is validated before any path join.

## cannot_verify

See the YAML block: downstream scratch install, CI platforms, full sweep, the real-corpus "missing" rows, and agent adherence to 3c.

## Next steps

1. Remediate B1 with a disclosed D3 amendment and a regression case (dirty-main refuse plus stray-doc false pass), and re-pin close-work-item only if that file changes.
2. Fold NB1 and NB2 into the same remediation (prompt text + diet-ledger entry), or file them as follow-ups. Record NB3 and NB4 per the dispositions above.
3. Re-review: one pass, the B1 hunk and the prompt edits.
