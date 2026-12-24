# Code review round 3, tests-audit-first-batch: FAIL

security_relevant: false

```yaml
review:
  scope: working tree of fix/tests-audit-first-batch against 8b2e5bd46e752766ffbba323da4198a60b7ab315
  spec: docs/specs/SPEC-0398-spec-tests-audit-first-batch.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "only tests/skills/test-aai-constitution.sh defines a strict-audit function; TEST-010 rc 0; removal-proof.log" }
      - { ac: Spec-AC-02, call: compliant, citation: "tests/skills/lib/nested-suite-fail.sh:22 is the only definition; TEST-404 rc 0; test_449 gone" }
      - { ac: Spec-AC-03, call: compliant, citation: "tests/skills/test-aai-close-work-item.sh:3281-3291; TEST-006 rc 0; no other reference in the two suites" }
      - { ac: Spec-AC-04, call: non-compliant, citation: "tests-audit-core.mjs:205, :218, :236, :260; repro B1 and B2 exit 1 on forms D5 lists. TEST-9407, 9408 and 9409 rc 0 but use other spellings" }
      - { ac: Spec-AC-05, call: compliant, citation: "validation round 4 sweep rc 0, 155 passed, 1 skipped; TEST-487 rc 0; row stays planned until close" }
      - { ac: confirmed-scope, call: compliant, citation: "all 23 changed paths map to a Will do item or its documents and evidence; map below" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B1, file: .aai/scripts/lib/tests-audit-core.mjs, line: 205,
          issue: "A line that starts with # inside a multi-line quoted argument is dropped as a comment, so the id or text on it is not compared",
          failure_scenario: "Two tests pass a quoted Markdown document with the heading '# TEST-1 title' and '# TEST-2 title' to a tool; they are reported as duplicates",
          backed-by: "repro docs/ai/reviews/review-tests-audit-first-batch-20261223T144516Z-repro.sh" }
      - { rank: BLOCKING, id: B2, file: .aai/scripts/lib/tests-audit-core.mjs, line: 218,
          issue: "A value or name in three listed forms is cut or not seen: export \"NAME=value\" (also :218), NAME[i]=value (:236), a name in (( )) (:260)",
          failure_scenario: "Two suites set export \"T=build #1\" and export \"T=build #2\"; tests that read T are reported as duplicates",
          backed-by: "repro docs/ai/reviews/review-tests-audit-first-batch-20261223T144516Z-repro.sh" }
      - { rank: NON-BLOCKING, id: NB1, file: docs/specs/SPEC-0398-spec-tests-audit-first-batch.md, line: 93,
          issue: "D5 lists forms but not the spellings it covers; six less common spellings of listed forms are still reported",
          failure_scenario: "mkdir -p d && exec > d/f, then echo \"PASS TEST-1\" against TEST-2: reported, because only exec at the start of a line counts" }
  cannot_verify:
    - { claim: "The strict audit still blocks every pull request on GitHub (doc-numbering job is a required check)",
        closes_with: "the branch protection settings of main; no GitHub calls were allowed here" }
    - { claim: "The edited suites pass on Linux",
        closes_with: "the pull request's CI run" }
  overall: fail
```

Reviewed against the frozen spec with the owner's narrowed Spec-AC-04, and the intake. Repro: `docs/ai/reviews/review-tests-audit-first-batch-20261223T144516Z-repro.sh <repo root> B1|B2|NB1`; exit 1 means the defect is present.

## What is right

- The seven blocking shapes of round 2 are fixed. The two old limits (same helper text over another value, value from a heredoc) are now named in D5 and the product doc.
- The new rule removes exactly the two false pairs on the base commit (6 findings to 4). It reports no duplicate on the current tree, in about 3 seconds.
- The removals, the shared helper and the stale references are sound. I found no defect there.

## Blocking findings

Neither gives a false finding in the current suites, the old rule had both, and the tool never edits a function. They block because D5 lists these forms and Spec-AC-04 says SHALL NOT for them.

**B1. A # line inside quotes is treated as a comment** (`tests-audit-core.mjs:205`). `normalizeBody` drops every line that starts with `#` without checking whether a quote is still open. D5 lists an id "inside a quoted argument or a quoted program". This is an ordinary spelling here: 10 lines in the current test bodies start with `#` inside a quote, for example the requirement headings at `tests/skills/test-aai-delta-stage2.sh:109`. None of them holds a TEST id today. Text other than an id is lost the same way.

**B2. Three listed forms lose the value or the name:**
- `:218`: `export "T=build #1"` is read without its opening quote, so the value ends at ` #`, or at the end of the first line if it spans lines.
- `:236`: `T[${#T[@]}]=a.mjs`, the usual Bash 3.2 append, is not seen as an assignment, because the index pattern stops at the first `]`.
- `:260`: in `(( ((n)) <= LIMIT-1 ))` reading stops at the inner `))`, and `LIMIT` next to `-` is not picked up by the fallback.

Suggested fix, tried on a scratch copy: carry the open quotes across lines before dropping a `#` line; start the value of a quoted export with its quote open; allow one nested bracket in the index; read `((` to the end of the line. About six changed lines. Both repros then exit 0, TEST-9407, 9408 and 9409 pass, and the base commit still gives the four real findings.

## Non-blocking finding

**NB1. D5 does not say which spellings it covers.** Still reported: `exec` after `&&`; a heredoc opened with `<<\EOF`, or on a line with `(( ))`, whose text looks like a message; `(( ))` over two lines with `LIMIT-1`; `printf -v "T"`; `x\ #1`. The suites do not use these in a way that bites, so I do not block on them, but a literal reading of D5 includes them, and a further review could find more.
Disposition: remediate in tree. Add one sentence to D5 and the product doc: a listed form is promised in the spelling of its fixture in TEST-9407 and TEST-9408, and any other spelling is a known limit. This changes the contract, so it needs an owner-signed amendment. If the owner signs that sentence, B1 and B2 can also be closed by it instead of by code; I recommend fixing B1 anyway.

## Confirmed scope map

- Will do 1: debug-gate, verify-gate, advisory-skills and hooks-overlay suites.
- Will do 2: the new library, friction-wiring and feedback-upsert suites.
- Will do 3: branch-guard and close-work-item suites.
- Will do 4: `tests-audit-core.mjs`, test-canon suite, product doc.
- Documents and evidence: intake, spec, CHANGELOG, INDEX, EVENTS, decisions, test-runs, two earlier reviews and their repros. The three ledgers keep the base as an exact prefix.

## What was run

In a scratch clone with the diff applied: all seven Test Plan commands (rc 0 each); spec-lint (pass); `spec-amend list --strict` (exit 0; the D3/D5 amendment of 11:02:27Z still waits for the owner's sign-off under `fu-amend-spec-tests-audit-first-batch`); the round 2 repro; 137 fixture pairs of my own (34 reported; the relevant ones are above, the rest are contrived or unlisted); the old and the new rule on the base commit. The full sweep is taken from validation round 4; its proof commit differs from the reviewed tree only in two ledgers.

## Next steps

Fix B1 and B2 with a fixture each, settle NB1 by the amendment, then re-validate and re-review the change.
