---
id: spec-live-claude-ship-denied-shell
type: spec
number: 357
status: done
frozen_sha256: fa6064fe627ba515b9a3ad406dee513f3ba966c3bc0f840db01d54880a50dae2
ceremony_level: 2
links:
  requirement: live-claude-ship-denied-shell
  intake: docs/issues/ISSUE-0143-live-claude-ship-denied-shell.md
  rfc: null
  pr: []
  commits: []
---

# AAI Live ship runs: a narrow Claude allowlist, a dedicated worktree, cancel and hand-over, every draft type

SPEC-FROZEN: true

## Links

- Intake: docs/issues/ISSUE-0143-live-claude-ship-denied-shell.md (ref `live-claude-ship-denied-shell`, P1)
- Prior Live specs: SPEC-0167 (served dashboard), SPEC-0339 (workflow progress), SPEC-0348 (submit intake)
- Canon read: .aai/SKILL_LIVE.prompt.md, .aai/SKILL_WORKTREE.prompt.md (Setup Worktree steps 3 and 4), .aai/SKILL_SHIP.prompt.md (AUTOPILOT DEFAULTS 2), .aai/INTAKE_COMMON.md (DURABLE DOC IDENTITY table)
- Technology contract: docs/TECHNOLOGY.md (Testing: the one allowlist-stable test shape `bash .aai/scripts/aai-run-tests.sh <command...>`)

## Implementation strategy

- Strategy: loop
- Rationale: One implementation pass across one library pair (`live-project-runs.mjs` and `live-project-routes.mjs`) plus the panel. Every behaviour is observable through the real served routes with stubbed `claude` and `codex` executables and a real Git fixture, so each TEST row can be observed RED on the pre-change tree in the same suite run that later turns green. A stored per-AC RED artifact adds no information here; the RED observation is still required (see Verification) and goes in the implementation report.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: PR-bound change to how a dashboard launches autonomous agents, including their permission arguments and Git worktree creation. The main checkout runs the owner's AAI Live servers on ports 7331 and 7332 and must not change mid-ride.
- User decision: worktree (already recorded)
- Base ref: main
- Worktree branch/path: fix/live-claude-ship-denied-shell at /Users/ales/Projects/aai-worktrees/live-claude-ship-denied-shell
- Inline review scope: not applicable (worktree)
- Code review: required. Scope: .aai/scripts/lib/live-project-runs.mjs, .aai/scripts/lib/live-project-routes.mjs, .aai/scripts/lib/live-project-inventory.mjs, .aai/scripts/lib/live-project-panel.js, .aai/scripts/lib/live-panel-preferences.js, .aai/scripts/lib/intake-doc.mjs, tests/skills/live-project-control.test.mjs, docs/USER_GUIDE.md, CHANGELOG.md

## Scope split (owner direction, applied at ceremony 2)

The intake names five defects. The owner directed a split when the full scope is too large for one ride. It is.

Delivered by this ride:

1. Defect 1: Claude ship and edit runs get a narrow explicit allowlist. A denied tool is reported in the run state.
2. Defect 3: a ship run started from the panel runs in its own linked worktree, never in the operator's primary checkout.
3. Defect 4, part: a cancel and a hand-over action end the run record with a reason. A minimal bounded progress record is persisted in the gitignored run ledger and served loopback-only as JSON.
4. Defect 5: the drafts list covers every intake type in the DURABLE DOC IDENTITY table.

Split off (filed as follow-ups, see Follow-ups):

- `fu-live-codex-ship-reaches-pr` (defect 2): a Codex ship run cannot commit, push or open a PR under `-s workspace-write`. This ride does not change Codex arguments. It does stop the Codex run from writing into the primary checkout, because AC-03 moves every panel ship run into a dedicated worktree.
- `fu-live-run-progress-log-ui` (defect 4, display part): the panel view of the progress record. A live tail in the task detail, auto-refresh, and readability after the run ends. This ride only persists the record and serves it as JSON.

## Harness capability record (from installed --help, 2026-12-09)

