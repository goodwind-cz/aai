---
id: spec-local-project-control-center
type: spec
number: 341
status: done
frozen_sha256: 392f9d03cba2280237476754fedea43b4faa954c547daa9df49f841a944aee46
ceremony_level: 2
links:
  requirement: local-project-control-dashboard
  pr: []
  commits: []
---

# Operate AAI work from the local project dashboard

SPEC-FROZEN: true

## Links

- Requirement: `docs/requirements/PRD-0002-local-project-control-dashboard.md`
- Technology contract: `docs/TECHNOLOGY.md`

## Implementation strategy

- Strategy: direct
- Rationale: Exercise the HTTP and browser boundaries against real checkout data, controlled harness streams and existing platform gates. Verify production harness integration in disposable projects.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The implementation is already isolated from the owner's development worktree.
- User decision: inline
- Base ref: main
- Inline review scope: Dashboard and runtime modules; existing intake and directed merge entry points; dashboard vendoring, focused tests and CI routing; PRD, roadmap, product guide and associated delivery records.
- Code review required: true

## Scope

Build a local project board with cards for drafts, work in progress, decisions, pull requests and completed work. Preserve meaningful state when one checkout, evidence file or optional tool is unavailable. Use the existing project documents and AAI state as the source for task detail. Associate each card with its checkout and reference. Display recorded milestones and acceptance criteria with their associated test plan and evidence. A reported phase, a planned test, an absent result or a result belonging to another work item supplies no PASS signal.

Accept typed dashboard actions that create an AAI draft, assign an available agent, launch intake or the canonical ship entry point, pause when supported and resume by the recorded session or work item. Keep one live browser-launched run per checkout because each checkout owns one mutable workflow focus. Separate linked worktrees may run in parallel. Bind browser actions to the original project and work item. Reuse existing intake question and answer stores and worker recovery. The dashboard should keep a completed decision visible long enough to show that it was applied. A prior answer from chat or browser wins once.

Discover supported harness commands in the local environment, without using browser-supplied executable names or shell fragments. Present the detected harness and usable actions independently, so a client present without an adapter or executable launch path cannot be assigned. Keep Codex and Claude Code as the verified adapters. Test native executable discovery and supported launcher forms for Windows, Linux and macOS. Report which platforms and harnesses were exercised.

Offer merge only as a distinct explicit operator action for a displayed PR and exact head. Use the existing merge preflight and preserve its refusal reason. A changed head invalidates the operator's previous instruction. Read PR status and separate post-merge CI status from platform evidence. A controller or agent may not assume permission to merge as part of a ship run. Keep local agent execution and local dashboard access without publishing project data.

Use the browser language for English or Czech by default, with English as fallback. Follow the system color scheme until the operator changes it. Store explicit selections on the local dashboard origin. Localize controls, built-in statuses and dashboard messages. Keep project documents, decisions and external agent diagnostics as supplied. Apply preference changes on the page without restarting a task or losing draft fields.

## Acceptance Criteria Mapping

