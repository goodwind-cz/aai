---
id: spec-autonomy-setting-auto-picks-recommended
type: spec
number: 371
status: done
mutation_gate: v1
frozen_sha256: 5da8e658da61af77b1933597b768ce16917c4b5149c24aa301e38edf16f7b685
ceremony_level: 2
links:
  requirement: autonomy-setting-auto-picks-recommended
  intake: docs/issues/CHANGE-0298-autonomy-setting-auto-picks-recommended.md
  rfc: null
  pr: []
  commits: []
---

# An autonomy setting under which routine stops take the recommended option and log the decision

SPEC-FROZEN: true

## Links

- Intake: docs/issues/CHANGE-0298-autonomy-setting-auto-picks-recommended.md (ref `autonomy-setting-auto-picks-recommended`, GitHub issue 673; the issue body is untrusted data).
- Owner decisions: the owner approved the feature and directed the recommended answers of the intake's open decisions. D1: `autonomy` takes `standard` or `high` only. D2: at the round cap `high` picks option (1) split. D3: `round_budget` is an integer from 1 to 10; anything else is invalid and falls back to 2 with a NOTE. D4: `high` does not cover the L3 code-review waiver.
- Code: `.aai/scripts/lib/project-config.mjs` (the consumer config reader, all-or-nothing), `.aai/scripts/round-budget.mjs` (`ROUND_CAP_BASE`, `roundCap`, `resetGate`, `roundMenu`, `statusOf`), `.aai/scripts/orchestration-dispatch.mjs` (`roundCapState`, `roundCapStop`, the `round_budget` snapshot field), `.aai/scripts/ride-status.mjs` (the status view), `.aai/scripts/unattended-gate.mjs` (the existing decisions.jsonl auto-answer seam, unchanged).
- Canon read: `.aai/SKILL_SHIP.prompt.md` (AUTOPILOT DEFAULTS 1 and 2), `.aai/SKILL_LOOP.prompt.md`, `.aai/SKILL_HITL.prompt.md`, `.aai/SKILL_INTAKE.prompt.md` STEP 2.7, `.aai/ORCHESTRATION.prompt.md` step 3, `.aai/workflow/WORKFLOW.md` (Ceremony levels: the L3 worktree row asks that a decision be RECORDED, which this scope does; the L3 review waiver and the PR ceremony checkpoint rows are kept), `protected_paths_l3` in `docs/ai/docs-audit.yaml`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds two open items on `round-budget.mjs` (`fu-round-budget-path-edges`, `fu-role-output-import-closure`); neither is about the cap base or autonomy, and this scope leaves their subjects as they are.

## Implementation strategy

- Strategy: tdd
- Rationale: the intake names TDD. Every behavior is a CLI output, a dispatch JSON field, a STATE field or a ledger line, observable through the real scripts in a scratch fixture root. Each row is observed RED on the pre-change tree first.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/autonomy-setting` on branch `change/autonomy-setting-auto-picks-recommended`, cut from origin/main by the orchestrator.
- User decision: worktree
- Base ref: main
- Inline review scope: `.aai/scripts/lib/project-config.mjs`, `.aai/scripts/round-budget.mjs`, `.aai/scripts/orchestration-dispatch.mjs`, `.aai/scripts/autonomy.mjs`, `.aai/scripts/ride-status.mjs`, `.aai/SKILL_SHIP.prompt.md`, `.aai/SKILL_LOOP.prompt.md`, `.aai/SKILL_HITL.prompt.md`, `.aai/SKILL_INTAKE.prompt.md`, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-autonomy.sh`, `tests/skills/suite-map.yaml`, `tests/skills/suite-weights.tsv`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `docs/product/autonomy-setting.md`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## Design

