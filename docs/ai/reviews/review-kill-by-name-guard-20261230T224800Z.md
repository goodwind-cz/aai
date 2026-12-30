```yaml
review:
  scope: git diff origin/main...HEAD at 560c2aaa (round 2; last commit git diff 8fbec3dc HEAD read line by line)
  spec: docs/specs/SPEC-DRAFT-spec-kill-by-name-guard.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/hook-gate.mjs killsByName/runsKill; TEST-8911 (now also covers --group, --chdir, --unset, --signal, --kill-after, --adjustment, --max-args, --max-procs)" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-8912; 85 own ordinary-work probes, 1 false block (case pattern pkill|killall), documented in the product page" }
      - { ac: Spec-AC-03, call: compliant, citation: "KILL_LINES; TEST-8913" }
      - { ac: Spec-AC-04, call: compliant, citation: "readCommand ceiling; TEST-8914 (message now pinned: may hold a pkill or killall); 200000-string fuzz 0 throws, max 0.4 ms" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/templates/hooks/settings-hooks.json; TEST-8915; overlay counts 4/6/5" }
      - { ac: Spec-AC-06, call: compliant, citation: "docs/product/kill-by-name-guard.md; CHANGELOG.md one entry; TEST-8916" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to the one Will do item (implementation, tests, product page, changelog, SPEC-0029/SPEC-0283 amendments with decisions records, generated INDEX/EVENTS, intake and spec drafts, round-1 review report); the round-2 commit adds no new path class and removes the extras (noglob, nocorrect, untested long options)" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/hook-gate.mjs, line: 617, issue: "timeout 5 -- pkill x passes (the word -- is read as the program)", failure_scenario: "exotic, no agent writes it by habit; accepted residual (P3, guard against habit)" }
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-DRAFT-spec-kill-by-name-guard.md, line: 95, issue: "D4 says no node process starts for a payload without the names; the older '*\\u*' pre-filter line still starts node for a payload with a backslash-u escape", failure_scenario: "harmless; accepted residual (P3, sentence too strong)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/hook-gate.mjs, line: 607, issue: "N6/N7 of validation round 3, accepted: noglob, nocorrect and the long options --class, --classdata, --input, --output, --error, --max-lines, --delimiter, --arg-file are not skipped", failure_scenario: "ionice --class 3 pkill x and noglob pkill x pass; exotic forms, accepted residual (P3)" }
    notes: "Round-1 findings 1 to 5 are resolved: the two extra runners and the eight untested long options are gone and every remaining LONG_VALUE entry has a block case; the tests are renamed to what they assert; the comment no longer lists no node; the ceiling text reads 'may hold a pkill or killall' and is pinned by TEST-8914; the header comment is wrapped. The round-2 diff touches no scanner logic. Older four gates and the launcher: suite test-aai-hook-gate.sh all PASS; same probes as round 1 give the same results."
  cannot_verify:
    - { claim: "the product page says a live headless Claude Code session blocked a main-agent pkill and a sub-agent killall", closes_with: "the session logs the validator cites; no live session was started by this review" }
    - { claim: "bypassPermissions mode and Windows behave as documented", closes_with: "a live run in each (named residual risk in the spec)" }
    - { claim: "the full sweep is green with the new suite-map inputs", closes_with: "the ride owner's one full sweep before close" }
  overall: pass
```

# Code review round 2: kill-by-name-guard

Scope: `git diff origin/main...HEAD` at 560c2aaa, spec named above. The gate was judged on text only; no pkill or killall was run.

Dispositions: the three open NON-BLOCKING items are `accepted residual: exotic shell form no agent writes by habit, no observed bite, no false record` (P3 each).

security_relevant: true