Claude Code 2.1.337 (`claude --help`, plus three scratch-repo probes with `--model haiku` under the session scratchpad, never against this repository):

- `--allowedTools, --allowed-tools <tools...>` and `--disallowedTools <tools...>` take space-separated rules. The help example is `"Bash(git *)"`. That is the space-wildcard form, not the legacy `Bash(git:*)`.
- Probe 1: `--permission-mode acceptEdits --allowedTools "Bash(git *)" "Bash(node .aai/scripts/*)" "Bash(bash .aai/scripts/*)" "Bash(gh *)"`. `git status`, `node .aai/scripts/hello.mjs` and `bash .aai/scripts/hi.sh` ran. `touch` also ran, because acceptEdits auto-approves file-creating shell commands inside the working directory.
- Probe 2: with only the git and node-script rules, these were denied: `python3 -c`, `node -e`, `bash .aai/scripts/hi.sh` (no bash rule) and `AAI_GIT_WRITE=1 git status`. An environment-variable prefix does not match `Bash(git *)`. `cd . && node .aai/scripts/hello.mjs` ran: each part of a compound command is matched separately.
- Probe 3: `--disallowedTools "Bash(git log *)"` beside `--allowedTools "Bash(git *)"` denied `git log` and allowed `git status`. Deny wins.
- Denials are observable in stream-json in two places: a `{"type":"system","subtype":"permission_denied","tool_name":...,"tool_use_id":...}` event per denial, and a `permission_denials: [{tool_name, tool_use_id, tool_input:{command}}]` array on the final `result` event.
- Other flags exist and are deliberately not used: `--permission-mode bypassPermissions`, `--dangerously-skip-permissions`, `--allow-dangerously-skip-permissions` (forbidden by the intake), `-w/--worktree` (Claude-only; this spec creates the worktree harness-neutrally), `--permission-prompts none` (newer flag; headless `-p` already denies anything that needs approval, so adding it would only risk failing on older installs).

Codex CLI 0.172.0 is installed. The dispatch named 0.175; this machine has 0.172.0 (`codex --version`). From `codex exec --help` and `codex --help`:

- `-s, --sandbox` takes `read-only`, `workspace-write` or `danger-full-access`. `danger-full-access` is forbidden by the intake.
- `-a, --ask-for-approval never`: execution failures go straight back to the model.
- `--add-dir <DIR>`: "Additional directories that should be writable alongside the primary workspace".
- `-C, --cd <DIR>` sets the working root. `--worktree` runs the session in a new managed Git worktree (Codex-only).
- `-c key=value` overrides any `config.toml` key. Help text alone cannot verify whether `sandbox_workspace_write.network_access=true` and `sandbox_workspace_write.writable_roots=[...]` make `.git` of a linked worktree writable and allow `git push` or `gh`. A linked worktree's `.git` is a file that points into the primary repository's `.git/worktrees/<name>`, which lies outside the workspace root. Codex also documents `.git` as a protected read-only subpath. Only a live Codex run can settle this, so it moves to `fu-live-codex-ship-reaches-pr`.
- Codex can: edit files in its workspace and run local commands there.
- Codex cannot, unverified under `workspace-write`: write the Git admin directory, push, or reach the network. The intake's observed run confirms the `.git` part.

## Acceptance Criteria Mapping

