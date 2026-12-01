review:
  scope: "HEAD 80fa1054 working-tree diff: tests/skills/lib/docnum-timeouts.test.mjs -> tests/skills/lib/docnum-timeouts-fixture.mjs; tests/skills/test-aai-doc-number-reservation.sh; tests/skills/suite-map.yaml"
  spec: docs/specs/SPEC-0326-spec-docnum-reservation-timeouts.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "unchanged from review-20261201-123526.md; TEST-001" }
      - { ac: Spec-AC-02, call: compliant, citation: "unchanged from review-20261201-123526.md; TEST-002" }
      - { ac: Spec-AC-03, call: compliant, citation: "unchanged from review-20261201-123526.md; TEST-003" }
      - { ac: Spec-AC-04, call: compliant, citation: "tests/skills/lib/docnum-timeouts-fixture.mjs:46-83,148-162; independent TEST-004 PASS" }
      - { ac: Spec-AC-05, call: compliant, citation: "unchanged from review-20261201-123526.md; TEST-005/006/007 independently PASS after edit" }
      - { ac: Spec-AC-06, call: compliant, citation: "unchanged from review-20261201-123526.md; TEST-008/009" }
      - { ac: Spec-AC-07, call: compliant, citation: "unchanged from review-20261201-123526.md; TEST-010" }
      - { ac: Spec-AC-08, call: compliant, citation: "unchanged from review-20261201-123526.md; TEST-011/012" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Live Azure Repos timing and behavior match the disposable Git fixtures", closes_with: "A bounded live Azure claim, timeout, and rollback exercise with suitable permissions" }
    - { claim: "A ref absent immediately after a timed-out push remains absent after the receiver completes", closes_with: "Server-side completion or cancellation evidence; the open orphan-completion follow-up addresses this" }
    - { claim: "The full Node 22 CI compatibility job passes with the fixture rename", closes_with: "Rerun the Node 22 compatibility job on the review-response commit" }
    - { claim: "Native Hermes integration passes on this exact tree", closes_with: "Run the framework in a prepared Hermes Python environment" }
  overall: pass

security_relevant: true

# Code review — PR #607 deadline test and fixture routing

[Full allocator code review](review-20261201-123526.md)

Scope: the three-file working-tree diff from `HEAD` (`80fa1054`) at review time. Frozen spec: `docs/specs/SPEC-0326-spec-docnum-reservation-timeouts.md`. This is a response to an external TEST-004 timing finding and a Node 22 CI discovery failure. The dispatch described the proposed timing approach; I inspected the complete diff and checked its behavior independently. The earlier product implementation and the other spec controls are unchanged from the prior passing review `docs/ai/reviews/review-20261201-123526.md`.

## Spec compliance

| AC | Call | Evidence |
|---|---|---|
| Spec-AC-01 | compliant | No change to singleton behavior or TEST-001; prior review records the passing control. |
| Spec-AC-02 | compliant | No change to coupled atomic behavior or TEST-002; prior review records the passing control. |
| Spec-AC-03 | compliant | No change to the network deadline helper or TEST-003; prior review records the passing control. |
| Spec-AC-04 | compliant | `docnum-timeouts-fixture.mjs:46-83,148-162` times each actual allocator `execFileSync('git', ['push', ...])` call, including first claim, later claim, and release. It checks exactly one matching push per scenario, the 500 ms timeout text, provisional outcome, no blind retry, and the 2000 ms ceiling. Independent Node 24 canonical wrapper TEST-004 passed after the rename with measured pushes of 503, 502, and 503 ms. |
| Spec-AC-05 | compliant | No product or assertion changes to TEST-005/006/007. An independent Node 24 canonical wrapper run passed all three after the dynamic import change. |
| Spec-AC-06 | compliant | No product or assertion changes to TEST-008/009; prior review records the passing controls. |
| Spec-AC-07 | compliant | No product or assertion changes to TEST-010; prior review records the passing control. |
| Spec-AC-08 | compliant | No product or assertion changes to TEST-011/012; prior review records the passing controls. |

The old TEST-004 aggregate operation clock could include separate reconciliation Git calls and unrelated overhead, while the spec sets the 2000 ms bound for each individual network call. The replacement starts and stops inside the allocator child around the actual `execFileSync` invocation. `syncBuiltinESMExports()` and the subsequent dynamic import ensure the allocator uses that measured binding. The fixture's 3.5 s stall still distinguishes a missing per-call timeout from the 2 s test threshold. The prior controlled overhead replay failed the old assertion with 2543 ms (`/private/tmp/aai-607-deadline-red.log`); the corrected test passed locally (`/private/tmp/aai-607-deadline-green.log`). These are diagnostic evidence, not a substitute for the independent wrapper run.

The Node 22 CI job's `node --test tests/skills/lib/*.test.mjs` glob had picked up this positional-argument CLI fixture and failed with `ERR_INVALID_ARG_TYPE` (`/private/tmp/aai-607-node22-fixture-red.log`). The file is now named `docnum-timeouts-fixture.mjs`; the shell caller and suite-map entry both point to it. The exact CI glob no longer selects it, while the shell suite still invokes it. `git diff --check` passed.

## Code quality

No blocking or non-blocking finding in this diff. The timer logs after a timed-out child exits, so it remains observable when the Git shim is killed. It records only the synchronous push duration, excludes later reconciliation calls, and requires one matching refspec before asserting the deadline. The three case-specific result checks remain in place. The fixture rename preserves suite ownership and avoids Node's standalone test discovery.

## Cannot verify

- Live Azure timing and service semantics require a bounded live exercise.
- Immediate absence after timeout does not prove a remote receiver will never install the ref later; this remains an explicit existing follow-up.
- The complete Node 22 compatibility job needs to rerun on the response commit. The local old-name failure is reproduced and the corrected discovery path is established from the glob and rename.
- Native Hermes integration still needs the prepared Python environment named by the prior review.

There are no NON-BLOCKING findings to disposition. Both review verdicts pass on the scoped diff.
