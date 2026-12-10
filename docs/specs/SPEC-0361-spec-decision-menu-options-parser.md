---
id: spec-decision-menu-options-parser
type: spec
number: 361
status: done
mutation_gate: v1
frozen_sha256: 0540766922762f650bc48ab9999547a795e04d0a1c87685a333ee4fd4834abe6
ceremony_level: 3
links:
  requirement: decision-menu-options-parser
  intake: docs/issues/CHANGE-0176-decision-menu-options-parser.md
  rfc: null
  pr: []
  commits: []
---

# A parked decision carries its options as a list, and the dashboard renders buttons only from that list

SPEC-FROZEN: true

## Links

- Intake: docs/issues/CHANGE-0176-decision-menu-options-parser.md (ref `decision-menu-options-parser`)
- Parent split: CHANGE-0175 `decisions-as-menus-in-dashboard` (Amendment 1, the option parser left that scope after two failed rounds)
- Owner sign-off for the L3 widening: `docs/ai/decisions.jsonl`, `hitl_decision` for ref `decision-menu-options-parser`, answer "Schvaluju L3 (Recommended)" (given in chat 2026-12-09, recorded 2026-12-10)
- Canon read: .aai/AGENTS.md (operator contract rule 2, "a question is a menu"), .aai/ORCHESTRATION_HITL.prompt.md (STATE WRITEBACK), .aai/SKILL_HITL.prompt.md (STEP 2), .aai/SKILL_SHIP.prompt.md (AUTOPILOT DEFAULTS 2, END-OF-TURN INVARIANT), .aai/SKILL_LOOP.prompt.md (STATE-WRITE NOTE), .aai/workflow/WORKFLOW.md (Ceremony levels)
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy

- Strategy: tdd
- Rationale: The core of this scope is a new contract on the L3 state writer and its one reader. Both failure directions the intake describes (fabricated options, dropped options) are data-corruption classes, and every behaviour is observable from a fixture STATE through the real CLI and the real served page. Each row is observed RED on the pre-change tree first, with a stored RED artifact and a mutation record, as the L3 surface warrants.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: Ceremony L3 (the scope edits `.aai/scripts/state.mjs`, a protected path). The main checkout runs the owner's AAI Live servers on ports 7331 and 7332 and holds another session's STATE.
- User decision: worktree (recorded before planning; the orchestrator directed a dedicated worktree from origin/main)
- Base ref: main
- Worktree branch/path: change/decision-menu-options-parser at /Users/ales/Projects/aai-worktrees/decision-menu-options-parser
- Inline review scope: not applicable (worktree)
- Code review: required, on the most capable tier (L3). Scope: `.aai/scripts/state.mjs`, `.aai/scripts/lib/live-waiting.mjs`, `.aai/scripts/aai-live-serve.mjs`, `.aai/scripts/lib/live-project-routes.mjs`, `.aai/scripts/lib/live-project-panel.js`, `.aai/scripts/lib/live-project-runs.mjs`, `.aai/ORCHESTRATION_HITL.prompt.md`, `.aai/ORCHESTRATION_PARALLEL.prompt.md`, `.aai/SKILL_HITL.prompt.md`, `.aai/SKILL_SHIP.prompt.md`, `.aai/SKILL_LOOP.prompt.md`, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-state.sh`, `tests/skills/test-aai-live-serve.sh`, `tests/skills/live-project-control.test.mjs`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/test-aai-suite-reuse.sh`, `docs/USER_GUIDE.md`, `docs/product/live-agent-dashboard-served-locally.md`, `CHANGELOG.md`

## Design

D1 Writer. `state.mjs set-human-input` gains a repeatable `--option "<label>"` and a single `--recommended <n>` (1-based option number). The options are written as their own list under `human_input`, one item per option, in argument order:

