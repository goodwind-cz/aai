# Code review: load-flaky-tests

security_relevant: true

(The first finding concerns the test of the merge gate's time limit. No shipped guard changed.)

```yaml
review:
  scope: "git diff origin/main (99e1dbffee8154787868c4bcc2053d3bc67f9c95), uncommitted changes on fix/load-flaky-tests"
  spec: docs/specs/SPEC-0404-spec-load-flaky-tests.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "Measured causes has a row for each test the intake names; TEST-4170 is stated as not reproduced under load" }
      - { ac: Spec-AC-02, call: compliant, citation: "section Can the merge gate run out of time; hook-gate.mjs:575-583 spawns without timeout; overlay sets none; public hooks documentation confirms 600 s, fail-open on timeout and onFailure v2.1.295; fu-merge-gate-gh-call-unbounded is open" }
      - { ac: Spec-AC-03, call: compliant, citation: "hook-gate.test.mjs:180-191,727-738,965-983; run-tests.sh TEST-4170 shim; follow-ups.sh TEST-021c handshake; unattended.sh fixed clock; validator test plan log, all exit 0" }
      - { ac: Spec-AC-04, call: compliant, citation: "validator replay 12 of 12 RED; see NB-1 and NB-2 for breakages outside the plan rows that are no longer caught" }
      - { ac: Spec-AC-05, call: compliant, citation: "repeat-side-by-side.log 24 runs, repeat-hook-gate.log 20 runs, 0 failures; sweep test-20261224-211107 155 passed, 1 skipped, 0 failed; judged against the amended text, owner sign-off open" }
      - { ac: Spec-AC-06, call: compliant, citation: "follow-ups.mjs list --json: none of the nine ids is open; decisions.jsonl carries nine done lines" }
      - { ac: confirmed-scope, call: compliant, citation: "seven test files map to Will do 1; spec, CHANGELOG and decisions.jsonl to Will do 1 and 2; INDEX, EVENTS, test-runs, factory-report, overview and skill-catalog are generated or evidence files; no shipped script changed" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/lib/hook-gate.test.mjs, line: 728,
          issue: "NB-1: the gate cases judge CPU time only; time spent waiting is free up to 120 s",
          failure_scenario: "a sleep 6 in claude-hook-gate.sh before the pre-filter: new TEST-3518 passes, old TEST-3518 fails" }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-close-work-item.sh, line: 4323,
          issue: "NB-2: the check that the configured bound is the one applied depends on machine load",
          failure_scenario: "close-work-item.mjs ignores AAI_FRICTION_BACKLOG_TIMEOUT_MS and uses 8000: new TEST-673 passes 8 of 8 at background priority, old TEST-673 fails" }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-hook-gate.sh, line: 429,
          issue: "NB-3: PASS messages still claim a decision in under two seconds, which is no longer checked (also 434, 439; 454 says inside the bound)",
          failure_scenario: "on a slow machine a case takes 4 s, passes, and the log records under two seconds" }
  cannot_verify:
    - { claim: "the changed tests are stable on the CI runners (macOS and Linux)", closes_with: "green skill-suite runs of the pull request and of main after the merge" }
    - { claim: "TEST-3454 and test_101 failures seen earlier came only from the early-closing reader", closes_with: "no recurrence in CI; the old tests failed 0 of 24 under S8, only the idiom was reproduced" }
    - { claim: "the 48-run TEST-4170 figure, the 300-run and 24000-run counts, the 64 MiB timing and the 40 s gh hang", closes_with: "raw logs; the evidence folder holds only the repetition logs and mutation records" }
  overall: pass
```

## Findings

### NB-1 (P3): waiting time is no longer limited in the hook-gate cases
`tests/skills/lib/hook-gate.test.mjs:728` (`KILL_MS`), `:735` (`within`).

The old cases required a decision within 2 s of elapsed time. The new ones limit CPU time and kill at 120 s.
A probe in a copy put `sleep 6` into `claude-hook-gate.sh` before the pre-filter. New TEST-3518: PASS, 6 min 32 s.
Old TEST-3518: `took 6064 ms (budget 2000 ms)`, FAIL.

Not blocking: the property is a decision before the host limit. That limit is 600 s, and 120 s still enforces it.
But the spec sentence that the kill bound "guards nothing by itself any more" is wrong: it is now the only limit on waiting,
and waiting is how the spec says the real gate can run out of time.

Recommended disposition: remediate in tree. Correct that sentence. Optionally also fail when elapsed time minus CPU time is far too large.

### NB-2 (P2): TEST-673 catches an ignored bound only on an idle machine
`tests/skills/test-aai-close-work-item.sh:4323`.

Probe: `backlogTimeoutMs` fixed at 8000, so the configured 300 ms is ignored.

| Version | Condition | Result |
|---|---|---|
| old | normal priority | FAIL (9 s) |
| new | normal priority | FAIL, 5149 ms against a limit of 5000 |
| new | 8 copies at background priority | PASS 8 of 8, 1170 to 1222 ms |

A busy machine hides the breakage. That is the class this item removes (`fu-test013-mutation-bite-load-dependent`),
and the failure text claims to detect it. Not blocking: a removed timeout still fails on every machine through the
`.ran-out` mark, and 8000 ms is the shipped default, so this mutant changes nothing for users.

Recommended disposition: remediate in tree. Let the child record its lifetime (`Date.now() - startMs`) instead of CPU time.
Measured under the same 8 copies: the mutant fails 8 of 8 (7316 to 7568 ms), the healthy script passes 8 of 8.

### NB-3 (P3): messages state a check that no longer exists
`tests/skills/test-aai-hook-gate.sh:429`, `:434`, `:439`, `:454`. The done `SPEC-0283` (Spec-AC-15, Spec-AC-16) also
still says "in under 2 seconds" and cites these tests.

Recommended disposition: remediate the four strings in tree; name the changed measure for SPEC-0283 in this spec.

### INFO
- `repeat-20.log` holds one finished row and then an aborted run. The other two logs carry the claim.
- The nine closure lines cite a gitignored log, so after the merge only the spec text remains as their evidence.
- Healthy cost on this machine is at most 9.3 of 40 units (8 MiB, no trigger word), the next is 3.6. This agrees with the stated factor of about 4.

## Deviations from the frozen spec
- Spec-AC-05 was amended after the freeze (contract class). `fu-amend-spec-load-flaky-tests` is open and waits for the owner.
- The 20 runs cover the changed tests, not whole suites as the intake AC-005 says. The spec discloses it.

## Checks run by the reviewer
- TEST-4170 through the wrapper, TEST-3515 to TEST-3518, TEST-021, TEST-3454, TEST-007, test_101: all pass.
- The three ledgers keep the base as a byte-exact prefix.
- The hashes of intake and spec equal those in the validation report.
- No coaching in the dispatch. No full sweep was run.

## Next steps
Record a disposition for NB-1 to NB-3 before closeout. The owner sign-off for the amendment is still owed.
