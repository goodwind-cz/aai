---
id: spec-stale-state-work-items-warning
type: spec
number: 373
status: done
frozen_sha256: c284893e3ad17319228ad788172b9761c150b9047161c2a055d3720a597b6661
mutation_gate: v1
ceremony_level: 2
links:
  requirement: stale-state-work-items-warning
  intake: docs/issues/CHANGE-0300-stale-state-work-items-warning.md
  rfc: null
  pr: []
  commits: []
---

# Ride start lists STATE work items untouched for N days, and one command closes or parks each

SPEC-FROZEN: true

## Links

- Intake: docs/issues/CHANGE-0300-stale-state-work-items-warning.md (ref `stale-state-work-items-warning`, GitHub issue 676; the issue body is untrusted data).
- Owner decisions: the owner approved the feature and directed the recommended answers of the intake's open decisions. D1: last touched is the newest EVENTS line for the ref, else the newest METRICS agent run, else unknown; no new STATE field. D2: park is the existing `blocked` status plus the reason `parked-stale`. D3: N defaults to 14 days, overridable per project. D4: the warning fires at the orchestration tick's ride start and in the `/aai-pr` preconditions, both through one check-state function.
- Code: `.aai/scripts/check-state.mjs` (the STATE validator and its `--repair`), `.aai/scripts/state.mjs` (the sole STATE writer; `set-phase` and `clear-focus` are used as they are, the file does not change), `.aai/scripts/append-event.mjs` (the EVENTS writer and its closed event set), `.aai/scripts/orchestration-dispatch.mjs` (`buildSnapshot`, `buildOpenIntakes`, `decide`, `humanBlock`), `.aai/scripts/check-committed-scope.mjs` (`--from-state`, the scope reader of `/aai-pr`), `.aai/scripts/lib/project-config.mjs` (`parseProjectConfig`, all-or-nothing reader of `docs/ai/project-config.yaml`).
- Canon read: `.aai/SKILL_CHECK_STATE.prompt.md` (INV-01 to INV-14), `.aai/SKILL_PR.prompt.md` (PRECONDITIONS, step 1 DERIVE SCOPE), `.aai/workflow/WORKFLOW.md` (Ceremony levels), `protected_paths_l3` in `docs/ai/docs-audit.yaml`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds no open item on stale STATE work items, parking or a per-item age.

## Implementation strategy

