---
id: docs-index-lifecycle-triage
type: issue
number: 165
status: done
user_visible: true
capability: docs-index-regeneration
links:
  pr:
    - TBD
  commits: []
---

# Make lifecycle exceptions actionable in the documentation index

## Summary

The operator wants the primary work view to contain drafts, work in implementation, and done work. Items outside that flow need a named action and supporting evidence. The index lists all nine approved deferrals, but their review dates live in prose and the audit misses them after the deadline. The audit also presents linked-document counts for RFCs without showing the unfinished or outdated phase rows that explain what to do next.

## Type

- Bug in work-item lifecycle reporting.

## Impact

At checkout `e612a645`, the enforced audit reports `CLEAN` for 975 documents, with zero drift, stale, or obsolete findings. Its open count of 83 includes 71 current product pages. The index has 12 unfinished work items: one draft, two implementing RFCs, and nine deferred documents. It also retains 864 done entries and 28 rejected or superseded entries. Operators must read individual documents to find the pending reviews and to interpret the RFC rollout counts.

## Current Behavior

| Finding | Evidence | Proposed disposition |
| --- | --- | --- |
| Nine dated deferrals | [SPEC-0323](../specs/SPEC-0323-spec-defer-stale-backlog-drafts.md) names DEBT-0003 through DEBT-0007 and ISSUE-0039, ISSUE-0041, ISSUE-0043, and ISSUE-0044. Each specifies 2027-01-29 in prose. A simulated audit on 2027-01-30 still marks all nine `tracked-open` and `aligned`. The audit reads overdue dates for deferred documents only from AC rows. | Preserve the approved deferrals. Surface the due date and the next review in the index and audit. At review, reopen, extend with a reason and a date, or close on delivery evidence. |
| ISSUE-0044 may already be resolved | [ISSUE-0044](ISSUE-0044-tripwire-reporting-and-run-dir-residuals.md) records the PR #601 reconciliation and proposes checking whether its original scope can close. | Verify the original scope against the recorded fixes before proposing closure. |
| RFC-0016 has partial delivery hidden in Drafts | [RFC-0016](../rfc/RFC-0016-downstream-pr-ceremony-reliability.md) says every phase is unstarted. [CHANGE-0204](CHANGE-0204-pr-capability-preflight.md) and [SPEC-0210](../specs/SPEC-0210-spec-pr-capability-preflight.md) are closed and explicitly cover phase A1 only. | Update phase A to acknowledge partial delivery. Review whether the parent should be implementing and identify the remaining phases. |
| RFC-0017 has a stale-looking phase label | [RFC-0017](../rfc/RFC-0017-smaller-node-core-and-faster-feedback.md) reports phase 0 in progress and the audit reports 38/38 linked documents done. Its named child [SPEC-0239](../specs/SPEC-0239-spec-selected-ci-scheduling-foundation.md) has closed. | Reconcile phase 0 against its full baseline scope, then record remaining evidence or propose closeout. |
| RFC-0012 is intentionally open | [RFC-0012](../rfc/RFC-0012-aai-self-improvement-feedback-loop.md) documents remaining phase 2 work and phases 3–5 that are waiting. The audit reports 12/12 linked documents done. | Preserve its implementing state and show the next unfinished phase. |

## Expected Behavior

- The primary work view presents Drafts, Implementing, and Done. It also exposes a compact review queue with the document, reason, and next action for lifecycle exceptions. Historical terminal records and product documentation remain available.
- A whole-document deferral has a machine-readable review date. The index shows pending and overdue review dates. The audit identifies a missing date on an applicable deferral and names an overdue deferral with a suggested action. Planning defines a migration for the nine existing records with provenance to the prior decision.
- A rollout count explicitly describes linked documents. Show the next unfinished roadmap phase when the evidence supports it. A draft parent with shipped children should surface a reconciliation action. When every linked item is closed but a phase remains open, surface a review candidate and preserve the closeout guard for intentional umbrellas.
- Audit summaries distinguish current product pages from open work-item totals. Keep existing report-only behavior for informational findings unless a separate policy decision makes one blocking.

## Steps to Reproduce

1. Run `node .aai/scripts/docs-audit.mjs --check --strict --no-event` and compare the rollout output against the three RFC roadmap tables.
2. Call `runAudit(process.cwd(), { today: new Date('2027-01-30T12:00:00Z') })` from `.aai/scripts/lib/docs-audit-core.mjs`. Each of the nine approved deferrals remains aligned the day after its named review date.
3. Read the Deferred and Overdue sections in `docs/INDEX.md`. The former lists the deferred items without dates; the latter shows zero and obtains review dates from individual AC rows.

## Verification

- Add deterministic audit and index cases for a future, overdue, and missing whole-document review date. Preserve the existing per-AC handling.
- Exercise an intentionally open umbrella with closed children, a draft with a delivered child and unfinished phases, and an implementing RFC with a remaining roadmap row. Verify actionable signals and safe closeout behavior for each.
- Verify that the nine existing deferrals retain their dates and that product pages and terminal history remain accessible. Exercise the focused docs-audit and docs-index suites and the strict audit.

## Constraints / Risks

- The generated index is owned by `.aai/scripts/generate-docs-index.mjs`. Current placement guarantees coverage for all known statuses. Prior approved deferrals and historical records require preservation.
- The audit currently skips stranded-intake detection in this checkout because `origin/HEAD`, `origin/main`, and `main` are unavailable locally. This report covers the checked-out index and corpus.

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

## Notes

- The index shows 738 broken path references in 636 distinct targets. Of the 738 source rows, 730 come from tests. Known examples include temporary fixture targets in `tests/skills/csv-intake-decision.test.mjs`. Follow-up to ISSUE-0100/SPEC-0231: distinguish fixture or example paths from genuine dangling references using positive and negative controls; continue reporting real source references.
- The strict audit lists eight documents with unreadable historical AC tables, each with a wrong heading and AC identifier column. Normalize their table shape against the canonical parser after verifying the existing evidence and statuses. Two separate pricing documents have missing close telemetry; reconcile existing close evidence before recording any event.
