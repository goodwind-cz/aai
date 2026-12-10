# Code review — decision-menu-options-parser (CHANGE-0176), ceremony L3

```yaml
review:
  scope: "git diff 5785b2b7..20f99dbe (branch change/decision-menu-options-parser, base origin/main)"
  spec: docs/specs/SPEC-0361-spec-decision-menu-options-parser.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/state.mjs:1197-1279 (yamlQuoted, humanInputOptions, optionFieldLines); .aai/scripts/lib/live-waiting.mjs:35-66; aai-live-serve.mjs render() o.label; TEST-6500, TEST-6501, TEST-6502 green (re-run by reviewer)" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "live-waiting.mjs never parses prose (only the explicit trailing AAI_OPTIONS marker); state.mjs clearOptionsIfPresent; TEST-6503 (37 corpus rows, table printed), TEST-6504 green" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "state.mjs humanInputOptions marks.length>1 / range checks; live-waiting.mjs:63-64; TEST-6505, TEST-6506 green" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "only .aai/scripts/state.mjs of protected_paths_l3 touched (docs-audit.yaml:84); decisions.jsonl:3853 owner hitl_decision 'Schvaluju L3 (Recommended)'; TEST-6507, TEST-6508 green. Note: the D3 'not well-formed UTF-16' refusal (state.mjs:1231) has no test and is unreachable through argv (see INFO-3)" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "live-waiting.mjs:68-97 legacyMenu + structured-wins; live-project-runs.mjs:579 direction names --option; TEST-6509 green" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "ORCHESTRATION_HITL/SKILL_SHIP/SKILL_LOOP/ORCHESTRATION_PARALLEL name --option; SKILL_SHIP HITL-7 park has --option worktree --option inline --option waived; SKILL_HITL STEP 2 names human_input.options; growth measured by reviewer = 126+104+79+53+42 = 404 B, matches ledger; TEST-6510, prompt-diet test_012, suite-reuse TEST-3278, retired-loop-runner TEST-3410 green" }
      - { ac: Spec-AC-07, call: compliant,
          citation: "live-project-panel.js:664 free-text form for HITL- tokens; live-project-routes.mjs:126-129; TEST-6511 green, full live-project-control.test.mjs 31/31 green" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-waiting.mjs, line: 26,
          issue: "LEGACY_MARKER /(?:^|\\s)AAI_OPTIONS (\\[.*\\])\\s*$/ backtracks O(k*n) on a question holding many 'AAI_OPTIONS [' occurrences without a trailing ']'; readWaiting runs on every /data.json and panel poll in the single-threaded server",
          failure_scenario: "a STATE question of 280 KB made of repeated 'AAI_OPTIONS [ ' (reviewer probe, scratch) blocks readWaiting for 5.26 s per call; at the 1 MiB read cap it is ~70 s per poll, freezing every Live route. STATE is written by local agents, so no realistic bite was observed" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-routes.mjs, line: 128,
          issue: "the panel's free-text form and its option buttons post the same `choice` field, so typed text that equals an option id is recorded as that option's label",
          failure_scenario: "a HITL-n decision with options [\"Two workers\", \"Four workers\"]; the operator types '1' in the free-text box meaning the literal answer 1; hitl-answers.jsonl records 'Two workers', not what was typed. Spec D6 wording permits this reading; no observed bite" }
  cannot_verify:
    - { claim: "Real agents (Claude, Codex) follow the new prompt wording and pass options with --option instead of prose",
        closes_with: "a live park from a dispatched ship/loop ride on each harness, inspected in STATE (spec residual risk; TEST-6510 is static)" }
    - { claim: "The classic page and panel render correctly in a real browser (buttons, recommended mark, free-text box side by side)",
        closes_with: "a manual browser probe on a non-7331/7332 port; tests run render() in a node vm with stub DOM" }
    - { claim: "The legacy run-row decision fallback in the panel (decisionChoices second branch) still behaves as before",
        closes_with: "a test parking with no STATE options and a run row carrying AAI_OPTIONS choices (spec residual risk: no new test)" }
  overall: pass
```

security_relevant: true

## Scope and spec

- Diff: `git diff 5785b2b7..20f99dbe`, 28 files, publication checkout
  `/Users/ales/Projects/aai-worktrees/decision-menu-options-parser` at `20f99dbe`. Working tree dirty only in the
  append-only ledgers `docs/ai/EVENTS.jsonl` and `docs/ai/tests/test-runs.jsonl` (outside the review scope).