```yaml
human_input:
  required: true
  question: >-
    Which way?
  blocking_reason: >-
    [HITL-3] scope
  options:
    - label: "Ship it - is it ready? see https://example.test/a `code` — now"
      recommended: true
    - label: "Hold"
      recommended: false
```

Each label is written as a YAML double-quoted scalar built from `JSON.stringify`, with the code points that YAML 1.1 readers treat as line breaks or refuse as non-printable (U+007F to U+009F, U+2028, U+2029, U+FEFF, U+FFFE, U+FFFF) additionally escaped as `\uXXXX`. No label text is ever reinterpreted: a label that ends in "(recommended)" stays literal, and only `--recommended` marks an option.

D2 Writer lifecycle. Options belong to the question they answer. `--option` requires `--question` and `--required true` in the same call. A call that sets `--question` without `--option`, or any `--required false` call, replaces an existing `options` field with `options: []`; when the field is absent it stays absent, so every existing STATE golden stays byte-identical.

D3 Writer refusals (exit 2, before any write, STATE byte-identical): `--option` without `--question`; `--option` with `--required false`; a label that is empty or whitespace only, longer than 500 characters, or not well-formed UTF-16; more than 10 options; two options with the same label; `--recommended` without `--option`; `--recommended` given more than once; `--recommended` that is not an integer from 1 to the number of options.

D4 Reader. A new library `.aai/scripts/lib/live-waiting.mjs` owns the line-level `human_input` reader that `aai-live-serve.mjs` used to define inline (`readWaiting`, `focusRef`), and adds the options list. It accepts only the writer's exact item shape (`    - label: "<json string>"` followed by `      recommended: true|false`). Any other line inside the list, a label that does not parse as a non-empty JSON string, more than 10 items, or more than one `recommended: true` makes the whole list unusable: the reader returns no options and a `degraded` note, so the page falls back to the free-text box. It never returns part of a list. Each option is returned as `{ id: "<1-based>", label, detail: "", recommended }`.

