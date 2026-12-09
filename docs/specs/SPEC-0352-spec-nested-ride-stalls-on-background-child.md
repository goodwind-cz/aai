---
id: spec-nested-ride-stalls-on-background-child
type: spec
number: 352
status: done
mutation_gate: v1
frozen_sha256: bed91b9ff7cce2d1343ab082d23f85009d7a1485bfd19163014edb288e7950b4
ceremony_level: 2
links:
  requirement: nested-ride-stalls-on-background-child
  intake: docs/issues/ISSUE-0142-nested-ride-stalls-on-background-child.md
  rfc: null
  pr: []
  commits: []
---

# A dispatched ride waits for its own children in the foreground

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0142-nested-ride-stalls-on-background-child.md` (rides for GitHub issues #635 and #636 stalled for about 8 hours on 2026-12-09).
- Rules changed: `.aai/SKILL_SHIP.prompt.md` STRICT RULES, END-OF-TURN INVARIANT (e); `.aai/ROLE_COMMON.md` OPERATOR INTERACTION ("in-flight dispatch still end the turn").
- Canonical home of the new rule: `.aai/SUBAGENT_PROTOCOL.md`, new section `## Nested dispatch`.
- Other prompts checked: `.aai/SKILL_LOOP.prompt.md` step 4 is the dispatch site a ride uses (pointer added); `.aai/SKILL_ISSUES.prompt.md` step 5 is a ride fan-out coordinator (pointer added); `.aai/ORCHESTRATION_PARALLEL.prompt.md` and `.aai/ORCHESTRATION.prompt.md` carry no end-of-turn exception for an in-flight dispatch (no edit; ORCHESTRATION keeps its 40-line cap untouched).
- Existing pins kept: `tests/skills/test-aai-downstream-autopilot.sh` TEST-4137 (`(e) waiting for an in-flight`, `never re-dispatch it`, `has not returned is not a park` stay single-line literals).
- Technology contract: `docs/TECHNOLOGY.md`.
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds no open item on nested dispatch, background children or stalled rides.

## Implementation strategy

- Strategy: tdd
- Rationale: the defect is prompt text, and the intake requires a corpus test that is RED on the current text and GREEN after the fix. The scanner test is written first and observed failing on the pre-change tree (the SKILL_SHIP and ROLE_COMMON exceptions carry no top-level qualifier), then the text is changed. Guard rows prove bite through recorded mutations. No intake-sourced strategy choice exists in STATE.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in the dedicated worktree `fix/nested-dispatch-wait` at `/Users/ales/Projects/aai-worktrees/nested-dispatch-wait`.
- User decision: undecided
- Base ref: main
- Inline review scope: `.aai/SUBAGENT_PROTOCOL.md`, `.aai/SKILL_SHIP.prompt.md`, `.aai/ROLE_COMMON.md`, `.aai/SKILL_LOOP.prompt.md`, `.aai/SKILL_ISSUES.prompt.md`, `tests/skills/test-aai-downstream-autopilot.sh`, `tests/skills/suite-map.yaml`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/test-aai-suite-reuse.sh`, `tests/skills/test-aai-retired-loop-runner.sh`, `tests/skills/test-aai-merge-cleanup.sh`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3`, but the change alters ride behavior every consumer project receives, so the full pipeline applies.

## Scope

1. `.aai/SUBAGENT_PROTOCOL.md` gains one section `## Nested dispatch`, placed after `## When to decompose`. It states, in harness-neutral words:
   - An agent that is itself a dispatched subagent dispatches its child roles in the foreground: it waits for each child's result block in the same turn, and it never ends its turn while a child or a sweep it started is still running, because nothing resumes it when the child completes.
   - Only the top-level session may end its turn waiting on an in-flight dispatch; its harness wakes it when the child completes.
   - A coordinator that receives "finished" from a ride with no PR URL, no HITL block and no refusal treats the ride as stalled: it reads the ride's worktree STATE (`node .aai/scripts/ride-status.mjs` run in that worktree), reports it, then resumes the ride.
   The section names no harness tool, flag or parameter.