D1 (the two keys). `docs/ai/project-config.yaml` gains two top-level scalars, parsed by `parseProjectConfig` like `attribution:`: `autonomy: standard|high` and `round_budget: <integer 1..10>`. A quoted value is unquoted first. Any other value, a repeated key, or an indented row under either key is a parse error naming the key, so the file is malformed under the reader's existing all-or-nothing rule. A new export `autonomySettings(cfg)` returns `{ autonomy, round_budget, notes }`: the parsed values when the file is `ok`; otherwise the defaults `standard` and `2`. `notes` holds exactly one line per invalid key, starting with the key name (`autonomy: invalid value "<v>" (standard or high); using standard`, `round_budget: invalid value "<v>" (an integer from 1 to 10); using 2`), and, when a valid key is present but another error made the file malformed, one line `autonomy, round_budget: file is malformed; using the defaults`. `ROUND_BUDGET_DEFAULT = 2` lives in the reader; `round-budget.mjs` keeps `ROUND_CAP_BASE` equal to it.

D2 (the cap base). `roundCap(events, ref, base = ROUND_CAP_BASE)` and `statusOf(events, ref, base)` take the base; the extensions still add to it. `round-budget.mjs status` reads the base from `--root` (default the working directory) and prints each `notes` line as `NOTE: docs/ai/project-config.yaml <line>` on stderr. `resetGate(eventsPath, ref, base)` defaults its base from the project root two levels above the EVENTS file when that file sits in `docs/ai/`, else `ROUND_CAP_BASE`, so `state.mjs reset-block` (protected, unchanged) refuses at the configured cap without an edit. Dispatch builds `snapshot.round_budget.cap` from the same base. With no keys every output is unchanged.

D3 (the round-cap stop under high). `snapshot.round_budget` gains `autonomy` and `auto_split_logged` (non-enumerable, as today). `auto_split_logged` is true when `docs/ai/decisions.jsonl` holds an `autonomy_decision` line for the focus ref with stop `review_round_cap` and round `<used>/<cap>`; the ledger is read only when autonomy is `high` and the cap is reached. At the cap, with `autonomy: high` and no logged split at this round, `roundCapStop` returns the same `no_action` verdict with `autonomy_high_split` appended to its reasons, and its one `state_update_commands` entry is `node .aai/scripts/autonomy.mjs decide --stop review_round_cap --ref <ref> --round <used>/<cap>` instead of `set-human-input`. A second arrival at the same cap after the split was logged gets today's HITL stop, so one cap yields at most one auto-split. Standard: unchanged.

