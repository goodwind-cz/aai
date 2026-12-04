---
id: spec-local-control-skill-launcher
type: spec
number: 343
status: done
frozen_sha256: b56154f64a656f93958dcb7e44019c110a4e11450571a757a54ed55e30ea378b
ceremony_level: 2
links:
  intake: docs/issues/CHANGE-0285-local-control-skill-launcher.md
  requirement: local-control-skill-launcher
  pr:
    - TBD
  commits: []
---

# Launch a documented read-only skill and retain its result

SPEC-FROZEN: true

## Links

- Intake: `docs/issues/CHANGE-0285-local-control-skill-launcher.md`
- Product requirement: `docs/requirements/PRD-0002-local-project-control-dashboard.md`
- Technology contract: `docs/TECHNOLOGY.md`

## Implementation strategy

- Strategy: direct
- Rationale: Verify the real checkout-bound HTTP and subprocess boundaries with focused fixtures and a Desktop browser run.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The dashboard history and skill launcher share an already isolated checkout.
- User decision: inline
- Base ref: 5a268e17
- Inline review scope: Dashboard history, settings and skill catalog; the local audit operation and receipts; supporting tests, profiles and routing; intake and delivery documents.
- Code review required: true

## Scope

Retain the preview's recent-history and settings changes. Render the five most recent evidenced completions by evidence time, with more results in history. Make CLI and desktop detection independent of supported launch actions.

Read installed project skill wrappers and documented purpose for the selected checkout. Show available actions, documented prerequisites, effects and any owner checkpoint. Keep browser favorites local. Resolve runnable actions with an explicit server-owned operation mapping rather than deriving executable names, shell fragments or approval flags from a wrapper description or request.

The first runnable operation is the installed `docs-audit.mjs --check --no-event` executed with Node and a typed argument vector inside the selected checkout. It requires a local owner action and does not create an intake draft, append a docs audit event or request mutation. Browser-ineligible skills retain a visible reason and their canonical entry point. Leave the existing checkout mutation slot and normal role and decision gates intact. Releases, deployments, update, roadmap and project configuration edits are separate deliveries.

Give an accepted audit one bound run identity for its operation, checkout and target. A duplicate active submission returns the same receipt or a named refusal without spawning a second process. An explicit rerun after completion can create a new receipt. Record start and terminal times, bounded output, exit and result. Recover persisted receipts on reload. Mark a previously active receipt interrupted when its original runner can no longer be proven, rather than silently retrying it or reporting success.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01.
- Intake AC-002 maps to Spec-AC-02.
- Intake AC-003 maps to Spec-AC-03.
- Intake AC-004 maps to Spec-AC-04.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | The initial history lists five evidenced completions in reverse evidence-date order with discoverable pagination. Settings distinguish a detected command or desktop client from a supported launch action. | done | TEST-001, `docs/ai/reports/VALIDATION-20261204T111100Z-local-control-skill-launcher.md` | — | — |
| Spec-AC-02 | The selected checkout's installed catalog is searchable, with contextual help and local favorites. Forged skill or checkout, unavailable operation and cross-origin control requests spawn no process. | done | TEST-002, TEST-004, `docs/ai/reports/VALIDATION-20261204T111100Z-local-control-skill-launcher.md` | — | — |
| Spec-AC-03 | A browser-launched documentation audit invokes the installed canonical script with read-only arguments and the selected checkout as root. The same run ID, target, time and result survive reload. Racing identical starts spawn once and the audit creates no draft or audit event. | done | TEST-003, TEST-004, `docs/ai/reports/VALIDATION-20261204T111100Z-local-control-skill-launcher.md` | — | — |
| Spec-AC-04 | A nonzero audit and an interrupted runner have distinct attributable receipts. After controller restart each can be inspected with its target, times and observable result or interruption reason. | done | TEST-003, `docs/ai/reports/VALIDATION-20261204T111100Z-local-control-skill-launcher.md` | — | — |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-001 | Spec-AC-01 | integration | `tests/skills/live-project-control.test.mjs` | Read completion records and detection through real project routes. Verify recency, preserved checkout/ref and distinction between detected and runnable clients. Inspect first page and pagination in the Desktop fixture. | — | green |
| TEST-002 | Spec-AC-02 | integration | `tests/skills/live-project-control.test.mjs` | Discover installed and missing wrappers in separate checkout fixtures. Exercise forged control requests and assert no receipt or child launch. | — | green |
| TEST-003 | Spec-AC-03, Spec-AC-04 | integration | `tests/skills/live-project-control.test.mjs` | Run checkout-bound audit through HTTP, race duplicate starts, compare checkout bytes and reload. Inject nonzero and interrupted child outcomes and reopen the same receipts from a replacement controller. | — | green |
| TEST-004 | Spec-AC-02, Spec-AC-03 | e2e | `docs/ai/validation/` | Search and favorite a documented installed skill in Codex Desktop. Launch a real checkout-bound audit, inspect its result and reload. | — | green |

## Verification

Run the focused Node test through the canonical platform wrapper and preserve a first-slice baseline failure followed by the implemented result. Retain the live server and intake regression suites. Classify any additional runtime module in `.aai/system/PROFILES.yaml`, route focused tests through the suite map, and account for prompt growth only if the implementation changes a counted prompt. Record actual platform coverage separately from simulated launcher detection.

## Constitution deviations

None.

Registry items closed by this scope: none. Existing catalog-generator follow-ups cover generated wrapper documentation and its validation; this scope reads installed wrappers without changing that generator.
