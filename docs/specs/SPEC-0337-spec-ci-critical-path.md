---
id: spec-ci-critical-path
type: spec
number: 337
status: done
frozen_sha256: 67ed47f6232c7209ceeef652283f5f7ad0d48f555716152569b37e2defe9360d
ceremony_level: 2
links:
  requirement: docs/issues/CHANGE-0282-ci-critical-path.md
  pr: []
  commits: []
---

# Shorten AAI verification on the CI critical path

SPEC-FROZEN: true

## Links

- Requirement: docs/issues/CHANGE-0282-ci-critical-path.md
- Technology contract: docs/TECHNOLOGY.md
- Release reader policy: docs/specs/SPEC-0257-spec-release-passes-first-time.md

## Implementation strategy

- Strategy: direct
- Rationale: Relocate six existing assertions with executable comparison, refresh measured scheduling data, and verify portability through CI.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The delivery runs in a clean isolated clone of the current main.
- User decision: inline
- Base ref: origin/main
- Inline review scope: Four reader source files, their focused Node suite and wrapper, suite selection and weights, the focused platform workflow, and delivery documents in the branch diff.

## Decisions and boundaries

SPEC-0257 D3 still discovers every lexical reader and runs each selected file completely. Extract the repository-document assertions from merge cleanup, metrics and recheck into one executable Node file. The ordinary full framework runs both their operational suites and the new documentation suite. Explicit stable test IDs still address the relocated assertions.

Refresh the weight of the two expensive suites that shared the longest shard, one substantially overestimated suite, one now-measured fallback and the previously separately measured release-cut suite. Keep other dated samples with their provenance. The two unsampled old suites and the new suite use the maximum measured weight. The historical selected-plan fixture and timeout headroom still pass. This supersedes the exact weight-source/fallback inventory recorded under SPEC-0313 without changing its median and provenance rules.

The platform workflow runs for changes to this contract. On each host it checks the real repository documents and exercises the production rollup in memory. The existing required Linux rehearsal remains authoritative for the complete reader inventory and history/isolation behavior.

## Constitution deviations

None.

## Acceptance Criteria Mapping

- AC-001 maps to Spec-AC-01 and TEST-001.
- AC-002 maps to Spec-AC-02 and TEST-002.
- AC-003 maps to Spec-AC-03 and TEST-003.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | WHEN release rehearsal selects its tracked readers it SHALL execute the six relocated assertions in one small reader, preserve all other reader paths and retain the operational tests in ordinary skill CI. | done | `docs/ai/reviews/REVIEW-ci-critical-path.md` | — | TEST-001 |
| Spec-AC-02 | WHEN the five recent successful main-push runs are replayed using the same actual suite durations, the refreshed weights SHALL reduce estimated maximum shard wall time on each run while preserving exact coverage and the existing selected-plan bound. | done | `docs/ai/reviews/REVIEW-ci-critical-path.md` | — | TEST-002 |
| Spec-AC-03 | WHEN the portable CI workflow runs on the change, Linux, macOS and Windows SHALL each execute the same focused contract, including production rollup and a duplicate-heading negative control. | done | `docs/ai/reviews/REVIEW-ci-critical-path.md` | — | TEST-003 |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-001 | Spec-AC-01 | integration | tests/skills/lib/rolled-docs.test.mjs | Compare baseline and candidate inventories. Run relocated cases against repository documents and the production rolled content. Check operational suite registration and stable IDs. | — direct strategy | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/test-aai-suite-select.sh | Validate measured medians and source runs, exact four-shard coverage, existing PR fixture and timeout guard. Replay five identical duration sets across old and new orders. | — direct strategy | green |
| TEST-003 | Spec-AC-03 | integration | .github/workflows/ci-portable-docs.yml | Run the focused Node suite on all three hosted systems. Check tool exit and the hosted CI head. | — direct strategy | green |

## Verification

Use the canonical test wrapper locally. Evaluate hosted job times and the historical model separately. The complete release gate, required contexts and the main full-suite policy continue to apply.

Registry items closed by this scope: none.

## Amendment 2026-12-31 (ci-dry-run-shards, unsigned)

Spec-AC-02 rests on a second window of five runs for five suites. All weights now come from one
window of five runs of 2026-12-31, so TEST-4037 no longer knows a second window. The
independence of the check from the planner is unchanged.
