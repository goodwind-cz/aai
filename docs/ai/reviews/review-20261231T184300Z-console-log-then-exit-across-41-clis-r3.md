# Code review round 3 - console-log-then-exit-across-41-clis

```yaml
review:
  scope: "git diff origin/main...HEAD (whole ride, origin/main = 4c9a8e87); delta since round 2 = git log 6191c308..HEAD"
  spec: docs/specs/SPEC-0434-spec-pipe-safe-cli-output.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-9981 PASS in test-aai-pipe-safe.sh, run in this review at HEAD; the seven scripts are byte-identical to round 2 (git diff 6191c308 HEAD empty for each)" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-9982 PASS in the same run" }
      - { ac: Spec-AC-03, call: compliant, citation: "tests/skills/test-aai-repo-tripwire.sh and test-framework.sh have an empty diff since round 2; round 2 and validation r3 stand" }
      - { ac: confirmed-scope, call: compliant, citation: "every path of the ride diff maps to a Will do item or a Behaviour line: seven scripts and suite-map.yaml, test-aai-pipe-safe.sh and hygiene-pack (cli-pipe-guard copy for the mutant tests) to item 1; tripwire, test-framework, README to item 3; DEBT/ISSUE documents, spec, reviews, ledgers, CHANGELOG, INDEX and the overview files to item 2 or generated output" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/README.md, line: 104, issue: "carried from round 2: the blind-spot list omits a path an earlier suite of the same run already dirtied", failure_scenario: "a reader treats the README as the full list and misses one blind spot; wording gap, no false statement" }
  cannot_verify:
    - { claim: "TEST-006 of test-aai-repo-tripwire.sh, TEST-013 of test-aai-doc-numbering.sh and TEST-028 of test-aai-deslop.sh are red only because of the open ride (docs-audit --strict shows exactly one item, probable-false-open for this ref)", closes_with: "rerun the three after close-work-item; this review saw them red and the audit show the single item" }
    - { claim: "owner answer relayed for fu-amend-spec-pipe-safe-cli-output", closes_with: "owner sign-off" }
    - { claim: "Linux and Windows behaviour of the unchanged scripts", closes_with: "CI on the PR" }
  overall: pass
```

security_relevant: false

## Scope

Whole ride diff against origin/main (33 files). Delta since round 2 (6191c308): merge 5df2f9ed of origin/main 4c9a8e87, 66ad8862 (numbering SPEC-0434), 01ce82a9 (evidence wording in nine intakes).

## Delta checks (read-only; runs in the shipping tree only read or ran suites)

- Merge resolution: the seven scripts, test-aai-pipe-safe.sh, repo-tripwire, ride-sweep, test-framework and README have an empty diff against 6191c308, so main brought nothing into them. The three files both sides touched (CHANGELOG.md, suite-map.yaml, test-aai-hygiene-pack.sh) show, in `git diff origin/main...HEAD`, only the ride's own hunks: one CHANGELOG entry (the empty `## [unreleased]` line above it is from main), eight suite-map entries under the pipe-safe suite, and the two cli-pipe-guard copies in test_108 and test_109. `cli-pipe-guard.mjs` exists on origin/main, so it is correctly not in the ride diff.
- Ledgers: EVENTS.jsonl, decisions.jsonl and tests/test-runs.jsonl each keep the origin/main blob as a byte-exact prefix (`head -c` and cmp), and every appended line parses as JSON.
- Numbering: the spec carries `number: 434`, its filename is SPEC-0434-..., STATE spec_path points there, and the two earlier review reports name the new path. Remaining mentions of the draft name are in append-only ledgers and old validation reports (history, correct to keep). `spec-lint` and `spec-amend list --strict` exit 0.
- Evidence wording: the nine intakes now say "and again on 4c9a8e87 after the merge of main"; validation r3 states the same re-check (its HEAD, the `git diff 4c9a8e87 HEAD` result). The ISSUE-0041 line that named `test-aai-hygiene-corpus.sh` now names `test-aai-hygiene-pack.sh`, where test_102 exists (line 1458).
- Suites run at HEAD with `env -u AAI_ROLE`: test-aai-pipe-safe.sh all PASS (TEST-9981, TEST-9982). `bash -n` on the hygiene pack ok. test-aai-repo-tripwire.sh: TEST-006 red (doc-numbering and deslop exited 1); both reds trace to docs-audit NEEDS-TRIAGE with the single probable-false-open of this ref (doc-numbering TEST-013 expects CLEAN, deslop TEST-028 expects a clean audit). Working tree was clean before and after these runs.

## Findings and disposition

- NB-R3-1 (= NB-R2-1, README same-run blind spot). Disposition: accepted residual: P3 wording gap on an already accepted limit, no false statement, no observed bite.
- Red TEST-006/TEST-013/TEST-028 before close: not code defects; disposition: the close ceremony, then rerun the three suites and docs-audit --strict (the orchestrator does it after the close, per the sequence facts).

## Next steps

Close (status flips, AC table), rerun affected suites including the three above, push.
