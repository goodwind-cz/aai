# Code review: untrue-reports (run 20261228T180000Z)

```yaml
review:
  scope: git diff origin/main...HEAD (c9f77bcb, 54645618)
  spec: docs/specs/SPEC-DRAFT-spec-untrue-reports.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/triage.mjs auditSection crashed/verdict-line; TEST-9841/9842 in test-aai-triage.sh (suite rc=0)" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/triage.mjs treeLine NO_TREE; TEST-9843 (suite rc=0)" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/generate-overview.mjs:377,471; TEST-9844 (suite rc=0)" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/generate-overview.mjs REVIEW_REPORT; TEST-9845 (suite rc=0)" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/generate-factory-report.mjs:814; TEST-9846 (not re-run here; validation report)" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/close-work-item.mjs recordedValidation; TEST-9847 (suite rc=0)" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/scripts/evidence-digest.mjs gatesAbsent; TEST-9848 (not re-run here)" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/scripts/metrics-report.mjs isTypedRecord/typedNote; TEST-9849 (not re-run here)" }
      - { ac: Spec-AC-09, call: compliant, citation: ".aai/scripts/ci-metrics.mjs belongsToPr; TEST-9850 (not re-run here)" }
      - { ac: Spec-AC-10, call: compliant, citation: ".aai/scripts/ride-status.mjs countMutationRecords; TEST-9851 (suite rc=0)" }
      - { ac: Spec-AC-11, call: compliant, citation: ".aai/scripts/state.mjs RUN_BOOKKEEPING in endOpenStall; TEST-9852 (not re-run here)" }
      - { ac: Spec-AC-12, call: compliant, citation: ".aai/scripts/lib/tests-audit-core.mjs stripHeredocs onUnclosed; TEST-9853 (not re-run here)" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to a Will do item (scripts, their suites, product docs, USER_GUIDE, CHANGELOG, generated overview, ledgers); the TEST-2623 pin edits and the RFC-0017 row are the disclosed amendments of the replaced clauses" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/generate-overview.mjs, line: 377, issue: "a ride with 0 < seconds < 30 gives agent_minutes 0 and the card reads '0 min agent time', a measured-but-rounded value that looks like the old zero", failure_scenario: "one run of 20 s recorded for a delivered item: Math.round(20/60) = 0, card shows '0 min agent time'" }
      - { rank: NON-BLOCKING, file: .aai/scripts/ci-metrics.mjs, line: 88, issue: "belongsToPr relies on gh pr view commits, which is capped (100); a longer PR loses the commit leg, and a missing field silently makes ci_reruns count 0 rather than unknown", failure_scenario: "PR with 150 commits and a force-pushed replaced head: runs of old commits outside the time window drop out" }
      - { rank: NON-BLOCKING, file: .aai/scripts/close-work-item.mjs, line: 773, issue: "recordedValidation overrides block.ref_id with the close ids before evaluateGate, so the waiver/archive scope is checked against the close, not the ride the block names; correct for the five D4 cases but the override is not explained in the comment", failure_scenario: "none observed; a future edit to evaluateGate scope handling could change D4 results unnoticed" }
  cannot_verify:
    - { claim: "gh pr view JSON shape (headRepository.name, headRepositoryOwner.login, commits[].oid) on live GitHub", closes_with: "one real ci-metrics run on a merged PR, fork and non-fork" }
    - { claim: "full sweep result on 54645618", closes_with: "sweep 2 in the separate sweep clone" }
    - { claim: "TEST-9846/9848/9849/9850/9852/9853 pass at HEAD (not re-run by this reviewer)", closes_with: "the validator's suites-rc evidence plus the sweep" }
    - { claim: "Windows and Pester legs for triage.mjs launcher", closes_with: "CI" }
  overall: pass
```

security_relevant: false

## Method
Read the full diff, the frozen spec and the validation report. Re-ran under env -u AAI_ROLE: test-aai-triage, test-aai-close-work-item, test-aai-overview, test-aai-ride-status: all rc=0. git status was clean before and after. No coaching in the dispatch prompt.

## Checked and found sound
- Triage: a crash is only status != 0 with no verdict line; a spawn error gives status null, which also reads as a crash ("exit unknown"), which is fail-safe. NEEDS-TRIAGE counts only on `### Verdict:` lines (docs-audit.mjs:884 emits the verdict that way).
- state.mjs: both MUTATORS call sites pass the command name, so the append-run/amend-run skip is reached; reset-block and other commands still end a stall.
- ride-status: rotated names (`mutation-TEST-x.<stamp>.txt`, mutation-record.mjs:150) contain a dot, so `[^.]+` excludes them; test ids contain none.
- close-work-item: waiver and archive ride-matching cannot leak a foreign ride's waiver (waiver_ref_mismatch against the close ids); result never gates the close.
- stripHeredocs: only a new optional callback; mutation-run.mjs keeps its own copy, untouched.

## Warning dispositions (H6)
- N1 overview 0 min: accepted residual: a measured sub-30-second ride shows 0 min agent time; it is a true rounding, not an unmeasured claim (P3, no false record).
- N2 ci-metrics commit cap: accepted residual: documented in the spec's residual risks (PRs over 100 commits); P3.
- N3 recordedValidation override comment: remediate in tree with one comment line, or accepted residual: tests TEST-9847 pin all five outcomes (P3).
