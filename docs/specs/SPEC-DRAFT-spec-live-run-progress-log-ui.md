---
id: spec-live-run-progress-log-ui
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: da11ee35233e77a8a22d098e8a572433281f92b4be2b10c935693f7cc66568fc
ceremony_level: 2
user_visible: true
product_doc: docs/product/live-agent-dashboard-served-locally.md
links:
  requirement: live-run-progress-log-ui
  rfc: null
  pr: []
  commits: []
---

# AAI Live shows the steps of an agent run in the task detail

SPEC-FROZEN: true

## Links
- Requirement: live-run-progress-log-ui (docs/issues)
- Extends `spec-live-claude-ship-denied-shell` (SPEC-0357), which stores the steps and serves them at `GET /project/progress/<worktree id>/<ref>`.
- Technology contract: docs/TECHNOLOGY.md

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-29

### Will do
- The task detail in AAI Live shows up to the latest 200 steps of the agent (commands, messages, denials, result), each at most 500 characters.
- It refreshes itself while the run is active and stays readable after the run ends.

### Won't do
- Full transcripts.
- Runs started outside AAI Live.

### Behaviour changes
- A new part in the task detail. What is stored does not change.

## Design

- D1 A new part **Agent steps** (**Kroky agenta**) stands beside the existing parts of the task detail. The route, the table and the limits of 200 rows and 500 characters stay as they are. Only the page changes.
- D2 Step text is written with `textContent` only. Each step isolates its text direction, so a direction mark in one step cannot reorder the rest.
- D3 One timer ticks every 2.5 seconds. A tick reads only when the detail is open, the part is shown and no read is in flight. Whether the run is active comes from the board data the page already polls every 5 seconds, so the end shows within about 8 seconds.
- D4 After the run ends one more read follows. It counts once it succeeded, so a failed last read is repeated. A run that starts again is read again.
- D5 A refresh compares the new rows with the shown ones, removes the steps that dropped out at the top and appends the new ones. Steps that stay keep their node, which keeps focus and selection. The view scrolls to the end only when the reader was there and has nothing selected; otherwise the visible step stays in place. A step under a selection is removed only after the selection is gone, so the list can be longer than 200 for that time.
- D6 One short status line says what the state is and is the only announced element. It changes only when the state changes. The list is a labelled region that takes keyboard focus for scrolling.
- D7 Rows carry no run identity. The view says that steps are kept per task and that older ones can come from an earlier run. No dividing line is guessed.

## Implementation strategy
- Strategy: tdd
- Rationale: untrusted text, timing and reader position each need an observed failure first.

## Isolation and review
- Worktree recommendation: required
- Worktree rationale: another ride runs in parallel, and the main checkout holds the owner's running servers.
- User decision: worktree
- Base ref: origin/main
- Worktree branch/path: change/live-run-progress-log-ui in a linked worktree
- Inline review scope: branch diff against origin/main

## Acceptance Criteria Mapping
- Maps to: Will do 1
  - Spec-AC-01 (AC-001): `bash tests/skills/test-aai-live-serve.sh test_9890_steps_listed_as_text`, exit 0.
  - Spec-AC-06 (AC-006): `test_9895_steps_limits` of the same suite, exit 0.
- Maps to: Will do 2
  - Spec-AC-02 (AC-002): `test_9891_steps_read_only_when_needed` and `test_9896_steps_of_a_real_run`, exit 0.
  - Spec-AC-03 (AC-003): `test_9892_steps_keep_the_place`, exit 0, and a check in a real browser.
  - Spec-AC-04 (AC-004): `test_9893_steps_states`, exit 0.
- Maps to: both
  - Spec-AC-05 (AC-005): `test_9894_steps_keyboard_and_reader`, exit 0, and a check in a real browser in light, dark and at 360 px width.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN the part Agent steps opens the system SHALL list the stored steps oldest first, each with time, kind and text, and SHALL show markup in a step as text. | done | docs/ai/tdd/spec-live-run-progress-log-ui/TEST-001-green.log | — | — |
