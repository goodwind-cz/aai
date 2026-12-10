```yaml
review:
  scope: "git diff 0a3f28272a3cfab628105265265b4e6c67096628...9c16b3ece48590503552b0a1ed467b74667c66b6 (branch fix/live-claude-ship-denied-shell); round delta d20325e9..9720f3a0 (+35775391 ledger, 9c16b3ec merge of origin/main)"
  spec: docs/specs/SPEC-0357-spec-live-claude-ship-denied-shell.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/live-project-runs.mjs agentTurn argv (CLAUDE_ALLOWED_TOOLS / CLAUDE_DISALLOWED_TOOLS branch, non-edit '--tools' '' dontAsk branch); TEST-6440 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "live-project-runs.mjs noteDenial (MAX_DENIALS cap), executeWorkflow error = DENIAL_ERROR_PREFIX only when blocked and denied; TEST-6441 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "live-project-runs.mjs runsInPlace / prepareShipWorktree / relocateShip, startDraft + resumeDraft routing; TEST-6442, TEST-6450, TEST-004 green; byte-identity carve-out per amendment 2026-12-09T21:03:12Z (owner signs on merge: fu-amend-live-claude-ship-denied-shell)" }
      - { ac: Spec-AC-04, call: compliant, citation: "prepareShipWorktree path/branch refusal before git worktree add; ride-handoff out when origin focus equals ref; TEST-6443, TEST-6444 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "live-project-runs.mjs:609-628 cancelDraft: one BEGIN IMMEDIATE read-then-update, 409 for a live foreign owner, abort of this process's controller; terminate/signalAgent :202-228 (POSIX group SIGTERM then SIGKILL); own() owner+run_id guard :115-117; TEST-6445, TEST-6463, TEST-6464, TEST-6465, TEST-6466 green; round-3 repro now exit 0" }
      - { ac: Spec-AC-06, call: compliant, citation: "live-project-routes.mjs ENDED_RUN_STATES decision drop + 409 answer; live-project-inventory.mjs taskStatus; assignDraft reset :193-200; TEST-6446 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "live-project-runs.mjs readDrafts via intakeTypes(); intake-doc.mjs export; TEST-6448, TEST-6451 green (measurement amendment 2026-12-09T19:51:49Z)" }
      - { ac: Spec-AC-08, call: compliant, citation: "live-project-runs.mjs:119-135 recordProgress (500-char clip, 200-row trim, owner+run_id guard); progress route behind permitted(); TEST-6449, TEST-6463 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "live-project-panel.js buttons/labels/denials; live-panel-preferences.js:75 new diagnostic prefix 'Běh vlastní jiný server Live'; TEST-6447 green (asserts the new key)" }
      - { ac: Spec-AC-10, call: compliant, citation: "TEST-004 updated; CHANGELOG fix heading count 1; 0 .aai/*.prompt.md in diff; USER_GUIDE 'Hand over' count 2; spec-lint exit 0; validation round 5 full sweep green at 9c16b3ec (TEST-6459)" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 618,
          issue: "The foreign-owner refusal trusts processAlive(owner) alone. A recycled pid reads as 'another live Live server', so a stale row can no longer be cancelled. Before this delta, cancel was the only panel escape hatch for such a row.",
          failure_scenario: "A Live server crashes or is SIGKILLed mid-ship (owner stays set; the row should read interrupted). After a reboot or a long uptime, an unrelated process gets that pid. runState then shows the row live, resume refuses (pre-existing: !processAlive(owner)), and now cancel answers 409 'owned by another Live server: port N, pid P'. Nothing serves on port N. assign refuses non-ended states, so the operator must edit decisions.sqlite by hand. The recorded port is available but unused: cancel could treat the owner as foreign-live only when the port still answers as Live, or the claim could record the owner's start time." }
      - { rank: NON-BLOCKING, file: .aai/scripts/aai-live-serve.mjs, line: 724,
          issue: "Server stop() sends SIGTERM to each agent group and exits after 1.5 s with no SIGKILL escalation. Agents are now detached into their own session, so a terminal Ctrl-C no longer reaches them directly either.",
          failure_scenario: "The operator presses Ctrl-C on the Live server while a ship agent (or a tool it spawned) ignores or delays on SIGTERM. Before: SIGINT reached the agent's foreground process group too. Now only SIGTERM reaches it, and the server exits before terminate()'s 4 s SIGKILL timer could exist. The agent is orphaned with a live row owner pointing at a dead pid, and the row reads interrupted, so another server may cancel it while it still runs. This is the same class as the validator's NB-2 (SIGHUP)." }
  cannot_verify:
    - { claim: "Real Claude Code matches Bash(gh pr merge *) for every merge spelling, and gh api merge stays reachable under Bash(gh *)", closes_with: "one live haiku probe per spelling in a scratch repo; spec records gh api writes as a residual" }
    - { claim: "Real claude and its Bash tool subprocesses stay in the agent's process group (no setsid/setpgid of their own), so the group SIGTERM/SIGKILL reaches them", closes_with: "a live cancel of a real Claude ship turn running a long Bash tool, then ps -o pgid check" }
    - { claim: "USER_GUIDE/CHANGELOG statement that a Codex ship under workspace-write cannot reach the network", closes_with: "fu-live-codex-ship-reaches-pr live run" }
    - { claim: "git worktree add -b feature/<ref> passes the real reference-transaction ref-guard and post-checkout hooks of an AAI checkout", closes_with: "one panel ship from a scratch install carrying the real hooks" }
    - { claim: "Windows behaviour: prepareShipWorktree paths, direct-child SIGTERM/SIGKILL fallback (no groups), TEST-6466 skipped on win32", closes_with: "a Windows CI leg exercising TEST-6442/6445/6464/6465" }
  overall: pass
```

