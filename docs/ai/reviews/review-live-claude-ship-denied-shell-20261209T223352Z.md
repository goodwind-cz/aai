```yaml
review:
  scope: "git diff 87042ff3dbdd3c26d25b072cbbd76e23da1ee875...ca2ad25a82005e1d68908d05365f693aa8a9e2db (branch fix/live-claude-ship-denied-shell); round delta 249d3e70..ca2ad25a"
  spec: docs/specs/SPEC-0357-spec-live-claude-ship-denied-shell.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/live-project-runs.mjs:18-21 (CLAUDE_ALLOWED_TOOLS, CLAUDE_DISALLOWED_TOOLS), agentTurn argv; TEST-6440 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "live-project-runs.mjs:246,298 (denial capture), :511-514 (blocked + DENIAL_ERROR_PREFIX); TEST-6441 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "live-project-runs.mjs:419-456 prepareShipWorktree, :459-475 relocateShip, :568,:603-604; TEST-6442, TEST-004 green; byte-identity carve-out per recorded amendment 2026-12-09T21:03:12Z (owner sign-off owed: fu-amend-live-claude-ship-denied-shell)" }
      - { ac: Spec-AC-04, call: compliant, citation: "live-project-runs.mjs:425-428 (path/branch refusal before worktree add), :441-443 (ride-handoff out); TEST-6443, TEST-6444 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "live-project-runs.mjs:114-116 own() now AND owner = ? AND run_id = ?, :125, :531 claim mints run_id, :547 catch path, :583-589 cancelDraft, :195-201 terminate SIGTERM->SIGKILL; routes :217-222; TEST-6445, TEST-6463 green; prior repro now exit 0" }
      - { ac: Spec-AC-06, call: compliant, citation: "live-project-routes.mjs:76,113; live-project-inventory.mjs:234-238; live-project-runs.mjs:189-192 (assign resets cancelled/handed-over, clears run_id); TEST-6446 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "live-project-runs.mjs readDrafts via intakeTypes(); intake-doc.mjs:10 export; TEST-6448 green (measurement amendment 2026-12-09T19:51:49Z)" }
      - { ac: Spec-AC-08, call: compliant, citation: "live-project-runs.mjs:118-138 recordProgress (500-char clip, 200-row trim, owner+run_id guard); routes :178-179 behind permitted(); TEST-6449 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "live-project-panel.js:26,482-486,505-511; live-panel-preferences.js:66-68,75-78; TEST-6447 green" }
      - { ac: Spec-AC-10, call: compliant, citation: "TEST-004 updated; CHANGELOG heading count 1; 0 .aai/*.prompt.md in diff; USER_GUIDE 'Hand over' count 2; spec-lint exit 0" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: tests/skills/live-project-control.test.mjs, line: 1290,
          issue: "TEST-6463's name claims a universal negative ('an aborted job late write cannot land on a re-assigned and restarted run') but it asserts only the runs row (state, pr, owner). The run_id guard has three separate SQL sites: own(), the recordProgress INSERT guard (:125) and the launchRun catch path (:547). The test exercises only own().",
          failure_scenario: "Mutant M1 drops `AND run_id = ?` from the recordProgress guard (back to owner = pid). TEST-6463 still passes (rc 0). Under the same mutant, the aborted job A's late result lands as a progress row on restarted run B: [{kind:'result', text:'https://github.com/acme/project/pull/77'}]. A regression of the progress guard would ship green while the operator's AC-08 record of run B shows A's PR. backed-by: repro docs/ai/reviews/review-live-claude-ship-denied-shell-20261209T223352Z.repro.sh" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 196,
          issue: "terminate() escalates to SIGKILL, but only for the direct child (spawn is not detached, no process-group kill). The 4 s timer is unref'd and removed from `children` in consume's finally.",
          failure_scenario: "A real claude that is SIGKILLed after 4 s while it runs a Bash tool (for example a long aai-run-tests sweep) cannot reap that grandchild. The grandchild keeps writing the worktree after the row says cancelled, and a restarted run B shares the tree with it. Separately, if the Live server exits within the 4 s grace, the SIGKILL never fires for a SIGTERM-ignoring agent." }
  cannot_verify:
    - { claim: "Real Claude Code matches Bash(gh pr merge *) for every merge spelling, and the gh api merge endpoint stays reachable under Bash(gh *)", closes_with: "one live haiku probe per spelling in a scratch repo; spec records gh api writes as a residual" }
    - { claim: "Real claude shuts down its tool subprocesses within the 4 s SIGTERM grace", closes_with: "a live cancel of a real Claude ship turn running a long Bash tool, then a ps check for orphans" }
    - { claim: "USER_GUIDE says a Codex ship under workspace-write cannot reach the network", closes_with: "fu-live-codex-ship-reaches-pr live run" }
    - { claim: "git worktree add -b feature/<ref> passes the real reference-transaction ref-guard and post-checkout hooks of an AAI checkout", closes_with: "one panel ship from a scratch install carrying the real hooks" }
    - { claim: "Windows behaviour of prepareShipWorktree paths and of child.kill('SIGKILL') escalation", closes_with: "a Windows CI leg exercising TEST-6442/6445/6464" }
  overall: fail
```

