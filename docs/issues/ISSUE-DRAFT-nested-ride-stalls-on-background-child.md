---
id: nested-ride-stalls-on-background-child
type: issue
number: null
status: draft
links:
  pr: []
  commits: []
---

# A ride running as a background subagent stalls after its background child returns

## Summary
- A ride may end its turn while it waits on a role it dispatched, such as a Validation round with a full sweep.
- That works when the ride is the top-level session: the harness wakes the session when the child completes.
- It fails when the ride is itself a background subagent of a coordinator. The child completes, but the finished ride is never resumed, so the ride stops without a pull request.
- Nothing in the prompts distinguishes the two cases. Nothing says whether a nested dispatch must run in the foreground.

## Type
- bug

## Impact
- Any coordinator that runs several rides in parallel as background subagents: the /aai-issues fan-out, an orchestrator handling several issues, the parallel orchestration. All of them lose wall-clock time silently.
- Observed 2026-12-09: rides for GitHub issues #635 and #636 sat idle from about 02:00 to 11:50 CET, about 8 to 10 hours. Both had already passed their final validation, at 01:59 (#635) and 03:07 (#636). Each was one step from opening its PR.
- Severity/priority: P1. There is no data loss, but autonomy fails silently and the owner notices only by asking for status.

## Current Behavior
- `.aai/SKILL_SHIP.prompt.md` lines 146-151, the END-OF-TURN INVARIANT, list "(e) waiting for an in-flight dispatch to return" as a legal end of turn.
  - It also says "A dispatched subagent that has not returned is not a park".
  - It does not check whether the ride itself is a background subagent.
- `.aai/ROLE_COMMON.md` line 133 says "in-flight dispatch still end the turn", without the same qualification.
- `.aai/SUBAGENT_PROTOCOL.md` defines when to spawn and the call contract.
  - It never says whether an agent that dispatches its own child roles must wait for them in the same turn (foreground) or may launch them in the background and end its turn.
- Observed sequence, from the subagent transcripts of session 2071b3a2:
  1. The ride (spawnDepth 1, background) launches its Validation role as a background agent (spawnDepth 2).
  2. The ride replies "Waiting on the sweep." and ends its turn.
  3. The coordinator gets a task notification that the ride "finished".
  4. The validator returns PASS later. Nothing resumes the ride.
  5. The ride stays idle until the coordinator sends it a message manually.

## Expected Behavior
- A ride that is itself a dispatched (background) subagent never ends its turn while a child role or a sweep it started is still running.
  - It dispatches child roles in the foreground and waits for the result block in the same turn.
  - Or it uses a mechanism that is proven to resume it.
- The end-of-turn exception for an in-flight dispatch applies only to the top-level session. There, the harness wakes the session on child completion.
- The coordinator guidance says what to do when a ride reports "finished" without a PR URL, a HITL block or a refusal: treat the ride as stalled, read the ride's worktree STATE and reports, and resume the ride.
- The same rule appears in every prompt that allows that exception, or is referenced from one place:
  - SKILL_SHIP
  - ROLE_COMMON
  - SUBAGENT_PROTOCOL
  - SKILL_LOOP and ORCHESTRATION_PARALLEL, if they carry an equivalent rule

## Steps to Reproduce (if applicable)
1) From a top-level Claude Code session, start a ride as a background Agent. In the brief, ask it to run /aai-ship-style roles and to dispatch Validation as a background agent.
2) The ride launches Validation in the background and ends its turn with a "waiting" message.
3) Let Validation finish.
4) Observe: the ride transcript has no entry after its "waiting" message until someone sends it a message. No PR is opened.

## Verification
- Command(s) and expected results:
  - A test reads the prompt corpus and asserts that every END-OF-TURN exception for an in-flight dispatch is limited to the top-level session. It must fail on the current text and pass after the fix.
  - A test asserts that SUBAGENT_PROTOCOL states the foreground-wait rule for nested dispatch.
  - `bash .aai/scripts/aai-run-tests.sh` passes with the selected suites and CORE.
  - The prompt-glob ceiling (`tests/skills/test-aai-suite-reuse.sh`, TEST-3278) gets a dated credit for the added bytes. The prompt-corpus governance checks (diet ledger, TEST-012) stay green.

## Constraints / Risks
- Known risks or constraints:
  - Prompt growth is capped: ORCHESTRATION has a 40-line cap, and the TEST-3278 ceiling applies. Keep the wording minimal and prefer one canonical statement referenced from the other prompts.
  - The fix must stay harness-universal (Codex `spawn_agent`, Claude Code Agent, Gemini). State the rule in terms of "the ride is itself a dispatched agent", not one harness's tool flags.
  - Do not remove exception (e) for the top-level session. Validation with a full sweep takes about 30 to 70 minutes, and blocking a top-level session for that long is acceptable only because it is resumed.
  - None of the files touched are in `protected_paths_l3`.
- Secrets preflight results (if any secret referenced): none referenced.

## Notes
- Rules found (PROJECT RULES FIRST):
  - `.aai/SKILL_SHIP.prompt.md:146-151` (END-OF-TURN INVARIANT (e))
  - `.aai/ROLE_COMMON.md:133`
  - `.aai/SUBAGENT_PROTOCOL.md` "When to decompose" and "Subagent call contract", which contain no foreground or background rule
- Evidence:
  - The subagent transcripts in the coordinator session's `subagents/` folder: rides a682dbb7 (#635) and a5650c4c (#636).
  - Validators a0c6fae4 (finished 01:59:12Z UTC) and a141b079 (finished 03:07:34Z UTC).
  - Ride turns ended at 00:55:27Z and 02:44:14Z; they were resumed manually at 10:50Z.
- Part of the failure was the coordinator's: it read "finished" without a PR as "still running" and set no fallback check. That operator lesson is recorded outside the repo; the prompt-level fix above is the durable part.
- Related: `fu-detached-sweep-test-runs-dirty` (a sweep in a detached tree).
