# Code re-review merge-gate-hanging-call (after the external finding on PR 786)

security_relevant: true

```yaml
review:
  scope: "origin/main...HEAD (HEAD 05c8ed57), focus 72e67a99..HEAD"
  spec: docs/specs/SPEC-0406-spec-merge-gate-hanging-call.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "hook-gate.mjs unchanged since 72e67a99; TEST-8902" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-8901, TEST-8903" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-8903, TEST-8906; Windows job and Linux shard 4 green at 908e120a; group-kill mutation still caught at 05c8ed57" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-8904" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-8905" }
      - { ac: Spec-AC-06, call: compliant, citation: "sweep test-20261225-074035: 155 passed, 1 skipped, 0 failed at 08ae6bbf; only one test file changed in code since" }
      - { ac: confirmed-scope, call: compliant, citation: "new paths are the test fix, the close records and generated reports of the one Will do item" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/hook-gate.mjs, line: 327,
          issue: "carried over: the out-of-time message gives no way out when many slow checks use up the budget",
          failure_scenario: "16 branch names at a 2 s round trip are denied on every retry" }
      - { rank: NON-BLOCKING, file: tests/skills/lib/hook-gate-budget.test.mjs, line: 236,
          issue: "without a ps that supports -o stat= -p a zombie counts as running, and the new zombie case always makes one",
          failure_scenario: "in a container without procps TEST-8903 fails even when its PID 1 reaps, where it could pass before" }
  cannot_verify:
    - { claim: "the new zombie case passes on Linux", closes_with: "Linux CI after 05c8ed57 is pushed" }
    - { claim: "the suite passes in a container whose PID 1 does not reap", closes_with: "a run in the environment of the external reviewer" }
    - { claim: "the slow-connection times in the spec table", closes_with: "a repeated measurement with the real gh" }
    - { claim: "Claude Code runs the command after a hook reaches 600 s", closes_with: "a run under Claude Code; its documentation states it" }
  overall: pass
```

## External finding

Codex, P2, `alive` counts a zombie as running: **real**. A signal reaches a zombie, so the fixture reported ended processes as left behind. Commit 05c8ed57 asks `ps` for the state and adds a zombie case to TEST-8903. The gate itself was right and is unchanged. The thread still needs a reply and a resolve after the push.

## What was checked

- The recorded red log fails on "a zombie: processes left behind"; the green log passes the whole suite.
- Budget tests in a clone at 05c8ed57: 6 of 6.
- The fix does not hide survivors: with the group kill removed, TEST-8903 and TEST-8906 fail with "processes left behind".
- The new fixture made a real zombie in 150 of 150 runs on macOS. Its parent is killed in `finally` and ends after 60 s in any case.
- If `ps` fails or finds nothing, the process counts as running, so an error there makes the test fail rather than pass.
- CI at 908e120a: the Windows step ran TEST-8901, 8902 and 8906 green, and reports that the child of gh keeps running, as the spec says. Linux ran the suite green. This does not include 05c8ed57.
- Ledgers only gained lines. spec-lint passes and `spec-amend list --strict` exits 0.

## Findings

- NB-1 (P3), carried over, recorded in STATE as `accepted residual: the deny is right and the remedy is in docs/product/configurable-merge-policy-lanes.md`.
- NB-2 (P3), `tests/skills/lib/hook-gate-budget.test.mjs:236`. Test portability only; it fails loudly and hides nothing. macOS and the CI runners have a suitable `ps`. Recommended: `accepted residual: a missing or minimal ps makes the test fail, never pass`.

## Next steps

Push 05c8ed57, wait for CI, reply to and resolve the thread.