# Code review round 4: live-claude-ship-denied-shell

security_relevant: true

- Scope: the full feature diff `git diff 0a3f2827...9c16b3ec` in `/Users/ales/Projects/aai-worktrees/live-claude-ship-denied-shell` (17 files, +1333/-99). The round delta `d20325e9..9720f3a0` was read line by line. `35775391` touches only ledgers. In the `9c16b3ec` merge, CHANGELOG.md is the only in-scope file, and its fix heading count is still 1.
- Spec: `docs/specs/SPEC-0357-spec-live-claude-ship-denied-shell.md`, frozen. It has a measurement amendment and an AC-03 contract amendment; the owner signs the AC-03 amendment at merge (decisions.jsonl). Intake: `docs/issues/ISSUE-0143-live-claude-ship-denied-shell.md`.
- Dispatch note: the dispatch summarised the delta and listed the filed follow-ups and the validator's NB ids. It did not pre-rate any finding or exclude any area. This was a full pass.

## Commands run

- `env -u AAI_ROLE node --test tests/skills/live-project-control.test.mjs`: rc 0, 29/29 pass, including TEST-6465 and TEST-6466.
- Round 3 repro `review-live-claude-ship-denied-shell-20261209T225009Z.repro.sh <worktree>` with a scratch TMPDIR: **rc 0**. Output: `cancel-via-B=409 row=starting first-agent-alive-6s-later=true reassign=409 restart=409 agent-turns-in-worktree=1`. Cancel through B is refused, and no second agent starts.
- AC-10 static checks:
  - CHANGELOG `fix: .*AAI Live` heading count: 1;
  - `.aai/*.prompt.md` files in the diff: 0;
  - `Hand over` count in USER_GUIDE: 2;
  - `spec-lint --path <spec>`: exit 0;
  - `git ls-files -ci --exclude-standard`: empty.

## AC walk

All 10 ACs are compliant; the YAML gives the citation for each. AC-05 was non-compliant in round 3 and is now compliant:
- `cancelDraft` reads the row and updates it inside one `BEGIN IMMEDIATE` transaction.
- It refuses a run whose owner is another live process with 409, and names that server's port and pid.
- Rows with a dead or NULL owner still cancel.
- The route maps `error.status === 409` to 409.