| Spec-AC-02 | The system SHALL read steps by itself only while the part is shown in an open detail and the run is active, never two reads at a time, and WHEN the run ends SHALL finish with one more successful read. | done | docs/ai/tdd/spec-live-run-progress-log-ui/TEST-002-green.log | — | TEST-007-green.log too |
| Spec-AC-03 | WHEN a refresh arrives the system SHALL keep the scroll position, focus and text selection, and SHALL follow new steps only for a reader at the end of the list without a selection. | done | docs/ai/tdd/spec-live-run-progress-log-ui/TEST-003-green.log | — | in Chromium by hand too |
| Spec-AC-04 | The system SHALL show its own text while it loads, for no steps, for a failed read with the last steps kept, for a run that is not active, and for a run that moved to its own checkout. | done | docs/ai/tdd/spec-live-run-progress-log-ui/TEST-004-green.log | — | — |
| Spec-AC-05 | The list SHALL take keyboard focus, the system SHALL announce state changes and no single steps, and the part SHALL be usable in light, dark and a 360 px wide window. | done | docs/ai/tdd/spec-live-run-progress-log-ui/TEST-005-green.log | — | in Chromium by hand too |
| Spec-AC-06 | The view SHALL state the limits, that tool output is missing and that older steps can come from an earlier run, in English and Czech. | done | docs/ai/tdd/spec-live-run-progress-log-ui/TEST-006-green.log | — | — |

## Implementation plan
- `.aai/scripts/lib/live-project-panel.js`: the part, its reader and its timer.
- `.aai/scripts/lib/live-control.css`: its styles from the existing theme variables.
- `docs/product/live-agent-dashboard-served-locally.md`: what the part shows and its limits.
- Seams: the rows a real run stores and the route serves (TEST-007); the board data that says whether the run is active (TEST-002, TEST-007).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | unit | tests/skills/test-aai-live-serve.sh | `test_9890_steps_listed_as_text`: every kind, an unknown kind, an empty text and a step with HTML markup | live-project-panel.js `sed:s/text\.dir = 'auto'/text.innerHTML = row.text/` | green |
| TEST-002 | Spec-AC-02 | unit | tests/skills/test-aai-live-serve.sh | `test_9891_steps_read_only_when_needed`: a slow read, a closed detail, another part, the end of the run and a resumed run | live-project-panel.js `sed:s/view\.reading = true;//` | green |
| TEST-003 | Spec-AC-03 | unit | tests/skills/test-aai-live-serve.sh | `test_9892_steps_keep_the_place`: a reader at the end, one in the middle and one with a selection on the oldest step | live-project-panel.js `sed:s/top - shift/top/` | green |
| TEST-004 | Spec-AC-04 | unit | tests/skills/test-aai-live-serve.sh | `test_9893_steps_states`: loading, no steps, a failed first and last read, each kind of end, a moved run and a task without a run | live-project-panel.js `sed:s/view\.error = diagnostic\(error\.message\)/view.error = ''/` | green |
| TEST-005 | Spec-AC-05 | unit | tests/skills/test-aai-live-serve.sh | `test_9894_steps_keyboard_and_reader`: focus, label, one announced element that new steps do not touch, theme colours only | live-project-panel.js `sed:s/box\.tabIndex = 0/box.tabIndex = -1/` | green |
| TEST-006 | Spec-AC-06 | unit | tests/skills/test-aai-live-serve.sh | `test_9895_steps_limits`: the note in both languages and the product doc | live-project-panel.js `sed:s/Steps are not separated by run/Steps/` | green |
| TEST-007 | Spec-AC-02 | integration | tests/skills/test-aai-live-serve.sh | `test_9896_steps_of_a_real_run`: a real server and a stub agent that takes 263 steps; the view ends with the 200 kept ones and stops reading | live-project-panel.js `sed:s/view\.settled = state/view.settled = null/` | green |

Residual risks:

- Real scrolling, selection and contrast are checked by hand in a browser; no browser runs in the suite.
- No real screen reader is used.
- Two runs of one task that follow each other within a few seconds look like one list; the note says so.

## Verification
- The suite above, a check in a real browser with a scratch project, one full sweep, CI with the Windows jobs. RED and GREEN logs under `docs/ai/tdd/spec-live-run-progress-log-ui/`.

## Evidence contract
- ref live-run-progress-log-ui; per TEST the command, exit code and log path above; review verdict with its report path.