2. `.aai/SKILL_SHIP.prompt.md` exception (e) is limited to the top-level session and points to `SUBAGENT_PROTOCOL.md "Nested dispatch"` for a ride that is itself a dispatched agent.
3. `.aai/ROLE_COMMON.md` limits the in-flight-dispatch turn end to the top-level session with the same pointer.
4. `.aai/SKILL_LOOP.prompt.md` step 4 "Preferred: spawn a role subagent" and `.aai/SKILL_ISSUES.prompt.md` step 5 each carry the same pointer.
5. `tests/skills/suite-map.yaml` row `aai-downstream-autopilot` gains globs for `.aai/SUBAGENT_PROTOCOL.md`, `.aai/SKILL_LOOP.prompt.md` and `.aai/SKILL_ISSUES.prompt.md`.
6. Companion obligations: the prompt-corpus growth (SKILL_SHIP, SKILL_LOOP, SKILL_ISSUES, ROLE_COMMON) gets one `JUSTIFIED_ADDITIONS` entry with ref `nested-ride-stalls-on-background-child` in `tests/skills/lib/prompt-diet-ledger.sh`, the TEST-012 pin in `tests/skills/test-aai-prompt-diet.sh` is bumped by the same bytes (comment line plus `want_growth`), and TEST-3278 in `tests/skills/test-aai-suite-reuse.sh` gets a dated credit comment and term for the `.aai/*.prompt.md` share (ROLE_COMMON is outside that glob). No new `.aai/**` file, so no PROFILES entry. SUBAGENT_PROTOCOL.md is outside both byte globs.
   Amendment (implementation, additive): four other budget pins measure the same files and get a matching exclusion or credit, each equal to this ride's measured delta: `tests/skills/test-aai-prompt-diet.sh` ride-state-handoff TEST-013 (SKILL_SHIP +139 B excluded), TEST-2824 and TEST-4134 (ROLE_COMMON +81 B credited outside the glob), `tests/skills/test-aai-merge-cleanup.sh` TEST-2923 (the same +81 B ROLE_COMMON credit; added after validation round 1, finding F-1), and `tests/skills/test-aai-retired-loop-runner.sh` TEST-3410 (SKILL_LOOP baseline +116 B).
7. `CHANGELOG.md` gets one entry under its own heading `## [unreleased] — fix: a ride dispatched as a subagent waits for its own children in the foreground`.

