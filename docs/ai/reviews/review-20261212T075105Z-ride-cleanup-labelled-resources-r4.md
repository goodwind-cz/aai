# Code Review — ride-cleanup-labelled-resources (round 4, single dual-verdict pass)

Intended path: docs/ai/reviews/review-20261212T075105Z-ride-cleanup-labelled-resources-r4.md

```yaml
review:
  scope: "git diff ebf672303d54610372f77e12899772a8c5a76ccc...60ec9fe6 (ride paths only); delta this round = merge 68f8b845 (origin/main ef7247b6 into the branch, conflict resolutions) + 60ec9fe6 (owner-directed running-container safety fix)"
  spec: docs/specs/SPEC-0375-spec-ride-cleanup-labelled-resources.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "ride-sweep.mjs:183-201 inspectObject (State.Running third field, only exact true/false understood), :500-506 running/unreadable skip before any rm; TEST-4701 (both cases) PASS; amended D5 (spec :72) implemented as written" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-4703, TEST-4704 PASS (unchanged code)" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-4705, TEST-4706 PASS; Pester file unchanged in the delta" }
      - { ac: Spec-AC-04, call: compliant, citation: "ride-sweep.mjs:56 RM_ARGS.container = ['rm']; amended C3 (:51) and Spec-AC-04 (:136); TEST-4707 expects exactly 'rm <id>' and PASSes; mutation back to rm -f fails TEST-4707 (review M3)" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-4708, TEST-4709 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-4710, TEST-4711 PASS" }
      - { ac: Spec-AC-07, call: compliant, citation: "merge-cleanup TEST-4712/4713 PASS; stub prints false for a container (test-aai-merge-cleanup.sh:5165) and handles plain rm (:5178), so RS_CT1 removal (:5234) is still asserted" }
      - { ac: Spec-AC-08, call: compliant, citation: "TEST-4714 PASS" }
      - { ac: Spec-AC-09, call: compliant, citation: "TEST-4715 (both) PASS" }
      - { ac: Spec-AC-10, call: compliant, citation: "TEST-4716 (both) PASS" }
      - { ac: Spec-AC-11, call: compliant, citation: "TEST-4717 PASS" }
      - { ac: Spec-AC-12, call: compliant, citation: "TEST-4718 PASS; TECHNOLOGY.md:240-246 states the running rule; hygiene-pack 153-row pin, prompt-diet 87253, suite-select nine unsampled, TEST-4039 w2=1446/30 min all PASS" }
      - { ac: Spec-AC-13, call: compliant, citation: "TEST-4719 PASS; mutation-gate GATE PASS 19 rows; contractHash(spec) == frozen_sha256 f848d225..." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-0375-spec-ride-cleanup-labelled-resources.md, line: 182,
          issue: "the amended D5 running-container rule has no Spec-AC text and no Test Plan row with a mutation target, so the mutation gate (19 rows) does not pin it; only the extra assertions inside the second TEST-4701 function guard it",
          failure_scenario: "a later edit trims or rewrites the second TEST-4701 function (its name still says 'is the ride's own and is removed') and drops the running assertions; the suite stays green, mutation-gate still says GATE PASS, and a mutation that deletes the running check at ride-sweep.mjs:500 is no longer caught by any recorded gate" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/test-residue.sh, line: 164,
          issue: "pre-existing (not in this ride's delta): the in-run cleaner still removes containers with rm -f, so a RUNNING container carrying the current run's aai.test.run label is force-removed",
          failure_scenario: "during an AAI_TEST_DOCKER=1 run X a test builds an image labelled aai.test.run=X; the owner starts a container from it by hand before run X ends; it inherits aai.test.run=X with a creation time after X's start, and the run's end-of-run cleanup force-removes it while it is running" }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-ride-sweep.sh, line: 317,
          issue: "the 'no mutating call named a running id' grep matches only lines starting rm/stop/kill, and mutating_calls (:235) counts only rm words",
          failure_scenario: "a change that both drops the running check and issues 'container stop <id>' or 'container kill <id>' (or 'pause') would not be seen by these greps; it is still caught today by the missing 'skipped ... - running' line and by the stub refusing unknown verbs (exit 64)" }
  cannot_verify:
    - { claim: "docker, podman and nerdctl print exactly 'true' or 'false' for {{.State.Running}} (docker: paused and restarting read true; podman: paused reads false) and their plain rm refuses a running or paused container", closes_with: "recorded inspect and rm transcripts from each CLI, fed to the stub; never the owner's daemon" }
    - { claim: "the race 'inspected stopped, started before rm' ends in a daemon refusal counted FAILED (the stub cannot flip state between inspect and rm)", closes_with: "a stub mode that reports false at inspect and refuses at rm, or a disposable daemon under the isolation rules" }
    - { claim: "real-daemon .Created/.CreatedAt formats parse via parseCreated (carried)", closes_with: "recorded docker/podman inspect transcripts" }
    - { claim: "the Windows Pester leg passes (carried)", closes_with: "green Windows CI on the PR head" }
    - { claim: "S4 equality for REF-shaped foci; the 3b abandon path followed by an agent (carried)", closes_with: "an end-to-end ride with a CHANGE-NNNN focus; an observed /aai-worktree cleanup run" }
  overall: pass
```

