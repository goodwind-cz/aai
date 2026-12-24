# Code review round 2, tests-audit-first-batch: FAIL

security_relevant: false

```yaml
review:
  scope: working tree of fix/tests-audit-first-batch against 8b2e5bd46e752766ffbba323da4198a60b7ab315
  spec: docs/specs/SPEC-0398-spec-tests-audit-first-batch.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "test-aai-constitution.sh test_010_strict_audit is the only one left; TEST-010 rc 0; removal-proof.log" }
      - { ac: Spec-AC-02, call: compliant, citation: "tests/skills/lib/nested-suite-fail.sh:22, equal to the base copy; TEST-404 rc 0; test_449 gone" }
      - { ac: Spec-AC-03, call: compliant, citation: "tests/skills/test-aai-close-work-item.sh:3281-3291; TEST-006 rc 0; no other reference left" }
      - { ac: Spec-AC-04, call: non-compliant, citation: "tests-audit-core.mjs:187, :230-233, :159-162; repro B1 and B2 exit 1. TEST-9407, 9408 and 9409 pass but use other shapes" }
      - { ac: Spec-AC-05, call: compliant, citation: "validation round 3 sweep rc 0, 155 passed, 1 skipped; TEST-487 rc 0; row stays planned until close" }
      - { ac: confirmed-scope, call: compliant, citation: "all 20 changed paths map to a Will do item or its documents and evidence; map below" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B1, file: .aai/scripts/lib/tests-audit-core.mjs, line: 187,
          issue: "A message inside a one-line substitution or a quoted argument has its TEST id masked, although the id is data",
          failure_scenario: "Two tests build out=\"$(echo \"INFO: x\"; echo \"FAIL TEST-1\")\" with ids 1 and 2 and pass it to a tool; they are reported as duplicates",
          backed-by: "repro docs/ai/reviews/review-tests-audit-first-batch-20261223T122500Z-repro.sh" }
      - { rank: BLOCKING, id: B2, file: .aai/scripts/lib/tests-audit-core.mjs, line: 233,
          issue: "Some suite values are dropped or cut before the comparison",
          failure_scenario: "Two suites set F=\"$(mktemp -d)/case1.json\" and \"$(mktemp -d)/case2.json\"; tests that read F are reported as duplicates",
          backed-by: "repro docs/ai/reviews/review-tests-audit-first-batch-20261223T122500Z-repro.sh" }
      - { rank: NON-BLOCKING, id: NB1, file: docs/product/tests-audit.md, line: 86,
          issue: "The limits do not name a helper with the same text that reads another suite value, or a variable reassigned between two calls in one file",
          failure_scenario: "Two suites share run_tool() { node \"$TOOL\" \"$@\"; } over different TOOLs; tests that call it are reported, and the operator finds no warning" }
      - { rank: NON-BLOCKING, id: NB2, file: docs/specs/SPEC-0398-spec-tests-audit-first-batch.md, line: 153,
          issue: "The residual-risk text on heredocs is out of date, and the product doc does not name the limit that remains",
          failure_scenario: "The spec says bodies differing only in a heredoc can be a false pair; the code now compares them. A suite value set from a heredoc is still not compared" }
  cannot_verify:
    - { claim: "The strict audit still blocks every pull request on GitHub (doc-numbering job is a required check)",
        closes_with: "the branch protection settings of main; no GitHub calls were allowed here" }
    - { claim: "The edited suites pass on Linux",
        closes_with: "the pull request's CI run" }
  overall: fail
```

Reviewed against the frozen spec and the intake. Repro: `docs/ai/reviews/review-tests-audit-first-batch-20261223T122500Z-repro.sh <repo root> B1|B2|NB1|NB2`; exit 1 means the defect is present.

## What is right

- Round 1 B1, B2 and NB3 no longer reproduce. NB1 is corrected in D3 with follow-up `fu-suite-map-nested-suite-fail`, NB2 is a named limit, and the report takes 2.6 s (NB4).
- On the base commit the old rule gives six duplicate findings and the new one four: exactly the two false pairs are gone.
- The removals are sound and unchanged since round 1.

## Blocking findings

None of these shapes causes a false finding in the current suites (the report lists no duplicate), the old rule had them too, and the tool never edits a function finding. They block because Spec-AC-04 says the audit SHALL NOT report such pairs, and neither the spec nor the product doc lists them as limits.

**B1. An id in a one-line substitution or a quoted argument is masked** (`tests-audit-core.mjs:187`). `MESSAGE_RE` accepts a message after `;`, `&&` or `||` without checking whether that point is inside `$(...)`, `<(...)` or quotes. `capturesOutput` only looks at constructs still open at the end of a line. The product doc says an id "passed to a command" counts as a difference.
Fix: mask only when the text before the message leaves no quote or parenthesis open. I tried this in the scratch clone using `scanShell`: all three shapes are fixed and the four real findings on the base commit remain.

**B2. A suite value is dropped or cut** in four shapes:
- `:233`: a value that starts with `$(mktemp` becomes `<mktemp>` whole, so a differing suffix is lost. D5 equates only the substitution.
- `:230`: a line that starts with `local` is skipped whole, so `local d; TOOL=a.mjs` gives TOOL no value.
- `:231`: `export "TOOL=a.mjs"` is not seen as an assignment.
- `:162`: in `"$(grep "x # g1" f)"` the inner quote closes the outer one, and ` #` ends the value as a comment.

Fix the first two at least. For any shape judged not worth covering, narrow Spec-AC-04 and D5 by a recorded amendment and name it in the product doc.

To end the rounds: a text rule cannot cover all of Bash, so an unqualified SHALL NOT will keep finding counterexamples. I recommend fixing B1 structurally as above, fixing the cheap B2 shapes, and amending Spec-AC-04 to the forms D5 lists, with the rest disclosed as a heuristic limit.

## Non-blocking findings

**NB1. Two undisclosed limits.** A test that calls a helper with identical text over another `$TOOL` is reported; the product doc warns only about a helper with "another body". The same holds for `TOOL=a; test_1; TOOL=b; test_2` in one file. Disposition: remediate in tree, one sentence in the product doc and in D5.

**NB2. Heredoc wording.** The spec's "Material untested risk" says heredoc bodies are blanked before comparison. For test bodies that is no longer true (`:200`, and the heredoc shape in TEST-9407). Suite values from a heredoc are still blanked. Disposition: remediate in tree, in the same amendment, and name the limit in the product doc.

## Confirmed scope map

- Will do 1: debug-gate, verify-gate, advisory-skills and hooks-overlay suites.
- Will do 2: the new library, friction-wiring and feedback-upsert suites.
- Will do 3: branch-guard and close-work-item suites.
- Will do 4: `tests-audit-core.mjs`, test-canon suite, product doc.
- Documents and evidence: spec, CHANGELOG, INDEX, EVENTS, decisions, test-runs, the round 1 review and its repro. The three ledgers keep the base as an exact prefix.

## What was run

In a scratch clone with the diff applied: all seven Test Plan commands (rc 0 each); the debug-gate, verify-gate, advisory-skills and friction-wiring suites whole (rc 0 each); spec-lint (pass); `spec-amend list --strict` (exit 0; the owner's sign-off on the contract amendment is still owed); both repro scripts; the old and the new rule on the base commit. The mutation records for 9407 to 9409 carry the hash of the reviewed core. The full sweep and the other suites are taken from the validation report.

## Next steps

Remediate B1 and B2, take NB1 and NB2 in the same change, then re-validate and re-review.
