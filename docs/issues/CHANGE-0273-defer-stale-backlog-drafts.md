---
id: defer-stale-backlog-drafts
type: change
number: 273
status: done
frozen_sha256: 64439c002f72709efc4d1ccc6547f73a0d2eca7ce6b0f855f64362cf93a16d48
ceremony_level: 1
links:
  spec: spec-defer-stale-backlog-drafts
  pr: []
  commits: []
---

# Defer stale backlog drafts for a 60-day review

SPEC-FROZEN: true

Ceremony justification: Documentation lifecycle correction and one historical replay fixture repair; no production runtime changes.

## Summary

Nine undelivered backlog drafts exceeded the documentation audit's 90-day
stale-open threshold. Defer them without claiming delivery or rejecting the work.

## Scope

DEBT-0003 through DEBT-0007 and ISSUE-0039, ISSUE-0041, ISSUE-0043,
and ISSUE-0044, their lifecycle events, and the generated documentation index.
The owner explicitly approved including ISSUE-0041 on 2026-11-30.
The owner also approved closing SPEC-0321/Spec-AC-05 with the successful
release dry-run check on PR #600's final head. No runtime behavior changes.

The full CI replay TEST-526 must use a fixed historical corpus, rather than
requiring the live DEBT-0003 and DEBT-0007 backlog states to stay open.

## Acceptance Criteria

- AC-001: Exactly these nine documents change from draft to deferred and each records review on 2027-01-29, 60 days after 2026-11-30.
- AC-002: The generated INDEX lists all nine under whole-document deferred items; the strict repository audit reports CLEAN with zero stale documents.
- AC-003: Existing debt descriptions remain intact; ISSUE-0044 asks for reconciliation after PR #601 merges, without claiming that merge occurred.
- AC-004: SPEC-0321/Spec-AC-05 is done with evidence of the successful release dry-run on PR #600's final head.

## Verification

- `node .aai/scripts/docs-audit.mjs --check --strict --no-event`: CLEAN, zero stale documents.
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-doc-numbering --skill aai-orchestration-dispatch --skill aai-docs-canon --skill aai-deslop`: all four suites pass.
- Inspect the nine document diffs and INDEX section for AC-001 and AC-003.

## Constraints / Risks

The review date is recorded in prose; it does not create an automated reminder.
The time-dependent stale-open test behavior remains separate follow-up work
(`fu-stale-open-90d-time-bomb`). No secrets are referenced. No merge of #601
or implementation of the deferred debt belongs to this change.
