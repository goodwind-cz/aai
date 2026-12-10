---
id: live-claude-ship-denied-shell
type: issue
capability: live-agent-dashboard-served-locally
number: 143
status: done
links:
  pr: []
  commits: []
---

# A ship run started from AAI Live cannot reach a PR (Claude is denied shell, Codex cannot write .git), and the panel shows no run log

## Summary
- AAI Live starts a ship run (`/aai-ship` from a task card) on Claude Code as a headless `claude -p` process with `--permission-mode acceptEdits`.
- That mode auto-approves file edits only. Every Bash call needs approval, and a headless run has nobody to grant it.
- Every repository script is denied with "This command requires approval": `node .aai/scripts/*`, `bash .aai/scripts/aai-run-tests.sh`. The ride stops before its first step and is recorded as `blocked`.
- While a run is in progress the panel shows nothing about it. Only the final result text is stored. To see what the agent did, the operator must find the Claude session transcript on disk by session id.

## Type
- bug

## Impact
- Every ship run started from AAI Live on Claude Code fails. That makes the advertised "operate AAI work from the local project dashboard" feature (v2026.12.05) unusable on Claude for the ship action. The Codex path uses `-s workspace-write` and is not affected the same way.
- The operator cannot follow or diagnose a run from the panel.
- Observed 2026-12-09 15:51 CET:
  - ref `decision-menu-options-parser`, agent `claude`, state `blocked`, session `abaefcc8-ae66-4403-8d47-9c57ef9682d6`;
  - result: "Blocked before step 1a: the ride did not start, and nothing in the repo was changed".
  - The denied commands were `ride-status.mjs`, `ride-select.mjs gate`, `state.mjs --help`, `check-state.mjs` and `aai-run-tests.sh true`.
  - Plain `git` and `node --version` were allowed.
- Severity/priority: P1. A released feature is broken on the primary harness.

## Current Behavior
- `.aai/scripts/lib/live-project-runs.mjs:162-167` (`agentTurn`): for Claude with `autonomous` (`mode === 'ship' || edit`), the args are `-p --output-format stream-json --verbose --permission-mode acceptEdits`. No tool allowlist is passed.
- The stream-json events are consumed only for the `session_id` and the final `result`, at about lines 176-183. Nothing is persisted or exposed while the run is in progress.
- The run record in `docs/ai/live/project-runs/decisions.sqlite` (table `runs`) holds only `state`, `session` and the final `result`.

## Expected Behavior
- A Claude ship run started from AAI Live can execute what an AAI ride needs without interactive approval, and nothing beyond that. The command families include at least:
  - `node .aai/scripts/*`
  - `bash .aai/scripts/*`
  - `git`
  - `gh`
  - the project test commands from `docs/TECHNOLOGY.md`
- Every other command keeps being denied. Pass an explicit allowlist (`--allowedTools`), not a bypass of all permissions. The user's own permission settings are not weakened.
- The read-only and intake turns keep `--tools '' --permission-mode dontAsk`, unchanged.
- The panel shows a live, bounded progress log for a running ship run: the agent's tool calls and messages, tail-limited, from the gitignored run ledger or a sibling file. The log stays readable after the run ends.
- A run that is denied a tool reports the denial in the run state. Today such a run is indistinguishable from a ride blocker.

## Steps to Reproduce (if applicable)
1) `node .aai/scripts/aai-live-serve.mjs --port 7332` in this repo, with Claude Code installed.
2) Open the page and start the ship action on any open task card. Observed with `decision-menu-options-parser`.
3) Wait for the run to finish. The card shows `blocked`, and the result lists "This command requires approval" for every repository script.
4) While it runs, the panel shows no progress.

## Verification
- Command(s) and expected results:
  - A unit test of `agentTurn` arguments with a stubbed `claude` executable. It asserts that a ship or edit turn passes the documented allowlist, and that it passes no `bypassPermissions` or `--dangerously-skip-permissions`. Read-only and intake turns keep `--tools ''`.
  - A test with a stub agent that emits stream-json tool events. It asserts that the run's progress log is written incrementally, tail-bounded, and served by the panel endpoint.
  - A manual or live proof: a ship run from AAI Live on Claude passes `ride-status.mjs` and `aai-run-tests.sh` without a denial.
  - The selected suites plus CORE pass through `bash .aai/scripts/aai-run-tests.sh`.

## Constraints / Risks
- Known risks or constraints:
  - Security: the allowlist must stay narrow and harness-native. Never widen the user's settings files, and never use a bypass mode.
  - The run log may contain command output. Keep it under gitignored `docs/ai/live/`, bounded in size, and served only on loopback, as the panel already is.
  - AAI Live user-facing strings are Czech in the current code. Keep the existing language policy.
  - None of these paths is in `protected_paths_l3`.
- Secrets preflight results (if any secret referenced): none referenced.

## Codex path is also broken (observed 2026-12-09 15:58 CET)
- The Codex ship run (`-a never -s workspace-write exec`) for ref `shared-worktree-moves-another-agents-head`, session `01a25b4c-3170-7480-8168-0a53dae01a70`, reported: "This session's permission profile makes `.git` read-only. Planning can finish in the workspace, but the ride will need an approved writable checkout for the dedicated branch, validation checkout, and PR."
- Under `workspace-write`, `.git` is read-only, so a Codex ship run cannot commit, create a worktree or branch, or open a PR. Network access for `git push` and `gh` is also unverified.
- In scope: a Codex ship run from AAI Live must reach a PR, and only through narrow means such as writable roots or a dedicated worktree. Do not use `danger-full-access`. Record what each harness can and cannot do.
- A ship run started from AAI Live must also run in its own worktree, never in the operator's main checkout. Today both harnesses start in the served checkout, which is the very hazard `shared-worktree-moves-another-agents-head` describes.

- The panel has no way to cancel a run or hand it over. When the operator takes over a parked run elsewhere, the task card keeps showing "waiting for decision", and answering it would resume an agent that cannot proceed. In scope: a cancel or hand-over action that ends the run record with a reason. Observed 2026-12-09: CHANGE-0180 was taken over by a Claude session, and the run row had to be edited by hand.

- The panel lists only `CHANGE-DRAFT-*` and `PRD-DRAFT-*` drafts (`readDrafts` in `.aai/scripts/lib/live-project-runs.mjs:31`). `ISSUE-DRAFT-*`, `DEBT-DRAFT-*` and other intake types are invisible, so a bug intake never appears in "Drafts and tasks". In scope: list every intake type from the DURABLE DOC IDENTITY table in `.aai/INTAKE_COMMON.md`.

## Notes
- Rules found (PROJECT RULES FIRST):
  - `.aai/SKILL_LIVE.prompt.md`: "Drafts, intake, ship, decisions and exact-head GitHub merge are explicit actions. Runs and answers use gitignored ledgers."
  - `.aai/scripts/lib/live-project-runs.mjs:162-167`.
- The separate decision about the `decision-menu-options-parser` ride itself is out of scope. That ride touches L3 `state.mjs` and will need the owner's sign-off.
- The owner chose "Intake + oprava" on 2026-12-09. Schedule this after the #637 ride and the P1 detached-sweep fix.
