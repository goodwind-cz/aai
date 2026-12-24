# Code review, tests-audit-first-batch: FAIL

security_relevant: false

```yaml
review:
  scope: working tree of fix/tests-audit-first-batch against 83c1359333ef1606b45b3e083e4a7932dcee3c5c
  spec: docs/specs/SPEC-0398-spec-tests-audit-first-batch.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "tests/skills/test-aai-constitution.sh:223 is the only one left; TEST-010 rc 0; removal-proof.log shows both sides fail under every mutation" }
      - { ac: Spec-AC-02, call: compliant, citation: "tests/skills/lib/nested-suite-fail.sh:22, byte-equal to the base copy; TEST-404 rc 0; test_449 gone" }
      - { ac: Spec-AC-03, call: compliant, citation: "tests/skills/test-aai-close-work-item.sh:3281-3291; TEST-006 rc 0, mutation-TEST-006 RED; no stale finding" }
      - { ac: Spec-AC-04, call: non-compliant, citation: "tests-audit-core.mjs:158-160 and :184-224; repro B1 and B2 exit 1. TEST-9407, 9408 and 9409 pass but use other shapes" }
      - { ac: Spec-AC-05, call: compliant, citation: "validation round 2, sweep 2: rc 0, 155 passed, 1 not attested; row stays planned until close" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to a Will do item or its documents and evidence; map below" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B1, file: .aai/scripts/lib/tests-audit-core.mjs, line: 158,
          issue: "The piped-or-written check sees one physical line, so an id in a continued pipe or a redirected group is masked as a message",
          failure_scenario: "Two tests feed 'PASS TEST-1' and 'PASS TEST-2' to a parser through a backslash-continued pipe; they are reported as duplicates" }
      - { rank: BLOCKING, id: B2, file: .aai/scripts/lib/tests-audit-core.mjs, line: 203,
          issue: "A suite variable read or set in some ordinary Bash forms is not seen, so its differing value is not compared",
          failure_scenario: "Two suites set LIMIT=100 and LIMIT=200 and both test (( n <= LIMIT )); they are reported as duplicates" }
      - { rank: NON-BLOCKING, id: NB1, file: docs/specs/SPEC-0398-spec-tests-audit-first-batch.md, line: 81,
          issue: "D3 says a change to the new library runs the full framework; it does not, and it does not select the suite that tests it",
          failure_scenario: "A pull request that edits only lib/nested-suite-fail.sh and breaks it is green; TEST-404 first fails on the full run after merge" }
      - { rank: NON-BLOCKING, id: NB2, file: docs/product/tests-audit.md, line: 83,
          issue: "Same-named suite helpers with different bodies are not compared, and the limits do not say so",
          failure_scenario: "Two suites define run_tool over different scripts; tests that call it with equal text are reported as duplicates" }
      - { rank: NON-BLOCKING, id: NB3, file: .aai/scripts/lib/tests-audit-core.mjs, line: 173,
          issue: "An apostrophe in a trailing comment or unrelated text opens a string, and the value swallows the lines after it",
          failure_scenario: "TOOL=tool.mjs # don't rename in two suites: a real duplicate that reads TOOL is no longer reported" }
      - { rank: NON-BLOCKING, id: NB4, file: .aai/scripts/lib/tests-audit-core.mjs, line: 193,
          issue: "Each added line rescans the whole value, which is quadratic on the values of NB3",
          failure_scenario: "The report over this repository takes 9.5 s instead of 0.9 s" }
  cannot_verify:
    - { claim: "The strict audit still blocks every pull request on GitHub (doc-numbering job is a required check)",
        closes_with: "the branch protection settings of main; no GitHub calls were allowed here" }
    - { claim: "The edited suites pass on Linux",
        closes_with: "the pull request's CI run" }
  overall: fail
```

Reviewed against the frozen spec and the intake. Repro script for B1, B2, NB2 and NB3:
`docs/ai/reviews/review-tests-audit-first-batch-20261223T105800Z-repro.sh <repo root> <id>`; exit 1 means the defect is present.