security_relevant: true

## Scope

- Base `ebf672303d54610372f77e12899772a8c5a76ccc`, head `60ec9fe6`. I reviewed the ride's 19 paths only. Main's own changes that came in with the merge were not reviewed.
- This round's delta:
  - (a) merge `68f8b845` of `origin/main` (`ef7247b6`). These conflict resolutions touch ride paths: `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/test-aai-hygiene-pack.sh`, `tests/skills/test-aai-suite-select.sh` and `.github/workflows/skill-suite.yml`. The ledgers and `roadmap.yaml` were also resolved.
  - (b) `60ec9fe6`, the owner-directed safety fix.
- Spec: `docs/specs/SPEC-0375-spec-ride-cleanup-labelled-resources.md` (L3). It was re-stamped for the C3, D5, D14, Spec-AC-04 and TEST-4707 amendments.
- Coaching check: the dispatch listed focus questions but gave no severity ratings and excluded nothing. I reviewed the whole delta and re-walked the full AC table.

## Evidence run

| Command | Exit | Result |
|---|---|---|
| `env -u AAI_ROLE DOCKER_HOST=unix:///nonexistent/aai-test-no-docker.sock bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-ride-sweep.sh` | 0 | 21 PASS, "All tests passed!" |
| same wrapper, `tests/skills/test-aai-merge-cleanup.sh` (`AAI_TEST_TIMEOUT=1500`) | 0 | 115 PASS, incl. TEST-4712, TEST-4713, TEST-058, TEST-2923; the two `FAIL 1 merged contract amendments not signed` lines are fixture output |
| same wrapper, `test-aai-prompt-diet.sh` | 0 | All passed; TEST-012 `JUSTIFIED_GROWTH_BYTES == 87253 == independent re-sum` |
| same wrapper, `test-aai-hygiene-pack.sh` | 0 | All passed (153-row suite-map pin) |
| same wrapper, `test-aai-suite-select.sh` | 0 | TEST-4037 nine unsampled; TEST-4039 `timeout-minutes 30 covers ... w2=1446 + 300 s` |
| Mutations on a scratch copy of the tree (`scratchpad/cr4/tree`, stub CLI only, `DOCKER_HOST` unreachable, `AAI_RESIDUE_DOCKER=/nonexistent/none`), suite run directly | — | M1 running check → `if (false)`: rc 1, TEST-4701 FAILs. The stub's plain rm refused the running ones (FAILED lines), and the garbled-state one was removed. M2 unreadable state read as stopped: rc 1, TEST-4701 FAILs. M3 container `['rm','-f']`: rc 1, TEST-4707 FAILs. M4 skip only `=== true`: rc 1, TEST-4701 FAILs. |
| RED log `docs/ai/tdd/ride-cleanup-labelled-resources/red-rem4-running.log` | — | product_red. Pre-fix code (rm -f, no check) removed cr1, cr2 and cr3 and issued rm for each. The same case is green at HEAD. |
| `node .aai/scripts/spec-lint.mjs --path <spec>` | 0 | LINT PASS |
| `node .aai/scripts/mutation-gate.mjs --spec <spec>` | 0 | GATE PASS 19 rows, degraded 0 |
| `contractHash(<spec>)` via `lib/spec-contract-hash.mjs` | 0 | `f848d225…` equals `frozen_sha256` |
| `node .aai/scripts/spec-amend.mjs list --strict` | 0 | unsigned-untracked 0. The two new amendment records (07:15:53Z, 07:16:02Z) are unsigned and tracked by `fu-amend-ride-cleanup-labelled-resources`. |
| byte-prefix check: `ef7247b6` and `origin/main` blobs vs HEAD for EVENTS, decisions, test-runs, METRICS; HEAD vs worktree EVENTS | 0 | all prefix-ok (HAZ-LEDGER) |
| `comm` of `559fe787` (pre-merge branch) lines vs HEAD per ledger; `uniq -d` | 0 | 0 branch lines lost, 0 duplicate lines |
| `node .aai/scripts/follow-ups.mjs list --ref ride-cleanup-labelled-resources --status all` | 0 | `fu-ride-sweep-inherited-image-labels` done. Still open: `fu-amend-…` (P2), `fu-ride-sweep-origin-inert` (P3), `fu-ride-sweep-build-cache-size` (P3). |
| `git ls-files -ci --exclude-standard` | 0 | empty |
| grep for `stop`, `kill`, `'-f'`, `--force` and `'rm'` in `ride-sweep.mjs` and `lib/ride-sweep-step.mjs` | 0 | Only `RM_ARGS` and the `process.kill(pid, 0)` liveness probe. No stop, kill or force verb. |

