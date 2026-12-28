---
id: live-reliability
type: issue
number: 185
status: done
user_visible: true
capability: live-agent-dashboard-served-locally
links:
  pr:
    - 812
  commits: []
---

# AAI Live leaves agents behind, gets stuck, stalls the page and loses pointers

## Summary
- AAI Live leaves its agents running when its terminal closes, can refuse every start until it is restarted, stops answering while it prepares a worktree or scans intakes, and loses the pointer to a kept clone and the CI record of a queued merge.

## Type
- bug

## Impact
- Anyone who starts agents from AAI Live.
- Severity: medium. An agent nobody sees keeps working in a checkout, and a stuck checkout needs a server restart.

## Current Behavior
- Shutdown: a hangup (SIGHUP) ends the server at once and its agents run on. SIGINT and SIGTERM send the agents one SIGTERM; the server exits within 1.5 s, so an agent that ignores it runs on (fu-live-serve-sighup-orphans-agents).
- Start and stop: when an agent executable cannot be started after an abort, the stopping claim is never released and every start in that checkout is refused until the server restarts (fu-live-stop-claim-spawn-fail). The claim is polled without a limit when the process group never disappears (fu-live-stop-claim-no-cap). Any process that reuses the pid of a dead server counts as that server, so its runs cannot be cancelled (fu-live-owner-liveness-pid-reuse).
- Blocking the page: a Claude ship prepares its worktree with blocking calls inside `POST /project/start`, and a preparation that fails half way leaves a path and a branch that refuse the next attempt (fu-live-worktree-prep-async). The stranded-intake scan runs one `git diff` per remote branch on the `/data.json` path (fu-live-intake-scan-async). On Windows `taskkill` blocks the server (fu-live-taskkill-sync-blocks).
- Lost data: a later start that is not a Codex ship clears the path of the kept clone from the task card (fu-live-clone-path-dropped). A merge that GitHub confirms only on a later read starts no CI record (fu-live-queued-merge-no-pr-ci). The intake decision page stops polling at the first failed read after an accepted answer (fu-intake-panel-status-retry).
- Tests: `live-project-control.test.mjs` opens the run databases without a busy timeout (fu-live-test-sqlite-no-wait).

## Expected Behavior
- When the server ends on SIGHUP, SIGINT or SIGTERM, every agent it started ends too, with SIGKILL after a bounded grace period.
- A checkout never stays refused for longer than a bounded time after an agent was told to stop.
- The page answers while a worktree is prepared, intakes are scanned or a Windows agent is stopped.
- The card keeps the path of a clone that still exists, a late confirmed merge gets its CI record, and the intake decision page shows the finished write after a transient failure.

## Steps to Reproduce (if applicable)
1) Start AAI Live, start an agent run, send SIGHUP to the server. The agent process still runs.
2) Start a Claude ship in a repository where `git worktree add` is slow. The page does not answer until it ends.
3) Accept an answer on the intake decision page and let one status read fail before the rule is written. The page stays on the pending status.

## Verification
- `bash tests/skills/test-aai-live-serve.sh`, `bash tests/skills/test-aai-live-intake-queue.sh`, `node --test tests/skills/csv-intake-decision.test.mjs` and the full sweep pass.
- New tests cover each item. They start their own servers on free ports and signal only processes they started.

## Constraints / Risks
- Only process groups provably started by this server are signalled. A pid that may have been reused is never signalled.
- When the identity of an owning server is in any doubt, Live keeps refusing.
- Only a path and a branch created by the failed preparation itself are removed, and only before an agent or a STATE hand-off touched them.
- Project rules: `docs/product/live-agent-dashboard-served-locally.md`, SPEC-0357 (worktree, cancel), SPEC-0402 (clone), SPEC-0380 (intake items), SPEC-0393 (CI record after a merge), SPEC-0339 (intake decision page).
- Native Windows behaviour is covered only by CI.
- Secrets preflight: no secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-28

### Will do
- Shutdown: closing the terminal or stopping the server ends the agents Live started, with SIGKILL after a bounded grace period; only process groups provably started by this server.
- Start and stop: a failed spawn no longer leaves every start refused; the wait for a stopped agent is bounded; a reused pid is no longer taken for the owning server, and Live keeps refusing in any doubt.
- Blocking the page: worktree preparation, the intake scan on the `/data.json` path and the Windows stop no longer block the server; a path left by a failed preparation no longer refuses the retry.
- Lost data: the card keeps the path of a kept clone; a merge GitHub confirms later starts its CI record; the intake decision page recovers from a transient status failure.
- Test only: the control tests wait for a busy run database.

### Won't do
- The run progress display.
- Wider agent permissions or allowlist rules.
- Removal of the legacy `AAI_OPTIONS` reading.
- The unverified question about the Windows `taskkill` process tree.
- A stopping claim shared between servers.
- The other AAI Live follow-ups.

### Behaviour changes
- Closing the terminal also ends agents started from Live.
- Any other visible change is small and follows directly from the items above.

## Notes
- Follow-ups addressed: the eleven named in Current Behavior.