## What is right

The removals are sound: the helper is byte-equal, the five audits ran the same command, and each recorded mutation fails both the removed and the remaining test. The strict audit still runs in the core suite `aai-spec-lint`. On this repository the new rule drops exactly the two false pairs.

## Blocking findings

Neither shape occurs in the current suites, and the old rule had both. They block because Spec-AC-04 says the audit SHALL NOT report such pairs, D5 and the product doc promise it, and the spec's residual-risk paragraph does not list them.

**B1. An id sent to a program over several lines is treated as a message** (`tests-audit-core.mjs:158`). `maskMessageIds` gets one line at a time. All three of these are reported as duplicates: `echo "PASS TEST-1" \` continued by `| node tool.mjs`; a `{ ...; } | node tool.mjs` group; and a `{ ...; } > "$f"` group. D5 excludes output that "is piped or written to a file".
Fix: join continued lines before masking, and keep ids inside a group or substitution that spans lines. Add these shapes to TEST-9407.

**B2. Some reads and assignments of a suite variable are missed** (`tests-audit-core.mjs:203`, `:212`, `:191`). Three shapes are reported as duplicates although the value differs:
- a read in arithmetic without `$`, such as `(( n <= LIMIT ))`;
- `local n=$(grep -c TOOL README)`, where the word `TOOL` is taken for a local and hides the later `$TOOL`;
- a value set by `: "${GATE_FILE:=a.md}"`.

Fix: cover them and add them to TEST-9408. If one is judged not worth covering, narrow Spec-AC-04 by a recorded amendment and name the limit in the product doc.

## Non-blocking findings

**NB1. D3 states a wrong selection result.** `select-suites.mjs` for `tests/skills/lib/nested-suite-fail.sh` returns the core suites plus `aai-win-fallback` (its glob is `tests/skills/lib/**`) and two companions, and drops 148. `aai-feedback-upsert`, which holds TEST-404, is dropped. Before this change an edit to its helper copy selected it. Disposition: correct D3 by a recorded amendment now, and promote a follow-up for the `suite-map.yaml` rows, because the confirmed scope excludes CI job selection.

**NB2. Different helpers with one name.** This is outside the letter of D5, so it is not a compliance gap. Disposition: remediate in tree by adding it to the product doc limits, or compare the helper bodies.

**NB3. Runaway values.** 45 suite files hold 215 values longer than 2000 characters; the longest is 33392. Any test that reads such a variable is compared with unrelated text, so a real duplicate is missed without notice. Disposition: remediate in tree, ending a value at an unquoted `#`, together with NB4.

**NB4. Run time.** Measured once each in the scratch clone: 0.89 s with the old core, 9.58 s with the new one. The CPU profile puts about 8 s in `suiteVariables` and `leavesOpen`; `test-aai-merge-cleanup.sh` alone takes 2 s. Disposition: remediate in tree by carrying the quote state forward and bounding the value.

## Confirmed scope map

- Will do 1: debug-gate, verify-gate, advisory-skills and hooks-overlay suites.
- Will do 2: the new library, friction-wiring and feedback-upsert suites.
- Will do 3: branch-guard and close-work-item suites. Only comments and log texts change beside the removals.
- Will do 4: `tests-audit-core.mjs`, test-canon suite, product doc.
- Documents and evidence: spec, CHANGELOG, INDEX, EVENTS, decisions, test-runs. The three ledgers keep the base as an exact prefix.

## What was run

In a scratch clone with the diff applied: the six Test Plan commands other than TEST-487 (rc 0 each); the debug-gate, verify-gate, advisory-skills, constitution, friction-wiring and feedback-upsert suites whole (rc 0 each); spec-lint (pass); the audit with the old and the new core. TEST-487 and the full sweep are taken from the validation report. The validated core is the reviewed one: its hash matches the mutation records.

## Next steps

Remediate B1 and B2, take NB2 to NB4 in the same change, amend D3, then re-validate and re-review.
