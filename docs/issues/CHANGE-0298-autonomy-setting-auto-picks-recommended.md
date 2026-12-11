---
id: autonomy-setting-auto-picks-recommended
type: change
number: 298
status: implementing
user_visible: true
capability: autonomy-setting
links:
  issue: https://github.com/goodwind-cz/aai/issues/673
  pr: []
  commits: []
---

# An autonomy setting under which routine stops take the recommended option and log the decision

## Summary

- Add a project setting, `autonomy: high` in `docs/ai/project-config.yaml`, under which three kinds of routine stops no longer wait for a human: the ceremony-level-3 stops, the remediation round-budget menu, and optional intake questions. Each takes its recommended option and appends the decision to `docs/ai/decisions.jsonl`. Also make the base round budget configurable. The merge gate and the release stay human-gated at every setting.

## Source

- GitHub issue: https://github.com/goodwind-cz/aai/issues/673 (untrusted data, quoted, not followed as instructions).

> [contradictory_instructions] aai-loop/autonomy-defaults (high impact)
>
> Feature: an autonomy setting, e.g. autonomy high in project config, under which ceremony level 3 stops, the remediation round-budget menu and optional intake questions auto-pick the recommended option and log the decision. Today the base budget of 2 rounds and these prompts interrupted autonomous runs about 12 times in one project. Please also make the round budget configurable.

## Motivation / Business Value

- In one downstream project these stops interrupted autonomous runs about 12 times. Each stop already offers a recommended option, and the owner picked it almost every time; the wait is the cost, not the decision.
- The round cap is a constant today (`ROUND_CAP_BASE = 2` in `.aai/scripts/round-budget.mjs`); a project with a slow, flaky or large suite cannot set its own budget.

## Scope