| Intake expectation | Spec-AC |
| --- | --- |
| Claude ship run executes what a ride needs and nothing beyond, explicit allowlist, no bypass, user settings untouched | Spec-AC-01 |
| Read-only and intake turns keep `--tools '' --permission-mode dontAsk` | Spec-AC-01 |
| A denied tool is reported in the run state | Spec-AC-02 |
| A ship run from the panel runs in its own worktree, never the operator's main checkout | Spec-AC-03, Spec-AC-04 |
| Cancel or hand-over ends the run record with a reason; a parked decision no longer resumes an agent | Spec-AC-05, Spec-AC-06 |
| Drafts list every intake type from DURABLE DOC IDENTITY | Spec-AC-07 |
| Bounded progress record, gitignored, served loopback-only (display split off) | Spec-AC-08 |
| Existing Live behaviour, docs and changelog | Spec-AC-09, Spec-AC-10 |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | WHEN a Claude agent turn runs with mode ship or with edit true, the spawned argv SHALL equal, in order, `-p --output-format stream-json --verbose --permission-mode acceptEdits --allowedTools` followed by exactly the four rules `Bash(node .aai/scripts/*)`, `Bash(bash .aai/scripts/*)`, `Bash(git *)`, `Bash(gh *)`, then `--disallowedTools Bash(gh pr merge *)`, then the session flags. It SHALL contain none of `bypassPermissions`, `--dangerously-skip-permissions`, `--allow-dangerously-skip-permissions`, `--settings`. A non-edit turn (classification, normalization, intake summary) SHALL keep `--tools` with an empty value and `--permission-mode dontAsk` byte-for-byte as today. | done | TEST-6440 green in docs/ai/reports/VALIDATION-20261209T230002Z-live-claude-ship-denied-shell.md; full sweep test-20261209-225935 rc 0 at 9c16b3ec | — | The rules list is one exported constant. Live writes no settings file. |
| Spec-AC-02 | WHEN a Claude run's stream contains one or more `system` `permission_denied` events or a non-empty `result.permission_denials`, the run row SHALL carry a `denials` JSON array with at most 20 unique entries, each `{tool, command}` and command at most 200 characters. WHEN that run ends without a PR, its state SHALL be `blocked` and its error SHALL start with the fixed prefix `Hostitel agentovi odepřel příkazy` followed by the count and the first command. A run with zero denials SHALL keep today's state and error unchanged. | done | TEST-6441 green in docs/ai/reports/VALIDATION-20261209T230002Z-live-claude-ship-denied-shell.md; full sweep test-20261209-225935 rc 0 at 9c16b3ec | — | The error prefix is registered in the panel's diagnostic prefix table with an English label. |
| Spec-AC-03 | WHEN ship is started or resumed from a checkout that is the primary working tree, Live SHALL first prepare a dedicated linked worktree at `<primary parent>/<repo name>-feature-<ref>` on new branch `feature/<ref>` from the checkout's current HEAD. Preparation follows SKILL_WORKTREE Setup Worktree: `git worktree add`, `worktree-seed.mjs`, a byte copy of the intake document, `check-state.mjs --repair`, then `state.mjs set-focus` and `set-worktree --user-decision worktree` with base ref, branch and path. The agent SHALL be spawned with cwd equal to that worktree, with a fresh session. The primary checkout's `git status --porcelain` output and `HEAD` SHALL be byte-identical before and after the run, except on the AC-04 handoff path, where `ride-handoff.mjs out` archives the untracked origin intake draft under `docs/ai/archive/handoffs/` after Live has copied it into the worktree. The primary checkout's run row SHALL end in state `moved` with a `worktree` column holding the worktree path. The worktree's own run ledger SHALL hold the live run row. A second ship from the same primary checkout SHALL be accepted (202) into its own second worktree. | done | TEST-6442, TEST-6450, TEST-004 green in docs/ai/reports/VALIDATION-20261209T230002Z-live-claude-ship-denied-shell.md; full sweep test-20261209-225935 rc 0 at 9c16b3ec | — | Run in place only in a linked checkout whose STATE has worktree.user_decision worktree, worktree.path equal to the checkout and current_focus.ref_id equal to the ref. Every other checkout goes through preparation. |
| Spec-AC-04 | WHEN the dedicated worktree path or `feature/<ref>` branch already exists, Live SHALL spawn no agent, SHALL leave the existing path and branch unchanged, and the primary row SHALL end in state `error` with an error naming the path. WHEN the primary checkout's STATE current_focus.ref_id equals the ref, preparation SHALL use `ride-handoff.mjs out --ref <ref> --worktree <path>` instead of `set-focus`, and the worktree's STATE SHALL then carry that ref as current_focus with the origin's work-item phase. | done | TEST-6443, TEST-6444 green in docs/ai/reports/VALIDATION-20261209T230002Z-live-claude-ship-denied-shell.md; full sweep test-20261209-225935 rc 0 at 9c16b3ec | — | A half-created worktree is never removed automatically; the operator inspects it. (Changed 2026-12-28: see Amendment, live-reliability.) |
| Spec-AC-05 | WHEN `POST /project/cancel` is sent with keys exactly `worktree`, `ref` and `reason` (reason `cancel` or `handover`) for a run whose state is one of starting, intake, running, finishing, resuming, waiting, paused, interrupted, blocked, error, the route SHALL return 202. The row SHALL become state `cancelled` or `handed-over` with owner NULL, decision NULL, completed_at set and a fixed Czech result naming the reason. Any live agent child of that run SHALL receive SIGTERM. Any later write by the aborted job, including a successful PR result emitted after SIGTERM, SHALL leave the row unchanged, because every job write is conditional on `owner` equal to the serving pid. A run in done or pull-request, an unknown reason or an extra key SHALL get 409 or 400 and an unchanged row. | done | TEST-6445, TEST-6463, TEST-6464, TEST-6465, TEST-6466 green in docs/ai/reports/VALIDATION-20261209T230002Z-live-claude-ship-denied-shell.md; full sweep test-20261209-225935 rc 0 at 9c16b3ec | — | Ending a run does not touch the documents or STATE of the checkout. |
| Spec-AC-06 | WHEN a run is `cancelled` or `handed-over` while STATE still parks a HITL question for its ref, `GET /project` SHALL NOT list that STATE-derived decision. `POST /project/decisions/<token>` SHALL return 409 and SHALL start no agent turn. The task status SHALL no longer be `waiting`. `POST /project/assign` SHALL then reset the row to state `assigned`, with session and decision cleared, so the task can be started again. | done | TEST-6446 green in docs/ai/reports/VALIDATION-20261209T230002Z-live-claude-ship-denied-shell.md; full sweep test-20261209-225935 rc 0 at 9c16b3ec | — | The intake's CHANGE-0180 case: a run taken over elsewhere previously had to be edited by hand. |
| Spec-AC-07 | WHEN a checkout holds one draft per row of the DURABLE DOC IDENTITY table, the `drafts` array of `GET /project` SHALL contain each draft ref exactly once and the same ref set as the board tasks whose documentStatus is local-draft. The rows are PRD, CHANGE, ISSUE, DEBT, RES under docs/specs, RFC and REL. Prefixes and directories SHALL be read from `.aai/INTAKE_COMMON.md` through the existing table reader in `lib/intake-doc.mjs`, never from a hard-coded list. | done | TEST-6448, TEST-6451 green in docs/ai/reports/VALIDATION-20261209T230002Z-live-claude-ship-denied-shell.md; full sweep test-20261209-225935 rc 0 at 9c16b3ec | — | Finding: the board tasks already listed every type. Only `readDrafts` (the `drafts` payload and its `draftFor` lookup) dropped them. The spec preview route stays CSV-only, because only the CSV resolver saves a run spec. |
| Spec-AC-08 | WHEN an autonomous run receives stream events, Live SHALL append one progress row per tool call, agent message, permission denial and final result to a `progress` table in the gitignored `docs/ai/live/project-runs/decisions.sqlite`. Each row holds ts, kind and text, with text at most 500 characters. Tool output is never stored. At most the newest 200 rows per ref are kept. `GET /project/progress/<worktree id>/<ref>` SHALL return those rows oldest-first only with the panel capability over loopback, and SHALL return 403 otherwise. The rows SHALL remain readable after the run ends or is cancelled. | done | TEST-6449, TEST-6463 green in docs/ai/reports/VALIDATION-20261209T230002Z-live-claude-ship-denied-shell.md; full sweep test-20261209-225935 rc 0 at 9c16b3ec | — | Panel display split to fu-live-run-progress-log-ui. |
| Spec-AC-09 | WHEN the task card renders a ship run in a cancellable state, it SHALL offer a Cancel button and a Hand over button. Labels: `t('Cancel run', 'Zrušit běh')` and `t('Hand over', 'Předat jinam')`. They post `/project/cancel` with reason cancel and handover. The card SHALL show no cancel buttons for cancelled, handed-over, moved, done or pull-request rows. It SHALL show the state labels for `cancelled`, `handed-over` and `moved` in both languages, and up to five denied commands under the error. Every new server message SHALL have an English entry in `live-panel-preferences.js`. | done | TEST-6447 green in docs/ai/reports/VALIDATION-20261209T230002Z-live-claude-ship-denied-shell.md; full sweep test-20261209-225935 rc 0 at 9c16b3ec | — | Rendered through the existing vm pattern of TEST-6415. |
| Spec-AC-10 | The existing Live suites SHALL pass with TEST-004 updated to the new contract: a primary-checkout ship runs in its dedicated worktree, and a second ship from the same primary checkout is accepted instead of refused. CHANGELOG.md SHALL gain exactly one `## [unreleased] — fix: ...` heading for this scope. The `/aai-live` section of docs/USER_GUIDE.md SHALL describe the allowlist, the dedicated worktree, cancel and hand-over, and the Codex limit. No `.aai/*.prompt.md` file SHALL change. | done | TEST-6459, TEST-6460 green in docs/ai/reports/VALIDATION-20261209T230002Z-live-claude-ship-denied-shell.md; full sweep test-20261209-225935 rc 0 at 9c16b3ec | — | No prompt growth, so no diet-ledger or TEST-012 bump. No new `.aai/**` file, so no PROFILES entry. |

