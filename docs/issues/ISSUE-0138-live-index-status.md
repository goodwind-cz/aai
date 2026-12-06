---
id: live-index-status
type: issue
number: 138
status: done
capability: live-agent-dashboard-served-locally
user_visible: true
links:
  pr: []
  commits: []
---

# Align AAI dashboard and overview work status with the project index

## Summary

The owner directed AAI Live to follow the Drafts, Active and Done sections of the selected checkout's generated docs/INDEX.md. Apply the same document lifecycle rule to the published project overview so its status categories cannot drift independently.

## Type

- bug

## Impact

Users see tasks in inconsistent queues across the documents index, the dashboard and the overview. During the reported observation, the main index contained four drafts and the dashboard showed five. RFC-0012 was indexed as Active and appeared as a draft. The dashboard also displayed 54 indexed Done work items as running or blocked, including CHANGE-0169 with a historical in_progress entry in STATE.yaml.

## Current Behavior

The dashboard inventories documents and derives one task status from the PR, decisions, saved runs, STATE and frontmatter. A historic runtime row can override a completed document, and an implementing document without runtime evidence falls through as a draft. The overview independently includes drafts under In progress. METRICS carries historical effort and EVENTS carries completion evidence and dates.

## Expected Behavior

- The dashboard and overview share the generated index's whole-document groups for eligible work items. Draft, Active and Done membership follows the selected checkout. Existing AAI runtime and platform records supply an independent phase, attention and PR signal. Indexed Done work cannot be moved back to Active by a stale local status. Active work without a current run still appears in progress without an active-agent signal.
- A newly saved, unindexed local draft can be opened and acted on from a separate dashboard group. After the index adds it, the same task appears once in Drafts. Draft assignment, run continuation, decision and PR actions keep their checkout binding.
- A missing, invalid or detectably stale index is surfaced with the origin of the displayed status. Continue with the usable projection or explicit document fallback without writing into a checkout merely by viewing it.
- Reuse the canonical generator and a shared status reader rather than creating a second tracked lifecycle store. Historical metrics and events remain readable and provide effort or time, not queue membership.

## Steps to Reproduce

1. Open AAI Live for the main checkout and compare its Drafts, In progress and Done to the generated docs/INDEX.md.
2. Check RFC-0012 and a completed intake such as CHANGE-0169 with an older STATE.yaml entry.
3. Save a draft locally and compare before and after the canonical index adds it.

## Verification

Run the dashboard workflow and overview suites plus targeted cases for all three status sections, stale runtime rows, unindexed draft promotion, missing or invalid index, and worktree or PR continuity. Use real AAI main Markdown, local STATE and event data in a disposable copy. Obtain exact set differences by path for each of the three work-item sections. Verify that a board read leaves documents and runtime records unchanged. Record the observed scope and differences in the PR.

## Constraints / Risks

Apply the lifecycle portion of the proposed PRD follow-up. Preserve terminal document status and linked checkouts. Preserve Markdown sources, local changes, workflow actions, ledgers and existing supported host behavior. Creator metadata and visual styling have separate PRD criteria.

## Notes

- Requirement: docs/requirements/PRD-0002-local-project-control-dashboard.md.
- Historical implementation: docs/specs/SPEC-0341-spec-local-project-control-center.md.
- Human intake time: null (autopilot default).
