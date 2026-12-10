```yaml
review:
  scope: "git diff 87042ff3dbdd3c26d25b072cbbd76e23da1ee875...d20325e990f0bbc15f6500496343ab1852e9cc65 (branch fix/live-claude-ship-denied-shell); round delta ca2ad25a..d20325e9"
  spec: docs/specs/SPEC-0357-spec-live-claude-ship-denied-shell.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/live-project-runs.mjs:18-21 (CLAUDE_ALLOWED_TOOLS, CLAUDE_DISALLOWED_TOOLS), agentTurn argv :235-260; TEST-6440 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "live-project-runs.mjs:239-248,288-296 (denial capture, 20-entry cap), agentTurn return (200-char cap), :512-519 (blocked + DENIAL_ERROR_PREFIX only when denied); TEST-6441 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "live-project-runs.mjs:411-457 runsInPlace/prepareShipWorktree, :459-475 relocateShip, startDraft/resumeDraft routing; TEST-6442, TEST-6450, TEST-004 green; byte-identity carve-out per amendment 2026-12-09T21:03:12Z (owner sign-off owed: fu-amend-live-claude-ship-denied-shell)" }
      - { ac: Spec-AC-04, call: compliant, citation: "live-project-runs.mjs:426-429 (path/branch refusal before git worktree add), :445-447 (ride-handoff out); TEST-6443, TEST-6444 green" }
      - { ac: Spec-AC-05, call: non-compliant, citation: "live-project-runs.mjs:582-589 cancelDraft flips any CANCELLABLE_RUN row and aborts only this process's controller; with two Live servers on one repository the run agent never receives SIGTERM while the route answers 202. repro docs/ai/reviews/review-live-claude-ship-denied-shell-20261209T225009Z.repro.sh (exit 1). Single-server path compliant: TEST-6445, TEST-6463, TEST-6464 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "live-project-routes.mjs:76,113 (ENDED_RUN_STATES drop decision and refuse answer); live-project-inventory.mjs:234-238; assignDraft reset live-project-runs.mjs:185-192; TEST-6446 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "live-project-runs.mjs:50-80 readDrafts via intakeTypes(); intake-doc.mjs:10 export; TEST-6448, TEST-6451 green (measurement amendment 2026-12-09T19:51:49Z)" }
      - { ac: Spec-AC-08, call: compliant, citation: "live-project-runs.mjs:118-138 recordProgress (500-char clip, 200-row trim, owner+run_id guard); routes :178-179 behind permitted() at :154; TEST-6449, TEST-6463 (now also asserts progress rows) green" }
      - { ac: Spec-AC-09, call: compliant, citation: "live-project-panel.js:26,482-486,505-511; live-panel-preferences.js:29,66-68,75-78; TEST-6447 green" }
      - { ac: Spec-AC-10, call: compliant, citation: "TEST-004 updated; CHANGELOG heading count 1; 0 .aai/*.prompt.md in diff; USER_GUIDE 'Hand over' count 2; spec-lint exit 0" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 582,
          issue: "cancelDraft releases a row whose owner is a different, live Live-server process. It can only abort a controller held by this process, so the run's agent is never signalled, yet the route answers 202 and the row says cancelled.",
          failure_scenario: "Two Live servers serve the same repository (allowed: no per-checkout lock, and each server discovers every linked worktree; this owner runs :7331 and :7332). Ship is started from server A. The operator clicks Cancel run in server B's tab. B answers 202 and the row reads cancelled with owner NULL, but A's agent keeps running for up to MAX_SHIP_MS (90 min) and can still commit, push and open a PR, while the panel says it was cancelled. B then accepts assign + start of the same ref (assignDraft resets cancelled rows; claim only checks other refs), so a second agent starts in the same worktree beside the first. Observed: cancel-via-B=202 row=cancelled first-agent-alive-6s-later=true reassign=202 restart=202 agent-turns-in-worktree=2 first-agent-still-alive=true. backed-by: repro docs/ai/reviews/review-live-claude-ship-denied-shell-20261209T225009Z.repro.sh" }
  cannot_verify:
    - { claim: "Real Claude Code matches Bash(gh pr merge *) for every merge spelling, and the gh api merge endpoint stays reachable under Bash(gh *)", closes_with: "one live haiku probe per spelling in a scratch repo; the spec records gh api writes as a residual" }
    - { claim: "Real claude shuts down its tool subprocesses within the 4 s SIGTERM grace", closes_with: "a live cancel of a real Claude ship turn running a long Bash tool, then a ps check (fu-live-cancel-kills-process-group)" }
    - { claim: "USER_GUIDE and CHANGELOG say a Codex ship under workspace-write cannot reach the network", closes_with: "fu-live-codex-ship-reaches-pr live run" }
    - { claim: "git worktree add -b feature/<ref> passes the real reference-transaction ref-guard and post-checkout hooks of an AAI checkout", closes_with: "one panel ship from a scratch install carrying the real hooks" }
    - { claim: "Windows behaviour of prepareShipWorktree paths and of child.kill('SIGKILL') escalation", closes_with: "a Windows CI leg exercising TEST-6442/6445/6464" }
  overall: fail
```

# Code review round 3: live-claude-ship-denied-shell

security_relevant: true