Out of scope: any script or harness hook that detects a stalled ride automatically; the Codex Stop hook text in ROLE_COMMON (it already requires all dispatched work to return); ORCHESTRATION and ORCHESTRATION_PARALLEL (no equivalent exception).

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Expected behavior bullet 2 (exception only at top level) and Verification bullet 1 | Spec-AC-01 | `bash tests/skills/test-aai-downstream-autopilot.sh test_5470_in_flight_exception_top_level_only` | Exit 0; the scanner finds at least three end-of-turn units naming an in-flight dispatch across `.aai/*.md` and `.aai/system/*.md`, each saying `top-level session`, and it flags a planted unit without that phrase. RED log on the pre-change tree names SKILL_SHIP and ROLE_COMMON. |
| Expected behavior bullets 1 and 3 and Verification bullet 2 | Spec-AC-02 | `bash tests/skills/test-aai-downstream-autopilot.sh test_5471_protocol_nested_dispatch_rule` | Exit 0; the `## Nested dispatch` section of SUBAGENT_PROTOCOL holds the foreground rule, the top-level exception and the stalled-ride rule, and no harness tool name. RED on the pre-change tree (section absent). |
| Expected behavior bullet 4 (one canonical rule, referenced) | Spec-AC-03 | `bash tests/skills/test-aai-downstream-autopilot.sh test_5472_nested_dispatch_pointers` | Exit 0; SKILL_SHIP, ROLE_COMMON, SKILL_LOOP and SKILL_ISSUES each carry `SUBAGENT_PROTOCOL.md "Nested dispatch"`, and `select-suites.mjs` selects `aai-downstream-autopilot` for a diff of SUBAGENT_PROTOCOL.md alone. |
| Verification bullet 4 (governance stays green) | Spec-AC-04 | `bash tests/skills/test-aai-prompt-diet.sh` and `bash tests/skills/test-aai-suite-reuse.sh test_3278_canon_wording` | Both exit 0 with the new ledger entry, the bumped TEST-012 pin and the dated TEST-3278 credit. |
| Consumer-visible change recorded | Spec-AC-05 | `bash tests/skills/test-aai-downstream-autopilot.sh test_5473_changelog_entry` | Exit 0; `CHANGELOG.md` holds exactly one line equal to the heading in Scope item 7, under `[unreleased]` or, after a release rollup, under its dated `[vYYYY.MM.DD]` section. |
| Existing invariant unchanged | Spec-AC-06 | `bash tests/skills/test-aai-downstream-autopilot.sh` | Whole suite exits 0, including TEST-4137's literal pins. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN any paragraph or list item of `.aai/*.md` or `.aai/system/*.md` names an in-flight dispatch as a reason to end the turn, that same unit SHALL say `top-level session`; the scanner SHALL find at least three such units and SHALL flag a planted unit that lacks the phrase. | done | docs/ai/tdd/nested-ride-stalls-on-background-child/red-TEST-5470-20261209T123822Z.log, docs/ai/tdd/nested-ride-stalls-on-background-child/green-20261209T134208Z.log, docs/ai/tdd/spec-nested-ride-stalls-on-background-child/mutation-TEST-5470.txt | — | RED first on the pre-change tree. |
| Spec-AC-02 | `.aai/SUBAGENT_PROTOCOL.md` SHALL hold a `## Nested dispatch` section stating that a dispatched agent dispatches child roles in the foreground, waits for the result block in the same turn, never ends its turn while a child or a sweep it started is running, that only the top-level session may end its turn on an in-flight dispatch, and that a coordinator treats a ride finished without a PR URL, a HITL block or a refusal as stalled, reads its worktree STATE, reports and resumes it; the section SHALL name no harness tool or flag. | done | docs/ai/tdd/nested-ride-stalls-on-background-child/red-TEST-5471-20261209T123822Z.log, docs/ai/tdd/nested-ride-stalls-on-background-child/green-20261209T134208Z.log, docs/ai/tdd/spec-nested-ride-stalls-on-background-child/mutation-TEST-5471.txt | — | Harness-neutral wording. |
| Spec-AC-03 | SKILL_SHIP, ROLE_COMMON, SKILL_LOOP and SKILL_ISSUES SHALL each reference `SUBAGENT_PROTOCOL.md "Nested dispatch"`, and a SUBAGENT_PROTOCOL.md diff SHALL select the `aai-downstream-autopilot` suite. | done | docs/ai/tdd/nested-ride-stalls-on-background-child/red-TEST-5472-20261209T123822Z.log, docs/ai/tdd/nested-ride-stalls-on-background-child/green-20261209T134208Z.log, docs/ai/tdd/spec-nested-ride-stalls-on-background-child/mutation-TEST-5472.txt | — | Seam: suite-map to select-suites. |
| Spec-AC-04 | The prompt-diet suite and TEST-3278 SHALL exit 0 with a ledger entry for this ref, a bumped TEST-012 pin and a dated TEST-3278 credit, each equal to the measured growth. | done | docs/ai/tdd/nested-ride-stalls-on-background-child/green-20261209T134208Z.log, docs/ai/tdd/spec-nested-ride-stalls-on-background-child/mutation-TEST-012.txt, docs/ai/tdd/spec-nested-ride-stalls-on-background-child/mutation-TEST-3278.txt | — | Credits 1:1. |
| Spec-AC-05 | `CHANGELOG.md` SHALL contain exactly one line `## [unreleased] — fix: a ride dispatched as a subagent waits for its own children in the foreground`, or after a release rollup the same title under its dated `## [vYYYY.MM.DD]` heading. | done | docs/ai/tdd/nested-ride-stalls-on-background-child/red-TEST-5473-20261209T123822Z.log, docs/ai/tdd/nested-ride-stalls-on-background-child/green-20261209T134208Z.log, docs/ai/tdd/spec-nested-ride-stalls-on-background-child/mutation-TEST-5473.txt | — | |
| Spec-AC-06 | The whole `tests/skills/test-aai-downstream-autopilot.sh` suite SHALL exit 0, including the TEST-4137 literal pins. | done | docs/ai/tdd/nested-ride-stalls-on-background-child/green-20261209T134208Z.log, docs/ai/tdd/spec-nested-ride-stalls-on-background-child/mutation-TEST-4137.txt | — | Regression row. |

