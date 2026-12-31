# Code review round 2 - console-log-then-exit-across-41-clis

```yaml
review:
  scope: "git diff dc8d1204...HEAD (delta), read inside git diff 47be210d...HEAD"
  spec: docs/specs/SPEC-DRAFT-spec-pipe-safe-cli-output.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "delta touches no script or test the AC rests on; round 1 and validation r2 stand" }
      - { ac: Spec-AC-02, call: compliant, citation: "same: no script or test changed in the delta" }
      - { ac: Spec-AC-03, call: compliant, citation: "same: TEST-007 files untouched in the delta" }
      - { ac: confirmed-scope, call: compliant, citation: "README.md, test-framework.sh (comment only), ISSUE-0041, spec, DEBT-0003, decisions.jsonl, EVENTS.jsonl all map to the Will do line 'ISSUE-0041 is closed with its known limit' or its disclosure" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/README.md, line: 104, issue: "Doc says a write is caught 'only when that file was clean before'; a path an earlier suite of the same run already dirtied is also invisible (repo-tripwire header). Not probed by this review either.", failure_scenario: "A reader trusts README as the full list of blind spots and misses this third one. Wording gap, no false record." }
  cannot_verify:
    - { claim: "The owner answered 'Prijmout limit a zavrit' on 2026-12-31", closes_with: "owner confirmation at sign-off of fu-amend-spec-pipe-safe-cli-output" }
    - { claim: "TEST-006 of test-aai-repo-tripwire.sh clean after the close step (docs-audit probable-false-open for this ref)", closes_with: "run after close-work-item" }
    - { claim: "Linux/Windows behaviour of the unchanged scripts", closes_with: "CI on the PR" }
  overall: pass
```

security_relevant: false

## Scope

Round 2 delta: three commits after dc8d1204 (9f44e3cf, 6191c308 and the ledger lines). Code changed: none; only a comment block in test-framework.sh, README prose, ISSUE-0041 closure table, the spec Will do line and ledgers. Round 1 report stands for everything else.

## Checks run (read-only)

- `bash -n tests/skills/test-framework.sh`: ok.
- README now says "three generated pages"; `TRIPWIRE_ALWAYS_WATCH` in test-framework.sh lists exactly three paths (docs/INDEX.md, docs/ai/overview.html, docs/ai/overview-data.json). Wording is true.
- The comment's claim and README agree (README names the exception; round 1 validation NB-6 is resolved by the last commit).
- decisions.jsonl: last six lines parse as JSON; the first 4587 lines are a byte-exact prefix of the base (append only); base has 4590 lines, delta adds 3.
- `spec-amend list --strict` rc 0. The new spec_amendment is unsigned and tracked by open follow-up `fu-amend-spec-pipe-safe-cli-output`, the disclosed additive-with-disclosure path; the canon assigns sign-off to the owner (stated in the follow-up text).
- Closure table of ISSUE-0041 matches the limit text and the validation r2 probes A to D (validation, not re-probed here).
- The EVENTS.jsonl delta is one appended docs_audit line; no rewrite.

## Findings and disposition

- NB-R2-1 (README omits the same-run earlier-dirtied blind spot). Disposition: accepted residual: P3 wording gap on an already accepted limit, no false statement, no observed bite; the limit text in test-framework.sh and the owner decision already name the class.
- Validation NB-5 (TEST-006 red until the close step): not a code defect; clears at close. Disposition: the close ceremony, which the dispatch says happens later; the orchestrator must run TEST-006 after it.
- Validation NB-7 (relayed owner answer): disposition (b), already filed as `fu-amend-spec-pipe-safe-cli-output` (filed: ran follow-ups add, present in decisions.jsonl).

## Next steps

Close, status flips, sync with main, push. After the close run `test-aai-repo-tripwire.sh` and docs-audit --strict once.
