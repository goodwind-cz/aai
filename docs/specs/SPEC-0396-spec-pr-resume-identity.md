---
id: spec-pr-resume-identity
type: spec
number: 396
status: done
frozen_sha256: 7f0c7f507d9b5d69a7099b9238dafdf6a2fb34bd931393421eee256ef76b5a1c
ceremony_level: 2
user_visible: true
product_doc: docs/product/ride-status-and-resume.md
links:
  requirement: pr-resume-identity
  rfc: downstream-pr-ceremony-reliability
  pr:
    - TBD
  commits: []
---

# Verify pull request identity when resuming an interrupted ride

SPEC-FROZEN: true

## Links

- Requirement: pr-resume-identity
- Parent: RFC-0016
- Technology contract: docs/TECHNOLOGY.md

## Confirmed Scope

Confirmed by: user in chat, 2026-12-21

### Will do

- Verify repository, source and target identity before reusing a PR.
- Recover from interruption after push or after create without repeating completed effects.
- Document and verify refusal on ambiguous results and uncertain creation.

### Won't do

- Change phases B through E, run a live Azure adoption exercise, or change merge authority.

### Behaviour changes

- Only a uniquely verified pull request can be reused or stamped.
- Unknown or ambiguous provider responses stop before new writes.

## Implementation strategy

- Strategy: loop
- Rationale: A mismatch or retry can persist an incorrect PR identity.

## Isolation and review

- Worktree recommendation: optional
- Worktree rationale: The dedicated checkout keeps unrelated in-progress work separate.
- Base ref: origin/main
- Inline review scope: Ride status, platform lookup and create guard, prompts, their tests and lifecycle documentation.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | GitHub and Azure lookup SHALL reuse an open PR only when repository, source and target match uniquely. | done | TEST-3153 GitHub and Azure identity and ambiguity controls | — | Wrong target, wrong repo, fork, multiple and invalid responses covered |
| Spec-AC-02 | Resumption SHALL skip already completed steps and recover the verified PR number when the closed intake is still unstamped. | done | TEST-3163 pushed, missing, unstaged, and committed stamp controls | — | Test push-before-create and create-before-stamp separately |
| Spec-AC-03 | When a prior create might have reached the provider, an empty or uncertain lookup SHALL NOT authorize another create. | done | TEST-5104 one create through uncertain response | — | Generic mode stays unchanged |

## Test Plan

| TEST | Spec-AC | Type | Where | What | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/lib/ride-status.test.mjs | Verify exact GitHub identity and refusal cases. | none | green |
| TEST-002 | Spec-AC-01 | integration | tests/skills/lib/ride-status.test.mjs | Verify an Azure repository-bound result and reject ambiguity. | none | green |
| TEST-003 | Spec-AC-02 | integration | tests/skills/lib/ride-status.test.mjs | Resume a closed and pushed ride before PR creation and after creation with a pending PR stamp. | none | green |
| TEST-004 | Spec-AC-03 | integration | tests/skills/lib/ride-status.test.mjs | Simulate a create with an uncertain result and verify that the next attempt cannot duplicate it. | none | green |

## Verification

Run the focused ride status and platform adapter suites plus the strict docs audit. Use disposable stub repositories for provider writes.
