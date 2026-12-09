---
id: nested-wait-in-subagent-contract
type: issue
number: null
status: draft
links:
  pr: []
  commits: []
---

# A dispatched role still backgrounds its sweep and ends its turn

## Summary
- PR #642 (ISSUE-0142 / SPEC-0352) added `.aai/SUBAGENT_PROTOCOL.md` "Nested dispatch": an agent that is itself dispatched waits for its children and sweeps in the foreground and never ends its turn while one is running.
- The rule never reaches the dispatched role agents. `.aai/SUBAGENT_CONTRACT.md` is the per-dispatch payload every subagent receives, and it carries no such line. `.aai/VALIDATION.prompt.md`, which runs the full sweep, does not point at the rule either.
- A Validation child can therefore launch its full sweep in the background and end its turn, which is the same stall one level down.

## Type
- bug

## Impact
- Every ride whose Validation (or any other role) runs a long sweep as a dispatched subagent.
- Live recurrence on 2026-12-09 at about 22:09 CET: the Validation child of the aai-live ride launched its full sweep in the background and ended its turn. The parent ride then ended with "Validation is waiting on its sweep" and stalled until the orchestrator resumed it by hand.
- Severity/priority: P1. The registry filed it as P2 (`fu-nested-wait-in-subagent-contract`); the owner's orchestrator raised it to P1 after the live recurrence. There is no data loss, but autonomy fails silently.

## Current Behavior
- `.aai/SUBAGENT_CONTRACT.md` (80 lines) lists the Standing hazards, the result block, timing and the single-writer rule. It has no foreground-wait rule and no pointer to `SUBAGENT_PROTOCOL.md "Nested dispatch"`.
- `.aai/VALIDATION.prompt.md` step c2 runs the full sweep ("then run the sweep there once with `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh`") without saying it must run in the foreground within the turn.
- `.aai/IMPLEMENTATION.prompt.md`, `.aai/REMEDIATION.prompt.md`, `.aai/SKILL_CODE_REVIEW.prompt.md` and `.aai/SKILL_TDD.prompt.md` contain no wording that allows backgrounding a sweep (checked with `grep -n -i -E "background|async|detach|poll"`), and none of them mentions a foreground wait either.

## Expected Behavior
- `.aai/SUBAGENT_CONTRACT.md` carries one short, harness-universal line that reaches every dispatched role: "Run every test sweep and long command in the foreground and wait for its result within this turn; never end your turn while a command or child you started is still running. A full sweep can take 70 minutes: wait in bounded foreground polls." The line points to `SUBAGENT_PROTOCOL.md "Nested dispatch"`.
- `.aai/VALIDATION.prompt.md` points to that rule where it runs the full sweep.
- IMPLEMENTATION, REMEDIATION, SKILL_CODE_REVIEW and SKILL_TDD are covered: they get the contract line through every dispatch. A role prompt gets its own pointer only where it has wording that allows backgrounding a sweep.

## Steps to Reproduce (if applicable)
1) Dispatch a Validation role as a subagent from a ride that is itself a dispatched agent.
2) Validation reaches step c2 and the sweep plan answers full.
3) The validator launches the sweep in the background and ends its turn with a waiting message; its parent ride ends too.
4) Observe: nothing resumes either agent until someone sends a message.

## Verification
- Command(s) and expected results:
  - A prompt-corpus test in `tests/skills/test-aai-downstream-autopilot.sh` (next to TEST-5470..5473) asserts that `SUBAGENT_CONTRACT.md` carries the foreground-wait rule with its pointer and that `VALIDATION.prompt.md` points at it. It fails on the current text and passes after the fix.
  - `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh` passes with the selected suites and CORE, plus one full sweep before close.
  - Prompt growth is credited: diet ledger, TEST-012 and the TEST-3278 dated credit; every other budget pin that measures a touched file stays green.

## Constraints / Risks
- Known risks or constraints:
  - `SUBAGENT_CONTRACT.md` has a 90-line hard cap and an 84-line headroom guard (`tests/skills/test-aai-role-output.sh` TEST-010 and TEST-020); it holds 80 lines now.
  - The Standing hazards count is pinned (canon `- HAZ-` lines), so the new line must not be a sixth `- HAZ-` hazard.
  - The canon duplicate-line refusal rejects a line repeated verbatim across the role prompt, the contract and LEARNED.md, so the VALIDATION pointer must not copy the contract line.
  - The wording must stay harness-universal: no harness tool, flag or parameter names.
  - No touched path is in `protected_paths_l3`.
  - A parallel ride (ISSUE-0143) also edits the TEST-3278 credit sum; the second to merge rebases its term.
- Secrets preflight results (if any secret referenced): none referenced.

## Notes
- Rules found (PROJECT RULES FIRST):
  - `.aai/SUBAGENT_PROTOCOL.md:31-42` "Nested dispatch" (the canonical rule).
  - `.aai/SUBAGENT_CONTRACT.md:3` ("The per-dispatch payload every spawned subagent ... receives").
  - `.aai/VALIDATION.prompt.md:193-216` step c2 (the full sweep).
  - `.aai/scripts/canon.mjs` hashes `.aai/SUBAGENT_CONTRACT.md` into every role prompt's effective hash, which confirms that every dispatch carries it.
- Closes registry item `fu-nested-wait-in-subagent-contract` (filed from `docs/ai/reviews/review-20261209T145907Z-nested-ride-stalls-on-background-child.md` NB-1).
- Implementation mode: Planning decides.
