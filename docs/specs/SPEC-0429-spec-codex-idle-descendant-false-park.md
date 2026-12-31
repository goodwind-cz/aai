---
id: spec-codex-idle-descendant-false-park
type: spec
number: 429
status: done
frozen_sha256: 849bd24cab96808e99c3b5246896253a04aa73e443d2df992fff9ee757786e17
mutation_gate: v1
ceremony_level: 2
user_visible: true
product_doc: docs/product/telemetry.md
links:
  requirement: codex-idle-descendant-false-park
  rfc: null
  pr:
    - 839
  commits: []
---

# A Codex sub-agent without a model call does not hide the usage of the run

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `codex-idle-descendant-false-park` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md`.
- Builds on `spec-codex-usage-missing-from-run-budgets`. Its D5 ("missing is not zero") stays in force. Its D5/D10 clause on a descendant without usage events is narrowed by D1 and D3 below; that change is recorded as an amendment of that spec.
- Registry items closed by this scope: `fu-codex-idle-descendant-false-park`.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-30

### Will do
- A Codex sub-agent that has recorded no usage yet no longer stops an unattended ride by itself.

### Won't do
- Change budget limits.
- Change the Claude side.
- Fix `fu-codex-thread-id-unverified` (stays open).

### Behaviour changes
- Such a ride goes on instead of parking.

## Implementation strategy

- Strategy: tdd
- Rationale: each of the three cases is a small synthetic log tree with a wrong exit code today, which gives the first failing tests.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: another ride is in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/codex-idle-descendant-false-park`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3`.

## Observations

Read from all 1015 logs of one machine (CLI 0.162 to 0.173, 857 sub-agents), event types and times only. 1002 of them are compressed (`.jsonl.zst`); Codex compresses a log about a week after its last line.

- [O1] 803 sub-agents started a turn (`event_msg/task_started`), and every one recorded usage. No thread recorded usage of its own without a turn.
- [O2] 54 sub-agents (6 percent) never started a turn and never recorded usage. All have the same three lines, written within 0.1 s: `session_meta`, a handed-over `response_item/compaction` and `event_msg/thread_settings_applied`. Their parents went on for hours or days.
- [O3] A sub-agent can wait long before its first turn: 80 s at the 90th percentile, hours at most. In that time its log holds only the kinds of [O2]. One that got a copied history starts its turn within 1 s.
- [O4] In a turn the context (`turn_context`, prompt) is written first, model output follows, the usage line comes last. From the start of the turn to the first usage: median 4.4 s, 99 percent within 14 s, 23 s at most. So for some seconds a healthy sub-agent has visible work and no usage.
- [O5] Three threads that are not sub-agents worked for about 200 s, with commands and reasoning items, and never recorded usage. "No usage event" does not mean "no work".
- [O6] No sub-agent was cut off between its prompt and its first usage line.

## Decisions

### D1: only a log that shows no model call counts as zero

A descendant has "not started" when every one of its log files shows no turn, or a turn that has not written anything yet. Before a turn the list of allowed lines is closed: `session_meta`, `event_msg/thread_settings_applied` and `response_item/compaction`. After `event_msg/task_started` nothing is allowed; a compaction there is a model call. By [O1] and [O4] such a thread has sent no request: its usage is known to be zero, not missing. Any other line, also an unknown type, a malformed line or a partial last line, means the usage is unknown, and D5 of the earlier spec applies unchanged.

The rule has no clock. It covers the just started, the never used and the older idle sub-agent alike.

### D2: it stays visible

The total is the sum of the other threads. The observation carries the reason `descendant_not_started` in `degraded` and the ids in `descendants_not_started`. The budget reports `enforcement=degraded` and its line names the ids, at every check for as long as the log stays that way.

### D3: the budget waits for a sub-agent at work

For the seconds of [O4], `budget` reads again every 5 seconds, 5 times at most, while the last line of the descendant without readable usage is less than 60 seconds old and the limit is not already reached. Then the answer is final. `observe` and `attribute` never wait.

### D4: what still stops the ride

- A sub-agent that was given its prompt and then died before its first usage line. A request may have been sent, so its usage is unknown. This lasts as long as the run. By [O6] it is rare.
- A sub-agent whose first answer takes longer than the wait.

Both are the existing exit 4, `token budget NOT enforced (descendant_unavailable)`.

Rejected: a grace by age alone counts work as zero while it runs. Leaving out everything stamped before `--since` would leave out an old sub-agent that works now. A retry in the loop prompt depends on the agent and does not help a sub-agent that is never used.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a descendant's log shows no turn, or a turn that has not written anything yet, whether it was just started, never writes again or was started before `--since`, THEN `budget` SHALL exit 0 below the limit and 3 at the limit, decided on the other threads. | done | docs/ai/tdd/spec-codex-idle-descendant-false-park/green-TEST-3493.txt | — | D1 |
| Spec-AC-02 | In that case `budget` SHALL report enforcement `degraded`, and its line and its JSON SHALL name the descendant. | done | docs/ai/tdd/spec-codex-idle-descendant-false-park/green-TEST-3492.txt | — | D2 |
| Spec-AC-03 | WHEN a descendant without usage has any other line in any of its log files THEN `budget` SHALL exit 4 below the limit and never print `within`. | done | docs/ai/tdd/spec-codex-idle-descendant-false-park/green-TEST-3494.txt | — | D1, D4 |
| Spec-AC-04 | WHEN the last line of the descendant with unknown usage is less than 60 seconds old THEN `budget` SHALL read again until the usage is there, for 25 seconds at most; an older log, or a limit already reached, SHALL not wait. | done | docs/ai/tdd/spec-codex-idle-descendant-false-park/green-TEST-3495.txt | — | D3 |
| Spec-AC-05 | The product doc SHALL state both rules and what stays visible; the changelog SHALL hold one entry. | done | docs/ai/tdd/spec-codex-idle-descendant-false-park/green-TEST-3496.txt | — | D1 to D4 |

Every Spec-AC maps to the one Will do item. Spec-AC-03 guards the limit of the scope.

## Implementation plan

- `.aai/scripts/lib/codex-rollout.mjs`: `readFile` notes any line that may mean model usage; `observe` leaves such descendants out of the loss check and names them.
- `.aai/scripts/codex-usage.mjs`: the wait and the named ids in `budget`.
- `docs/product/telemetry.md`, `CHANGELOG.md`.
- Tests: `tests/skills/test-aai-codex-usage.sh`.

No prompt changes: exit codes keep their meaning, so step 2f of `.aai/SKILL_LOOP.prompt.md` stays as it is.

## Test Plan

Command: `bash tests/skills/test-aai-codex-usage.sh --test <Test ID>`. All log trees are synthetic. TEST-3494 pins what must not move and is green before the change.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-3491 | Spec-AC-01, Spec-AC-02 | integration | tests/skills/test-aai-codex-usage.sh | Just started: meta alone, then meta and task_started, give exit 0, degraded, id named; exit 3 at the limit | sed:s/kind === 'event_msg.task_started'/false/ in .aai/scripts/lib/codex-rollout.mjs takes the second line for work | green |
| TEST-3492 | Spec-AC-01, Spec-AC-02 | integration | tests/skills/test-aai-codex-usage.sh | Never used, only a meta line: the budget stays enforced while the parent works on, and exits 3 when the parent reaches the limit | sed:s/no_model_call=/x=/ in .aai/scripts/codex-usage.mjs no longer names the sub-agent | green |
| TEST-3493 | Spec-AC-01 | integration | tests/skills/test-aai-codex-usage.sh | Started before --since, as the meta line alone and in the real shape of [O2]: exit 0, id named | sed:s/ && !all\[i\]\.not_started// in .aai/scripts/lib/codex-rollout.mjs counts it as lost again | green |
| TEST-3494 | Spec-AC-03 | integration | tests/skills/test-aai-codex-usage.sh | Prompt, turn context, output, a compaction inside a turn, unknown type, malformed line, partial line, a second copy with work: each exits 4 | sed:s/res\.turn .. !BEFORE_TURN/!BEFORE_TURN/ in .aai/scripts/lib/codex-rollout.mjs takes a compaction inside a turn for a handed-over one | green |
| TEST-3495 | Spec-AC-04 | integration | tests/skills/test-aai-codex-usage.sh | A sub-agent that writes its usage during the wait gives exit 0 with the full sum; one that does not gives exit 4 after 25 s; an old log and a reached limit do not wait | sed:s/< FRESH_MS/< 0/ in .aai/scripts/codex-usage.mjs never waits | green |
| TEST-3496 | Spec-AC-05 | integration | tests/skills/test-aai-codex-usage.sh | Product doc text; the release-notes gate checks the entry of Spec-AC-05 | sed:s/has made no model call/is idle/ in docs/product/telemetry.md drops the rule | green |

Residual risk: the order in [O1] and [O4] is measured, not documented by Codex. A later version that sends a request before it writes the context would make D1 count that request as zero until the next line is written. The logs come from one machine.

## Verification

- `bash tests/skills/test-framework.sh --skill aai-codex-usage --skill aai-token-capture --skill aai-metrics`
- One full sweep before close.
- PASS: every TEST-xxx green and every Spec-AC in a terminal status.