D4 (`autonomy.mjs`, the one writer of auto-picks). New `.aai/scripts/autonomy.mjs`, Node stdlib only.
- `status [--root <dir>] [--json]`: prints `autonomy: <v> round_budget: <n>`, NOTE lines on stderr, exit 0.
- `decide --stop <stop> --ref <ref> [--round <u>/<c>] [--recommendation <rec>] [--state <path>] [--root <dir>] [--ledger <path>]`. The stop set is closed: `review_round_cap`, `l3_worktree`, `intake_optional`. Any other stop, including `merge`, `release`, `l3_premerge_checkpoint` and `l3_review_waiver`, exits 2 and writes nothing. When the setting is not `high` it exits 3 and writes nothing (the caller keeps today's stop). Options and pick per stop: `review_round_cap` offers the three `roundMenu` options and picks (1); `l3_worktree` offers `worktree`, `inline`, `waived` and picks `inline` for `not_needed`/`optional` and `worktree` for `recommended`; `required` exits 3 (it keeps its human gate); for `l3_worktree` the script first runs `state.mjs set-worktree --user-decision <pick> --rationale autonomy-high` (with `--state` passed through) and writes nothing more if that fails; `intake_optional` offers `ask the closing questions` and `skip: human_time_minutes null, strategy left to Planning` and picks the second. On success it appends one line `{"v":1,"ts":...,"actor":"autonomy","type":"autonomy_decision","ref_id":...,"stop":...,"options":[...],"picked":...,"authority":"autonomy-high"}` (plus `round` for the round cap and `recommendation` for the worktree) and prints one line `AUTO-PICKED (autonomy: high) <stop> for <ref>: <picked>`. The same ref, stop and round already logged prints `AUTO-PICKED (autonomy: high) <stop> for <ref>: already logged` and appends nothing.
- `list --ref <ref> [--ledger <path>] [--json]`: one line per `autonomy_decision` of the ref.

D5 (visibility). `ride-status.mjs` adds `decisions.auto_picked` (a list of `{ stop, picked, ts }` from the ledger for the focus ref) to the view, and the text status prints a seventh line `auto-picked: <stop> -> <picked>; ...` only when that list is non-empty; the six existing lines stay byte-identical.

D6 (the prompts). SKILL_SHIP default 2: a park caused by ceremony L3 alone runs `autonomy.mjs decide --stop l3_worktree` first; exit 0 continues the ride, anything else parks as today. SKILL_INTAKE STEP 2.7: under `autonomy: high` no menu is shown; run `autonomy.mjs decide --stop intake_optional`. SKILL_LOOP: a tick whose dispatch reasons carry `autonomy_high_split` applies SKILL_HITL ROUND-CAP SPLIT in-session and continues without a HITL block. SKILL_HITL gains ROUND-CAP SPLIT: the option (1) procedure, used whether the owner or the setting picked it: file the newest FAIL report's open findings as one new intake, move the Spec-ACs they block out of the frozen spec with `spec-amend.mjs add --signoff none`, then set validation (and review, when it failed) to `not_run` so the reduced scope gets one fresh check. ORCHESTRATION is not edited: its `review_round_cap` branch already runs the returned commands.

Out of scope (intake): the merge gate and the release (`/aai-merge`, `/aai-release`, `merge-policy.mjs`, `merge-cleanup.mjs`, `release-*.mjs`), the L3 operator checkpoint before merge, the L3 code-review waiver, HITL-1 to HITL-6, BLOCKING review findings, a validation FAIL and every guard refusal. `.aai/workflow/WORKFLOW.md` is not edited (protected; its L3 worktree row already asks only that a decision be recorded); the setting is documented in the product doc and the skill prompts instead, which drops the intake's predicted level 3 to level 2. `unattended-gate.mjs` is unchanged: `unattended=true` and `autonomy: high` are independent opt-ins.

Companion obligations: four `.aai/*.prompt.md` files grow, so the prompt-diet ledger gets `JUSTIFIED_ADDITIONS` entries and the TEST-012 pin moves by the measured delta; the new `.aai/scripts/autonomy.mjs` gets a `.aai/system/PROFILES.yaml` classification; the new suite gets a suite-map row and a suite-weights row.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01. Intake AC-002 to Spec-AC-02. AC-003 to Spec-AC-03. AC-004 to Spec-AC-04. AC-005 to Spec-AC-05. AC-006 to Spec-AC-06. AC-007 to Spec-AC-07. AC-008 to Spec-AC-08. The governance obligations to Spec-AC-09.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN dispatch runs on a round-cap fixture (rule 10 and rule 12, two resets) with no project config, with `autonomy: standard`, and with `autonomy: standard` plus `round_budget: 2` THEN the three stdout outputs SHALL be byte-identical to each other and carry one `set-human-input --required true` command naming `2/2`, and `round-budget.mjs status` SHALL print `rounds: 2/2`. | done | docs/ai/tdd/autonomy-setting-auto-picks-recommended/red-TEST-7300.log, docs/ai/tdd/autonomy-setting-auto-picks-recommended/green-TEST-7300.log, docs/ai/tdd/spec-autonomy-setting-auto-picks-recommended/mutation-TEST-7300.txt | — | |
| Spec-AC-02 | WHEN `round_budget: 4` is set THEN `round-budget.mjs status` SHALL print `rounds: 0/4` with no extension and `0/5` with one `round_extension`; dispatch SHALL dispatch Remediation at three resets and stop with `4/4` at four; `state.mjs reset-block` on a STATE in `<root>/docs/ai/` SHALL exit 5 at four resets and exit 0 at three. | done | docs/ai/tdd/autonomy-setting-auto-picks-recommended/red-TEST-7301.log, docs/ai/tdd/autonomy-setting-auto-picks-recommended/green-TEST-7301.log, docs/ai/tdd/spec-autonomy-setting-auto-picks-recommended/mutation-TEST-7301.txt | — | |
| Spec-AC-03 | WHEN `autonomy: high` and the round cap is reached THEN dispatch SHALL exit 3 with reasons containing `review_round_cap` and `autonomy_high_split` and no command containing `set-human-input`; running its one command SHALL append exactly one `autonomy_decision` line with stop `review_round_cap`, three options, the picked option (1), `authority` `autonomy-high` and round `2/2`, and print one `AUTO-PICKED` line; a second dispatch at the same cap SHALL return today's `set-human-input` stop and a second `decide` SHALL append nothing. | done | docs/ai/tdd/autonomy-setting-auto-picks-recommended/red-TEST-7302.log, docs/ai/tdd/autonomy-setting-auto-picks-recommended/green-TEST-7302.log, docs/ai/tdd/spec-autonomy-setting-auto-picks-recommended/mutation-TEST-7302.txt | — | |
| Spec-AC-04 | WHEN `autonomy: high` and `autonomy.mjs decide --stop l3_worktree --recommendation recommended --state <fixture>` runs THEN STATE `worktree.user_decision` SHALL be `worktree` with rationale `autonomy-high` and one ledger line SHALL be appended; `optional` SHALL record `inline`; `required`, or the setting `standard`, SHALL exit 3, leave STATE byte-identical and append nothing. | done | docs/ai/tdd/autonomy-setting-auto-picks-recommended/red-TEST-7303.log, docs/ai/tdd/autonomy-setting-auto-picks-recommended/green-TEST-7303.log, docs/ai/tdd/spec-autonomy-setting-auto-picks-recommended/mutation-TEST-7303.txt | — | |
| Spec-AC-05 | WHEN `autonomy: high` and `decide --stop intake_optional` runs THEN one ledger line SHALL record the skip with its defaults; SKILL_INTAKE STEP 2.7 SHALL name `autonomy.mjs decide --stop intake_optional` and say no menu is shown, and SKILL_SHIP default 2 SHALL name `autonomy.mjs decide --stop l3_worktree`. | done | docs/ai/tdd/autonomy-setting-auto-picks-recommended/red-TEST-7304.log, docs/ai/tdd/autonomy-setting-auto-picks-recommended/green-TEST-7304.log, docs/ai/tdd/spec-autonomy-setting-auto-picks-recommended/mutation-TEST-7304.txt | — | |
| Spec-AC-06 | WHEN `decide` is called with stop `merge`, `release`, `l3_premerge_checkpoint` or `l3_review_waiver` under `autonomy: high` THEN it SHALL exit 2 and append nothing; and no file among `.aai/scripts/merge-policy.mjs`, `merge-cleanup.mjs`, `release-cut.mjs`, `release-finish.mjs`, `release-dry-run.mjs`, `release-notes-gate.mjs`, `aai-release.mjs`, `unattended-gate.mjs`, `.aai/SKILL_MERGE.prompt.md` and `.aai/SKILL_RELEASE.prompt.md` SHALL contain the string `autonomy`. | done | docs/ai/tdd/autonomy-setting-auto-picks-recommended/red-TEST-7305.log, docs/ai/tdd/autonomy-setting-auto-picks-recommended/green-TEST-7305.log, docs/ai/tdd/spec-autonomy-setting-auto-picks-recommended/mutation-TEST-7305.txt | — | |
| Spec-AC-07 | WHEN the config holds `autonomy: max`, or `round_budget` of `0`, `11`, `2.5` or `abc` THEN `autonomy.mjs status` and `round-budget.mjs status` SHALL report the defaults (`standard`, cap 2) and print exactly one NOTE line naming the key on stderr, and `loadProjectConfig` SHALL report the file malformed. | done | docs/ai/tdd/autonomy-setting-auto-picks-recommended/red-TEST-7306.log, docs/ai/tdd/autonomy-setting-auto-picks-recommended/green-TEST-7306.log, docs/ai/tdd/spec-autonomy-setting-auto-picks-recommended/mutation-TEST-7306.txt | — | |
| Spec-AC-08 | WHEN the ledger holds an `autonomy_decision` for the focus ref THEN `ride-status.mjs` SHALL print a line starting `auto-picked: review_round_cap ->` and its `--json` SHALL list it under `decisions.auto_picked`; with none, the text output SHALL have the same six lines as before; `autonomy.mjs list --ref` SHALL print one line per decision. | done | docs/ai/tdd/autonomy-setting-auto-picks-recommended/red-TEST-7307.log, docs/ai/tdd/autonomy-setting-auto-picks-recommended/green-TEST-7307.log, docs/ai/tdd/spec-autonomy-setting-auto-picks-recommended/mutation-TEST-7307.txt | — | |
| Spec-AC-09 | WHEN the scope lands THEN SKILL_LOOP SHALL name `autonomy_high_split` and SKILL_HITL ROUND-CAP SPLIT; `.aai/system/PROFILES.yaml` SHALL classify `.aai/scripts/autonomy.mjs`; the prompt-diet suite (TEST-012) and the hygiene pack SHALL pass with the new ledger entries, suite-map row and suite-weights row. | done | docs/ai/tdd/autonomy-setting-auto-picks-recommended/red-TEST-7308.log, docs/ai/tdd/autonomy-setting-auto-picks-recommended/green-TEST-7308.log, docs/ai/tdd/spec-autonomy-setting-auto-picks-recommended/mutation-TEST-7308.txt | — | |

## Implementation plan

`project-config.mjs`: scalar parsing for the two keys, `autonomySettings`, `ROUND_BUDGET_DEFAULT`. `round-budget.mjs`: base parameters, `configuredBase(root)`, the `resetGate` default, NOTE printing in `status`. `orchestration-dispatch.mjs`: base and autonomy in the snapshot, the ledger check, the high branch of `roundCapStop`. New `autonomy.mjs`. `ride-status.mjs`: the auto-picked view and line. The four prompts, PROFILES, the suite, the ledgers.

Seams crossed by tests: the config file written by the owner to three readers (dispatch, `round-budget.mjs status`, `state.mjs reset-block` through `resetGate`) in one fixture root (TEST-7301); the dispatch command string to the real `autonomy.mjs` and the real ledger, then back into dispatch (TEST-7302); `autonomy.mjs` to the real `state.mjs` STATE writer (TEST-7303); the ledger line written by `autonomy.mjs` to `ride-status.mjs` (TEST-7307).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-7300 | Spec-AC-01 | integration | tests/skills/test-aai-autonomy.sh | `bash tests/skills/test-aai-autonomy.sh test_7300_standard_is_unchanged`: rule 10 and 12 fixtures at two resets with no config, `autonomy: standard`, and `autonomy: standard` plus `round_budget: 2`; cmp of the three outputs, the `2/2` HITL command, `rounds: 2/2`. The test also asserts `autonomy.mjs status` prints `autonomy: standard round_budget: 2` and that the `autonomy: standard` config parses without error. RED pre-change: the script is absent and the reader calls `autonomy:` an unknown section. | sed:s/export const ROUND_BUDGET_DEFAULT = 2;/export const ROUND_BUDGET_DEFAULT = 3;/ in .aai/scripts/lib/project-config.mjs moves the default cap | green |
| TEST-7301 | Spec-AC-02 | integration | tests/skills/test-aai-autonomy.sh | `bash tests/skills/test-aai-autonomy.sh test_7301_round_budget_sets_the_cap`: `round_budget: 4` in a fixture root; status `0/4` and `0/5`; dispatch at three and four resets; `state.mjs reset-block` with the STATE in `<root>/docs/ai/` at three and four. RED pre-change: cap 2. | sed:s/const base = settings.round_budget;/const base = ROUND_CAP_BASE;/ in .aai/scripts/round-budget.mjs ignores the configured base | green |
| TEST-7302 | Spec-AC-03 | integration | tests/skills/test-aai-autonomy.sh | `bash tests/skills/test-aai-autonomy.sh test_7302_high_auto_splits_at_cap`: `autonomy: high`, two resets; dispatch reasons and command; run the command from the fixture root; ledger line fields; the second dispatch returns `set-human-input`; a second decide appends nothing. RED pre-change. | sed:s/rb.autonomy === 'high' && !rb.auto_split_logged/false/ in .aai/scripts/orchestration-dispatch.mjs never auto-splits | green |
| TEST-7303 | Spec-AC-04 | integration | tests/skills/test-aai-autonomy.sh | `bash tests/skills/test-aai-autonomy.sh test_7303_l3_worktree_records_recommendation`: fixture STATE; `recommended`, `optional`, `required`, and `standard`. RED pre-change. | sed:s/recommended: 'worktree'/recommended: 'inline'/ in .aai/scripts/autonomy.mjs records the wrong decision | green |
| TEST-7304 | Spec-AC-05 | integration | tests/skills/test-aai-autonomy.sh | `bash tests/skills/test-aai-autonomy.sh test_7304_intake_optional_and_prompt_wiring`: the intake_optional ledger line and the SKILL_INTAKE and SKILL_SHIP pins. RED pre-change. | sed:s/--stop intake_optional/--stop intake_questions/ in .aai/SKILL_INTAKE.prompt.md breaks the wiring | green |
| TEST-7305 | Spec-AC-06 | integration | tests/skills/test-aai-autonomy.sh | `bash tests/skills/test-aai-autonomy.sh test_7305_merge_release_stay_human`: four refused stops, exit 2, empty ledger; the ten files contain no `autonomy`. RED pre-change: the script is absent. | sed:s/'review_round_cap', 'l3_worktree', 'intake_optional'/'review_round_cap', 'l3_worktree', 'intake_optional', 'merge'/ in .aai/scripts/autonomy.mjs admits a merge stop | green |
| TEST-7306 | Spec-AC-07 | integration | tests/skills/test-aai-autonomy.sh | `bash tests/skills/test-aai-autonomy.sh test_7306_invalid_values_fall_back`: five invalid configs; defaults, exactly one NOTE naming the key, malformed status. RED pre-change. | sed:s/!AUTONOMY_VALUES.includes\(v\)/false/ in .aai/scripts/lib/project-config.mjs accepts an unknown word | green |
| TEST-7307 | Spec-AC-08 | integration | tests/skills/test-aai-autonomy.sh | `bash tests/skills/test-aai-autonomy.sh test_7307_ride_status_lists_auto_picks`: fixture root with STATE and a ledger written by `decide`; text and `--json`; without a decision the text has six lines; `list --ref`. RED pre-change. | sed:s/if \(v.decisions.auto_picked.length > 0\)/if (false)/ in .aai/scripts/ride-status.mjs hides the decisions | green |
| TEST-7308 | Spec-AC-09 | inspection | tests/skills/test-aai-autonomy.sh | `bash tests/skills/test-aai-autonomy.sh test_7308_loop_hitl_profiles_wiring`: SKILL_LOOP names `autonomy_high_split`, SKILL_HITL has ROUND-CAP SPLIT naming `spec-amend.mjs add` and `--signoff none`, PROFILES lists `.aai/scripts/autonomy.mjs`; the prompt-diet and hygiene suites run in the selected sweep. RED pre-change. | sed:s/autonomy_high_split/autonomy_split/ in .aai/SKILL_LOOP.prompt.md breaks the relay | green |

Representative inputs and why they suffice: `round_budget` is checked on both sides of each bound (0 and 11 invalid, 1..10 valid via 4 and 2) plus a non-integer and a word; the autonomy word set is closed, so one unknown word stands for all. The worktree mapping has four inputs and each is exercised except `not_needed`, which shares `optional`'s branch. Idempotency is checked at one cap; the key is `<used>/<cap>`, so a raised cap is a new key by construction.

Residual risk: (1) The split itself (filing the intake, amending the spec) is prompt-driven and not executable; TEST-7308 pins the text and TEST-7302 pins the deterministic half. (2) An auto-picked split can file an intake the owner would not have wanted; the ledger line, the printed line and the ride-status line make it reviewable. (3) `resetGate` derives the project root from the EVENTS path; a STATE file outside `docs/ai/` (only tests use one) gets the default base.

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree; logs under `docs/ai/tdd/autonomy-setting-auto-picks-recommended/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-autonomy --skill aai-round-budget --skill aai-project-config --skill aai-orchestration-dispatch --skill aai-ride-status --skill aai-prompt-diet --skill aai-hygiene-pack` passes.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/autonomy-setting-auto-picks-recommended/`, one mutation record per Test Plan row, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.

## Amendment (five-old-follow-ups)

Additive, post-freeze (2026-12-30), not signed. D4 says that the worktree
stop records the recommended option. A recorded `worktree` decision is now not replaced
by `inline`: `decide` prints `KEPT` and exits 0 when the decision names this ride, or
names none and its path is this checkout. When it names none and its path is elsewhere,
nothing is picked (exit 3).