D5 Legacy `AAI_OPTIONS`. The convention comes from `.aai/scripts/lib/live-project-runs.mjs` (PR #624/#649): Live told a ship agent to print one `AAI_OPTIONS <json>` line in its final reply, which Live stores in the run row's `decision` column. A Codex ship run (HITL-6, 2026-12-09) instead put the marker inside `--question`, so STATE carried a folded question ending in `AAI_OPTIONS [...]`, which no reader parsed. Migration: (a) Live's agent direction now names `--option` and no longer asks for `AAI_OPTIONS`; (b) when STATE has no structured list, the reader accepts exactly one trailing `AAI_OPTIONS <json array>` on the question (1 to 10 objects, each with a non-empty string `label`, optional string `detail`, optional boolean `recommended`, at most one recommended), returns those options with their detail, and strips the marker from the displayed question; malformed JSON leaves the question unchanged and yields no options; (c) the panel uses a run row's stored `decision` only when STATE yields no options. A structured list always wins. Removing (b) and (c) is tracked as follow-up `fu-live-aai-options-legacy-removal`.

D6 Rendering. The classic page (`/`) renders one button per option (label text, recommended mark) and always keeps the free-text box. The project panel takes a HITL decision's choices from the same reader, renders the buttons, and now also keeps the free-text form under them for `HITL-n` decisions. `POST /project/decisions/HITL-n` records the label when the choice is an option id and the sanitized text otherwise; it no longer refuses free text when options exist. The panel's free-text form sends its answer as `text`, which is always recorded as typed, even when it equals an option id; only a button's `choice` is resolved to an option. Intake-card decisions (64-hex tokens) are unchanged.

D7 Producers. `.aai/ORCHESTRATION_HITL.prompt.md` (STATE WRITEBACK), `.aai/SKILL_SHIP.prompt.md` (the HITL-7 park and the END-OF-TURN park), `.aai/SKILL_LOOP.prompt.md` (STATE-WRITE NOTE) and `.aai/ORCHESTRATION_PARALLEL.prompt.md` (the setter usage line) tell a parking role to pass each option as `--option` and never inside `--question`. `.aai/SKILL_HITL.prompt.md` STEP 2 lists `human_input.options` first, the recommended one marked.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01 (writer to STATE to page, exact and ordered) and Spec-AC-07 (the free-text fallback survives).
- Intake AC-002 maps to Spec-AC-02 (the real corpus yields no options; a re-park clears stale ones).
- Intake AC-003 maps to Spec-AC-03 (at most one recommended, at the writer and at the reader).
- Intake AC-004 maps to Spec-AC-04 (the L3 widening is exactly the owner-approved file set, and the writer refuses bad input before writing).
- Prior art reconciliation maps to Spec-AC-05 (legacy `AAI_OPTIONS`) and Spec-AC-06 (producers).

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | WHEN `state.mjs set-human-input --required true --question <q>` runs with N `--option` labels (1 to 10), STATE `human_input.options` SHALL hold exactly N items in argument order, `check-state.mjs` SHALL exit 0, and the served `/data.json` `waiting.options` labels SHALL deep-equal the N input labels. The label set SHALL include a question mark, a ` - ` dash, a leading `- `, a URL, a backtick code span, an em dash, a double quote, a backslash, ` #`, `: `, a newline, U+2028 and a non-ASCII letter. The rendered classic page SHALL show N option buttons, and `GET /project` SHALL list the decision with the same N labels as choices. | done | TEST-6500, TEST-6501, TEST-6502 green: RED docs/ai/tdd/spec-decision-menu-options-parser/red-*.log, GREEN docs/ai/tdd/spec-decision-menu-options-parser/green-*.log, mutation records docs/ai/tdd/spec-decision-menu-options-parser/mutation-TEST-*.txt | — | — |
| Spec-AC-02 | WHEN every `question` of a `hitl_decision` or `hitl` record in `docs/ai/decisions.jsonl`, plus the four round-1 and round-2 examples of the intake and the TEST-008 multi-line menu, is written with `set-human-input --question` and no `--option`, the reader SHALL return zero options for each and the displayed question SHALL equal the written text with whitespace folded. The suite SHALL print the corpus as a table. WHEN a question is re-parked without `--option`, options from the earlier park SHALL be gone. | done | TEST-6503, TEST-6504 green: RED docs/ai/tdd/spec-decision-menu-options-parser/red-*.log, GREEN docs/ai/tdd/spec-decision-menu-options-parser/green-*.log, mutation records docs/ai/tdd/spec-decision-menu-options-parser/mutation-TEST-*.txt | — | — |
| Spec-AC-03 | WHEN `--recommended k` is given, exactly option k SHALL carry `recommended: true` and every other option `false`. Two `--recommended` flags, `--recommended` without `--option`, and the values 0, N+1 and `x` SHALL exit 2 with STATE byte-identical. WHEN a STATE list carries two `recommended: true` items, the reader SHALL return no options and a degraded note. The rendered page SHALL show exactly one recommended mark for a list with one recommended option. | done | TEST-6505, TEST-6506 green: RED docs/ai/tdd/spec-decision-menu-options-parser/red-*.log, GREEN docs/ai/tdd/spec-decision-menu-options-parser/green-*.log, mutation records docs/ai/tdd/spec-decision-menu-options-parser/mutation-TEST-*.txt | — | — |
| Spec-AC-04 | Among `protected_paths_l3` of `docs/ai/docs-audit.yaml`, the ride diff against its merge base SHALL touch only `.aai/scripts/state.mjs`, `.aai/scripts/lib/state-engine.mjs` and `.aai/scripts/lib/state-core.mjs`, and `docs/ai/decisions.jsonl` SHALL hold an owner `hitl_decision` for ref `decision-menu-options-parser` whose answer is "Schvaluju L3 (Recommended)". The writer refusals of D3 SHALL each exit 2 and leave STATE byte-identical. The Live server SHALL still never write STATE (existing TEST-005 of the live-serve suite). | done | TEST-6507, TEST-6508 green: RED docs/ai/tdd/spec-decision-menu-options-parser/red-*.log, GREEN docs/ai/tdd/spec-decision-menu-options-parser/green-*.log, mutation records docs/ai/tdd/spec-decision-menu-options-parser/mutation-TEST-*.txt | — | — |
| Spec-AC-05 | WHEN STATE has no `options` list and the question ends in `AAI_OPTIONS <json array>`, the reader SHALL return those options with their detail and SHALL display the question without the marker. Malformed JSON SHALL yield no options and the question unchanged. WHEN a structured list is also present, the structured list SHALL win. Live's ship direction SHALL name `--option` and SHALL no longer ask for an `AAI_OPTIONS` line. | done | TEST-6509 green: RED docs/ai/tdd/spec-decision-menu-options-parser/red-*.log, GREEN docs/ai/tdd/spec-decision-menu-options-parser/green-*.log, mutation records docs/ai/tdd/spec-decision-menu-options-parser/mutation-TEST-*.txt | — | — |
| Spec-AC-06 | `.aai/ORCHESTRATION_HITL.prompt.md`, `.aai/SKILL_SHIP.prompt.md`, `.aai/SKILL_LOOP.prompt.md` and `.aai/ORCHESTRATION_PARALLEL.prompt.md` SHALL name `--option` for a park with a menu, `.aai/SKILL_SHIP.prompt.md` SHALL park HITL-7 with the three options worktree, inline and waived, and `.aai/SKILL_HITL.prompt.md` STEP 2 SHALL name `human_input.options`. The prompt-corpus pins (TEST-3278 dated credit, the diet ledger and its TEST-012 pin, and any live-size pin) SHALL pass with the measured growth credited. | done | TEST-6510 green: RED docs/ai/tdd/spec-decision-menu-options-parser/red-*.log, GREEN docs/ai/tdd/spec-decision-menu-options-parser/green-*.log, mutation records docs/ai/tdd/spec-decision-menu-options-parser/mutation-TEST-*.txt | — | — |
| Spec-AC-07 | WHEN a HITL decision has options, the project panel SHALL render one button per option and a free-text form, and `POST /project/decisions/HITL-n` SHALL record the option label for an option id and the typed text for anything else. The classic page SHALL keep its free-text box next to the option buttons. | done | TEST-6511 green: RED docs/ai/tdd/spec-decision-menu-options-parser/red-*.log, GREEN docs/ai/tdd/spec-decision-menu-options-parser/green-*.log, mutation records docs/ai/tdd/spec-decision-menu-options-parser/mutation-TEST-*.txt | — | — |

## Implementation plan

- `.aai/scripts/state.mjs` (L3, owner-approved): `option` and `recommended` join `MULTI_FLAGS`, `CMD_FLAGS['set-human-input']` and `CMD_FLAG_META`; new helpers `yamlQuoted`, `humanInputOptions`, `optionFieldLines`, `clearOptionsIfPresent`; `cmdSetHumanInput` writes or clears the list per D2; header usage comment updated. `state-engine.mjs` and `state-core.mjs` are expected to stay unchanged; the existing exported helpers (`setField`, `fieldRe`, `scalarLine`) suffice.
- `.aai/scripts/lib/live-waiting.mjs` (new): `readWaiting`, `focusRef` moved from `aai-live-serve.mjs` byte-equivalent, plus `humanInputMenu` (D4, D5).
- `.aai/scripts/aai-live-serve.mjs`: imports the reader; the classic page renders `o.label` and posts the label.
- `.aai/scripts/lib/live-project-routes.mjs`: one `decisionChoices(waiting, run)` helper feeds both `decisionsFor` and `answer`; free text accepted next to options.
- `.aai/scripts/lib/live-project-panel.js`: the free-text form renders under the option buttons for `HITL-n` tokens.
- `.aai/scripts/lib/live-project-runs.mjs`: the direction line names `--option`; `reportedChoices` stays for legacy replies.
- Prompts per D7; `.aai/system/PROFILES.yaml` classifies the new library with its live siblings.
- Docs: `docs/USER_GUIDE.md` `/aai-live` section, `docs/product/live-agent-dashboard-served-locally.md`, one `CHANGELOG.md` entry `## [unreleased] — feat: ...`.

Seams crossed: state.mjs writes the list that the Live reader parses (TEST-6500, TEST-6501, TEST-6503 produce with the real CLI and assert through the real reader or server); the reader feeds both the classic page and the panel routes (TEST-6501, TEST-6502); prompts instruct agents that call the CLI (TEST-6510 is static, see residual risks).

Edge cases: a label equal to the empty string or whitespace; a label at 500 characters and at 501; 10 options and 11; a label beginning with `-` (accepted) or `--` (not passable as a CLI value, see residual risks); duplicate labels; a hand-edited STATE list with an extra key or two recommended items; legacy marker with invalid JSON.

## Test Plan

Bash rows run as `bash tests/skills/<suite> <test function>` through `bash .aai/scripts/aai-run-tests.sh`. The two panel rows are node tests in `tests/skills/live-project-control.test.mjs`, selected by a bash wrapper function in `tests/skills/test-aai-live-serve.sh` that runs `node --test --test-name-pattern` with the TEST id.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-6500 | Spec-AC-01 | integration | tests/skills/test-aai-state.sh | `test_6500_options_written_in_order`: set-human-input with nine adversarial labels covering the 13 character classes and `--recommended 3`; check-state exit 0; the reader in `lib/live-waiting.mjs` returns the nine labels deep-equal and in order, only item 3 recommended; 10 options accepted at the boundary. RED pre-change (unknown flag). | sed:s/return JSON\.stringify\(text\)/return JSON.stringify(text.replace('?', ''))/ in .aai/scripts/state.mjs corrupts a label | green |
| TEST-6501 | Spec-AC-01 | integration | tests/skills/test-aai-live-serve.sh | `test_6501_options_round_trip_to_page`: state.mjs writes the options into a fixture STATE; the served `/data.json` options labels deep-equal the input; the rendered `render()` block has N option buttons and the free-text box. RED pre-change (options always empty). | sed:s/options: menu\.options,/options: [],/ in .aai/scripts/lib/live-waiting.mjs drops the list | green |
| TEST-6502 | Spec-AC-01 | integration | tests/skills/test-aai-live-serve.sh | `test_6502_panel_choices_from_state` runs the `TEST-6502` node test in tests/skills/live-project-control.test.mjs: a linked checkout parks HITL-5 with three options through state.mjs; `GET /project` lists the decision with the three labels as choices; posting option id 2 records label 2 in hitl-answers.jsonl. RED pre-change (choices empty). | sed:s/waiting\.options\?\.length \? waiting\.options : // in .aai/scripts/lib/live-project-routes.mjs ignores STATE options | green |
| TEST-6503 | Spec-AC-02 | integration | tests/skills/test-aai-live-serve.sh | `test_6503_prose_corpus_yields_no_options`: every hitl and hitl_decision question in docs/ai/decisions.jsonl, the four intake examples and the TEST-008 menu, each written with set-human-input and no option, read through `readWaiting`; table printed; zero options and the folded question for every row; the corpus holds at least 30 rows. | sed:s/const labels = Array\.isArray\(flags\.option\) \? flags\.option : \[\];/const labels = question === undefined ? [] : [String(question)];/ in .aai/scripts/state.mjs derives an option from the question | green |
| TEST-6504 | Spec-AC-02 | integration | tests/skills/test-aai-state.sh | `test_6504_repark_clears_stale_options`: park with two options, re-park with a new question and no option, then `--required false`; the list is `options: []` after each; a STATE that never had options gets no options key. | sed:s/if \(bl\.some\(line => fieldRe\(2, 'options'\)\.test\(line\)\)\) setField/if (false) setField/ in .aai/scripts/state.mjs keeps stale options | green |
| TEST-6505 | Spec-AC-03 | integration | tests/skills/test-aai-state.sh | `test_6505_recommended_at_most_one`: `--recommended 2` marks only item 2; two `--recommended`, `--recommended` without option, and values 0, N+1 and x exit 2 with STATE byte-identical. | sed:s/if \(marks\.length > 1\) fail/if (false) fail/ in .aai/scripts/state.mjs lets two marks through | green |
| TEST-6506 | Spec-AC-03 | integration | tests/skills/test-aai-live-serve.sh | `test_6506_reader_refuses_two_recommended`: a fixture STATE list with two `recommended: true` items serves zero options and a degraded note; a writer list with one recommended renders exactly one recommended mark. | sed:s/if \(marked > 1\) return refuse/if (false) return refuse/ in .aai/scripts/lib/live-waiting.mjs serves two recommended options | green |
| TEST-6507 | Spec-AC-04 | integration | tests/skills/test-aai-state.sh | `test_6507_option_refusals_before_write`: each D3 refusal (no question, required false, empty label, whitespace label, 501-character label, 11 options, duplicate labels) exits 2 and leaves STATE byte-identical; a 500-character label is accepted. | sed:s/if \(question === undefined\) fail/if (false) fail/ in .aai/scripts/state.mjs writes options with no question | green |
| TEST-6508 | Spec-AC-04 | static | tests/skills/test-aai-state.sh | `test_6508_l3_widening_is_owner_signed`: `git diff --name-only <merge-base with origin/main>` intersected with `protected_paths_l3` is a subset of the three state-engine files (skipped with an info line when no merge base is reachable); decisions.jsonl holds the owner hitl_decision for the ref with the quoted answer. | sed:s/Schvaluju L3 \(Recommended\)/approved/ in docs/ai/decisions.jsonl removes the owner record | green |
| TEST-6509 | Spec-AC-05 | integration | tests/skills/test-aai-live-serve.sh | `test_6509_legacy_aai_options_question`: a question ending in `AAI_OPTIONS [two objects]` serves two options with detail and the question without the marker; malformed JSON serves none and the question unchanged; a structured list plus a legacy suffix serves the structured list; the ship direction in live-project-runs.mjs names `--option` and not `include one line AAI_OPTIONS`. | sed:s/const legacy = structured \? null : legacyMenu\(question\);/const legacy = null;/ in .aai/scripts/lib/live-waiting.mjs drops the migration | green |
| TEST-6510 | Spec-AC-06 | static | tests/skills/test-aai-live-serve.sh | `test_6510_producers_pass_options`: ORCHESTRATION_HITL, SKILL_SHIP, SKILL_LOOP and ORCHESTRATION_PARALLEL contain `--option`; SKILL_SHIP's HITL-7 park line has `--option worktree --option inline --option waived`; SKILL_HITL STEP 2 names `human_input.options`. Budget pins are proven by the existing prompt-diet and suite-reuse suites in Verification. | sed:s/--option worktree --option inline --option waived/--question-only/ in .aai/SKILL_SHIP.prompt.md drops the HITL-7 menu | green |
| TEST-6511 | Spec-AC-07 | unit | tests/skills/test-aai-live-serve.sh | `test_6511_panel_keeps_free_text` runs the `TEST-6511` node test in tests/skills/live-project-control.test.mjs: `renderDecision` extracted through the existing vm pattern renders three option buttons and a free-text form for a HITL-5 decision with choices, and a 64-hex intake decision with choices renders no free-text form; through the server, a typed answer to a decision with options is recorded as typed. | sed:s/ \x7C\x7C decision\.token\.startsWith\('HITL-'\)// in .aai/scripts/lib/live-project-panel.js hides the free-text form | green |

Mutation patterns use `\x7C` for a literal vertical bar, because a bar would split the table cell. Implementation runs each declared `--sed` through `mutation-run.mjs` with the row's test function as selector and stores the records under `docs/ai/tdd/spec-decision-menu-options-parser/`. If a fragment must change, amend the spec before recording.

Test selection rationale:

- One representative per class: one adversarial label set covers every character class the intake names (AC-001); the real ledger corpus is the prose class (AC-002); each refusal of D3 is one row inside TEST-6507, with the 500/501 and 10/11 boundaries on both sides.
- Data-loss and corruption risks get their own rows: a corrupted label (TEST-6500), stale options from an earlier park (TEST-6504), a partial or double-recommended list (TEST-6506), and a lost legacy menu (TEST-6509).
- Lowest level that sees the effect: the writer rows read STATE through the real reader without a server; one server row (TEST-6501) and one panel row (TEST-6502) cross the HTTP seam.

Residual risks:

- An agent can still ignore the prompts and write options into the question as prose. That then shows as a question with no buttons and the free-text box, which is the safe direction; TEST-6510 only proves the prompts say it.
- A label that begins with `--` cannot be passed through the CLI, because `parseArgs` reads it as the next flag. No current menu needs one.
- YAML validity of the written list is proven by `check-state.mjs` and the project's own line reader; no third-party YAML parser is a project dependency. The escaping follows the YAML 1.2 double-quoted grammar, with the YAML 1.1 line-break code points escaped as well.
- The legacy run-row `decision` fallback in the panel keeps its pre-existing behaviour and has no new test.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-state.sh` and `... bash tests/skills/test-aai-live-serve.sh` exit 0; then the suites `node .aai/scripts/select-suites.mjs` selects for the changed paths, plus CORE; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- RED: each TEST row is run against the pre-change tree first; the failing line is stored under `docs/ai/tdd/spec-decision-menu-options-parser/`.
- Mutation: one `mutation-run.mjs` record per Test Plan row with verdict RED; `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- `grep -c '^## \[unreleased\] — feat: ' CHANGELOG.md` grows by exactly one for this scope.
- Registry items closed by this scope: none. `follow-ups.mjs list` was scanned for live, decision, option, menu, hitl and human_input subjects; the open `fu-live-*` items concern run control, progress and the Claude allowlist, not decision options.
- PASS criteria: all TEST rows green and all Spec-AC in a terminal status.

## Follow-ups

- `fu-live-aai-options-legacy-removal` (P3): remove the legacy `AAI_OPTIONS` question-suffix reader and the run-row `decision` fallback one release after this ships.

## Amendments

- 2026-12-10, post-open (signoff none, class contract): D6 adds that the panel free-text form sends `text`, recorded as typed even when it equals an option id, and only a button `choice` resolves to an option (review NB-2 / Codex P2, fixed in a9d81cd5). Additive; no Spec-AC text changed.
- 2026-12-10, Implementation (signoff none, autopilot default, class measurement): the TEST-6500 description says nine labels covering the 13 character classes instead of 13 labels, because Spec-AC-01 caps a list at 10 options; the Spec-AC is unchanged. The File path cells of TEST-6502 and TEST-6511 name `tests/skills/test-aai-live-serve.sh`, the bash suite whose wrapper function runs the node test, because mutation-gate.mjs binds a record to the suite it ran; the tests, assertions and Spec-AC are unchanged.

## Evidence contract

For each implementation, validation and code review artifact, record: ref_id `decision-menu-options-parser`, the Spec-AC and TEST ids, the command, its exit code, the evidence path under docs/ai/, and the commit SHA or diff range.

### Evidence by strategy

Strategy tdd: a stored RED artifact per AC-gating test under docs/ai/tdd/spec-decision-menu-options-parser/ plus the mutation records and the full verification above.