- PRD AC-001 maps to Spec-AC-01 and Spec-AC-02.
- PRD AC-002 and AC-003 map to Spec-AC-03 and Spec-AC-04.
- PRD AC-004 maps to Spec-AC-05.
- PRD AC-005 maps to Spec-AC-06.
- PRD AC-006 maps to Spec-AC-04 and Spec-AC-07.
- PRD AC-012 maps to Spec-AC-08.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | A fixture containing a draft, two active or waiting tasks in linked worktrees, an open PR, and completed work shows each under its evidenced status. A task action targets its exact checkout. | done | TEST-001, `docs/ai/reports/VALIDATION-20261204-local-project-control-dashboard.md` | — | — |
| Spec-AC-02 | The task detail renders intake, specification, acceptance criteria and planned or executed tests as readable content. Known outcomes link to their evidence and unavailable or unmatched outcomes remain unknown. | done | TEST-001, TEST-002, `docs/ai/reports/VALIDATION-20261204-local-project-control-dashboard.md` | — | — |
| Spec-AC-03 | Local agent discovery distinguishes a runnable supported launcher, a missing launcher and a detected unsupported harness. POSIX native and supported Windows launchers preserve typed arguments and the project working directory. | done | TEST-003, `docs/ai/reports/VALIDATION-20261204-local-project-control-dashboard.md` | — | — |
| Spec-AC-04 | Create and assign a draft in the browser, then start intake or ship on its chosen available agent. Repeated start cannot launch a second run for the same checkout, while independent worktrees remain usable. Pause and supported resume retain the bound task and session. Reload restores recorded state. | done | TEST-003, TEST-004, `docs/ai/reports/VALIDATION-20261204-local-project-control-dashboard.md` | — | — |
| Spec-AC-05 | A blocking decision shows the task, assigned agent, question and proposed choices, including the recommendation when available. Existing policy skips the prompt. Competing chat and dashboard answers and recovery after either intake checkpoint preserve one choice and one effect. | done | TEST-001, TEST-005, `docs/ai/reports/VALIDATION-20261204-local-project-control-dashboard.md` | — | — |
| Spec-AC-06 | The operator can direct a merge for the displayed PR and exact head. A stale head or merge preflight refusal shows the reason without merging. A verified merge displays its commit and independent CI status for that commit. | done | TEST-006, `docs/ai/reports/VALIDATION-20261204-local-project-control-dashboard.md` | — | — |
| Spec-AC-07 | A disposable browser run with Codex and another with Claude Code demonstrate draft assignment, start, decision and result on the original work item. A browser-started ship run initiates the canonical entry point and displays an actual outcome. Support claims name separately verified hosts and harnesses. | done | TEST-004, TEST-007, `docs/ai/reports/VALIDATION-20261204-local-project-control-dashboard.md` | — | — |
| Spec-AC-08 | English and Czech labels and light, dark and automatic themes are selectable. Defaults follow supported browser settings, selections survive reload, and changing preferences leaves the current task and unsaved draft fields intact. | done | TEST-008, `docs/ai/reports/VALIDATION-20261204-local-project-control-dashboard.md` | — | — |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-001 | Spec-AC-01, Spec-AC-02, Spec-AC-05 | integration | `tests/skills/live-project-control.test.mjs` | Read real project and worktree fixtures through the dashboard. Verify status buckets, queryable artifacts and matching evidence. Contrast a mismatched report and a question from another checkout. | — | green |
| TEST-002 | Spec-AC-02 | e2e | `docs/ai/validation/` | Open the board and detail in the Desktop browser at desktop and narrow widths. Inspect the displayed task state, formatted document, criteria and tests. | — | green |
| TEST-003 | Spec-AC-03, Spec-AC-04 | integration | `tests/skills/live-project-control.test.mjs` | Enumerate fixture launchers and exercise the real subprocess boundary in supported platform jobs. Cover an absent and unadapted client, argument boundaries, and a working directory containing spaces. | — | green |
| TEST-004 | Spec-AC-04, Spec-AC-07 | integration | `tests/skills/live-project-control.test.mjs` | Start an assigned draft through HTTP, race duplicate starts, exercise linked checkout isolation and pause/resume, and assert the emitted canonical intake and ship dispatch plus preserved identities. | — | green |
| TEST-005 | Spec-AC-05 | integration | `tests/skills/csv-intake-decision.test.mjs` | Run existing-rule, competing-channel and worker recovery cases through existing intake ledgers. Verify one applied response and unchanged specification on replay. | — | green |
| TEST-006 | Spec-AC-06 | integration | `tests/skills/live-project-control.test.mjs` | Use a controlled platform response at the real route. Check stale-head refusal, existing preflight use, explicitly directed merge and post-merge CI keyed to the verified commit. Never modify a live PR in this test. | — | green |
| TEST-007 | Spec-AC-07 | e2e | `docs/ai/validation/` | Record real Codex and Claude Code browser runs, their task identity and one decision effect. Record the observed ship outcome separately from a deterministic CI test. | — | green |
| TEST-008 | Spec-AC-08 | integration | `tests/skills/live-project-control.test.mjs` | Verify default settings, explicit overrides, browser storage and fallback if it is unavailable. Inspect both theme palettes and localized actions in a browser. | — | green |

## Verification

Run the repository wrapper for `node --test tests/skills/live-project-control.test.mjs tests/skills/csv-intake-decision.test.mjs tests/skills/intake-crash-check.test.mjs` on POSIX and use the equivalent PowerShell wrapper on Windows. The first test file must reproduce a contract failure on the first-slice baseline before its green result supports the implementation claim. Keep the existing live server regression suite green. Test at least one supported platform beyond local macOS through CI or a disposable environment. A platform test using a fixture harness establishes portability of discovery and execution, while a production harness claim requires evidence from that harness.

The update to `SKILL_LIVE.prompt.md` must stay within the existing prompt budget and pass the TEST-012 checkpoint. Classify any additional runtime assets in `.aai/system/PROFILES.yaml` and route the focused tests through the appropriate suite map.

## Constitution deviations

None.

Registry items closed by this scope: none. Keep the existing intake panel retry follow-up open until its stale acknowledgement recovery is independently demonstrated. Platform merge-policy check-versus-review diagnosis remains with its existing follow-up.