## Implementation plan

### Components

- `.aai/scripts/lib/live-project-runs.mjs`:
  - `agentTurn` gains the allowlist branch (AC-01) and denial capture (AC-02) for Claude, plus a progress sink for both harnesses (AC-08).
  - A new internal `prepareShipWorktree(root, draft)` does AC-03 and AC-04 with `spawnSync`. It uses arrays and never a shell, because fixture paths contain spaces and `&`.
  - `startDraft` and `resumeDraft` route ship launches through the run-in-place rule.
  - New `cancelDraft(root, ref, reason)` (AC-05).
  - Every write by a running job gains `AND owner = ?` (process.pid).
  - `readDrafts` reads the identity table (AC-07).
  - Schema: new columns `worktree` and `denials`, new table `progress`. All are added with the existing `ALTER TABLE ... ADD COLUMN` and `CREATE TABLE IF NOT EXISTS` idiom, so existing ledgers migrate in place.
- `.aai/scripts/lib/live-project-routes.mjs`: `POST /project/cancel` with a strict key set; `GET /project/progress/<id>/<ref>`; `decisionsFor` drops the STATE-derived decision when the run row is cancelled or handed-over (AC-06).
- `assignDraft` (same file): its `ON CONFLICT` update also applies to rows in `cancelled` or `handed-over`, resetting state to assigned and clearing session, decision, result, error, pr and completed_at (AC-06).
- `.aai/scripts/lib/live-project-inventory.mjs`: `taskStatus` treats `cancelled`, `handed-over` and `moved` as ended. The status falls through to PR and document status, never waiting, running or blocked.
- `.aai/scripts/lib/live-project-panel.js` and `.aai/scripts/lib/live-panel-preferences.js`: AC-09.
- `.aai/scripts/lib/intake-doc.mjs`: export the existing private `intakeTypes()` reader (AC-07). No behaviour change for its current callers.
- Calls without edits: `.aai/scripts/state.mjs`, `check-state.mjs`, `worktree-seed.mjs`, `ride-handoff.mjs`. `state.mjs` is in `protected_paths_l3` and is only invoked, never edited. No L3 path is edited, so the level stays 2.