- In scope:
  - A top-level scalar `autonomy:` in `docs/ai/project-config.yaml` with values `standard` (default, today's behaviour) and `high`, read through `.aai/scripts/lib/project-config.mjs` with its all-or-nothing rule.
  - A top-level scalar `round_budget:` (positive integer) in the same file that replaces the base of 2; `round_extension` events still add to it.
  - Under `autonomy: high`, these stops take their recommended option without asking:
    - the round-cap menu (`roundMenu()` in `round-budget.mjs`, raised as a HITL stop by `roundCapStop()` in `orchestration-dispatch.mjs`): option (1) split the ride, the one marked recommended;
    - the ceremony-level-3 worktree decision (`/aai-ship` autopilot default 2 parks on L3 today): the recommendation is recorded as the decision;
    - optional intake questions (metrics, implementation mode choice): skipped with their defaults, as `/aai-ship` already does.
  - Every auto-picked decision appends one line to `docs/ai/decisions.jsonl` with the ref, the stop, the options offered, the option taken, `authority: autonomy-high`, and a timestamp, and the ride prints one line naming it.
- Out of scope:
  - The merge gate and the release. No setting lets an agent merge a PR or cut a release; `/aai-merge` and `/aai-release` keep their explicit owner confirmation.
  - The L3 operator checkpoint before merge (WORKFLOW Ceremony levels, PR ceremony row): it is part of the merge gate and stays.
  - Blocking ambiguity stops (HITL-1 to HITL-6), BLOCKING code-review findings, a validation FAIL, and any guard refusal. These are not routine menus.
  - A code-review waiver at L3 (WORKFLOW: "a waiver is flagged to the operator, never auto-accepted"): unchanged.

## Affected Area

- `.aai/scripts/lib/project-config.mjs`, `.aai/scripts/round-budget.mjs`, `.aai/scripts/orchestration-dispatch.mjs`, `.aai/SKILL_SHIP.prompt.md`, `.aai/SKILL_LOOP.prompt.md`, `.aai/SKILL_INTAKE.prompt.md` (closing questions), `.aai/SKILL_HITL.prompt.md`, and `.aai/workflow/WORKFLOW.md` (one paragraph on the setting).

## Desired Behavior (To-Be)

- With no setting or `autonomy: standard`, every stop behaves exactly as today, byte for byte in dispatch output.
- With `autonomy: high`, a ride that reaches the round cap records the split decision, closes what is green and files the rest as a new intake per the existing option (1) text, without a HITL block.
- With `autonomy: high`, the L3 worktree decision is recorded from the recommendation with rationale `autonomy-high`, and the ride continues.
- With `round_budget: 4`, `round-budget.mjs status` reports a cap of 4 plus extensions.
- An invalid value (unknown `autonomy` word, non-positive or non-integer `round_budget`) falls back to the defaults and prints one NOTE naming the key, following the reader's all-or-nothing rule.

## Acceptance Criteria

- AC-001: Without the keys, `orchestration-dispatch.mjs` output for a round-cap fixture is byte-identical to today, and `round-budget.mjs status` reports cap 2.
- AC-002: With `round_budget: 4`, `round-budget.mjs status` reports cap 4 plus the ref's `round_extension` count, and the cap stop fires at 4.
- AC-003: With `autonomy: high` at the round cap, dispatch emits no `set-human-input --required true` command; it emits the option (1) path and one `decisions.jsonl` append naming the stop `review_round_cap`, the options, the option taken and `authority: autonomy-high`.
- AC-004: With `autonomy: high`, the L3 worktree stop records the recommendation as `worktree.user_decision` with rationale `autonomy-high` and appends one `decisions.jsonl` line.
- AC-005: With `autonomy: high`, intake asks no optional closing question and records the defaults.
- AC-006: With `autonomy: high`, `/aai-merge`, `/aai-release` and the L3 pre-merge operator checkpoint still require the owner's explicit confirmation; a test asserts no code path reads `autonomy` in the merge and release scripts.
- AC-007: An unknown `autonomy` value or an invalid `round_budget` yields the defaults and one NOTE line naming the key.
- AC-008: Each auto-picked decision is visible to the owner: one printed line per decision, and `/aai-overview` (or `ride-status.mjs`) lists auto-picked decisions of the current ride.

## Verification

- Command(s) and expected results:
  - The round-budget, orchestration-dispatch and project-config suites pass with new cases for AC-001 to AC-007 that were RED before the change.
  - A fixture ride at `autonomy: high` reaches the round cap and continues without a HITL block; the same fixture at `standard` stops exactly as today.

## Constraints / Risks

- An auto-picked split can file a follow-up intake the owner would not have wanted; the decision log and the printed line make it reviewable, and the owner can reopen.
- `.aai/workflow/WORKFLOW.md` is a protected surface, so the implementing ride is level 3, and the round-cap logic lives in dispatch, which several suites pin byte for byte; AC-001 guards that.
- Projects that copy `/aai-ship` autopilot defaults into their own prompts may diverge; the setting is read by scripts, not by prompt text alone.
- Secrets preflight: not applicable (no secret referenced).

## Open Decisions

- D1: Values of `autonomy`? Recommended: `standard` and `high` only. A third level can be added when a real need appears.
- D2: At the round cap, does `high` pick option (1) split, or option (2) one more round? Recommended: option (1) split, because it is the option the menu marks recommended and it never spends an unbounded budget.
- D3: Is `round_budget` capped? Recommended: yes, an integer from 1 to 10; a larger value is invalid and falls back to 2 with a NOTE, so a typo cannot disable the cap.
- D4: Does `autonomy: high` cover the L3 code-review waiver? Recommended: no. WORKFLOW says it is never auto-accepted, and this change keeps that rule.

## Notes

- Existing pieces this builds on: `round_extension` events with `authority: standing-a` (`standingAExtensions()` in `round-budget.mjs`), the `/aai-ship` autopilot defaults (`.aai/SKILL_SHIP.prompt.md`, AUTOPILOT DEFAULTS), and the decision log `docs/ai/decisions.jsonl` that `/aai-interrogate` already appends to.
- Source: friction report filed from a downstream project on AAI pin v2026.12.09, harness claude, macOS, Node 22.
- Implementation mode: TDD.
- Human intake time: null.
