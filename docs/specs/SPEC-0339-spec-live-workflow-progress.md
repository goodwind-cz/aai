---
id: spec-live-workflow-progress
type: spec
number: 339
status: done
frozen_sha256: 0eeb4fced1e1609ef940453fb7a200f9821c2285c42d136db82378c19871ece3
ceremony_level: 2
links:
  requirement: live-workflow-progress
  pr: []
  commits: []
---

# Show workflow progress in the AAI panels

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0283-live-workflow-progress.md`
- Existing panels: `docs/specs/SPEC-0167-spec-live-agent-dashboard-served-locally.md` and `docs/specs/SPEC-0331-spec-csv-intake-decision.md`
- Technology contract: `docs/TECHNOLOGY.md`

## Implementation strategy

- Strategy: direct
- Rationale: Build two read-only views over established state and decision interfaces and verify their observable results with focused regression tests.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The existing isolated checkout contains the scoped change and uses `main` as its base.
- User decision: inline
- Base ref: main
- Inline review scope: `main...HEAD` on `codex/live-workflow-progress`, including the live page, intake panel, any shared read helpers, focused tests, vendoring and delivery documents.
- Code review required: true

## Acceptance Criteria Mapping

- AC-001 maps to Spec-AC-01 and Spec-AC-02. The live server supplies a compact focus summary on its existing data route and the page renders that same projection.
- AC-002 maps to Spec-AC-03. Both intake profiles use the existing decision status to render progress and continue through the established answer paths.
- AC-003 maps to Spec-AC-04. Exercise the visible workflow in Codex Desktop and Claude Code using a disposable task for each harness.

## Scope and boundaries

The project live panel serves the summary below the existing actionable wait and before secondary project figures. The task-local decision panel keeps its existing question and options above the progress detail. Preserve the existing loopback, origin, capability, answer and recovery behavior. Display the stage and outcome in text accessible without color. Progress reads local data. It requires no new route, server, state or telemetry writes, decision transport, or transcript parsing.

For the project panel, bind the focus to its unique active work item. Treat the observed phase and any explicitly completed stages as workflow progress. A preceding phase inferred from where the item is now may be described as reached. The presence of a later stage supplies no check verdict. Display validation and review only when their existing ref fields identify the focused work item. The relevant fields are `last_validation.ref_id` and `code_review.scope_ref_id`. The view reports recorded outcomes, with their scope, and does not attest that either check covered the current commit. Remediation is a current phase, not proof that earlier checks succeeded.

A running indication requires a fresh heartbeat for the same ref, phase and checkout, using the existing heartbeat freshness window. The project still displays a recorded current phase without such a heartbeat, with an explicit indication that live activity is unavailable or stale. A quiet or old heartbeat alone proves neither failure nor completion. Missing, unreadable, malformed or ambiguous state leaves progress unavailable while the other usable panel sections continue to render.

For CSV and repeated submissions, derive progress from the existing broker data for the exact decision binding. Before rule lookup finishes, show lookup without an actionable menu. Once the active choice is available, show the existing menu and the waiting state. After a durable answer, show the winning choice and source with the specification write pending. Show the specification write as completed only when the existing applied-effect acknowledgement establishes it. An inactive question cannot take another answer or present itself as the current wait. A previously recorded result may remain visible as historical. Keep the existing behavior for diagnostic or historical panel bindings.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | WHEN a uniquely focused work item has a recorded phase, the live panel SHALL show its ref, current phase and observed progress, and show running only with a fresh heartbeat matching ref, phase and checkout. | done | TEST-01, `docs/ai/reports/VALIDATION-20261203-live-workflow-progress.md` | — | — |
| Spec-AC-02 | WHEN a check record is for a different or unidentified ref, the live panel SHALL omit its outcome from the focused summary. WHEN workflow state or liveness cannot be established, the panel SHALL identify the missing signal and keep its remaining sections usable. | done | TEST-02, `docs/ai/reports/VALIDATION-20261203-live-workflow-progress.md` | — | — |
| Spec-AC-03 | WHEN the same intake binding moves through lookup, waiting, accepted and applied, the decision panel SHALL distinguish those states, offer the established menu only for an active waiting decision, and display the persisted winner after a competing or delayed response. | done | TEST-03, `docs/ai/reports/VALIDATION-20261203-live-workflow-progress.md` | — | — |
| Spec-AC-04 | WHEN a disposable AAI task is viewed from Codex Desktop and from Claude Code, the rendered panels SHALL show scope, activity, an actionable choice and its recorded result as applicable to the task. | done | TEST-04, `docs/ai/reports/VALIDATION-20261203-live-workflow-progress.md` | — | — |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-001 | Spec-AC-01 | integration | `tests/skills/test-aai-live-serve.sh` | Start the real live server with a focused validation item and a matching fresh heartbeat. Read its data route and rendered page. Check scope, phase and progress, and verify that swapping the heartbeat role, ref or checkout removes the running indication. | — | green |
| TEST-002 | Spec-AC-02 | integration | `tests/skills/test-aai-live-serve.sh` | Exercise matching validation and review outcomes, then introduce another ref's positive results, ambiguous or unreadable state and a stale heartbeat. Check that results do not leak across refs and that missing signals do not take down the remaining page. | — | green |
| TEST-003 | Spec-AC-03 | integration | `tests/skills/csv-intake-decision.test.mjs` | Use actual HTTP status and existing answer paths. Observe rule lookup, waiting, accepted without a write, and applied. Contrast a stale panel and competing answer without inventing state. Reuse existing CSV/form decision and crash-recovery checks for binding and duplicate-write coverage. | — | green |
| TEST-004 | Spec-AC-04 | e2e | `docs/ai/validation/` | Run an isolated task in each real harness. Open the running project live panel and applicable decision panel locally, and compare the visible stage, decision and outcome with that task's saved snapshots. Record harness name, ref, observed transitions and the accessible local evidence. | — | green |

## Verification

- Run the live-server suite using the canonical wrapper and the intake suite with Node test. Inspect result and decision state from the real routes.
- Retain the focused scope diff, named test results, and Codex Desktop and Claude Code observations. Record a named environment gap if one harness cannot be exercised. A synthetic browser fixture is evidence for display behavior, not a harness observation.
- Keep local screenshots and logs in `docs/ai/validation/`. Evidence may identify the disposable fixture, outcome and timestamps. It does not publish transcript contents, task credentials or capability URLs.

## Constitution deviations

None.

Registry items closed by this scope: none.