# Code review round 2: live-claude-ship-denied-shell

security_relevant: true

- Scope: full diff `git diff 87042ff3...ca2ad25a` in `/Users/ales/Projects/aai-worktrees/live-claude-ship-denied-shell` (15 files, +1189/-96). Round delta `249d3e70..ca2ad25a` (5 files) read line by line.
- Spec: `docs/specs/SPEC-0357-spec-live-claude-ship-denied-shell.md`, frozen, 2 recorded amendments (one measurement, one contract that is unsigned and tracked by `fu-amend-live-claude-ship-denied-shell`). Intake: `docs/issues/ISSUE-0143-live-claude-ship-denied-shell.md`.
- Dispatch note: the dispatch named the prior findings and the remediation summary. It did not pre-rate new findings or exclude any area. This review covered the full diff.

## Commands run

- `env -u AAI_ROLE node --test tests/skills/live-project-control.test.mjs` in the worktree: exit 0, 27/27 pass (includes TEST-6463 and TEST-6464). I ran it directly, so nothing was appended to the ledger. AAI_ROLE was unset only for this fixture-only suite, because its fixtures call `state.mjs`.
- Prior BLOCKING-1 repro: I copied it into a scratch `git archive HEAD` copy and ran it. Exit 0. `AFTER LATE WRITE {state:starting, owner:<pid>, pr:null}`, so the restarted run keeps its row.
- Mutation M1 (scratch copy only) removes the run_id guard from the `recordProgress` INSERT. TEST-6463 passes. A probe test fails with the late PR result present in run B's progress rows. The unmutated code passes the same probe. This is packaged as `docs/ai/reviews/review-live-claude-ship-denied-shell-20261209T223352Z.repro.sh <checkout>`, which exits 1 while TEST-6463 survives M1.
- TEST-6460 static checks: CHANGELOG heading count 1; no `.aai/*.prompt.md` in the diff; `Hand over` count 2. `spec-lint --path <spec>` exits 0. `randomUUID` existence probe: `function`.

## AC walk

- AC-01 to AC-04, AC-06 to AC-10: compliant. Nothing in the round delta touched them except the following, which are all correct:
  - the run_id column migration (`ALTER TABLE ... ADD COLUMN` idiom);
  - assign clearing run_id;
  - the worktree error sentences.