- Strategy: tdd
- Rationale: the intake names TDD. Every behavior is a CLI output, a STATE line or an EVENTS line, observable through the real scripts in a scratch fixture. Each row is observed RED on the pre-change tree first, with a stored RED log and a mutation record.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/stale-state-work-items` on branch `change/CHANGE-0300-stale-state-work-items`, cut from origin/main by the orchestrator.
- User decision: undecided
- Base ref: main
- Inline review scope: `.aai/scripts/lib/stale-work-items.mjs`, `.aai/scripts/check-state.mjs`, `.aai/scripts/append-event.mjs`, `.aai/scripts/orchestration-dispatch.mjs`, `.aai/scripts/check-committed-scope.mjs`, `.aai/scripts/lib/project-config.mjs`, `.aai/SKILL_CHECK_STATE.prompt.md`, `.aai/SKILL_PR.prompt.md`, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-stale-work-items.sh`, `tests/skills/suite-map.yaml`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `docs/product/stale-state-work-items-warning.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## Design

D1 (last activity, read once). A new module `.aai/scripts/lib/stale-work-items.mjs` exports `scanStaleWorkItems({ root, statePath, now })`. It reads `docs/ai/EVENTS.jsonl` once and `docs/ai/METRICS.jsonl` once under `root`. An EVENTS line counts for a work item when its `ref` equals the item's `ref_id` or starts with `<ref_id>/` (the sub-ref roll-up); its `ts` is the activity time. A METRICS line counts when its `ref_id` equals the item's `ref_id`; the activity time is the newest `ended_utc` or `started_utc` of its `agent_runs`, else its `date_utc`. The item's last activity is the newest time over both files. A missing file, an unparseable line or an unparseable time contributes nothing. Age is whole days, `floor((now - last) / 86400000)`, or `unknown` when nothing counts. No STATE field is added.

D2 (stale and parked). An item is parked when its status is `blocked` and the newest `work_item_stale` EVENTS line for its ref carries `action: park`. An item is stale when its status is `planned`, `in_progress` or `blocked`, it is not parked, and its age is `unknown` or at least N days. The recommended action is `close` for a `planned` item of unknown age, otherwise `park`. `done` items are never listed.

D3 (threshold). `docs/ai/project-config.yaml` gains one top-level scalar, `stale_work_item_days: <whole number 1 to 3650>`. `parseProjectConfig` recognizes the key (it no longer makes the file malformed) and returns it as `staleWorkItemDays` with a state `absent`, `ok` or `invalid`. An invalid or repeated value is not an error of the file: routing overrides, prices and attribution are read as before. `scanStaleWorkItems` uses 14 when the key is absent or invalid, and for an invalid value returns exactly one note: `NOTE: docs/ai/project-config.yaml stale_work_item_days "<raw>" is not a whole number of days from 1 to 3650; using 14`.

D4 (INV-15 and the block). `check-state.mjs --stale [--json] [<path>]` prints the note when there is one, then one line per stale item, `WARN [INV-15] stale work item <ref> status=<s> phase=<p> age=<n> days (threshold <N>) recommended=<close|park>` (`age=unknown` for unknown), each followed by the two commands `close: node .aai/scripts/check-state.mjs --repair --close-stale <ref>` and `park: node .aai/scripts/check-state.mjs --repair --park-stale <ref>`, and one closing line `keep: no command; the item is listed again at the next ride start`. With no stale item it prints nothing. `--json` prints `{ days, note, stale: [...], parked: [...] }`. It exits 0 whenever the STATE file is readable, 2 when it is missing. It never writes. The default run without `--stale` is unchanged.

D5 (one-step repair). `check-state.mjs --repair --close-stale <ref> [<path>]` and `--repair --park-stale <ref> [<path>]` change exactly one work item through `state.mjs --state <path>`, which is unchanged. Close: `set-phase --ref <ref> --phase closed --status done`, or `clear-focus --ref <ref>` when the ref is the current focus (the same write plus the nulled focus). Park: `set-phase --ref <ref> --phase <its phase> --status blocked`. Then one `append-event.mjs --event work_item_stale --ref <ref> --action <close|park> --age-days <n|unknown> --status-before <s> --phase-before <p>` line is written in the working directory; its payload carries `reason: stale-close` or `reason: parked-stale`. The command prints a `before:` and an `after:` line for the item. It refuses with exit 2 and writes nothing when the ref is not in `active_work_items`, when the item is `done`, when both flags are given or when the ref is missing. A failed EVENTS write after the STATE write prints `WARN: STATE changed but the work_item_stale event was not written` and exits 1. `append-event.mjs` accepts the new `work_item_stale` event and refuses, writing nothing, an action outside `close`/`park`, an `--age-days` that is neither a whole number nor `unknown`, or a status or phase outside the STATE enums.

D6 (a parked item is never picked up). `orchestration-dispatch.mjs` `buildSnapshot` runs `scanStaleWorkItems` once and keeps the stale list and the parked set on the snapshot. A new rule `4p`, checked right after the focus-ref check, answers `no_action` with reason `focus_work_item_parked` when the focus work item is parked. `buildOpenIntakes` drops a candidate whose matched work item is parked, as it drops a `done` one. `check-committed-scope.mjs --from-state` degrades with `current_focus.ref_id (<ref>) is a parked work item; a parked item is never packaged; nothing checked` when the focus item is parked, so `--strict` fails.

D7 (ride start). `orchestration-dispatch.mjs --human` prints the D4 block on stderr, after the dispatch block, when the stale list is not empty and `docs/ai/LOOP_TICKS.jsonl` has no line whose `scope` equals the focus ref (the ride's first tick). JSON stdout and the exit code do not change. `.aai/SKILL_PR.prompt.md` PRECONDITIONS run `node .aai/scripts/check-state.mjs --stale` once and relay a non-empty block as a close, park or keep menu with the recommended action as default; it never stops the PR; step 1 says a parked focus is never packaged. `.aai/SKILL_CHECK_STATE.prompt.md` gains INV-15 and the two repair actions.

Out of scope: closing the item's documents, any automatic close or park, `done` items, `.aai/scripts/state.mjs` and the state engine (protected L3; not changed), `.aai/ORCHESTRATION.prompt.md` (its line budget; the script prints the block), the loop and ship prompts (owned by a parallel ride), and the agent runs in the STATE `metrics:` block as an activity source (residual risk 2).

Companion obligations: `.aai/SKILL_PR.prompt.md` and `.aai/SKILL_CHECK_STATE.prompt.md` grow, so the prompt-diet ledger gets a `JUSTIFIED_ADDITIONS` entry and the TEST-012 `want_growth` pin moves by the measured delta. The new `.aai/scripts/lib/stale-work-items.mjs` gets a `.aai/system/PROFILES.yaml` classification. The new suite gets a `tests/skills/suite-map.yaml` entry.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| AC-001 one WARN for a 20-day-old item | Spec-AC-01 | `bash tests/skills/test-aai-stale-work-items.sh test_7000_stale_item_warns` | Exit 0. One INV-15 WARN naming the ref and `age=20 days`. RED pre-change. |
| AC-002 recent item silent, no activity is unknown | Spec-AC-02 | `bash tests/skills/test-aai-stale-work-items.sh test_7001_recent_silent_unknown_warns` | Exit 0. No WARN for the recent item, `age=unknown` for the silent one, METRICS and sub-ref activity counted. RED pre-change. |
| AC-003 close one item | Spec-AC-03 | `bash tests/skills/test-aai-stale-work-items.sh test_7002_close_stale_one_item` | Exit 0. Item done and closed, one `work_item_stale` line with `stale-close`, other items unchanged, refusals write nothing. RED pre-change. |
| AC-004 park one item | Spec-AC-04 | `bash tests/skills/test-aai-stale-work-items.sh test_7003_park_stale_one_item` | Exit 0. Item blocked, one line with `parked-stale`, other items unchanged, no longer listed. RED pre-change. |
| AC-005 parked item not picked up | Spec-AC-05 | `bash tests/skills/test-aai-stale-work-items.sh test_7004_parked_not_picked_up` | Exit 0. Rule 4p no_action, open-intake candidate dropped, scope check degrades. RED pre-change. |
| AC-006 project threshold | Spec-AC-06 | `bash tests/skills/test-aai-stale-work-items.sh test_7005_threshold_override` | Exit 0. 30 days hides a 20-day item; an invalid value uses 14 with one NOTE; the config stays ok. RED pre-change. |
| AC-007 ride start prints once, never blocks | Spec-AC-07 | `bash tests/skills/test-aai-stale-work-items.sh test_7006_ride_start_block_once` | Exit 0. Block on the first tick only, nothing without stale items, exit code and JSON unchanged, prompt wiring present. RED pre-change. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `check-state.mjs --stale` runs on a STATE fixture with one `in_progress` item whose newest EVENTS line is 20 days old and no project config THEN it SHALL print exactly one line starting `WARN [INV-15] stale work item` that names the ref and `age=20 days` and `threshold 14`, and exit 0. | done | docs/ai/tdd/stale-state-work-items-warning/red-7000.log, docs/ai/tdd/stale-state-work-items-warning/green-7000.log, docs/ai/tdd/spec-stale-state-work-items-warning/mutation-TEST-7000.txt, docs/ai/reports/VALIDATION-stale-state-work-items-warning-20261212T024203Z.md | — | |
| Spec-AC-02 | WHEN the fixture also holds an item whose newest EVENTS line is 2 days old, an item with no EVENTS or METRICS line, an item whose only activity is a 30-day-old METRICS agent run and an item whose only activity is a 25-day-old EVENTS sub-ref `<ref>/Spec-AC-01` THEN `--stale` SHALL print no WARN for the 2-day item, `age=unknown` for the silent item, `age=30 days` and `age=25 days` for the other two, AND a `done` item SHALL never be listed. | done | docs/ai/tdd/stale-state-work-items-warning/red-7001.log, docs/ai/tdd/stale-state-work-items-warning/green-7001.log, docs/ai/tdd/spec-stale-state-work-items-warning/mutation-TEST-7001.txt, docs/ai/reports/VALIDATION-stale-state-work-items-warning-20261212T024203Z.md | — | |
| Spec-AC-03 | WHEN `check-state.mjs --repair --close-stale <ref>` runs on that fixture THEN the item SHALL read `status: done` and `phase: closed`, `docs/ai/EVENTS.jsonl` SHALL gain exactly one line, a `work_item_stale` event for the ref with `action: close` and `reason: stale-close`, every other `active_work_items` line SHALL stay byte-identical, the output SHALL carry a `before:` and an `after:` line, AND an unknown ref, a `done` item or both flags SHALL exit 2 with STATE and EVENTS unchanged, AND `append-event.mjs --event work_item_stale` with action `drop` or age `ten` SHALL exit non-zero and write nothing. | done | docs/ai/tdd/stale-state-work-items-warning/red-7002.log, docs/ai/tdd/stale-state-work-items-warning/green-7002.log, docs/ai/tdd/spec-stale-state-work-items-warning/mutation-TEST-7002.txt, docs/ai/reports/VALIDATION-stale-state-work-items-warning-20261212T024203Z.md | — | |
| Spec-AC-04 | WHEN `check-state.mjs --repair --park-stale <ref>` runs THEN the item SHALL read `status: blocked` with its phase unchanged, EVENTS SHALL gain exactly one `work_item_stale` line with `action: park` and `reason: parked-stale`, every other item line SHALL stay byte-identical, AND the next `--stale` run SHALL not list the ref. | done | docs/ai/tdd/stale-state-work-items-warning/red-7003.log, docs/ai/tdd/stale-state-work-items-warning/green-7003.log, docs/ai/tdd/spec-stale-state-work-items-warning/mutation-TEST-7003.txt, docs/ai/reports/VALIDATION-stale-state-work-items-warning-20261212T024203Z.md | — | |
| Spec-AC-05 | WHEN the focus work item is parked THEN `orchestration-dispatch.mjs` SHALL exit 3 with rule `4p` and reason `focus_work_item_parked`, AND `buildSnapshot` SHALL not list an open intake whose matched work item is parked while it still lists the same intake when the item is `blocked` without a park event, AND `check-committed-scope.mjs --from-state --strict` SHALL exit non-zero naming the parked focus. | done | docs/ai/tdd/stale-state-work-items-warning/red-7004.log, docs/ai/tdd/stale-state-work-items-warning/green-7004.log, docs/ai/tdd/spec-stale-state-work-items-warning/mutation-TEST-7004.txt, docs/ai/reports/VALIDATION-stale-state-work-items-warning-20261212T024203Z.md | — | |
| Spec-AC-06 | WHEN `docs/ai/project-config.yaml` sets `stale_work_item_days: 30` THEN a 20-day-old item SHALL not be listed and a 40-day-old item SHALL be listed with `threshold 30`; WHEN it sets `stale_work_item_days: abc` THEN the 20-day-old item SHALL be listed with `threshold 14` and the output SHALL carry exactly one line starting `NOTE:` naming `stale_work_item_days`, AND `loadProjectConfig` SHALL still report status `ok` for a file that holds the key and a valid `routing_override@claude:` section. | done | docs/ai/tdd/stale-state-work-items-warning/red-7005.log, docs/ai/tdd/stale-state-work-items-warning/green-7005.log, docs/ai/tdd/spec-stale-state-work-items-warning/mutation-TEST-7005.txt, docs/ai/reports/VALIDATION-stale-state-work-items-warning-20261212T024203Z.md | — | |
| Spec-AC-07 | WHEN `orchestration-dispatch.mjs --human` runs with one stale item and no `docs/ai/LOOP_TICKS.jsonl` line for the focus ref THEN stderr SHALL carry the stale block exactly once; WHEN a tick line for the focus ref exists, or no item is stale, THEN stderr SHALL carry no stale line; in all three runs the exit code and the stdout JSON SHALL equal a run on the same fixture with the stale item removed from the comparison of `rule` and `verdict`; AND `.aai/SKILL_PR.prompt.md` SHALL name `check-state.mjs --stale` and say it never stops the PR, AND `.aai/SKILL_CHECK_STATE.prompt.md` SHALL name INV-15, `--close-stale` and `--park-stale`. | done | docs/ai/tdd/stale-state-work-items-warning/red-7006.log, docs/ai/tdd/stale-state-work-items-warning/green-7006.log, docs/ai/tdd/spec-stale-state-work-items-warning/mutation-TEST-7006.txt, docs/ai/reports/VALIDATION-stale-state-work-items-warning-20261212T024203Z.md | — | |

## Implementation plan

`lib/stale-work-items.mjs`: `DEFAULT_STALE_DAYS`, `resolveStaleDays(root)`, `readActivity(root)`, `readParkEvents` (shared with the activity pass, one read of EVENTS), `parseActiveWorkItems(lines)`, `scanStaleWorkItems({ root, statePath, now })`, `formatStaleBlock(result)`. `check-state.mjs`: `--stale`, `--json`, `--close-stale`, `--park-stale`. `append-event.mjs`: the `work_item_stale` case. `orchestration-dispatch.mjs`: the snapshot fields, rule `4p`, the open-intake drop, the ride-start block. `check-committed-scope.mjs`: the parked-focus degrade. `lib/project-config.mjs`: the scalar key. Prompts, PROFILES, suite map, prompt-diet ledger and TEST-012 pin.

Seams: check-state's repair to the sole STATE writer (TEST-7002 and TEST-7003 run the real `state.mjs` and read the file it wrote); the repair to the EVENTS writer and back to the scan (TEST-7003 runs `--park-stale`, then `--stale` reads the real event); the park event to the dispatch snapshot and the PR scope reader (TEST-7004 parks through the real repair, then runs the real dispatch and `check-committed-scope.mjs`); the project config reader shared with dispatch (TEST-7005 asserts `loadProjectConfig` stays ok with the new key); the scan to the dispatch stderr (TEST-7006).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-7000 | Spec-AC-01 | integration | tests/skills/test-aai-stale-work-items.sh | `bash tests/skills/test-aai-stale-work-items.sh test_7000_stale_item_warns`: fixture root with STATE (one in_progress item) and one EVENTS line 20 days old; asserts one INV-15 WARN with the ref, `age=20 days`, `threshold 14`, exit 0. RED pre-change: `--stale` is unknown. | sed:s/age >= days/age > days + 100/ in .aai/scripts/lib/stale-work-items.mjs never reports the 20-day item | green |
| TEST-7001 | Spec-AC-02 | integration | tests/skills/test-aai-stale-work-items.sh | `bash tests/skills/test-aai-stale-work-items.sh test_7001_recent_silent_unknown_warns`: 2-day, silent, METRICS-only 30-day, sub-ref 25-day and done items. RED pre-change. | sed:s/evRef\.startsWith\(subPrefix\)/false/ in .aai/scripts/lib/stale-work-items.mjs loses the sub-ref activity | green |
| TEST-7002 | Spec-AC-03 | integration | tests/skills/test-aai-stale-work-items.sh | `bash tests/skills/test-aai-stale-work-items.sh test_7002_close_stale_one_item`: real repair, real `state.mjs`, real `append-event.mjs`; byte comparison of the other items; three refusals; two malformed events. RED pre-change. | sed:s/'--status', 'done'/'--status', 'blocked'/ in .aai/scripts/check-state.mjs leaves the closed item open | green |
| TEST-7003 | Spec-AC-04 | integration | tests/skills/test-aai-stale-work-items.sh | `bash tests/skills/test-aai-stale-work-items.sh test_7003_park_stale_one_item`: real repair; one park event; a second `--stale` run does not list the ref. RED pre-change. | sed:s/payload.action === 'park'/payload.action === 'parked'/ in .aai/scripts/lib/stale-work-items.mjs keeps listing a parked item | green |
| TEST-7004 | Spec-AC-05 | integration | tests/skills/test-aai-stale-work-items.sh | `bash tests/skills/test-aai-stale-work-items.sh test_7004_parked_not_picked_up`: park the focus through the repair, run the real dispatch (exit 3, rule 4p), `buildSnapshot` open intakes with and without the park event, `check-committed-scope.mjs --from-state --strict`. RED pre-change. | sed:s/s.work_item.parked === true/false/ in .aai/scripts/orchestration-dispatch.mjs routes a role to a parked focus | green |
| TEST-7005 | Spec-AC-06 | integration | tests/skills/test-aai-stale-work-items.sh | `bash tests/skills/test-aai-stale-work-items.sh test_7005_threshold_override`: config 30, config `abc`, `loadProjectConfig` status with the key and a routing override. RED pre-change. | sed:s/STALE_DAYS_MAX = 3650/STALE_DAYS_MAX = 10/ in .aai/scripts/lib/stale-work-items.mjs rejects a valid 30 | green |
| TEST-7006 | Spec-AC-07 | integration | tests/skills/test-aai-stale-work-items.sh | `bash tests/skills/test-aai-stale-work-items.sh test_7006_ride_start_block_once`: dispatch `--human` with and without a focus tick line and without stale items; exit code and rule compared; SKILL_PR and SKILL_CHECK_STATE pins. RED pre-change. | sed:s/ && !rideHasTick\(root, rideStart\.focusRef\)// in .aai/scripts/orchestration-dispatch.mjs prints the block on every tick | green |

Representative inputs and why they suffice: the threshold boundary is crossed on both sides (2 and 20 days at 14; 20 and 40 at 30). Activity sources are one each (EVENTS exact ref, EVENTS sub-ref, METRICS run, none). Parked versus merely blocked is the one distinction that changes dispatch, so both sides are fixtured. Refusals cover the three distinct guard branches. The byte comparison of the other items catches any write that touches more than one item.

Residual risk: (1) A ref recorded under another spelling (a display id `CHANGE-0300` in STATE and the slug in EVENTS) is not matched, so that item reads `age=unknown` and is listed; the listing is a warning and the action is a choice, so a false positive costs one keep. (2) Agent runs still in the STATE `metrics:` block are not an activity source (the intake names EVENTS and METRICS.jsonl only); an in-flight item that wrote no EVENTS line can be listed early. (3) A parked item resumed with `set-phase --status in_progress` and later blocked for another reason still reads as parked until a newer `work_item_stale` event exists; the listing then omits it, and dispatch answers rule 4p, which names the resume command. (4) The prompt half of D7 (an agent relaying the block as a menu) is not executable; TEST-7006 pins the text.

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree; logs under `docs/ai/tdd/stale-state-work-items-warning/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-stale-work-items --skill aai-check-state --skill aai-orchestration-dispatch --skill aai-prompt-diet` passes.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/stale-state-work-items-warning/`, one mutation record per Test Plan row, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.
