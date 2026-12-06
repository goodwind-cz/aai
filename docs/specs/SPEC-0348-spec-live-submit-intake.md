---
id: spec-live-submit-intake
type: spec
number: 348
status: done
frozen_sha256: 55d0fe39089652262968cf7a05a8d82c4e5faa0a66b20b1ae2fcc7d91c6da4d1
ceremony_level: 2
links:
  requirement: local-project-control-dashboard
  intake: docs/issues/CHANGE-0288-live-submit-intake.md
  rfc: null
  pr: []
  commits: []
---

# Submit an AAI Live draft to the project

SPEC-FROZEN: true

## Implementation strategy

- Strategy: direct
- Rationale: Exercise the HTTP route, the installed submission helper and Git together in an isolated fixture. Test reauthentication independently through the browser request handler.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: Use an already isolated clone and dedicated PR branch. The main checkout contains the owner's local edits.
- Base ref: main
- Inline review scope: the Live submission library, panel, route, inventory, canonical submission helper, profile and its regression fixtures.

## Acceptance Criteria Mapping

| Intake AC | Spec-AC |
| --- | --- |
| AC-001 | Spec-AC-01 |
| AC-002 | Spec-AC-02 |
| AC-003 | Spec-AC-03 |

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | WHEN a local draft is explicitly submitted, the panel SHALL use the canonical documentation-only submission for the selected checkout and concurrent requests SHALL create one PR. | done | TEST-6420, `docs/ai/reports/VALIDATION-live-submit-intake.md` | — | Keep unrelated author staging and source text. |
| Spec-AC-02 | WHEN the panel stops after the provider accepts the PR create and before Live stores the result, the restarted panel SHALL recover the same verified PR with no second create, and an open page SHALL rejoin without replaying a write. | done | TEST-6420, TEST-6421, `docs/ai/reports/VALIDATION-live-submit-intake.md` | — | Match the originally prepared PR head; also recover after main moves and the provider removes the source branch. |
| Spec-AC-03 | WHEN the merged numbered draft is indexed in the selected checkout, the board and detail SHALL show its canonical document exactly once without modifying the unnumbered local file. | done | TEST-6420, `docs/ai/reports/VALIDATION-live-submit-intake.md` | — | Preserve the PR link on the card. |

## Approach

Persist one receipt row per checkout and durable draft ID before starting the canonical helper. Use the helper's prepared and create-attempt records to recover the immutable head and PR via read-only hosting operations. Keep the documentation PR distinct from implementation activity. Prefer the indexed numbered document over its local unnumbered copy with the same identity and type. During a restart a still-open same-origin page may renew its read capability without replaying a mutation.

## Test Plan

| TEST_ID | Spec-AC(s) | Level | File | Description | Fixtures | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-6420 | Spec-AC-01, Spec-AC-02, Spec-AC-03 | integration | tests/skills/lib/intake-doc-pr.test.mjs | Two requests, real CLI and local Git, kill Live after the simulated host creates a PR, recover, merge and assert one canonical draft. | Disposable repository and host fixture. | green |
| TEST-6421 | Spec-AC-02 | unit | tests/skills/live-project-control.test.mjs | Renew an open page's GET capability after a restart without replaying a POST. | Stubbed same-origin requests. | green |

## Verification

- Run the Live control, platform, update and intake documentation PR suites using the AAI test dispatcher.
- Review the scoped diff against all criteria and check installed-file profile coverage.
- Registry items closed by this scope: none.