## Focus questions

1. **Can any path still remove, stop or kill a running container?**
   - In this ride's code, no.
     - `ride-sweep.mjs` has one container mutation: `RM_ARGS.container = ['rm']` (:56).
     - That call runs only after `info.running === false` (:500-506), and the check comes before both the dry-run and the apply branch.
     - `lib/ride-sweep-step.mjs` only spawns the sweep. SKILL_WORKTREE 3b only runs it.
     - No stop, kill or pause verb exists in either file.
     - If a container starts between the inspection and the rm, the daemon refuses the rm without `-f`. The sweep then reports `FAILED` and counts it as failed (runCli returns null on a non-zero exit).
   - Outside this ride's delta, the in-run cleaner `lib/test-residue.sh:164` still uses `rm -f`, scoped to the current run's own label. See NB-8.
   - The TECHNOLOGY sentence "A running container is never removed" sits inside the ride-sweep paragraph, so it does not over-claim for the in-run cleaner.
2. **Is the State.Running parse fail-safe?**
   - Yes. Only the exact strings `true` and `false` are understood (:197). Any other value becomes `undefined` and the container is skipped as `running state unreadable`: `<no value>`, empty, `True`, a trailing `\r`, extra whitespace.
   - A template error or a non-zero exit gives `inspection failed`, also skipped.
   - An extra tab gives a field count other than 3, so `inspection output not understood`, skipped.
   - The skip is keyed on `!== false`, so every non-false value skips. M4 shows that narrowing it to `=== true` is caught.
   - Real CLI semantics are in cannot_verify: docker paused reads true, podman paused reads false. Plain rm refuses a paused container in both CLIs, so either way the result is no removal.
3. **Is the TEST-4701 running case a real guard?**
   - Yes. The RED log shows the pre-fix code removing all three containers.
   - M1 (check removed, plain rm kept) still fails: no `skipped … - running` line, rm calls are issued, and the garbled-state container is removed.
   - M2 and M4 (permissive parse) fail on the garbled case.
   - It is not pinned by a Test Plan row or a mutation record. See NB-7.
4. **Is plain rm consistent with every pin?**
   - These all agree: TEST-4707's exact expected call list `rm $c`, spec C3 :51, Spec-AC-04 :136, the TEST-4707 row :185, the file header comment (:23) and `RM_ARGS`.
   - The intake `CHANGE-0297` AC-004 and the brief still list `rm -f <id>`. Plain rm is strictly narrower, so the AC still holds. INFO.
   - SPEC-0303 and `test-aai-test-residue.sh` TEST-3903 pin `rm -f` for the in-run cleaner, which is not changed.
5. **Did the stub change in test-aai-merge-cleanup.sh keep its cases meaningful?**
   - Yes. Before the change, the stub printed an empty third field. With the new parse, the foo container would then have been skipped as `running state unreadable`, and TEST-4712's `RS_CT1` removal assertion (:5234) would have failed.
   - Printing `false` for containers and accepting `"rm "*` keeps that assertion live. OTHER's container is still asserted to remain (:5236, :5246).
   - The `"rm -f"` branch is now dead in both stubs. It is harmless, and TEST-4707 pins the call form.

## Merge resolution (a)

- **prompt-diet-ledger.sh:** main's `stale-state-work-items-warning` entry (1013) is inserted before this ride's 405 entry.
  - `want_growth` 85835 → 86848 → 87253 is the sum of both, and TEST-012's independent re-sum agrees.
  - The SKILL_PR base sums in test_2936 and test_3837 gain main's +276.
- **hygiene-pack:** 151 → 152 (stale-work-items) → 153 (ride-sweep), with the comment lines in order. PASS.
- **suite-select TEST-4037:** nine unsampled, `aai-stale-work-items` and `aai-ride-sweep` included. PASS.
- **skill-suite.yml:** the history comment keeps each step: 27, then 29 for stale-work-items (w2=1382), then 30 for ride-sweep (w2=1446, 1746 s). TEST-4039 PASS.
- **Ledgers:** main first, byte-exact prefix, no branch line lost, no duplicate.
- **roadmap.yaml:** main's `stale-state-work-items-warning: done` is kept above this ride's `active` entry.

## Findings

### BLOCKING

None.

### NON-BLOCKING