- Spec: `docs/specs/SPEC-0361-spec-decision-menu-options-parser.md` (frozen; D1-D7, Spec-AC-01..07, TEST-6500..6511,
  one measurement-class amendment that is recorded in `decisions.jsonl:3855`).
- Dispatch coaching check: the dispatch listed focus areas, explicitly "not conclusions", and did not pre-rate or exclude anything. No coaching was recorded. The full declared scope was reviewed.
- Report location: the dispatch named `docs/ai/reports/CODE_REVIEW-decision-menu-options-parser.md`.
  SKILL_CODE_REVIEW names `docs/ai/reviews/review-<timestamp>.md`, and `docs/ai/reports/**` is gitignored
  (`.gitignore:21`). The orchestrator should copy the report to `docs/ai/reviews/` if it must be committed.

## L3 constraint

The only path from `protected_paths_l3` in the diff is `.aai/scripts/state.mjs`. `state-engine.mjs` and `state-core.mjs`
are unchanged, which is within the owner-approved set. The owner record is `decisions.jsonl:3853`
(`actor: owner`, answer "Schvaluju L3 (Recommended)"). TEST-6508 asserts both and passed when I re-ran it.

## AC walk (evidence)

Every AC test below was re-run by the reviewer, one function at a time through `aai-run-tests.sh`. All exited 0: TEST-6500, 6504, 6505, 6507 and 6508 in
test-aai-state.sh; TEST-008, 6501, 6502, 6503, 6506, 6509, 6510 and 6511 in test-aai-live-serve.sh. I also ran the whole
`live-project-control.test.mjs` (31/31), prompt-diet `test_012_growth_sum_matches_ledger`, suite-reuse
`test_3278_canon_wording` and retired-loop-runner `test_3410_diet`. `mutation-gate.mjs --spec` reported GATE PASS with 12 rows, and
`spec-lint` reported LINT PASS. RED, GREEN and mutation records for all 12 rows are present under `docs/ai/tdd/spec-decision-menu-options-parser/`.

- Spec-AC-01: compliant. The writer emits `JSON.stringify` plus escapes for the YAML 1.1 line-break and non-printable code points.
  As an independent check I wrote nine adversarial labels with `state.mjs`, among them U+2028, U+2029, U+0085, U+FEFF, U+007F, ESC,
  a tab, a newline, an emoji and `: `/` #`/backtick/quote/backslash. PyYAML 6.0.3 `safe_load` returned all nine labels equal. `check-state.mjs`
  exits 0 on the result, and so do `orchestration-dispatch.mjs` (rule 2, no_action) and `ride-status.mjs` on a copy of the real
  STATE that carries options.
- Spec-AC-02: compliant. The reader reads options only from the structured list or from an explicit trailing `AAI_OPTIONS [json]`. The prose
  corpus has 37 rows: the ledger questions, the intake examples and the TEST-008 menu. All 37 yield 0 options and the folded question. A re-park or an unblock
  splices `options: []` through `setField`/`fieldSpan`; I checked that a replaced multi-item list leaves no stale item lines.
- Spec-AC-03: compliant. The writer rejects every invalid case before `editBlock`, and TEST-6505 checks with `cmp -s` that STATE stays byte-identical. The reader
  refuses the whole list when two items are recommended and names the refusal in `degraded`.
- Spec-AC-04: compliant. See L3 above. TEST-6507 tests seven of the D3 refusal classes plus a no-value case. The lone-surrogate refusal is
  untested; see INFO-3.
- Spec-AC-05: compliant. The legacy marker is read only when it ends the question, it is strictly typed, and it is stripped from the display. Malformed JSON leaves the question as it was.
  A structured list wins over the marker. An emptied `options: []` lets the marker apply, which is consistent with D5 ("when STATE has no structured list").
- Spec-AC-06: compliant. The wording is minimal: one sentence per producer, and SKILL_SHIP passes the three HITL-7 options inline.
  The credited growth matches what I measured byte for byte.
- Spec-AC-07: compliant. The panel renders the free-text form when there are no choices, or when the token is a `HITL-` token.
  Intake cards (64-hex tokens) keep their option-only shape, and their route (`answerDashboardIntake`) is unchanged. The removed
  refusal string has no remaining users in tests or code.

## Code quality — focus areas checked

