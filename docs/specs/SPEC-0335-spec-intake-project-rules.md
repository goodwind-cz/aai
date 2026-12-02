---
id: spec-intake-project-rules
type: spec
number: 335
status: done
frozen_sha256: 8568059dc03bc3b47bd922a94b078445445e8130c8cbe833be1eca2254f92097
ceremony_level: 2
links:
  requirement: docs/issues/CHANGE-0280-intake-project-rules.md
  pr: []
  commits: []
---

# Check project rules before asking during intake

SPEC-FROZEN: true

## Links

- Requirement: docs/issues/CHANGE-0280-intake-project-rules.md
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy

- Strategy: direct
- Rationale: Intake prompts and two additive menu fields share existing behavior. Targeted integration cases cover the rule lookup, choice contract, and recovery.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The work is isolated in a clean clone of main.
- User decision: inline
- Base ref: origin/main
- Inline review scope: The shared intake policy, router, eight type prompts, decision discovery and panel, intake tests, documentation and closeout artifacts in this branch's diff.

## Constitution deviations

None.

## Acceptance Criteria Mapping

- AC-001 maps to Spec-AC-01 and TEST-001.
- AC-002 maps to Spec-AC-02 and TEST-002.
- AC-003 maps to Spec-AC-03 and TEST-003.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | WHEN a request is given through any intake entry point the agent SHALL use the request and current project evidence first. A known applicable rule resolves without questions. | done | [Intake suite and Codex CLI evidence](../ai/reviews/REVIEW-intake-project-rules.md#spec-compliance) | — | TEST-001 |
| Spec-AC-02 | WHEN a material decision is unresolved the agent SHALL offer one menu with a recommended option and viable alternatives. Chat and panel SHALL use the same CSV and form options. | done | [Menu and Claude Code CLI evidence](../ai/reviews/REVIEW-intake-project-rules.md#spec-compliance) | — | TEST-002 |
| Spec-AC-03 | WHEN the supported decision is accepted, the existing draft and Planning handoff SHALL retain the accepted choice across worker recovery without duplicating the rule. | done | [Crash and Planning evidence](../ai/reviews/REVIEW-intake-project-rules.md#spec-compliance) | — | TEST-003 |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-intake.sh | Check every entry point follows the shared triage and that applicable project rules resolve both existing profiles without a waiting receipt. | — direct strategy | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/test-aai-intake.sh | Exercise missing and conflicting rules and compare CLI and panel recommendations. Check the explicitly requested closing menu contract. | — direct strategy | green |
| TEST-003 | Spec-AC-03 | integration | tests/skills/test-aai-intake.sh | Run existing same-session and crash checks through the shipped commands and check that chat and panel each accept a single decision. | — direct strategy | green |

## Verification

Run the intake, implementation-mode and prompt-diet suites with the canonical wrapper. Independently review the intentional change to the default closing menu from SPEC-0238. Keep its menu available on explicit request.
