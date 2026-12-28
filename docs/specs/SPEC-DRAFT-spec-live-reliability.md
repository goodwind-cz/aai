---
id: spec-live-reliability
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: 21ddb05d88136f845742ac093e1935279a8384d4999a8daa6315163e0e7eca8a
ceremony_level: 2
user_visible: true
product_doc: docs/product/live-agent-dashboard-served-locally.md
links:
  requirement: live-reliability
  rfc: null
  pr: []
  commits: []
---

# AAI Live ends its agents, stays responsive and keeps its pointers

SPEC-FROZEN: true

## Links
- Requirement: live-reliability (docs/issues)
- Changes one note of `spec-live-claude-ship-denied-shell` (SPEC-0357, Spec-AC-04): "A half-created worktree is never removed automatically". See D6. The rest of SPEC-0357 stays in force.
- Extends D4 of `spec-flow-metrics-chat-stalls-live-merge` (SPEC-0393) to a merge that GitHub confirms on a later read, and moves the scan of `spec-live-intake-panel` (SPEC-0380) off the request path.
- Technology contract: docs/TECHNOLOGY.md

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

## Design

- D1 One module ends agents. `lib/live-agent-process.mjs` takes over signalling and the stopping claim from `live-project-runs.mjs`. `terminate(child, root)` sends SIGTERM, polls every 100 ms, sends SIGKILL after 4 s, and settles when nothing is left or after 30 s. A second call for the same child returns the first one's promise.
- D2 Provable groups. A process group is signalled only by the server that created it. From the moment the agent's leader exits, its group is watched every 100 ms; once it was seen empty it is never signalled or counted again, so a later owner of the same number is safe. A child that never started has no pid and gets neither a signal nor a claim.
- D3 The limit. After 30 s the claim is released with one warning on stderr. Until then a start in that checkout is refused as before.
- D4 Shutdown. SIGINT, SIGTERM and SIGHUP run the same path: no new agent starts, every run is aborted, every agent is ended as in D1, and the server exits with 0 when they are gone or after 8 s. Without agents it exits as fast as before. A closed terminal or log pipe no longer ends the server by a write error, because that would skip this path.
- D5 Owner identity. A claim stores the start identity of the server process beside its pid: boot, pid namespace and start ticks on Linux, the start time from `ps` elsewhere on POSIX. A live pid counts as another process only when both identities are known, comparable and different. No recorded identity, an unreadable process, another pid namespace and Windows keep today's answer, which refuses.
- D6 Worktree preparation runs in the background of the claimed run. `POST /project/start` returns at once and the card shows the run as starting. The path is created with an exclusive mkdir and the branch by `git worktree add -b`, so both are known to be this attempt's. When a step fails, times out (10 minutes, as for a clone) or is cancelled, the attempt removes its own path, its worktree record, and its branch while the branch still points at the starting commit. From the STATE hand-off on nothing is removed: the worktree then holds the ride's only STATE. A path or branch that existed before is refused and left alone, as before.
- D7 The stranded-intake scan runs in a worker thread. `/data.json` serves the last snapshot. Before the first scan ends the page notes that it is still checking. A pull-request list becomes visible together with the scan that used it.
- D8 On Windows `taskkill` runs without waiting. If it cannot start or fails while the agent still runs, the agent process itself is ended.
- D9 Kept clone. A start that is not a Codex ship moves the clone's path to a second column, and a ship that moves to a worktree takes it along. The card shows it with the same warnings as long as the directory exists.
- D10 Late merge. The read that first sees the merge Live asked for, with the confirmed head, starts the CI record. Whichever read or merge call sees it first removes the pending entry, so there is one record. After a server restart nothing is pending and no record starts, as before.
- D11 The intake decision page keeps polling after an accepted answer until the write is confirmed. It gives up after 40 failed reads in a row, about 30 s, and then says that the result is in the original chat.
- D12 The control tests open run databases through one helper that waits 1500 ms.

## Implementation strategy
- Strategy: tdd
- Rationale: process signals and removal of directories need an observed failure on the old code.

## Isolation and review
- Worktree recommendation: required
- Worktree rationale: another ride runs in parallel, and the main checkout holds the owner's running servers.
- User decision: worktree
- Base ref: origin/main
- Worktree branch/path: fix/live-reliability in a linked worktree
- Inline review scope: branch diff against origin/main

## Acceptance Criteria Mapping
- Maps to: Will do 1 (shutdown)
  - Spec-AC-01: `bash tests/skills/test-aai-live-serve.sh test_9820_shutdown_ends_agents`, exit 0.
- Maps to: Will do 2 (start and stop)
  - Spec-AC-02: `test_9821_failed_spawn_holds_nothing`, Spec-AC-03: `test_9822_stopping_claim_is_bounded`, Spec-AC-04: `test_9823_reused_owner_pid` of the same suite, exit 0.