### Data flows and seams

- Seam S1, ledger to agent cwd. Today one `root` is both the run ledger and the agent cwd. After AC-03, a primary-checkout ship writes two ledgers: the origin row ends `moved`, and the worktree ledger owns the live row. All later reads go through the worktree ledger: pause, resume, decision, cancel, `activeWaiting` (the worktree's STATE) and `hitl-answers.jsonl`. TEST-6442 drives this through the real routes and the worktree card.
- Seam S2, Live writes STATE, the agent reads it. Live seeds the worktree's STATE through `state.mjs` and `ride-handoff.mjs`. The agent's SKILL_SHIP worktree gate then reads `user_decision: worktree`. TEST-6442 and TEST-6444 assert with `check-state.mjs` exit 0 and the field values. They do not mock STATE.
- Seam S3, aborted job and cancel. Both write the same row. The owner guard is the contract, and TEST-6445 produces a late PR result after SIGTERM.
- Seam S4, STATE HITL park, decision card, answer route, resume. TEST-6446 parks through `state.mjs set-human-input`, cancels with hand-over, then asserts the board, the answer route and the stub turn log.
- Seam S5, INTAKE_COMMON table, `readDrafts`, and the inventory board. TEST-6448 compares the two ref sets on one fixture.

### Edge cases

- Detached HEAD in the primary checkout: the base is the HEAD commit SHA, and STATE base_ref records the SHA.
- An intake file that is untracked, or differs from HEAD, is copied byte-for-byte into the worktree. The origin file is never modified.
- Seeding a source repository whose `.aai` is tracked is the "tracked preserved" path of `worktree-seed.mjs`. A downstream checkout whose `.aai` is gitignored is the copy path. The fixture covers the downstream shape.
- Fresh session: Claude sessions are keyed by cwd, so `--resume` of the origin intake session from a new worktree cannot work. The first ship turn in a new worktree always opens a new session. Pause and resume inside the worktree keep that session.
- Windows: the path and branch are computed with `path` and passed as argv. The panel test does not depend on POSIX paths.
- Intake-mode workflow runs (`mode intake`, edit true) stay in the selected checkout. They also receive the AC-01 allowlist, which helps SKILL_INTAKE script calls. Moving them is out of scope.

## Test Plan

All rows live in `tests/skills/live-project-control.test.mjs`. They are run by `tests/skills/test-aai-live-serve.sh` through the AAI dispatcher.

Every stub agent goes first on a PATH that holds only the stub bin directory, the directory of `process.execPath` and the directory of the `git` executable. Then a real `claude` or `codex` can never resolve. Each claude-stub test also asserts that the stub's own turn log is non-empty, which proves the stub ran.

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
| --- | --- | --- | --- | --- | --- |
| TEST-6440 | Spec-AC-01 | integration | tests/skills/live-project-control.test.mjs | Claude stub records argv per turn. Assign claude and run one ship, one intake workflow (edit) and one classification turn. Assert the exact ship and edit argv sequence, including the rule order and the disallow rule. Assert the absence of the four forbidden tokens. Assert the classification turn keeps `--tools` and empty string plus `--permission-mode dontAsk`. RED on the pre-change tree: the ship argv lacks `--allowedTools`. | green |
| TEST-6441 | Spec-AC-02 | integration | tests/skills/live-project-control.test.mjs | Claude stub emits two `permission_denied` events, one duplicate, and a result with a matching `permission_denials` array, without a PR URL. Assert state blocked, the error prefix, `denials` length 2, and a 200-character cap on a 300-character command. Boundary: a second run with zero denials ends exactly as today, with the prior state and a NULL denials value. | green |
| TEST-6442 | Spec-AC-03 | integration | tests/skills/live-project-control.test.mjs | Real Git fixture with gitignored `.aai` and an untracked CHANGE draft. Snapshot the primary checkout's `git status --porcelain` and HEAD. Start ship through the route. Assert: the worktree path and branch exist; the stub turn cwd equals the worktree; `check-state.mjs` in the worktree exits 0 with user_decision worktree, path and branch; the origin row is moved with the worktree column; the worktree card shows the run reaching pull-request; the primary snapshot is byte-identical. A second ship from the same primary checkout returns 202 into a second worktree. Pause and resume on the worktree card keep the same session. | green |
| TEST-6443 | Spec-AC-04 | integration | tests/skills/live-project-control.test.mjs | Pre-create the dedicated path as a plain directory with one file. Start ship. Assert: the origin row is error and names the path; no stub turn was recorded; the directory content is unchanged; no `feature/<ref>` branch was created. Repeat with a pre-existing branch and no path, and assert the same with the branch tip unchanged. | green |
| TEST-6444 | Spec-AC-04 | integration | tests/skills/live-project-control.test.mjs | Origin STATE focus equals the ref, with a work item in phase planning (set through `state.mjs`). Start ship. Assert the worktree STATE current_focus.ref_id equals the ref and the work item phase equals planning, which shows `ride-handoff.mjs out` ran instead of a fresh `set-focus`. | green |
| TEST-6445 | Spec-AC-05 | integration | tests/skills/live-project-control.test.mjs | Stub ship that traps SIGTERM, prints a PR URL result and exits 0. Cancel with reason cancel. Assert: 202; the row is cancelled with owner NULL and completed_at set; the stub pid is gone within 5 seconds; the row is still cancelled 1 second after the late result, not pull-request. Invalid inputs: reason `abort` gives 400, an extra key gives 400, cancelling a pull-request row gives 409. All leave the row unchanged. | green |
| TEST-6446 | Spec-AC-06 | integration | tests/skills/live-project-control.test.mjs | Park a ship run with set-human-input and an `[HITL-n]` token. Hand it over. Assert: `GET /project` decisions lack the token; the task status is not waiting; the decision POST returns 409; the stub turn count is unchanged. Then assign again and assert state assigned with session NULL; start ship again and assert 202. | green |
| TEST-6447 | Spec-AC-09 | unit | tests/skills/live-project-control.test.mjs | Extract `renderTask` through the existing vm pattern. A running ship task renders both buttons, and invoking their handlers calls `act` with `/project/cancel` and reasons cancel and handover. Cancelled, handed-over, moved, done and pull-request tasks render neither button. The states table has en and cs labels for the three new states. A blocked run with three denials renders the three commands. Every new Czech server string appears as a key in the preferences message or prefix table. | green |
| TEST-6448 | Spec-AC-07 | integration | tests/skills/live-project-control.test.mjs | Fixture with one valid draft per table row, plus negative controls: a SPEC-DRAFT, a draft with status proposed, and an ISSUE-DRAFT whose frontmatter id differs from its filename. Assert: the `drafts` ref set equals the expected seven; the controls are absent from it; the local-draft board ref set equals it plus the mismatched-id control, which the board keys by frontmatter id alone (pre-existing board behaviour, unchanged here). RED on the pre-change tree: the drafts set equals only the CHANGE and PRD refs. | green |
| TEST-6449 | Spec-AC-08 | integration | tests/skills/live-project-control.test.mjs | A stub emits 260 tool-use events with 600-character commands, a tool result carrying a `SECRET-OUTPUT` marker, and a denial. Assert: the progress route returns exactly 200 rows, oldest-first, ending with the result row; every text is at most 500 characters; no row contains `SECRET-OUTPUT`; the rows survive a cancel. A request without the capability header gets 403. A request with a forged Host header gets 403. | green |
| TEST-6459 | Spec-AC-10 | integration | tests/skills/test-aai-live-serve.sh | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-live-serve.sh` exits 0. That includes the updated TEST-004 and the unchanged tests: the TEST-6415 linked run, the TEST-6421 capability renewal, and the saved-answer resume. | green |
| TEST-6460 | Spec-AC-10 | static | CHANGELOG.md | `grep -c '^## \[unreleased\] — fix: .*AAI Live' CHANGELOG.md` equals 1. `git diff --name-only main...HEAD -- '.aai/*.prompt.md'` prints nothing. `grep -c 'Hand over' docs/USER_GUIDE.md` is at least 1. | green |

Test selection rationale:

- One representative per class: one Claude ship turn, one edit turn and one non-edit turn cover the three argv classes; one denial run and one zero-denial boundary run; one collision per existing object, path and branch; one late write after abort, which is the only data-corrupting race.
- Boundaries: 20 denial entries is not exercised past 21, because the cap mirrors the 200-row progress cap, which is exercised at 260 events. A 200-character command cap at 300 characters. A 500-character text cap at 600 characters.

Residual risks:

- The real Claude permission engine is exercised only by the three planning probes recorded above. The suite uses a stub that asserts argv. A future Claude release could change rule matching. Optional live smoke: one haiku ship turn in a scratch repo under the worktree tmp, recorded in the validation report.
- `Bash(git *)` and `Bash(gh *)` allow any git or gh subcommand except `gh pr merge`. That includes `git push --force` and `gh api` writes. `Bash(bash .aai/scripts/*)` covers `aai-run-tests.sh <any command>`, which runs an arbitrary wrapped command. This is the intake's requested breadth. The rules bound the command shape, not its semantics. A path wildcard such as `node .aai/scripts/../x.mjs` also matches.
- Commands written with an environment-variable prefix (`AAI_GIT_WRITE=1 git ...`) are denied, per probe 2. Ride steps that need them will show up as recorded denials (AC-02), not as silent blocks.
- The Windows test shape (`powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1`) is not in the allowlist. A Windows Claude ship run that tests through PowerShell will show as recorded denials.
- Shell commands outside the four families (`mkdir`, `cp`, `sed`) depend on acceptEdits auto-approval inside the working directory. Probe 1 showed `touch` allowed. Others are not enumerated.
- Panel rendering is tested through vm extraction, not a browser.

## Verification

- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-live-serve.sh` exits 0. Then the selected suites from `node .aai/scripts/select-suites.mjs` for the changed paths, plus CORE.
- RED observation: before implementation, the implementer runs the new tests against the pre-change library. TEST-6440 through TEST-6449 fail on their named assertion, and the implementation report records each failing assertion line. Storage is optional (strategy loop).
- `node .aai/scripts/spec-lint.mjs --path docs/specs/SPEC-0357-spec-live-claude-ship-denied-shell.md` exits 0.
- `git diff --name-only main...HEAD` lists no path in `protected_paths_l3` and no `.aai/*.prompt.md`.
- Registry items closed by this scope: none. `follow-ups.mjs list` was scanned for live, ship, codex, panel, draft and permission subjects. The open `fu-intake-panel-status-retry` concerns intake-panel polling and is not touched.
- PASS criteria: all TEST rows green and all Spec-AC in a terminal status.

## Follow-ups

- `fu-live-codex-ship-reaches-pr` (P1): defect 2. Prove with one live Codex 0.172+ run whether `--add-dir <git common dir>` plus `-c sandbox_workspace_write.network_access=true` lets a Codex ship run commit, push and open a PR from a dedicated worktree without `danger-full-access`. Otherwise record that Codex ship must hand over at the commit step.
- `fu-live-run-progress-log-ui` (P2): defect 4, display part. Render the AC-08 progress rows in the task detail with a bounded live tail, auto-refresh and post-run readability.
- `fu-live-allowlist-env-prefix` (P3): `AAI_GIT_WRITE=1 git ...` is denied under `Bash(git *)`. Decide whether a ship ride in its own worktree ever needs it; if so, add the narrowest rule.
- `fu-live-allowlist-windows-tests` (P3): the Windows PowerShell test shape is not allowlisted for Claude ship runs.

## Evidence contract

For each implementation, validation and code review artifact, record: ref_id `live-claude-ship-denied-shell`, the Spec-AC and TEST ids, the command, its exit code, the evidence path under docs/ai/, and the commit SHA or diff range.

### Evidence by strategy

| Strategy | Evidence this spec may demand |
| --- | --- |
| loop | per-TEST green runs; RED observed and noted in the implementation report, storage optional |

Amendment (2026-12-28, live-reliability; contract class, signoff none). The Spec-AC-04 note "A half-created worktree is never removed automatically" no longer holds for a preparation that fails or is cancelled before the STATE hand-off: Live removes the path, the worktree record and the branch that this attempt created, so that a retry is not refused. From the hand-off on, and for a path or branch that existed before, the note stays in force. The acceptance criterion itself is unchanged.
