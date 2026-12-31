# Code review: hook-gate-cpu-time-rounding (SPEC-0435)

```yaml
review:
  scope: git diff HEAD (uncommitted; HEAD equals origin/main) plus the staged new spec
  spec: docs/specs/SPEC-0435-spec-hook-gate-cpu-time-rounding.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "tests/skills/lib/hook-gate.test.mjs:187-189 (%6U %6S, 3-6 digit reader), TEST-8991 first case 1249.7; suite case test_8991_cpu_time_is_read run here, rc 0" }
      - { ac: Spec-AC-02, call: compliant, citation: "hook-gate.test.mjs TEST-8991 cases 2 and 3 (1250, 57 with comma, null for 0.:00); null still fails the unchanged r.cpu > 0 / cpu !== null assertions at lines 1003 and 766" }
      - { ac: confirmed-scope, call: compliant, citation: "tests/skills/lib/hook-gate.test.mjs and tests/skills/test-aai-hook-gate.sh = Will do 1 and 2 (fix plus failing-first test); docs/specs/SPEC-0435 = the frozen spec of this scope; docs/INDEX.md, docs/ai/overview-data.json, docs/ai/overview.html, docs/ai/EVENTS.jsonl = generated or ledger side effects of the new spec and its lifecycle event (VALIDATION step 3b). No Behaviour-changes line is needed (None). No unmapped path." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/lib/hook-gate.test.mjs, line: 189, issue: "Regex accepts 3 to 6 fraction digits, so 4 or 5 digits are also accepted although no bash prints them", failure_scenario: "None that bites: every value is padded to microseconds, so a 4/5-digit line reads correctly. Cosmetic breadth only. Disposition: leave as is." }
      - { rank: NON-BLOCKING, file: tests/skills/lib/hook-gate.test.mjs, line: 214, issue: "Case 1 stub keys on the format string it receives; it proves the helper asks for six digits and reads them, not that real bash 5.3 prints them", failure_scenario: "If a future bash 5.3 patch changes the %6 output, the stub still passes. Already stated in the spec Residual risks. Disposition: leave; real proof is the hosted Linux CI run." }
      - { rank: NON-BLOCKING, file: tests/skills/lib/hook-gate.test.mjs, line: 189, issue: "cpu is now fractional ms (1249.7) where it was an integer", failure_scenario: "Only a consumer that formats it as an integer would show it; all consumers (lines 761-766, 1003-1010) compare, divide or toFixed. Disposition: leave." }
    # No BLOCKING finding.
  cannot_verify:
    - { claim: "Real bash 5.3.9 prints 0.:00 for %3U and exact digits for %6U", closes_with: "A run of the suite on an ubuntu-26.04 hosted runner (CI); the one-off container log is local and was not re-run here" }
    - { claim: "Full-suite green and the mutation replay recorded by the validator", closes_with: "The orchestrator's separate full sweep; local docs/ai/tdd evidence is gitignored and not reviewed" }
    - { claim: "macOS bash 3.2 caps %6U at three digits", closes_with: "Only asserted by the validator; the reader accepts 3 digits so it holds either way" }
  overall: pass
```

## Notes

- Ran `env -u AAI_ROLE bash tests/skills/test-aai-hook-gate.sh test_8991_cpu_time_is_read`: PASS, rc 0 (local bash 3.2.57). No full sweep run.
- Reviewed the stub arguments: node calls `bash -c <cmd> timed <script> <name> <cpuFile>`, so `$2` is the command and `$6` the cpu file; the stub reads them correctly and the case asserts rc 2 to prove the stub ran.
- The reader still returns null for a non-time line, so `no CPU time was recorded` assertions keep their power; no limit constant is in the diff.
- Dispatch prompt did not characterise expected findings or pre-rate severity.
- Process: the new spec is staged and the working-tree EVENTS/INDEX/overview changes are ceremony output; the PR role must stage them as such.