- Scope: full diff `git diff 87042ff3...d20325e9` in `/Users/ales/Projects/aai-worktrees/live-claude-ship-denied-shell` (15 files, +1206/-96). Round delta `ca2ad25a..d20325e9`: two TEST-6463 assertion lines plus two follow-up ledger lines. I read it line by line.
- Spec: `docs/specs/SPEC-0357-spec-live-claude-ship-denied-shell.md`. It is frozen and has 2 recorded amendments. One is a measurement amendment. The other is a contract amendment that is still unsigned and is tracked by `fu-amend-live-claude-ship-denied-shell`. Intake: `docs/issues/ISSUE-0143-live-claude-ship-denied-shell.md`.
- Dispatch note: the dispatch named the round delta and the filed follow-ups. It did not pre-rate findings or exclude any area. This was a full fresh pass over the whole diff.

## Commands run

- `env -u AAI_ROLE node --test tests/skills/live-project-control.test.mjs`: 27/27 pass. Run directly, so nothing was appended to the ledger.
- Round 2's repro `review-...-20261209T223352Z.repro.sh <worktree>`, scratch TMPDIR: **exit 0**. Under mutant M1, TEST-6463 now fails (rc 1) and the probe fails too. The round-2 BLOCKING is closed.
- New repro `review-...-20261209T225009Z.repro.sh <worktree>`: **exit 1**. It does `git archive HEAD` into a scratch dir and starts two real Live servers over one fixture repository with the stub Claude. Output: `cancel-via-B=202 row=cancelled first-agent-alive-6s-later=true reassign=202 restart=202 agent-turns-in-worktree=2 first-agent-still-alive=true`.
- TEST-6460 static checks:
  - CHANGELOG heading count 1;
  - no `.aai/*.prompt.md` in the diff;
  - `Hand over` count 2;
  - `spec-lint --path <spec>` exit 0.

## AC walk

See the YAML. Every AC is compliant except AC-05.

AC-05 says: "Any live agent child of that run SHALL receive SIGTERM." The route answers 202 and ends the row. When the run is owned by another live Live-server process, no SIGTERM is sent. The single-server path is compliant and covered by TEST-6445, TEST-6463 and TEST-6464.

Recorded deviation, not a non-compliance: the AC names the guard as "owner equal to the serving pid". The code adds `run_id` on top of that condition. This is strictly stronger.

## Findings

### BLOCKING-1: cancel lies when another Live server owns the run (`.aai/scripts/lib/live-project-runs.mjs:582-589`)

`cancelDraft` filters on `state IN (CANCELLABLE_RUN)` only. It then calls `liveRuns.get(runKey(root, ref))?.abort()`, and that map holds only this process's controllers.

The siblings already handle another server's run:
- `pauseDraft` refuses (409) when this process holds no controller.
- `resumeDraft` refuses while `processAlive(run.owner)`.

`cancelDraft` alone overrides a live foreign owner. Two servers on one repository are a supported shape:
- `aai-live-serve.mjs` takes no per-checkout lock;
- `discoverProjectWorktrees` lists every linked worktree;
- the owner runs :7331 and :7332.

The failure scenario is in the YAML: a false `cancelled` record, an agent that keeps running and can still push or open a PR, and a second agent in the same worktree after assign and start.

Fix (smallest): in `cancelDraft`, refuse with 409 when the row's `owner` is non-NULL, is not `process.pid`, and `processAlive(owner)`. Do this inside one `BEGIN IMMEDIATE` read-then-update, the way `claim()` does. A dead foreign owner (an interrupted run) stays cancellable. Add a two-server regression test; the probe in the repro is ready to fold in. The alternative is cross-process signalling, for example through the agent pid recorded on the row, but that is a larger change.

backed-by: repro `docs/ai/reviews/review-live-claude-ship-denied-shell-20261209T225009Z.repro.sh` (exit 1).

### INFO (no failure mode that gates)

- The USER_GUIDE sentence "A command the host denies is recorded and the run ends as blocked" is true only when the run ends without a PR. The code and AC-02 are correct; only the wording is too broad.
- The USER_GUIDE says "a ship started from a primary checkout runs in its own linked worktree". The code relocates from any checkout that is not already dedicated to the ref, which is the AC-03 Notes rule. The guide wording undersells it.
- In `relocateShip`, `lookupIntake(target, ...)` at `:474` sits outside the try. If it threw, the route would answer 400 after the primary row is already `moved` and the worktree row is `starting` with a live owner. I found no input that makes it throw, because the intake has just been byte-copied.

## Prior findings

- Round 2 BLOCKING-1 (TEST-6463 overclaims): **fixed**. It now asserts the progress rows, and M1 is killed.
- Round 2 NB-1 (SIGKILL reaches only the direct child): filed as `fu-live-cancel-kills-process-group` (decisions.jsonl 2026-12-09T22:35:45Z). Verified in the ledger.
- Round 1 NBs: `fu-live-worktree-prep-async`, `fu-live-drafts-symlink-containment`, `fu-live-catch-path-runid-test` and `fu-live-resume-parked-primary-restarts` are all present in decisions.jsonl.

## Warning dispositions (H6)

- BLOCKING-1: remediate in tree, with a RED-first two-server regression test.
- No new NON-BLOCKING findings this round.

## Next steps

1. Fix BLOCKING-1 in `cancelDraft` and add the two-server test.
2. Re-run `tests/skills/live-project-control.test.mjs` and this round's repro. It must exit 0.
3. Re-review the delta.
