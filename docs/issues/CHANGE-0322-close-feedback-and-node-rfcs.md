---
id: close-feedback-and-node-rfcs
type: change
number: 322
status: done
user_visible: true
capability: feedback-upsert-agent-drafted-description
links:
  pr:
    - 844
  commits: []
---

# Change Request: Keep local document paths out of public reports and close RFC-0012, RFC-0017 and the wave 2 list

## Summary
- A problem report sent to the public tracker no longer shows a path of a document in the reporter's project.
- RFC-0012 (feedback loop) and RFC-0017 (smaller Node core, faster feedback) are closed with their measured results, including what was not reached.
- Three unbuilt entries leave the wave 2 list of the roadmap.

## Motivation / Business Value
- Several public reports carry the path of a document from another project. Such a path contains the document's name. The owner treats this as a leak of document names.
- Both RFCs have been open for months although the useful parts are delivered. An open RFC suggests that more work is coming.
- The three roadmap entries are covered by existing commands or have no real queue behind them.

## Scope
- In scope: `.aai/scripts/aai-feedback-upsert.mjs` and its suite, the documents that describe it, RFC-0012, RFC-0013 (a dated note only), RFC-0017 with its roadmap entry, two tests that pin the RFC-0017 status, one scheduling weight, the wave 2 list.
- Out of scope: see Won't do.

## Affected Area
- Feedback publishing, two RFC documents, the roadmap, test scheduling.

## Desired Behavior (To-Be)
- The text built for a public report contains an AAI document number when the record has one, and no document path. The local record is unchanged.
- A description that contains a path is refused, as today, before anything is sent. The documents say what this check cannot recognise.
- RFC-0012 states the calibration result, the dropped phases, the withdrawn 14-day expiry and the default mode that is really shipped.
- RFC-0017 states each target next to its measured value.

## Acceptance Criteria
- AC-001: a record whose evidence points to a document path produces a draft and a published report without that path; a record with an AAI document number still shows the number.
- AC-002: a path in any other field of the record does not reach the title, the body or the comment of a report.
- AC-003: RFC-0012 is `done`, and its phases, decisions and figures match what was measured.
- AC-004: RFC-0017 is `done` with a reconciliation of every target; its roadmap entry is `done`; the tests that pin its status agree.
- AC-005: `aai-state` has a scheduling weight measured on hosted runs.
- AC-006: the wave 2 list no longer holds the three entries, the reason is recorded, and `ride-select.mjs validate` passes.

## Verification
- New tests in the feedback suite that fail before the change; the affected suites; one full sweep before close.

## Constraints / Risks
- Current rules (context): RFC-0013 decision D5 allows a repository-relative document path in a record; RFC-0012 decision D6 forbids project identifiers in a report. This change keeps D5 for the local record and applies D6 to the report.
- Risk: a maintainer loses a pointer. The path could rarely be opened outside the reporter's own checkout.
- Limit: a document name written as ordinary words, or a file name without a folder, cannot be told apart from normal text. A hand-written comment is not checked at all.
- No secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-31

### Will do
- New feedback reports leave out local document paths. The script that builds the public text enforces it and tests cover it, including a path hidden in a free-text field as far as the current redaction design allows. The limits are stated.
- RFC-0012: record the calibration (threshold 4 stays), the figures, the dropped phases 4 and 5, the withdrawn 14-day expiry, the true default mode, the leak of document names, and close it.
- RFC-0017: write the final reconciliation with each target against its measured value, correct the stale text, set the measured `aai-state` weight, update TEST-2310 and TEST-2623 together with the status, and close it with its roadmap entry.
- Remove `standardized-backlog-drain`, `cloud-morning-digest` and `cross-harness-universality-proof` from the wave 2 list with a recorded reason.

### Won't do
- Change what is captured locally, or the confirmation before a report is sent.
- Unlock the `auto` mode.
- Speed up CI or shorten prompts further. CI speed is separate work.
- Port more shell scripts.
- Edit existing public issues.

### Behaviour changes
- New reports no longer show a local document path.
- CI may order the `aai-state` suite differently.

## Notes
- Owner decisions by menu, 2026-12-31: close RFC-0012 without automation; no local document path in public reports; close RFC-0017 with the missed targets stated; drop the three wave 2 entries.