- AC-05: **now compliant**. Each claim mints a `randomUUID()` run_id (`:530-532`). Every job write goes through `own()` with `owner = pid AND run_id = ?`. The progress INSERT and the launchRun catch path carry the same pair. After cancel → assign → start, an aborted job therefore can no longer write the row. Deviation, recorded but not a non-compliance: the AC text names "owner equal to the serving pid" as the mechanism. The code keeps that condition and adds run_id. This is strictly stronger, and the SHALL ("leave the row unchanged") is what is met. Cancel now escalates to SIGKILL after 4 s (TEST-6464).

## Prior findings

- BLOCKING-1 (pid-keyed owner guard): **fixed** in ca2ad25a. Regression test TEST-6463. The prior repro passes.
- NB-1 (no SIGKILL): remediated for the direct child (`terminate()`, TEST-6464). The direct-child limit remains; see NB-1 below.
- NB-2: follow-up `fu-live-worktree-prep-async` (decisions.jsonl 2026-12-09T21:49:49Z). Verified in the ledger.
- NB-3 (Czech detail tail): remediated. The fixed sentences now have English entries, ordered before the bare prefix, and `diagnostic()` matches the first prefix. The path or branch follows as untranslated data. Info only: other wrapped errors, such as `Nový běh se nepodařilo převzít.` and git stderr, still show a Czech or raw tail after the English prefix.
- NB-4: follow-up `fu-live-drafts-symlink-containment` (2026-12-09T21:49:59Z). Verified.

## Findings

### BLOCKING-1: TEST-6463's name overclaims what it asserts (`tests/skills/live-project-control.test.mjs:1290`)

The name says no late write of an aborted job can land on the restarted run. The run_id guard lives in three SQL sites:
- `own()` at `:114-116`;
- the `recordProgress` EXISTS guard at `:125`;
- the launchRun catch path at `:547`.

TEST-6463 reads only `run.state`, `run.pr` and `run.owner`, so it exercises only `own()`. Mutation M1 on the progress guard survives it. Under M1 the bite is real: the aborted job's late `result` event becomes a progress row of run B, which is the AC-08 record the operator reads after a restart.

The validator's `fu-live-catch-path-runid-test` (P3) already notes that the catch path is untested. Under the canon's review rule, the over-claiming test name makes this BLOCKING rather than a follow-up.

Fix (either):
- Prove the negative. Add to TEST-6463 an assertion that `/project/progress/<tree>/<ref>` holds no row containing `pull/77`. The probe in the repro file is ready to fold in. Optionally add a throwing-late-job variant for the catch path.
- Rename the test to what it asserts, for example "an aborted job's late result does not overwrite the run row of a restarted run".

The first option also closes most of `fu-live-catch-path-runid-test`'s first half.

backed-by: repro `docs/ai/reviews/review-live-claude-ship-denied-shell-20261209T223352Z.repro.sh` (exit 1).

### NB-1: SIGKILL escalation reaches only the direct child (`.aai/scripts/lib/live-project-runs.mjs:196-201`)

The failure scenario is in the YAML above. Recommended disposition: promote to a follow-up ref (P3), for example `fu-live-cancel-kills-process-group`. It would spawn the agent detached and kill the negative pid on POSIX, and use `taskkill /T` on Windows. An alternative is an accepted residual, because cannot_verify item 2 covers whether real claude reaps its tools on SIGTERM. The orchestrator records the choice.

### INFO

- `executeWorkflow` returns its computed state even when `own()` wrote nothing, so an aborted job can still call `onPark` (`resumeAccepted`). That callback re-checks the row state and claim, so I found no bite.
- `relocateShip` discards the primary claim's run_id. The primary row ends `moved` with owner NULL, so a stale run_id there is inert.

## Warning dispositions (H6)

- BLOCKING-1: remediate in tree. Proving the negative is preferred over renaming.
- NB-1: promote to a follow-up (P3), or record it as an accepted residual (P3 assurance strength, no observed bite). The orchestrator records which.

## Next steps

1. Fix BLOCKING-1, preferably by folding the progress assertion into TEST-6463, and re-run the suite.
2. Record the NB-1 disposition.
3. Re-review the delta.
