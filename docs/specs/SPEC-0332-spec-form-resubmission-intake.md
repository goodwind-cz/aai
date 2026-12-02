---
id: spec-form-resubmission-intake
type: spec
number: 332
status: done
frozen_sha256: 4a07619810e13fcc53605390bbc960863744bb422f0d6cb5bc25d2a05953ad61
ceremony_level: 2
links:
  requirement: docs/issues/CHANGE-0278-form-resubmission-intake.md
  pr:
    - 613
  commits:
    - 0d1f40e6701ee4f1db91190eb399df7dbaf9739b
---

# Intake decision for repeated form submissions

SPEC-FROZEN: true

## Links

- Requirement: docs/issues/CHANGE-0278-form-resubmission-intake.md
- Technology contract: docs/TECHNOLOGY.md

## Scope and decisions

For a repeated submission with the same key and payload, the two supported policies are `reuse` (return the original result) and `reject` (report that the request has already been processed). Both guarantee one stored record. Reusing the key with a different payload yields a conflict. An unused key permits a new record.

Resolve project rules before opening a question. Read the applicable requirements, specifications, form handler and tests. An established rule in one applicable source suffices. Present the same question in chat and in the local panel only if the answer is missing or sources disagree. Take the first accepted reply. Carry the original intake and same spec to the ordinary Planning step. Preserve accepted decisions across a worker crash before the spec write or before acknowledgment. Preserve the matching CSV and sample prototype flows.

## Implementation strategy

- Strategy: direct
- Rationale: reuse the existing decision transaction, supervisor, spec writer, transport and regression harness. Three integration scenarios verify application differences and both crash points.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the implementation branch is already isolated. CSV validation and review use a separate immutable candidate.

## Acceptance Criteria Mapping

- Intake AC-001 → Spec-AC-01 → TEST-101. A matching project requirement creates a source-cited rule and emits no pending question.
- Intake AC-002 → Spec-AC-02 → TEST-102 and TEST-103. Chat and panel each accept a winning answer and ordinary Planning receives the same ref and spec.
- Intake AC-003 → Spec-AC-03 → TEST-102 and TEST-103. Terminate the real worker after durable acceptance and after publication respectively. No replay adds a second rule or changes written bytes.
- Intake AC-004 → Spec-AC-04 → TEST-101, TEST-102 and TEST-103. The fixture consumes the rule from the actual spec. Repeat and changed-payload requests leave row count 1. A distinct key raises it to 2.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | Applicable project rule resolves without a question and its source is recorded in the actual draft. | done | [docs/ai/tdd/spec-form-resubmission-intake/full-intake.log](../ai/tdd/spec-form-resubmission-intake/full-intake.log) (direct, no RED log required) | — | TEST-101 |
| Spec-AC-02 | Exactly one answer from the original chat or panel joins the same normal Planning handoff. | done | [docs/ai/tdd/spec-form-resubmission-intake/full-intake.log](../ai/tdd/spec-form-resubmission-intake/full-intake.log) (direct, no RED log required) | — | TEST-102 and TEST-103 |
| Spec-AC-03 | After either worker interruption, one rule persists and a competing reply cannot change it. | done | [docs/ai/tdd/spec-form-resubmission-intake/full-intake.log](../ai/tdd/spec-form-resubmission-intake/full-intake.log) (direct, no RED log required) | — | TEST-102 and TEST-103 |
| Spec-AC-04 | A repeated identical submission and a changed payload keep one record. A distinct key permits a second record. | done | [docs/ai/tdd/spec-form-resubmission-intake/full-intake.log](../ai/tdd/spec-form-resubmission-intake/full-intake.log) (direct, no RED log required) | — | TEST-101, TEST-102 and TEST-103 |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-101 | Spec-AC-01, Spec-AC-04 | integration | tests/skills/csv-intake-decision.test.mjs | Stored project rule resolves silently and the same ref goes to Planning. The fixture reuses the result and writes once. | direct | green |
| TEST-102 | Spec-AC-02, Spec-AC-03, Spec-AC-04 | integration | tests/skills/csv-intake-decision.test.mjs | Chat resolves missing policy. SIGKILL after accepting the choice and before writing the spec. The supervisor resumes. | direct | green |
| TEST-103 | Spec-AC-02, Spec-AC-03, Spec-AC-04 | integration | tests/skills/csv-intake-decision.test.mjs | Panel resolves missing policy. SIGKILL after spec publication and before acknowledgment. Replay preserves bytes. | direct | green |

## Verification

Run the canonical intake suite, including its specific CSV and form cases. Use a valid loopback browser session to confirm the form options and the response. Confirm that the fixture reads the actual specification and that repeating the same key does not create another record under either policy.
