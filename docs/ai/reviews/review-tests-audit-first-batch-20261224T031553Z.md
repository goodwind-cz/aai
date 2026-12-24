# Code review round 5, tests-audit-first-batch: PASS

security_relevant: false

```yaml
review:
  scope: PR 764, git diff 3576660f3662180b353588f473f9ecede053eca2 c6ed69b3e534f6456af320e7369540b321505c44
  spec: docs/specs/SPEC-0398-spec-tests-audit-first-batch.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "tests/skills/test-aai-constitution.sh:223 is the only strict-audit function; TEST-010 rc 0; removal-proof.log" }
      - { ac: Spec-AC-02, call: compliant, citation: "tests/skills/lib/nested-suite-fail.sh:22 is the only definition, equal to both removed copies, sourced by both suites; TEST-404 rc 0" }
      - { ac: Spec-AC-03, call: compliant, citation: "tests/skills/test-aai-close-work-item.sh:3281-3291; TEST-006 rc 0; no reference left in either suite" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-9407, 9408 and 9409 rc 0; on the base tree the new rule drops exactly the two false pairs and keeps the four real findings" }
      - { ac: Spec-AC-05, call: compliant, citation: "validation round 6 sweep on c6ed69b3: rc 0, 155 passed, 1 skipped; TEST-487 rc 0" }
      - { ac: Spec-AC-06, call: compliant, citation: "tests/skills/suite-map.yaml:571 and :734; TEST-9410 rc 0, and FAIL when either glob is dropped or widened to lib/**" }
      - { ac: confirmed-scope, call: compliant, citation: "all 34 changed paths map to a Will do item or its documents and evidence; map below" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, id: NB1, file: docs/product/tests-audit.md, line: 98,
          issue: "The list of cases in which a real duplicate is missed is incomplete, but reads as the full list",
          failure_scenario: "Two tests with the same body differ only in echo \"TEST-1 x\" against echo \"TEST-2 x\"; the report does not name them, and no listed case tells the operator why" }
  cannot_verify:
    - { claim: "The strict audit blocks every pull request on GitHub (the doc-numbering job is a required check)",
        closes_with: "the branch protection settings of main; no GitHub calls were allowed here" }
    - { claim: "The edited suites pass on Linux, and the CI workflow runs the newly selected suites",
        closes_with: "the pull request's CI run on the final head" }
  overall: pass
```

Reviewed against the frozen spec with the owner's signed amendments (13:32:53Z, 15:55:00Z, 23:32:24Z) and the intake. The dispatch did not rate or predict findings.

## Non-blocking finding

**NB1. The product doc's list of missed duplicates is incomplete** (`docs/product/tests-audit.md:98`). Every listed case is correct when probed. These cases are also missed and not listed:
- the body has a line that starts with `exec`;
- the id is in an `echo` that does not start with a verdict word, for example `echo "TEST-1 x"`;
- the message holds a `$( )` before the id.

A miss is the safe side, and the doc says that an empty list proves nothing, so no promise is broken.

Recommended disposition: the open follow-up `fu-tests-audit-missed-duplicates` (P3), which already covers stating this limit. No new follow-up is needed.

## Notes that do not gate

- The Spec-AC-05 evidence cell names the round 5 sweep, which ran before the scope extension and the merge of main. The sweep that covers this head is round 6, recorded in EVENTS.jsonl.
- The amendment of 11:02:27Z still waits for the owner's sign-off (`fu-amend-spec-tests-audit-first-batch`, open).

## What was checked

- **CI selection.** The library selects both suites by its own path, next to `aai-win-fallback` and the companions D3 names. I compared the old and new maps for the 84 files under `tests/skills/lib`, 3 other paths of the two rows and 120 paths under `.aai/scripts/lib`: only `nested-suite-fail.sh` selects differently.
- **Duplicate rule.** On the base tree the old rule reports 6 duplicates and the new rule 4. On the reviewed head there is no duplicate, orphan or stale finding, in about 4 seconds.
- **Removals.** The helper equals both old copies. The assertions of the removed `test_449` equal those of TEST-404; only comments and ids differ.
- **Merge of main.** The diff against `3576660f` holds only scope files, and the four ledgers keep the base as an exact prefix.

## Confirmed scope map

- Will do 1: debug-gate, verify-gate, advisory-skills and hooks-overlay suites.
- Will do 2: the shared library, friction-wiring and feedback-upsert suites.
- Will do 3: branch-guard and close-work-item suites.
- Will do 4: `tests-audit-core.mjs`, the test-canon suite, the product doc.
- Will do 5: `suite-map.yaml` and the suite-select suite.
- Documents and evidence: intake, spec, CHANGELOG, INDEX, four ledgers, overview and factory report pages, the skill catalog timestamp, four earlier reviews and three repro scripts.

## What was run

In a scratch clone at `c6ed69b3`:
- all eight Test Plan commands, rc 0 each;
- ten edited suites whole, rc 0 each: debug-gate, verify-gate, advisory-skills, hooks-overlay, friction-wiring, feedback-upsert, branch-guard, close-work-item, suite-select and test-canon;
- spec-lint (pass) and `spec-amend list --strict` (exit 0);
- 23 probe pairs against the old and the new duplicate rule.

The full sweep and the document mutations of the removal proof are taken from the validation report and evidence.

## Next steps

1. Record the disposition of NB1.
2. Read the CI run on Linux before the merge.