- Maps to: Will do 3 (blocking the page)
  - Spec-AC-05: `test_9824_worktree_prepared_in_background`, Spec-AC-07: `test_9826_taskkill_does_not_wait` of the same suite; Spec-AC-06: `bash tests/skills/test-aai-live-intake-queue.sh test_9825`, exit 0.
- Maps to: Will do 4 (lost data)
  - Spec-AC-08: `test_9827_kept_clone_stays_on_the_card`, Spec-AC-09: `test_9828_late_merge_is_recorded_once`, Spec-AC-10: `test_9829_decision_page_recovers` of the first suite, exit 0.
- Maps to: Will do 5 (test only)
  - Spec-AC-11: `test_9830_control_tests_wait_for_the_database` of the first suite, exit 0.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN the server gets SIGHUP, SIGINT or SIGTERM it SHALL end every agent process group it started, with SIGKILL when SIGTERM is ignored, SHALL exit 0 within 10 s, and SHALL leave every other process alone. | done | docs/ai/tdd/spec-live-reliability/TEST-001-green.log | — | POSIX; Windows has no process groups |
| Spec-AC-02 | WHEN an agent executable cannot be started and the run is aborted the system SHALL hold no stopping claim on the checkout. | done | docs/ai/tdd/spec-live-reliability/TEST-002-green.log | — | — |
| Spec-AC-03 | WHILE a stopped agent's process group does not disappear the system SHALL refuse starts for at most 30 s and SHALL then release the checkout with one warning. | done | docs/ai/tdd/spec-live-reliability/TEST-003-green.log | — | — |
| Spec-AC-04 | WHEN the owner pid of a run belongs to a process with a different recorded start identity the system SHALL treat the owner as gone, and WHEN the identity is missing or equal it SHALL keep refusing. | done | docs/ai/tdd/spec-live-reliability/TEST-004-green.log | — | not on Windows |
| Spec-AC-05 | WHILE a ship worktree is prepared the system SHALL answer other requests, and WHEN the preparation fails before the STATE hand-off it SHALL remove only the path and branch it created so that a retry succeeds; after the hand-off it SHALL keep them. | done | docs/ai/tdd/spec-live-reliability/TEST-005-green.log | — | — |
| Spec-AC-06 | WHILE the stranded-intake scan runs the system SHALL answer `/data.json` without waiting for it, and SHALL show the result on a later read. | done | docs/ai/tdd/spec-live-reliability/TEST-006-green.log | — | — |
| Spec-AC-07 | WHEN an agent is stopped on Windows the system SHALL not wait for `taskkill`, and WHEN `taskkill` fails it SHALL end the agent process itself. | done | docs/ai/tdd/spec-live-reliability/TEST-007-green.log | — | proven with a stand-in; native Windows by CI |
| Spec-AC-08 | WHEN a task with a kept clone is started again by a run that is not a Codex ship the card SHALL keep naming the clone while its directory exists. | done | docs/ai/tdd/spec-live-reliability/TEST-008-green.log | — | — |
| Spec-AC-09 | WHEN GitHub confirms a merge Live asked for only on a later read the system SHALL start exactly one CI record for it. | done | docs/ai/tdd/spec-live-reliability/TEST-009-green.log | — | — |
| Spec-AC-10 | WHEN a status read fails after an accepted answer the intake decision page SHALL read again and show the finished write, and SHALL stop after 40 failures in a row. | done | docs/ai/tdd/spec-live-reliability/TEST-010-green.log | — | — |
| Spec-AC-11 | WHILE another process holds a run database for a short time the control tests SHALL wait for it. | done | docs/ai/tdd/spec-live-reliability/TEST-011-green.log | — | test only |

## Implementation plan
- `.aai/scripts/lib/live-agent-process.mjs` (new, D1 to D5, D8), `lib/live-project-runs.mjs` (D4 to D6, D9), `aai-live-serve.mjs` (D4).
- `lib/live-intake-queue.mjs` (D7), `lib/live-project-platform.mjs` (D10), `lib/live-project-panel.js` (D9), `lib/csv-panel.html` (D11).
- `.aai/system/PROFILES.yaml` and `tests/skills/suite-map.yaml` for the new module.
- `tests/skills/live-project-control.test.mjs`, `live-project-platform.test.mjs`, `csv-intake-decision.test.mjs`, `lib/live-intake-queue.test.mjs`, `test-aai-live-serve.sh`, `test-aai-live-intake-queue.sh`.
- `docs/product/live-agent-dashboard-served-locally.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`.

Seams: the run row is written by a start, a cancel, a second server and the background preparation. TEST-004 and TEST-005 write it on one side and read the board on the other. The pull-request list and the stranded scan meet in one snapshot, which the existing TEST-7720 to TEST-7725 read.

Registry items closed by this scope:

- fu-live-serve-sighup-orphans-agents
- fu-live-stop-claim-spawn-fail
- fu-live-stop-claim-no-cap
- fu-live-owner-liveness-pid-reuse
- fu-live-worktree-prep-async
- fu-live-intake-scan-async
- fu-live-taskkill-sync-blocks
- fu-live-clone-path-dropped
- fu-live-queued-merge-no-pr-ci
- fu-intake-panel-status-retry
- fu-live-test-sqlite-no-wait

The other open AAI Live items stay open: the owner left them out.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-live-serve.sh | `test_9820_shutdown_ends_agents`: for each signal a real server with an agent that ignores SIGTERM and has a child; both are gone, the exit code is 0, a process the test started beside them lives | aai-live-serve.mjs `sed:s/, 'SIGHUP'\]/]/` | green |
| TEST-002 | Spec-AC-02 | unit | tests/skills/test-aai-live-serve.sh | `test_9821_failed_spawn_holds_nothing`: ending a child whose executable does not exist claims nothing | lib/live-agent-process.mjs `sed:s/if \(!child\.pid\) return Promise\.resolve\(\);//` | green |
| TEST-003 | Spec-AC-03 | unit | tests/skills/test-aai-live-serve.sh | `test_9822_stopping_claim_is_bounded`: a group that never disappears holds the claim until the limit, then one warning | lib/live-agent-process.mjs `sed:s/waited >= capMs/false/` | green |
| TEST-004 | Spec-AC-04 | integration | tests/skills/test-aai-live-serve.sh | `test_9823_reused_owner_pid`: a row owned by a live process of the test, with another, the same and no recorded identity | lib/live-agent-process.mjs `sed:s/ && !replaced\(pid, started\)//` | green |
| TEST-005 | Spec-AC-05 | integration | tests/skills/test-aai-live-serve.sh | `test_9824_worktree_prepared_in_background`: a slow `git worktree add` with requests beside it, a failure before the hand-off with a retry, a cancel in the middle, a failure in the hand-off | lib/live-project-runs.mjs `sed:s/if \(!handedOver\)/if (false)/` | green |
| TEST-006 | Spec-AC-06 | integration | tests/skills/test-aai-live-intake-queue.sh | `test_9825`: a real server whose `git diff` is slow answers every read fast and shows the stranded intakes later | lib/live-intake-queue.mjs `sed:s/await scanInWorker\(\{ root, prs \}\)/(await import('.\/stranded-intakes.mjs')).scanStranded({ root, prs })/` | green |
| TEST-007 | Spec-AC-07 | unit | tests/skills/test-aai-live-serve.sh | `test_9826_taskkill_does_not_wait`: a stand-in that does not end, one that fails and one that cannot start | lib/live-agent-process.mjs `sed:s/code !== 0/false/` | green |
| TEST-008 | Spec-AC-08 | integration | tests/skills/test-aai-live-serve.sh | `test_9827_kept_clone_stays_on_the_card`: a Codex ship, then a Claude ship of the same task; then the clone is moved away | lib/live-project-runs.mjs `sed:s/COALESCE\(clone, kept_clone\)/kept_clone/` | green |
| TEST-009 | Spec-AC-09 | unit | tests/skills/test-aai-live-serve.sh | `test_9828_late_merge_is_recorded_once`: a queued merge confirmed by a later read, read again, and one whose head changed | lib/live-project-platform.mjs `sed:s/if \(landed\) recordMergedPrCi/if (false) recordMergedPrCi/` | green |
| TEST-010 | Spec-AC-10 | unit | tests/skills/test-aai-live-serve.sh | `test_9829_decision_page_recovers`: the served script with a failed read after acceptance, then the finished write; and 40 failures | lib/csv-panel.html `sed:s/\+\+missed >= 40/true/` | green |
| TEST-011 | Spec-AC-11 | integration | tests/skills/test-aai-live-serve.sh | `test_9830_control_tests_wait_for_the_database`: the helper reads while another process holds the lock for 400 ms | tests/skills/live-project-control.test.mjs `sed:s/busy_timeout = 1500/busy_timeout = 0/` | green |

Residual risks:

- Native Windows is proven by CI only, and closing a Windows console window is not tested at all. Windows ends the server about 10 s after such a close whatever it does.
- A server that is killed with SIGKILL or crashes still leaves its agents and a half-prepared worktree behind.
- A process that an agent moved out of its group (its own session) is not found.
- The pid reuse check cannot be proven with a really reused pid; the test records another start identity instead.
- The merge record is lost when the server restarts before GitHub confirms the merge.

## Verification
- The suites above, `node --test tests/skills/csv-intake-decision.test.mjs`, one full sweep, CI with the Windows jobs. RED and GREEN logs under `docs/ai/tdd/spec-live-reliability/`.

## Evidence contract
Each validation, TDD and review artifact records ref_id, the Spec-AC and TEST ids, the command, the exit code, the evidence path and the commit.