- Writer safety: `humanInputOptions` runs before `editBlock`, so a refusal exits 2 with nothing written. Labels are always one physical line.
  `setField` replaces the full span of the field. `--option` without a value is refused (TEST-6507 `novalue`). A repeated `--recommended` is
  refused instead of letting the last one win, because both flags were added to `MULTI_FLAGS`. Existing scalar readers of `human_input`
  (`ride-status`, `ride-handoff`, `orchestration-dispatch`, `generate-overview`, `live-project-runs`) read keys at 2-space indent only.
  The nested `label`/`recommended` lines do not collide with them, and I confirmed this on a probe STATE.
- Reader strictness: it accepts only the writer's exact two-line item shape. Comment lines, extra keys, items indented 2 spaces, inline values,
  non-JSON labels, more than 10 items, an empty block list or two recommended items all degrade to no options plus a named note, never part of a list.
  The read cap is 1 MiB, the same as `SWEEP_READ_CAP`, which the previous inline reader used.
- Escaping: the classic page puts labels through `esc()` in element text, and the index lives in a numeric `data-i`. The panel builds DOM with
  `textContent` (`node()`). The panel shows a legacy `detail` through `textContent`. The classic page ignores `detail`, which the spec allows.
- Back-compat: a STATE with no options gains no key (TEST-6504). The legacy run-row `decision` is used only when STATE yields no options.

## Findings

### NB-1 (P3): ReDoS-shaped legacy marker regex. `.aai/scripts/lib/live-waiting.mjs:26`
- Failure scenario: a STATE question with many `AAI_OPTIONS [` occurrences and no closing `]`. My scratch probe used a 280 KB question, and each `readWaiting` call took 5.26 s.
  At 1 MiB it would be about 70 s per poll, blocking every Live route.
- Fix: find the marker with `lastIndexOf(' AAI_OPTIONS ')` (or the start of the string) and `JSON.parse` the tail, or cap the question length before matching.
- Recommended disposition: (d) accepted residual. It is P3 assurance strength, has not bitten, STATE is written by local agents, and the code is scheduled for deletion
  under `fu-live-aai-options-legacy-removal`. Alternatively, fold the one-line fix into that follow-up.
  `accepted residual: legacy AAI_OPTIONS regex is super-linear on pathological questions; removed with fu-live-aai-options-legacy-removal next release`

### NB-2 (P3): typed answer equal to an option id is recorded as that option. `.aai/scripts/lib/live-project-routes.mjs:128`
- Failure scenario: the panel's free-text form posts `{choice: '1'}`, and the route records option 1's label instead of the literal "1".
  The operator's typed text is rewritten silently.
- Fix: send typed text under a separate field (for example `text`) so that only a button click resolves an id.
- Recommended disposition: (b) a P3 follow-up `fu-live-panel-typed-answer-vs-option-id` (suggested, not filed), or (d) accepted residual.
  Spec D6 can be read as allowing it, and a typed number most likely means that option.

### INFO (non-gating)
- INFO-1: `live-waiting.mjs:51`. A stray line indented less than 4 spaces after a valid list ends the list scan, and the list is returned. The list itself is whole,
  so this does not violate "never part of a list". It is invalid YAML that only a hand edit could produce.
- INFO-2: TEST-6510 checks for `--option` anywhere in the ORCHESTRATION_HITL, SKILL_LOOP and ORCHESTRATION_PARALLEL files, not at the park site. SKILL_SHIP is checked at the site.
- INFO-3: the `isWellFormed()` refusal (`state.mjs:1231`) cannot be reached through argv, because Node decodes argv to well-formed strings. It is harmless defence in depth,
  and it is the only D3 refusal without a test.
- INFO-4: a re-park with the same `[HITL-n]` token but different options could map a stale button id to the new label. Answers are already keyed by token,
  so this class predates this change.
- INFO-5: `.aai/STATE_FALLBACK.md` (the hand-edit path) does not mention `options`. A fallback park simply has no buttons, which is the safe direction.

## Warning dispositions (H6)
- NB-1: (d) accepted residual. The quoted line is above. The legacy-removal follow-up removes the code.
- NB-2: the orchestrator chooses (b), suggested `fu-live-panel-typed-answer-vs-option-id` P3, or (d). The reviewer recommends (b).

## Next steps
- Orchestrator: record the NB dispositions, then run the returned `set-code-review` / `set-phase` commands.
- Before close, as the spec's Verification section requires, run one full sweep with `AAI_TEST_TIMEOUT=3600`. This review did not run it.