- **NB-7 (P2): the running-container rule is not pinned by the spec's Test Plan or the mutation gate.**
  - Where: spec :182 (the TEST-4701 row), with the test at `tests/skills/test-aai-ride-sweep.sh:299-319`.
  - The amendment changed D5, C3, D14, Spec-AC-04 and TEST-4707. It added no AC text and no Test Plan row for "a running or unreadable-state container is skipped and never removed".
  - The guard lives as extra assertions inside the second `TEST-4701` function. That function's name still reads "… is the ride's own and is removed".
  - GATE PASS covers 19 rows, and none of their mutation targets touches `ride-sweep.mjs:500`. A later rewrite of that function could drop the assertions without any gate noticing.
  - This review's mutations M1, M2 and M4 show the assertions bite today.
  - Recommended disposition: (a) remediate-in-tree.
    - Add a Test Plan row, e.g. `TEST-4720 | Spec-AC-01 | integration | tests/skills/test-aai-ride-sweep.sh | running, run-label-running and unreadable-state containers are skipped with a reason and get no mutating call`.
    - Give it the mutation target `sed:s/if \(kind === 'container' && info\.running !== false\) \{/if (false) {/` and record its RED mutation.
    - Move the three containers into a function named for that behaviour.
    - Use `spec-amend add` and then `restamp`/re-freeze per the amendment convention, and run `spec-amend list --strict` and `mutation-gate` afterwards.
  - Alternative: (b) a P2 follow-up, if the owner prefers to merge first.
- **NB-8 (P3): the in-run cleaner force-removes a running container of its own run.**
  - Where: `.aai/scripts/lib/test-residue.sh:164`. Pre-existing (CHANGE-0259 / SPEC-0303 D6, whose intake assumed `-f` is acceptable). Not in this delta.
  - Failure scenario: a container hand-started from an image built and run-labelled inside the still-running run X inherits `aai.test.run=X` and is created after X's start. X's end-of-run cleanup removes it with `rm -f` while it runs.
  - The window is the run's own lifetime, so the risk is narrow. But it contradicts the spirit of the owner's directive.
  - Recommended disposition: (b) `follow-ups.mjs add --id fu-in-run-cleaner-rm-force-running --ref ride-cleanup-labelled-resources --severity P3` (suggested, not filed). The fix is the same shape: inspect `.State.Running`, skip running, plain rm, and update SPEC-0303 TEST-3903.
- **NB-9 (P3): the mutating-call greps in the running case are narrower than "no mutating call".**
  - Where: `tests/skills/test-aai-ride-sweep.sh:317` matches only `^(rm|stop|kill) `, and `mutating_calls` (:235) counts only `rm` words.
  - It would not see `container stop|kill|rm <id>` or `pause`.
  - Today such a call needs two simultaneous changes: dropping the check and adding a new verb. It would also be caught by the missing skip line, and the stub refuses unknown verbs with exit 64, leaving the object in place.
  - Recommended disposition: (d) `accepted residual: assurance-strength only; a bite needs the running check dropped AND a new verb added, the skip-line assertion and the stub's unknown-verb refusal still catch it; no observed bite, no false record`.

### INFO

- The intake `CHANGE-0297` AC-004 and `docs/ai/briefs/ride-cleanup-labelled-resources.md` still say `rm -f <id>`. Plain rm is narrower and the AC still holds, but a validator quoting R04 will see the older form.
- The stub vocabulary in the spec (:154) does not list `state=running` or `state=garbled`.
- The r3 NB-6 accepted-residual text named `fu-ride-sweep-inherited-image-labels` as the place for a linked-stub case. That follow-up is now done by the owner's choice: inherited labels still attribute, and only stopped containers are removed. So the linked-stub case is no longer owed, and NB-6's residual still stands on its first clause, "the sweep reads no image field".
- Carried: TEST-4719's name overpromises; no PATHEXT on native Windows; only the owner pid is checked for liveness; a concurrent sweep gives a false FAILED; CRLF in the 3b awk.

## Warning dispositions (H6)

| WARNING | Disposition |
|---|---|
| NB-1..NB-6 (r1-r3) | unchanged from the r3 report (NB-1 (b) is now done via 60ec9fe6) |
| NB-7 (r4) | (a) remediate-in-tree recommended: Test Plan row plus mutation target for the running check; alternative (b) P2 follow-up |
| NB-8 (r4) | (b) suggested follow-up `fu-in-run-cleaner-rm-force-running` P3 (not filed; the orchestrator files it) |
| NB-9 (r4) | (d) accepted residual: assurance-strength only; a bite needs the running check dropped AND a new verb added, the skip-line assertion and the stub's unknown-verb refusal still catch it; no observed bite, no false record |

## Next steps

1. The orchestrator records `code_review` pass, with the NB-7 and NB-8 dispositions.
2. NB-7: either add the Test Plan row and mutation record before the PR, or file it as a P2 follow-up.
3. The validator's full sweep on `60ec9fe6`, plus green CI including the Windows Pester leg, closes the carried cannot_verify items.