## Implementation plan

Components: four prompt edits plus one new protocol section, one test suite, the suite map, two governance test files, the ledger and the changelog.

Binding text fragments (the Test Plan mutations match them verbatim):
- SKILL_SHIP exception (e) reads `(e) waiting for an in-flight` then, on the following line, `dispatch to return, in the top-level session only (its`.
- ROLE_COMMON carries the sentence fragment `the last only in the top-level session`.
- SUBAGENT_PROTOCOL `## Nested dispatch` carries `dispatches its child roles in the foreground`.
- SKILL_LOOP carries `SUBAGENT_PROTOCOL.md "Nested dispatch"` exactly once.
- The ledger entry starts `"<bytes> nested-ride-stalls-on-background-child `.
- The TEST-3278 credit term is the last term of the `was=$((was + ...))` sum, after `+ 769`.

Scanner design (TEST-5470): split each corpus file into units: a unit starts at a blank line or at a line whose first non-space characters are a list marker (`-`, `*`, or digits followed by `.` or `)`), and continuation lines join the current unit with single spaces. A unit is an end-of-turn exception when it matches `in-flight[[:space:]]+dispatch` and also `turn` (case-insensitive). Each such unit must contain `top-level session`. The function reports every offending file, asserts at least three exception units in the live corpus, and runs the same scanner over a planted fixture file (one exception unit without the phrase) to prove it flags. Implement the scanner as one awk program called through a shell function, so the planted fixture and the live corpus share one code path.

TEST-5471 extracts the section from `## Nested dispatch` to the next `## ` heading and checks, joined to one line: `foreground`, `same turn`, `never ends its turn`, `a child or a sweep`, `top-level session`, `stalled`, `PR URL`, `HITL block`, `refusal`, `STATE`, `resumes`; and the absence of `run_in_background`, `spawn_agent`, `SendMessage`, `Agent tool`, `Task tool`.

TEST-5472 greps each of the four prompt files for the pointer, then runs `select-suites.mjs --files-from` with `.aai/SUBAGENT_PROTOCOL.md` alone and expects `SELECTED aai-downstream-autopilot`.

