# Code review: delete-retired-launchers

```yaml
review:
  scope: origin/main...HEAD (HEAD 4800e9f4, base bf894a3c)
  spec: docs/specs/SPEC-DRAFT-spec-delete-retired-launchers.md
  reviewer_model: claude-opus-5-6
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "seven scripts, prompt and four wrapper directories deleted; TEST-3392 rerun PASS and fails when a name is put back in AGENTS.md. Boundary: docs/product is outside TEST-3392, see NB-1" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-9871 rerun PASS and fails when the wrapper stays in the source; own updates from a71abf9f exit 0 in core and extended (bash) and core (pwsh); doctor CAT-03 23/23 and 44/44" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-9871; own runs: 3 PRESERVE target-only script lines in core, 7 in extended" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-3408 byte-identical to origin/main and PASS; TEST-3458, TEST-3133, TEST-3511, prompt-diet, suite-map pin and expert-fetch rerun PASS" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to a Will do item or is its evidence, ledger or generated file; RFC-0017 rows and three test contracts are disclosed in Changed contracts; no Won't do path changed" }
  code_quality:
    verdict: pass
    findings:
      - id: NB-1
        rank: NON-BLOCKING
        severity: P3
        file: docs/product/precise-suite-evidence-reuse.md
        line: 137
        issue: "A product doc with status current says the runner adapter autonomous-loop is unchanged and will be migrated in a later slice. This change deletes it."
        failure_scenario: "A reader of the current limits looks for the autonomous-loop runner, or plans its migration, and finds no file. TEST-3392 cannot report it, because it skips docs/product."
        disposition: "remediate-in-tree: drop autonomous-loop from the sentence"
      - id: NB-2
        rank: NON-BLOCKING
        severity: P2
        file: docs/specs/SPEC-DRAFT-spec-delete-retired-launchers.md
        line: 75
        issue: "Changed contracts and the amendment ledger omit SPEC-0286 TEST-3614, SPEC-0287 TEST-3631 and SPEC-0288 TEST-3648. Their frozen test rows require TEST-3398 and TEST-3410 to be green; the diff removes both runs (test-aai-round-budget.sh:659 and :995, test-aai-model-effort.sh:830)."
        failure_scenario: "Someone who re-validates one of the three specs looks for TEST-3398 and TEST-3410, finds neither, and no amendment record explains why. The ledger then under-reports the frozen contracts this ride changed."
        disposition: "remediate-in-tree: add the three specs to Changed contracts and file one spec_amendment record for each"
      - id: INFO-1
        rank: INFO
        severity: INFO
        file: docs/ai/decisions.jsonl
        line: 4482
        issue: "The four follow_up_status done records of this ride have an empty source; resolved_by names the ride."
        failure_scenario: "none, does not gate"
        disposition: "no action; the ledger is append-only"
      - id: INFO-2
        rank: INFO
        severity: INFO
        file: tests/skills/suite-map.yaml
        line: 1610
        issue: "Neither a change to aai-sync.mjs nor a re-added deleted script selects aai-legacy-migrations, so TEST-3392 and TEST-9871 guard those cases only in a full run."
        failure_scenario: "none observed, does not gate"
        disposition: "no action"
  cannot_verify:
    - { claim: "All suites pass on 4800e9f4", closes_with: "a full sweep or the CI run on the final head; the last full sweep was on 16243101 with three failures, fixed since" }
    - { claim: "Pester and the update behave the same on native Windows, including Windows PowerShell 5.1", closes_with: "the ps1-quality run of the pull request" }
    - { claim: "No project calls a deleted script from its own cron job or CI", closes_with: "nothing in this repository; recorded in the spec as an accepted residual risk" }
  overall: pass
```

security_relevant: false

## Scope

The diff `origin/main...HEAD` at 4800e9f4 (60 files), reviewed against the frozen draft spec at ceremony level 3. The working tree was clean at the start.

## Acceptance criteria

| Row | Call | Evidence |
|---|---|---|
| Spec-AC-01 | compliant | TEST-3392 passes. It fails when `aai-canonicalize.sh` is written back into `.aai/AGENTS.md`. |
| Spec-AC-02 | compliant | TEST-9871 passes. It fails when the wrapper directory stays in the source. My own updates from a71abf9f exit 0 in core and extended through bash and in core through pwsh. |
| Spec-AC-03 | compliant | The update prints a PRESERVE line for each of the 3 leftover scripts in core and 7 in extended. TEST-9871 covers the fresh install. |
| Spec-AC-04 | compliant | TEST-3408 moved without a change. The count, pair, prompt-byte and wiring tests pass. |
| confirmed-scope | compliant | Every path maps to a Will do item or supports one. |

Spec-AC-01 depends on what counts as a living file. The spec excludes historical documents without listing them, and TEST-3392 skips `docs/product`. I followed that boundary. On a strict reading, NB-1 is a gap in Spec-AC-01.

## Findings

- NB-1 (P3), `docs/product/precise-suite-evidence-reuse.md:137`: a current product doc calls `autonomous-loop` unchanged. A reader looks for a runner that no longer exists. Recommended: remediate in tree, one line.
- NB-2 (P2), `docs/specs/SPEC-DRAFT-spec-delete-retired-launchers.md:75`: the changes to TEST-3614 (SPEC-0286), TEST-3631 (SPEC-0287) and TEST-3648 (SPEC-0288) are not disclosed. Their frozen rows still require TEST-3398 and TEST-3410. Recommended: remediate in tree, with three lines in Changed contracts and three amendment records.
- INFO-1, `docs/ai/decisions.jsonl:4482`: the four closing records have an empty source. No action.
- INFO-2, `tests/skills/suite-map.yaml:1610`: the deletion guard runs only in a full run when a deleted script returns or the sync module changes. No action.

No BLOCKING finding.

## Tests run in this review

- Whole suites, exit 0: legacy-migrations, unattended, check-state, phase5-closeout, validate-skills, expert-fetch, harness-shims, prompt-diet.
- Single cases, exit 0: TEST-3511, TEST-3456 to TEST-3461, the manifest conformance case and the suite-map pin.
- `spec-amend.mjs list --strict` exit 0; `docs-audit.mjs --check --strict` CLEAN.
- A search of the hook installers, hook bodies, templates, workflows and modules of every release tag found no call to a deleted script.

The docs audit appended one `docs_audit` line to `docs/ai/EVENTS.jsonl`. It is uncommitted and was left in place.

## Cannot verify

- All suites on 4800e9f4: needs a full sweep or CI on the final head.
- Native Windows behaviour: needs the ps1-quality run of the pull request.
- Calls from a project's own cron job or CI: the spec records this as an accepted risk.

## Next steps

The orchestrator records a disposition for NB-1 and NB-2 before the close. The five `fu-amend-*` items of this ride still wait for the owner's sign-off.
