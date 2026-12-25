# Code review: load-flaky-tests, round 2

security_relevant: true

(True since round 1: a finding there concerned the test of the merge gate's time limit. No shipped guard changed.)

```yaml
review:
  scope: "git diff origin/main (99e1dbffee8154787868c4bcc2053d3bc67f9c95), uncommitted on fix/load-flaky-tests; content of 659ae39dd456b5e8e77cf69883e62279a7442ca3 plus four ledger lines"
  spec: docs/specs/SPEC-0404-spec-load-flaky-tests.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "Measured causes has a row for each test the intake names; the TEST-673 row describes the new lifetime limit" }
      - { ac: Spec-AC-02, call: compliant, citation: "section Can the merge gate run out of time, unchanged since round 1; fu-merge-gate-gh-call-unbounded is open" }
      - { ac: Spec-AC-03, call: compliant, citation: "test-aai-close-work-item.sh:4287-4335 times only the hung child; hook-gate.test.mjs:718-738; round 2 test plan log, 12 selectors exit 0" }
      - { ac: Spec-AC-04, call: compliant, citation: "round 2 replay 12 of 12 RED; the ignored-bound probe now fails TEST-673 8 of 8 under load" }
      - { ac: Spec-AC-05, call: compliant, citation: "repeat-673-lifetime.log 24 runs, repeat-side-by-side.log 24, repeat-hook-gate.log 20, 0 failures; sweep test-20261224-225734 155 passed, 1 skipped, 0 failed; judged against the amended text, owner sign-off open" }
      - { ac: Spec-AC-06, call: compliant, citation: "the nine done lines in decisions.jsonl are unchanged since round 1, where the registry listed none of the nine as open" }
      - { ac: confirmed-scope, call: compliant, citation: "eight test files map to Will do 1, test-aai-hook-gate.sh among them (messages of the changed tests); spec, CHANGELOG and decisions.jsonl to Will do 1 and 2; the rest are generated or evidence files; no shipped script changed" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-0404-spec-load-flaky-tests.md, line: 55,
          issue: "NB-4: the inline review scope names seven test files; test-aai-hook-gate.sh, changed since round 1, is missing (lines 25 and 123 also say seven)",
          failure_scenario: "the PR step builds its file list from this line, leaves test-aai-hook-gate.sh behind as out of scope, and the merged suite still prints under two seconds" }
  cannot_verify:
    - { claim: "the changed tests are stable on the CI runners (macOS and Linux)", closes_with: "green skill-suite runs of the pull request and of main after the merge" }
    - { claim: "TEST-3454 and test_101 failures seen earlier came only from the early-closing reader", closes_with: "no recurrence in CI; only the idiom was reproduced" }
    - { claim: "the 48-run TEST-4170 figure, the 300-run and 24000-run counts, the 64 MiB timing and the 40 s gh hang", closes_with: "raw logs; the evidence folder does not hold them" }
  overall: pass
```

## Round 1 findings

| Finding | State | Check |
|---|---|---|
| NB-1 waiting time limited only at 120 s | closed as disclosed | The spec and the comment now name the kill bound as the only limit on waiting, and say that a wait of a few seconds no longer fails these tests. 120 s stays below the 600 s host limit. |
| NB-2 TEST-673 missed an ignored bound under load | fixed | Bound fixed at 8000 ms in a copy, 8 copies at background priority: FAIL 8 of 8, lived 7589 to 7890 ms. Healthy: PASS, 249 ms. |
| NB-3 messages claimed two seconds | fixed | The four messages name the CPU measure. The spec says it replaces the measure of SPEC-0283 Spec-AC-15 and Spec-AC-16. |

## Findings

### NB-4 (P3): the spec's file list misses a changed file
`docs/specs/SPEC-0404-spec-load-flaky-tests.md:55`, also `:25` and `:123`.

The fix for NB-3 changed `tests/skills/test-aai-hook-gate.sh`, but the list still names seven test files.
`.aai/SKILL_PR.prompt.md` step 1 derives the files to stage from this line and from STATE, and lists other dirty files as left behind.
The behaviour of the tests would not change, only the messages would stay wrong. Hence not blocking.

Recommended disposition: remediate in tree, by adding the file and changing seven to eight in lines 25 and 123.
If the frozen spec should not move again, name the file explicitly in STATE's `code_review.scope`; the command returned with this report does that.

### INFO
- The round 2 validation report says that `frozen_sha256` no longer matches the file. It does match: `contractHash` of the current spec gives 34225612acbc..., the stored value.

## Deviations from the frozen spec
- Two contract amendments after the freeze (Spec-AC-05, and the round 1 remediation) are unsigned. Both are tracked by `fu-amend-spec-load-flaky-tests`, which is open and waits for the owner.
- The 20 runs cover the changed tests, not whole suites as the intake AC-005 says. The spec discloses it.

## Checks run by the reviewer
- In a fresh copy: TEST-673 three times, TEST-3515, TEST-3516, TEST-3517 and TEST-3520, all pass. The probe above.
- `spec-lint` on the spec: no findings.
- The three ledgers keep the base as a byte-exact prefix. The spec hash equals the one in the validation report.
- No coaching in the dispatch. No full sweep was run.

## Next steps
Record a disposition for NB-4 before closeout. The owner sign-off for the amendments is still owed.