Edge cases decided here:
- A unit that mentions an in-flight dispatch without a turn end (for example SKILL_PR's "in-flight files") does not match: the regex needs `dispatch`, and `turn` is also required.
- The SUBAGENT_PROTOCOL section itself names the exception and carries `top-level session`, so it counts as one of the three live units.
- Line wraps: units are joined before matching, so a phrase wrapped across lines still matches.

Seams:
- Prompt text (producer) to the agent that reads it (consumer): no automated test can run a nested harness; covered by text assertions, recorded as residual risk.
- `tests/skills/suite-map.yaml` (producer) to `select-suites.mjs` (consumer): TEST-5472 drives the real selector.
- Prompt bytes (producer) to the TEST-010/TEST-012/TEST-3278 budgets (consumers): TEST-012 and TEST-3278 run unchanged over the real corpus.

## Test Plan

Every row names a directly executable command. Run suites with `env -u AAI_ROLE`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-5470 | Spec-AC-01 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh test_5470_in_flight_exception_top_level_only`; live corpus scan plus planted negative fixture. RED on the pre-change tree: SKILL_SHIP and ROLE_COMMON flagged. | sed:s/the last only in the top-level session/the last always/ in .aai/ROLE_COMMON.md drops the qualifier from one exception unit | green |
| TEST-5471 | Spec-AC-02 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh test_5471_protocol_nested_dispatch_rule`; section present with every required phrase and no harness tool names. RED on the pre-change tree: no section. | sed:s/dispatches its child roles in the foreground/dispatches its child roles in the background/ in .aai/SUBAGENT_PROTOCOL.md removes the foreground rule | green |
| TEST-5472 | Spec-AC-03 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh test_5472_nested_dispatch_pointers`; four pointers and the real suite selector. | sed:s/SUBAGENT_PROTOCOL\.md "Nested dispatch"/SUBAGENT_PROTOCOL.md/ in .aai/SKILL_LOOP.prompt.md removes the loop pointer | green |
| TEST-012 | Spec-AC-04 | integration | tests/skills/test-aai-prompt-diet.sh | `bash tests/skills/test-aai-prompt-diet.sh`; ledger entry, pin and headroom agree with the measured corpus. | sed:s/"([0-9]+) nested-ride-stalls-on-background-child/"0 nested-ride-stalls-on-background-child/ in tests/skills/lib/prompt-diet-ledger.sh zeroes the credit | green |
| TEST-3278 | Spec-AC-04 | integration | tests/skills/test-aai-suite-reuse.sh | `bash tests/skills/test-aai-suite-reuse.sh test_3278_canon_wording`; the prompt glob stays within baseline plus credits. | sed:s/ \+ 769 \+ [0-9]+\)\)/ + 769))/ in tests/skills/test-aai-suite-reuse.sh drops this ride's credit | green |
| TEST-5473 | Spec-AC-05 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh test_5473_changelog_entry`; exactly one matching heading line, unreleased or dated (survives the release rollup rehearsal). | sed:s/waits for its own children in the foreground/waits for its children/ in CHANGELOG.md breaks the heading | green |
| TEST-4137 | Spec-AC-06 | integration | tests/skills/test-aai-downstream-autopilot.sh | `bash tests/skills/test-aai-downstream-autopilot.sh`; whole suite including the TEST-4137 literal pins. | sed:s/has not returned is not a park/has not returned is a park/ in .aai/SKILL_SHIP.prompt.md breaks a TEST-4137 pin | green |

Coverage reasoning: one representative per class: a live exception missing the qualifier (two today), a planted one (scanner bite), a missing canonical rule, a missing pointer, a governance budget drift, a changelog heading. The harmful outcome is a silent stall, which only the end-of-turn wording can cause, so TEST-5470 is the primary guard.

Residual risks:
- No test runs a real nested harness; whether a given harness resumes a background parent is outside the repo. The rule is written so it is correct whether or not it does.
- The scanner relies on the words `in-flight` and `dispatch`; a future exception phrased differently ("while a child runs") would escape it. TEST-5471 and the pointers keep the canonical rule visible.
- The parallel ride for #637 also edits the TEST-3278 credit sum; the second to merge rebases its term.

## Verification

- RED: on the pre-change tree, `env -u AAI_ROLE bash tests/skills/test-aai-downstream-autopilot.sh test_5470_in_flight_exception_top_level_only` and `... test_5471_protocol_nested_dispatch_rule` exit nonzero; logs under `docs/ai/tdd/nested-ride-stalls-on-background-child/`.
- GREEN: every Test Plan command exits 0.
- Mutation: one `node .aai/scripts/mutation-run.mjs` record per Test Plan row with verdict RED; `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- Spec: `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- PASS criteria: all TEST rows green with RED or mutation evidence, all Spec-AC rows in a terminal status with evidence.

## Evidence contract

- Implementation: RED logs for TEST-5470 and TEST-5471, GREEN logs for all rows under `docs/ai/tdd/nested-ride-stalls-on-background-child/`, mutation records under `docs/ai/tdd/spec-nested-ride-stalls-on-background-child/`, the measured byte deltas, and reconciled AC Status and Test Plan tables.
- Validation: independent re-run of each command; an independent read that the new rule is harness-neutral and that exception (e) still holds for the top-level session; one `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.
- Review: AC walk over the inline review scope; confirm the wording is minimal, the TEST-4137 pins stay single-line and no other prompt keeps an unqualified in-flight-dispatch exception.

### Evidence by strategy

| Strategy | Evidence this spec may demand |
|----------|-------------------------------|
| tdd | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the verification above; guard rows prove bite through mutation records |
