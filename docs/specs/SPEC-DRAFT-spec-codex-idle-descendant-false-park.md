---
id: spec-codex-idle-descendant-false-park
type: spec
number: null
status: implementing
frozen_sha256: 35c2f8c13f8b6e823dc3c02617f1f0ec5095a2aa11bfa6f495d8b33a4d07c93a
mutation_gate: v1
ceremony_level: 2
user_visible: true
product_doc: docs/product/telemetry.md
links:
  requirement: codex-idle-descendant-false-park
  rfc: null
  pr: []
  commits: []
---

# A Codex sub-agent without a model call does not hide the usage of the run

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `codex-idle-descendant-false-park` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md`.
- Builds on `spec-codex-usage-missing-from-run-budgets`. Its D5 ("missing is not zero") stays in force. Its D5/D10 clause on a descendant without usage events is narrowed by D1 and D3 below; that change is recorded as an amendment of that spec.
- Registry items closed by this scope: `fu-codex-idle-descendant-false-park`. Not touched: `fu-codex-thread-id-unverified` (excluded by the owner) and the four P3 items `fu-codex-usage-noresp-copy-sum`, `fu-codex-usage-root-thread-label`, `fu-codex-attr-parallel-overlap`, `fu-codex-usage-meta-index-once` (other causes).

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

Read from 13 real logs of CLI 0.172.0 (6 sub-agents, 7 other threads), event types and times only:

- [O1] A sub-agent log grows in a fixed order. `session_meta` and `event_msg/task_started` come first (within 0.1 s). At 1.3 to 2.3 s come the prompt, `world_state` and `turn_context`. Model output follows at 3.2 to 5.0 s. The first usage line comes last, at 4.3 to 6.9 s.
- [O2] So for some seconds a healthy sub-agent has visible work and no usage.
- [O3] Three other threads worked for about 200 s, with commands and reasoning items, and never recorded usage. "No usage event" does not mean "no work".
- [O4] No log on this machine holds only its first lines. The final shape of an aborted start is therefore not observed; the follow-up describes it as the meta line alone.

## Decisions

### D1: only a log that shows no model call counts as zero

A descendant has "not started" when every one of its log files holds nothing but `session_meta` and `event_msg/task_started` lines. By [O1] the prompt is written before the first request, so such a thread has sent none: its usage is known to be zero, not missing. The list is closed. Any other line, also an unknown type, a malformed line or a partial last line, means the usage is unknown, and D5 of the earlier spec applies unchanged.

The rule has no clock. It covers the just started, the aborted and the older idle sub-agent alike.

### D2: it stays visible

The total is the sum of the other threads. The observation carries the reason `descendant_not_started` in `degraded` and the ids in `descendants_not_started`. The budget reports `enforcement=degraded` and its line names the ids, at every check for as long as the log stays that way.

### D3: one second look at a young sub-agent

For the seconds of [O2], `budget` waits 10 seconds and reads once more, but only when the descendant without readable usage was started less than 60 seconds ago and the limit is not already reached. Then the answer is final. `observe` and `attribute` never wait.

### D4: what still stops the ride

- A sub-agent that was given its prompt and then died before its first usage line. A request may have been sent, so its usage is unknown. This lasts as long as the run.
- A sub-agent whose first answer takes longer than the second look.

Both are the existing exit 4, `token budget NOT enforced (descendant_unavailable)`.

Rejected: a grace by age alone counts work as zero while it runs. Leaving out everything stamped before `--since` would leave out an old sub-agent that works now. A retry in the loop prompt depends on the agent and does not help an aborted start.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a descendant's log holds only `session_meta` and `task_started` lines, whether it was just started, never writes again or was started before `--since`, THEN `budget` SHALL exit 0 below the limit and 3 at the limit, decided on the other threads. | planned | — | — | D1 |
| Spec-AC-02 | In that case `budget` SHALL report enforcement `degraded`, and its line and its JSON SHALL name the descendant. | planned | — | — | D2 |
| Spec-AC-03 | WHEN a descendant without usage has any other line in any of its log files THEN `budget` SHALL exit 4 below the limit and never print `within`. | planned | — | — | D1, D4 |
| Spec-AC-04 | WHEN the descendant with unknown usage was started less than 60 seconds ago THEN `budget` SHALL read once more after 10 seconds and decide on that; an older one, or a limit already reached, SHALL not wait. | planned | — | — | D3 |
| Spec-AC-05 | The product doc SHALL state both rules and what stays visible; the changelog SHALL hold one entry. | planned | — | — | D1 to D4 |

Every Spec-AC maps to the one Will do item. Spec-AC-03 guards the limit of the scope.

## Implementation plan

- `.aai/scripts/lib/codex-rollout.mjs`: `readFile` notes any line outside the closed list; `observe` leaves such descendants out of the loss check and names them.
- `.aai/scripts/codex-usage.mjs`: the second look and the named ids in `budget`.
- `docs/product/telemetry.md`, `CHANGELOG.md`.
- Tests: `tests/skills/test-aai-codex-usage.sh`.

No prompt changes: exit codes keep their meaning, so step 2f of `.aai/SKILL_LOOP.prompt.md` stays as it is.

## Test Plan

Command: `bash tests/skills/test-aai-codex-usage.sh --test <Test ID>`. All log trees are synthetic. TEST-3494 pins what must not move and is green before the change.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-3491 | Spec-AC-01, Spec-AC-02 | integration | tests/skills/test-aai-codex-usage.sh | Just started: meta alone, then meta and task_started, give exit 0, degraded, id named; exit 3 at the limit | sed:s/p\.type === 'task_started'/false/ in .aai/scripts/lib/codex-rollout.mjs takes the second line for work | pending |
| TEST-3492 | Spec-AC-01, Spec-AC-02 | integration | tests/skills/test-aai-codex-usage.sh | Aborted start: the budget stays enforced while the parent works on, and exits 3 when the parent reaches the limit | sed:s/no_model_call=/x=/ in .aai/scripts/codex-usage.mjs no longer names the sub-agent | pending |
| TEST-3493 | Spec-AC-01 | integration | tests/skills/test-aai-codex-usage.sh | Started before --since: exit 0, id named | sed:s/ && !all\[i\]\.not_started// in .aai/scripts/lib/codex-rollout.mjs counts it as lost again | pending |
| TEST-3494 | Spec-AC-03 | integration | tests/skills/test-aai-codex-usage.sh | Prompt, turn context, output, unknown type, malformed line, partial line, a second copy with work: each exits 4 | sed:s/if \(!beforePrompt\) res\.activity = true;// in .aai/scripts/lib/codex-rollout.mjs takes unknown lines for idle | pending |
| TEST-3495 | Spec-AC-04 | integration | tests/skills/test-aai-codex-usage.sh | A young sub-agent that writes its usage during the wait gives exit 0 with the full sum; one that does not gives exit 4; an old one and a reached limit do not wait | sed:s/< YOUNG_MS/< 0/ in .aai/scripts/codex-usage.mjs never looks twice | pending |
| TEST-3496 | Spec-AC-05 | integration | tests/skills/test-aai-codex-usage.sh | Product doc and changelog text | sed:s/has made no model call/is idle/ in docs/product/telemetry.md drops the rule | pending |

Residual risk: the order in [O1] is measured on one CLI version. A later version that sends a request before it writes the prompt would make D1 count that request as zero until the next line is written. The real shape of an aborted start is not observed ([O4]); a shape with a prompt falls under D4.

## Verification

- `bash tests/skills/test-framework.sh --skill aai-codex-usage --skill aai-token-capture --skill aai-metrics`
- One full sweep before close.
- PASS: every TEST-xxx green and every Spec-AC in a terminal status.