Recorded deviations, not non-compliances:
- (a) The write guard is `owner` plus `run_id`, which is stronger than the spec's pid-only wording.
- (b) AC-05 lists the inputs that answer 409 or 400. The code adds one more 409: a live foreign owner. This is a refusal the spec does not list, and it closes the round-3 BLOCKING.

## Findings

No BLOCKING findings.

### NB-1 (P3): a recycled pid makes a stale row uncancellable (`live-project-runs.mjs:618`)

Liveness is `process.kill(pid, 0)` alone. If a crashed server's pid is reused by any process, cancel answers "owned by another Live server: port N, pid P", although nothing listens on port N. Resume and the board's "interrupted" view already share this pid-only check. Before this delta, cancel released such a row; now nothing in the panel can, and the operator edits sqlite by hand.

Suggested disposition: promote to a follow-up, `suggested: fu-live-owner-liveness-pid-reuse` (P3). The fix: confirm the owner through its recorded port, or record a start-time or nonce at claim time.

### NB-2 (P3): server stop has no SIGKILL escalation (`aai-live-serve.mjs:724`)

Agents are now detached into their own session, so a terminal Ctrl-C reaches only the server. `stop()` then sends one SIGTERM to each group and exits after 1.5 s, before any SIGKILL could follow. An agent that ignores SIGTERM is orphaned, and its row reads interrupted while it keeps running.

Suggested disposition: fold into the validator's `suggested: fu-live-serve-sighup-orphans-agents` (same class: the server ends, the agents survive). Widen that follow-up to cover SIGINT/SIGTERM escalation in `stop()`. If the orchestrator prefers it separate: `suggested: fu-live-serve-stop-no-sigkill` (P3).

### INFO

- `groupAlive` treats EPERM as alive. A pgid reused by another user's group would trigger one spurious SIGKILL attempt, and that attempt fails with EPERM. No impact.
- USER_GUIDE does not say that cancel through a second Live server is refused with the owner's port. The panel shows the translated message, so this is wording only.
- The validator's NB-1 (`fu-live-group-kill-surviving-grandchild`, mutant M9 survives) is confirmed by reading the code. `close` clears the SIGKILL timer only when the group is gone, and no test pins a group member that ignores SIGTERM after the direct agent exits.

## Prior findings

- Round 3 BLOCKING-1 (cancel through a foreign server): **fixed** in 9720f3a0. The repro is now rc 0, and TEST-6465 pins the 409 and the message, an unchanged row, a still-running owner agent, a successful owner cancel, and dead/NULL owners still cancelling.
- Round 2 NB-1 (`fu-live-cancel-kills-process-group`): closed by 9720f3a0 on POSIX, and TEST-6466 is green. Its follow_up_status line is in decisions.jsonl (2026-12-09T22:59:02Z). Windows still signals only the direct child (cannot_verify).
- Earlier NBs remain filed: fu-live-worktree-prep-async, fu-live-drafts-symlink-containment, fu-live-catch-path-runid-test, fu-live-resume-parked-primary-restarts, fu-live-allowlist-env-prefix, fu-live-allowlist-windows-tests.

## Warning dispositions (H6)

- NB-1: promote to a follow-up, `suggested: fu-live-owner-liveness-pid-reuse` (P3). Not filed by this read-only reviewer.
- NB-2: fold into `suggested: fu-live-serve-sighup-orphans-agents`, widened to cover stop() SIGKILL escalation. Otherwise use `suggested: fu-live-serve-stop-no-sigkill` (P3). Not filed by this read-only reviewer.

## Next steps

1. Orchestrator files NB-1 and NB-2 (and the validator's NB-1/NB-2) through `follow-ups.mjs add`.
2. Record code_review pass, then go to the PR ceremony. The owner signs the AC-03 amendment at merge.
