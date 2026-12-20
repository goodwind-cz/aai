---
id: spec-docs-index-lifecycle-triage
type: spec
number: 394
status: done
frozen_sha256: a134df2d159ecdc0d300f64abadd705e57abca254f13fc6aa9224060ab04a391
ceremony_level: 2
user_visible: true
product_doc: docs/product/docs-index-regeneration.md
links:
  requirement: docs-index-lifecycle-triage
  pr:
    - TBD
  commits: []
---

# Make lifecycle reviews actionable in the documentation index

SPEC-FROZEN: true

## Links

- Requirement: docs/issues/ISSUE-0165-docs-index-lifecycle-triage.md
- Technology contract: docs/TECHNOLOGY.md
- Registry items closed by this scope: none. Source reference cleanup remains separate.

## Confirmed Scope

Confirmed by: user in chat, 2026-12-20

### Will do
- Expose a review queue for lifecycle exceptions, surface whole-document review dates, and make the RFC rollout signal actionable.
- Reconcile the nine existing deferred records and the three named RFCs using documented evidence and the project owner's lifecycle decisions.
- Add focused coverage and document the user-visible index behavior in the existing `docs-index-regeneration` capability.

### Won't do
- Changes to the substantive implementation described by the deferred documents or the three RFCs.
- Corpus-wide repairs of source-reference noise, historical AC table syntax, or close telemetry. These each have a separate remediation path below.

### Behaviour changes
- The generated index surfaces lifecycle exceptions with a reason, review date when applicable, and next action.
- The audit reports missing or overdue whole-document review dates and presents linked-child counts separately from the roadmap's outstanding work.

## Implementation strategy

- Strategy: loop
- Rationale: A focused cross-surface regression verifies the same audit data in both outputs, with existing compatibility coverage for per-AC reviews and closeout.

## Isolation and review

- Worktree recommendation: optional
- Worktree rationale: The Cloud checkout is isolated and uses a dedicated branch and explicit review scope.
- User decision: inline, autopilot default
- Base ref: e612a64532e563f0be5a8b0ccea0f8fb020886de
- Inline review scope: docs-audit CLI/core, docs index generator, existing docs-audit tests, the nine approved deferrals, three RFCs, this issue/spec, product documentation, changelog, and regenerated index.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a whole document is deferred, the audit and index SHALL provide its valid UTC review date and next action, or show a missing or invalid date. Reviews become overdue the day after the deadline. The nine approved dates stay 2027-01-29. | done | docs/ai/reports/VALIDATION-docs-index-lifecycle-triage.md | — | Scope: review queue and deferred reconciliation |
| Spec-AC-02 | WHEN linked work and the roadmap differ, the audit and index SHALL label linked document counts, name the next unfinished phase where supplied, and flag delivered work under a draft or an unfinished roadmap with all linked work done. Existing closeout protections remain effective. | done | docs/ai/reports/VALIDATION-docs-index-lifecycle-triage.md | — | Scope: rollout and RFC reconciliation |
| Spec-AC-03 | The audit SHALL exclude current product pages from the open work-item count, and the index SHALL render a compact lifecycle review queue while retaining terminal and product records. Both lifecycle outputs are advisory. | done | docs/ai/reports/VALIDATION-docs-index-lifecycle-triage.md | — | Scope: review queue and index behavior |

## Test Plan

| TEST | Spec-AC | Type | Where | What | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/lib/docs-audit-closeout.test.mjs | Fixed dates around UTC boundary for missing, invalid and scheduled reviews. Check rendered fixture and approved corpus dates. | none | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/lib/docs-audit-closeout.test.mjs | Compare rollout rows and linked children on a draft, an unfinished umbrella and a genuine closeout candidate. Assert guarded parent stays open. | none | green |
| TEST-003 | Spec-AC-03 | integration | tests/skills/lib/docs-audit-closeout.test.mjs | Audit and index fixture show the queue and work count. Retain the product and historic sections and keep an untracked fixture outside the index. | none | green |

## Verification

- Run the Node suite through the AAI test wrapper and retain RED and GREEN output.
- Run both CLI paths against governed fixtures and run the strict audit and generator against the repository. Confirm repeatability of generated index bytes.

## Evidence contract

Use named tests and CLI stdout from this branch. RFC reconciliation preserves unresolved phases and cited scope.

## Constitution deviations

None.
