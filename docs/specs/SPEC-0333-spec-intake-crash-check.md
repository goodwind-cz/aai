---
id: spec-intake-crash-check
type: spec
number: 333
status: done
mutation_gate: v1
frozen_sha256: a049f3ff89471a8c6e2d1ae6613cb983dd475ec1b6386530ff6393f040776c08
ceremony_level: 2
links:
  requirement: docs/issues/CHANGE-0279-intake-crash-check.md
  pr:
    - TBD
  commits:
    - 1293c00f679f9f2beb9119c319587b7f4dced3bf
---

# One-command intake crash recovery check

SPEC-FROZEN: true

## Links
- Requirement: docs/issues/CHANGE-0279-intake-crash-check.md
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy
- Strategy: tdd
- Rationale: Red-first regression checks cover the delivered entry point and the interactive user contract. A failed simulation must never report PASS.

## Isolation and review
- Worktree recommendation: not_needed
- Worktree rationale: the implementation uses a clean isolated clone with an explicit main baseline.

## Constitution deviations

None.

## Acceptance Criteria Mapping
- AC-001 and AC-003 are verified by TEST-001.
- AC-002 is verified by TEST-002.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | The installed command observes a real worker restart at each checkpoint. It verifies one pending receipt, the same session, question and spec, one publication, byte-identical replay and Planning dispatch. The caller's project stays outside the fixture. | done | `docs/ai/tdd/spec-intake-crash-check/core-final.log` | — | TEST-001 |
| Spec-AC-02 | The interactive command emits one decision for the first checkpoint and carries the accepted choice into the second checkpoint without requiring another input. | done | `docs/ai/tdd/spec-intake-crash-check/final-linux.log` | — | TEST-002 |

## Implementation plan
- Use a private temporary directory with one fixture per checkpoint, the shipped form intake and a test-only Node import. Instrument publication at the file operation boundary and kill only the instrumented writer.
- Use the existing receipt and answer protocol. Report both cases and keep the interactive decision in the originating client's conversation.
- Classify the diagnostic and probe in core and document the literal invocation.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-intake.sh | Invoke the command, check both completed cases, publication and replay, and check the caller directory for side effects. | `sed:s/'SIGKILL'/0/` | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/test-aai-intake.sh | Wait for the first intake, answer from chat and verify both use that choice with one visible question. | `sed:s/savedChoice \?\? 'reuse'/'reuse'/` | green |

## Verification

Run `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/intake-crash-check.test.mjs` and the existing intake suite. Verify the core profile installation in a separate project.
