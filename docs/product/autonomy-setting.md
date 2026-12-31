---
id: autonomy-setting
type: product
capability: autonomy-setting
status: current
delivered_by:
  - autonomy-setting-auto-picks-recommended
  - five-old-follow-ups
spec: docs/specs/SPEC-0371-spec-autonomy-setting-auto-picks-recommended.md
updated: 2026-12-30
---

# An autonomy setting under which routine stops take the recommended option and log it

## What it does

A project can set `autonomy: high` in `docs/ai/project-config.yaml`. Three routine stops then stop waiting for the owner and take the option they already mark as recommended: the review round cap (the ride is split), the worktree decision of a ceremony level 3 ride, and the optional closing questions of an intake. Every such pick is written to `docs/ai/decisions.jsonl` and printed as one `AUTO-PICKED` line, and `ride-status.mjs` lists the picks of the current ride. A project can also set its own review round budget with `round_budget:`. The merge, the release, the level 3 checkpoint before merge and the level 3 review waiver stay with the owner at every setting.

## How to use it

Add either key to `docs/ai/project-config.yaml` (the file is the project's own; AAI never writes it):

```yaml
autonomy: high      # standard (default) or high
round_budget: 4     # an integer from 1 to 10; default 2
```

Check what is in force with `node .aai/scripts/autonomy.mjs status` (prints `autonomy: high round_budget: 4`). List the picks of a ride with `node .aai/scripts/autonomy.mjs list --ref <ref>`, or read the `auto-picked:` line of `node .aai/scripts/ride-status.mjs`.

With no key, or `autonomy: standard`, every stop behaves as before. An invalid value (an unknown word, `round_budget` outside 1 to 10 or not an integer) makes the whole file invalid under the reader's all-or-nothing rule: the defaults apply and one NOTE names the key.

## Data model

One new record type in `docs/ai/decisions.jsonl`: `type: autonomy_decision` with `ref_id`, `stop` (`review_round_cap`, `l3_worktree` or `intake_optional`), `options` (the options the stop offered), `picked`, `authority: autonomy-high`, `ts`, plus `round` (`<used>/<cap>`) for the round cap and `recommendation` for the worktree decision. One line per ref, stop and round: a repeated pick is not logged twice.

Two new keys in `docs/ai/project-config.yaml`: `autonomy` and `round_budget`.

## Interfaces and contracts

- `node .aai/scripts/autonomy.mjs status [--root <dir>] [--json]`: the settings in force; NOTE lines on stderr; exit 0.
- `node .aai/scripts/autonomy.mjs decide --stop <stop> --ref <ref> [--round <u>/<c>] [--recommendation <rec>] [--state <path>]`: exit 0 picked, already logged or kept (`KEPT`, see the next line); 3 not picked (setting not `high`, a `required` worktree recommendation, or a recorded worktree elsewhere that names no ride), the caller keeps its stop; 2 a stop outside the closed set, including any merge or release stop; 1 the STATE write or the ledger append failed.
- A recorded `worktree` decision is never replaced by `inline`: when it names this ride, or names none and its path is this checkout, `decide` prints `KEPT`, keeps path and branch and logs nothing. A decision that names another ride is replaced as before.
- `node .aai/scripts/autonomy.mjs list --ref <ref> [--json]`.
- `orchestration-dispatch.mjs`: at the round cap under `autonomy: high` the verdict stays `no_action` with the added reason `autonomy_high_split`, and its one command is the `autonomy.mjs decide` call instead of `set-human-input`. A second arrival at the same cap stops for the owner as before.
- `round-budget.mjs status` and `state.mjs reset-block` use `round_budget` as the base of the cap; `round_extension` events still add to it.
- `ride-status.mjs`: a seventh line `auto-picked: ...` and `decisions.auto_picked` in `--json`, only when the ride has picks.

## Limits and non-goals

- The split itself (filing the open findings as a new intake, moving the blocked acceptance criteria out of the spec) is done by the ride following `/aai-hitl` ROUND-CAP SPLIT; it is reviewable through the decision log, and the owner can reopen.
- A worktree recommendation of `required` keeps its human gate under `high`.
- Ambiguity questions, BLOCKING review findings, a failing validation and every guard refusal are not routine stops and are never auto-picked.
- `autonomy: high` and unattended rides (`unattended=true`) are separate opt-ins.

## Links

- Request: docs/issues/CHANGE-0298-autonomy-setting-auto-picks-recommended.md
- Spec: docs/specs/SPEC-0371-spec-autonomy-setting-auto-picks-recommended.md
- Validation evidence: docs/ai/validation/
