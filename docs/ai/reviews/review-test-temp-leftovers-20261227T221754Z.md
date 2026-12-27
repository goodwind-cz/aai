# Code review: test-temp-leftovers (two rounds)

Reviewer: claude-sonnet-5-5, independent context; wrote none of the change. Implementer: claude-opus-5-6.
Round 1 read the whole diff at f47d1dc0, round 2 the delta to 3c90e617 and gave the verdict for the whole change. The verdicts and findings below are the reviewer's, written down by the ride.

security_relevant: false

```yaml
review:
  scope: d7bf83c8...3c90e617
  spec: docs/specs/SPEC-0417-spec-test-temp-leftovers.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-9761, TEST-9762 run by the reviewer" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-9767 run by the reviewer; suite diffs read, no test weakened" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-9763, TEST-9766 run by the reviewer" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-9765 and an own sweep experiment under bash and dash" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-9764 run by the reviewer" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-9768 run by the reviewer" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-framework.sh, line: 712,
          issue: "through aai-run-tests.sh KEEP_TEST_DIR keeps nothing, because the wrapper removes its own root",
          failure_scenario: "a developer sets KEEP_TEST_DIR, runs the framework through the wrapper and the fixtures are gone" }
      - { rank: NON-BLOCKING, file: tests/skills/test-framework.sh, line: 790,
          issue: "with KEEP_TEST_DIR the kept fixtures cause the warning about new aai-* entries",
          failure_scenario: "the warning names directories the developer asked to keep; the exit code does not change" }
  cannot_verify:
    - { claim: "Linux, Git Bash, pid namespaces and a container that shares the temp directory", closes_with: "CI for Linux and Windows; nothing for containers" }
    - { claim: "the lsof listing under real load", closes_with: "a timeout keeps every root by design" }
    - { claim: "the chmod gate with a real mount in the root", closes_with: "a test with a real mount" }
  overall: pass
```

## Round 1 findings

| Finding | Disposition |
|---|---|
| chmod ran before the mount probe | fixed: only when the mount table shows no mount in the root; round 2 confirms |
| live cache: an empty parent can be a volume that is not mounted | fixed, TEST-9768 extended; a leftover record of a few bytes is accepted |
| two Macs that share one temp directory | named as a limit in the product doc |
| KEEP_TEST_DIR did not work through the runner | fixed, TEST-9761 extended; recorded as an unsigned spec amendment |
| glob in the mutation-gate cleanup, extra walks, warning counts other sessions | accepted: the pid in the name makes a wrong match improbable, the walks cost seconds, the warning says that another process may have made the entry |

## Round 2 findings

The product doc now says that the wrapper also needs `AAI_TEST_TMPDIR=keep`, which was already so before this change. The warning is accepted: it is true and harmless.
