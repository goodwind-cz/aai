# Code review round 4, tests-audit-first-batch: PASS

security_relevant: false

```yaml
review:
  scope: working tree of fix/tests-audit-first-batch against 8b2e5bd46e752766ffbba323da4198a60b7ab315
  spec: docs/specs/SPEC-0398-spec-tests-audit-first-batch.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "tests/skills/test-aai-constitution.sh:223 is the only strict-audit function; TEST-010 rc 0; removal-proof.log shows the same exit codes for all five under each mutation" }
      - { ac: Spec-AC-02, call: compliant, citation: "tests/skills/lib/nested-suite-fail.sh:22 is the only definition, sourced by both suites; TEST-404 rc 0; test_449 gone" }
      - { ac: Spec-AC-03, call: compliant, citation: "tests/skills/test-aai-close-work-item.sh:3281-3291; TEST-006 rc 0; no other reference in the two suites" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-9407, 9408 and 9409 rc 0; all 37 shape fixtures reported by the old rule and not by the new one, and reported by the new one once the difference is removed" }
      - { ac: Spec-AC-05, call: compliant, citation: "validation round 5 sweep rc 0, 155 passed, 1 skipped, same content as the reviewed tree except two ledgers; TEST-487 rc 0; row stays planned until close" }
      - { ac: confirmed-scope, call: compliant, citation: "all 25 changed paths map to a Will do item or its documents and evidence; map below" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, id: NB1, file: .aai/scripts/lib/tests-audit-core.mjs, line: 194,
          issue: "The rule misses many real duplicates that differ only in message ids, and the product doc does not say how often or when",
          failure_scenario: "Two tests with the same body hold a node -e program over several lines, or the message log_info \"TEST-1: a -> b; c > d (TEST-1)\"; only the ids differ; the report lists no duplicate and the operator reads that as clean" }
  cannot_verify:
    - { claim: "The strict audit blocks every pull request on GitHub (the doc-numbering job is a required check)",
        closes_with: "the branch protection settings of main; no GitHub calls were allowed here" }
    - { claim: "The edited suites pass on Linux",
        closes_with: "the pull request's CI run" }
  overall: pass
```

Reviewed against the frozen spec with the owner's signed amendments of 13:32:53Z and 15:55:00Z, and the intake.

## What was checked

- **Round 3 findings.** B1 and B2 no longer reproduce, and each of their seven shapes now has a fixture. NB1 is settled by the signed amendment: the spec, the intake and the product doc limit the promise to the fixture spellings.
- **The fixtures prove what they claim.** I rebuilt all 37 shapes of TEST-9407 and TEST-9408 outside the suite. The old rule reports every pair and the new rule none. With the difference between the two functions removed, the new rule reports every pair again, so none passes for an unrelated reason. The fixture names in D5 match the suite one to one.
- **Remaining repro failures are named limits.** Round 1 NB2, round 2 NB1 and NB2, and round 3 NB1 still exit 1. D5 lists each of them.
- **Removals, shared helper, stale references.** No defect found.
- **Whole tree.** The report lists no duplicate, orphan or stale test, in about 3 seconds.

## Non-blocking finding

**NB1. Many real duplicates are now missed** (`tests-audit-core.mjs:194`, also `:180`). I copied every suite whose log lines hold a TEST id, changed only those ids, and ran both rules. The old rule reported 3608 copied functions, the new one 2218, so about 39% are missed. Two causes stand out:
- `capturesOutput` (`:180`) turns masking off for the whole body when it holds any quote, `$( )` or `( )` over several lines, a written `{ }` group or an inner function, even if no message is inside it.
- `maskMessageIds` (`:194`) treats a `;`, `|` or `>` inside a quoted message as an operator, so ids in such messages are compared.

This does not break Spec-AC-04: D5 describes both conditions, TEST-9409 holds the promised case, and a missed duplicate is the safe side. Nothing is missed today, because the four real pairs on the base commit are still reported. But the product doc says only that the rule "prefers to miss a duplicate", so an empty list looks stronger than it is.

Recommended disposition: promote to a follow-up, `suggested: fu-tests-audit-missed-duplicates`, severity P3. It should state the limit in the product doc and look for operators outside quotes only.

## Confirmed scope map

- Will do 1: debug-gate, verify-gate, advisory-skills and hooks-overlay suites.
- Will do 2: the new library, friction-wiring and feedback-upsert suites.
- Will do 3: branch-guard and close-work-item suites.
- Will do 4: `tests-audit-core.mjs`, test-canon suite, product doc.
- Documents and evidence: intake, spec, CHANGELOG, INDEX, EVENTS, decisions, test-runs, three earlier reviews and their repros. The three ledgers keep the base as an exact prefix.

## What was run

In a scratch clone with the diff applied: all seven Test Plan commands (rc 0 each); the debug-gate, verify-gate, advisory-skills, friction-wiring, feedback-upsert and branch-guard suites whole (rc 0 each); the three earlier repro scripts; spec-lint (pass); `spec-amend list --strict` (exit 0). The mutation records of 9407 to 9409 carry the hash of the reviewed core. The full sweep, the hooks-overlay and close-work-item suites, and the old-against-new comparison on the base commit are taken from the validation report and evidence.

## Next steps

1. Record the disposition of NB1.
2. The amendment of 11:02:27Z (D3 and D5) still waits for the owner's sign-off, tracked by the open follow-up `fu-amend-spec-tests-audit-first-batch`.
3. Close Spec-AC-05 in the close ceremony, and read the CI run on Linux.
