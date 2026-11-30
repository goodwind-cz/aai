---
id: spec-defer-stale-backlog-drafts
type: spec
number: 323
status: done
frozen_sha256: d4f1c8bedaafa71e86941a1f1d5a893151162f6a0bbe901dc6c61906b86c1aaa
ceremony_level: 1
links:
  requirement: defer-stale-backlog-drafts
  pr: []
  commits: []
---

# Defer stale backlog drafts and reconcile delivered CI evidence

SPEC-FROZEN: true

Ceremony justification: Documentation lifecycle correction and one historical replay fixture repair; no production runtime changes.

## Links

- Requirement: docs/issues/CHANGE-0273-defer-stale-backlog-drafts.md
- Technology contract: docs/TECHNOLOGY.md
- Owner approval: docs/decisions/DECISION-defer-stale-backlog-drafts.md

## Implementation strategy

- Strategy: loop
- Rationale: Run existing regression suites and inspect the persisted documentation.

## Isolation and review

- Worktree recommendation: not_needed
- Base ref: origin/main
- Inline review scope: The nine named backlog documents, CHANGE-0273, this spec, SPEC-0321's Spec-AC-05 row, the owner decision, generated index and overview pages, and scope-specific lifecycle/evidence/amendment events.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | DEBT-0003 through DEBT-0007 and ISSUE-0039, ISSUE-0041, ISSUE-0043 and ISSUE-0044 SHALL be deferred with review on 2027-01-29, exactly 60 days after 2026-11-30. | done | docs/ai/reports/VALIDATION-20261130T093342Z-defer-stale-backlog-drafts.md | — | AC-001 |
| Spec-AC-02 | The generated INDEX SHALL list all nine under whole-document deferred items and the strict repository audit SHALL report CLEAN with zero stale documents. | done | docs/ai/reports/VALIDATION-20261130T093342Z-defer-stale-backlog-drafts.md | — | AC-002 |
| Spec-AC-03 | Original debt descriptions SHALL remain intact and ISSUE-0044 SHALL request reconciliation after PR #601 merges without claiming delivery. | done | docs/ai/reports/VALIDATION-20261130T093342Z-defer-stale-backlog-drafts.md | — | AC-003 |
| Spec-AC-04 | SPEC-0321/Spec-AC-05 SHALL be done with the successful release dry-run check on PR #600 final head 32f4a502306ceed19ae15b5c5771ea98053aee31 as evidence. | done | docs/ai/reports/VALIDATION-20261130T093342Z-defer-stale-backlog-drafts.md | — | AC-004 |

## Test Plan

| TEST | Spec-AC | Type | Where | What | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01, Spec-AC-03 | manual | nine-document diff and saved bytes | Exact approved set, review date arithmetic, original descriptions preserved and conditional #601 note | none | green |
| TEST-002 | Spec-AC-02 | integration | docs-audit.mjs and generated INDEX | Strict audit CLEAN, zero stale and all nine in deferred section | none | green |
| TEST-003 | Spec-AC-02 | regression | tests/skills/test-framework.sh | aai-doc-numbering, aai-orchestration-dispatch, aai-docs-canon and aai-deslop all pass | none | green |
| TEST-004 | Spec-AC-04 | manual | GitHub PR #600 head check-runs and SPEC-0321 row | Check name, success conclusion and exact final head match the saved evidence | none | green |
| TEST-005 | Spec-AC-02 | regression | tests/skills/test-aai-close-reconcile.sh | TEST-526 replays current detector against fixed v2026.11.26 corpus; existing named positive controls remain armed after live backlog deferral | none | green |

## Verification

- `node .aai/scripts/docs-audit.mjs --check --strict --no-event`
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-doc-numbering --skill aai-orchestration-dispatch --skill aai-docs-canon --skill aai-deslop`
- Inspect saved document bytes and `git diff` for the named rows.
- Read PR #600 final head and its check-runs from GitHub.

## Evidence contract

The initial strict audit on 2026-11-30 reported nine probable-stale-open
documents before the change. After deferral it reported CLEAN. Existing
regressions are used; this change adds no production runtime code. TEST-526
failed on the deferred live corpus, then passed against the fixed historical
corpus. See the post-CI remediation report for RED and GREEN evidence.

## Constitution deviations

None.

## Constraints / Risks

The review date is prose and creates no automated reminder. Implementing the
deferred work, merging #601 and fixing time-dependent tests remain outside
this PR. The follow-up is fu-stale-open-90d-time-bomb. No secrets are referenced.
