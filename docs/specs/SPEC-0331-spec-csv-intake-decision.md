---
id: spec-csv-intake-decision
type: spec
number: 331
status: done
frozen_sha256: 8c035d88486095d82eec5b927def4a95d39fd188d6a4f104eaf0c67c7c6c39f7
ceremony_level: 2
links:
  requirement: docs/issues/CHANGE-0277-csv-intake-decision.md
  pr:
    - TBD
  commits:
    - 0d1f40e6701ee4f1db91190eb399df7dbaf9739b
---

# Resolve CSV row errors during intake

SPEC-FROZEN: true

## Links

- Requirement: docs/issues/CHANGE-0277-csv-intake-decision.md
- Technology contract: docs/TECHNOLOGY.md
- Existing decision transport: prototypes/decision-panel/broker.mjs and its Codex and Claude adapters

## Implementation strategy

- Strategy: direct
- Rationale: the operator requested implementation and verification only. Use direct implementation with targeted integration tests that execute the actual intake decision writer and normal planning handoff. No stored RED artifact or full matrix beyond the tests below is required.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: this scope is already on dedicated branch `codex/csv-intake-decision` in an isolated checkout. No second worktree is useful.
- User decision: inline
- Base ref: a87bedabfa5614835273cd885e097d53ad61457b
- Inline review scope: `.aai/INTAKE_COMMON.md`, `.aai/INTAKE_*.prompt.md`, `.aai/SKILL_INTAKE.prompt.md`, `.aai/PLANNING.prompt.md`, `.aai/scripts/*csv*`, `.aai/scripts/lib/*csv*`, `.aai/system/PROFILES.yaml`, `prototypes/decision-panel/`, `tests/skills/*csv*`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, this spec, and its linked intake; use only paths actually changed for review.

## Scope and decisions

The requested capability is general AAI intake behavior, demonstrated with a CSV import question. An intake describing row errors searches relevant project specifications and requirements, importer code, and importer tests before asking. A clear, applicable existing rule suffices even if other layers are absent; cite the sources actually available. Consistent importer behavior and tests can also establish the current rule where appropriate. Do not demand all three source types. Missing rules or genuine contradictions trigger one operator decision with `atomic` and `partial` choices in the original chat and the local panel, bound to the current worktree, host session, intake ref, and question. A contradiction is surfaced with its source paths; it is never silently resolved by source order.

`atomic` means a batch containing any invalid row imports zero rows and reports the row error. `partial` means it imports every valid row once and reports each rejected row. Both choices import all rows of an all-valid batch. The implementation records the selected policy in the real `docs/specs/SPEC-DRAFT-<slug>.md` for this intake, with the supporting project citations or the durable operator decision identity. It makes one bounded, marked rule edit and preserves every byte outside that edit. If the marked rule was manually changed, or the spec is frozen, the writer reports the conflict and does not overwrite it. A retry of the same accepted decision returns the existing rule. A conflicting retry cannot produce a second rule.

The existing prototype proves local first-winner acceptance and session binding for a sample effect. This scope must connect that accepted choice to the real intake/spec writer and the ordinary Planning dispatch. It may reuse the prototype transport, but its sample `effects` row is not proof of a real spec write. After the write, normal AAI planning reads the same draft and proceeds through its existing freeze and state handoff. No alternate planning or STATE writer is introduced.

Registry items closed by this scope: none. The open follow-up list has no CSV intake or decision-panel item; unrelated `fu-sg-r6-config-ext-and-xml` concerns secret scanning, not importing rows.

## Acceptance Criteria Mapping

- Intake AC-001 → Spec-AC-01. Run `bash .aai/scripts/aai-run-tests.sh node --test --test-name-pattern=TEST-001 tests/skills/csv-intake-decision.test.mjs`. It must exit 0 and assert an evidence-backed atomic policy in the real draft spec, citations only to applicable fixture sources actually present, no pending question, all-valid import count 3, and mixed import count 0 with one rejected row. The three-source fixture tests full discovery; a requirement-only fixture tests sufficiency without importer or tests.
- Intake AC-001 → Spec-AC-02. Run the same command with `TEST-002`. It must exit 0 and assert that contradictory requirement and implementation evidence is reported with both source paths and produces one pending decision, with no draft rule before the answer.
- Intake AC-002 → Spec-AC-03. Run the same command with `TEST-003`. It must exit 0 and assert that either chat or panel can win the same question, the loser reads that winner, the original session and intake ref continue, and the partial choice imports 3 all-valid rows or 2 valid rows from a mixed batch with one rejected row. No second question or operator action occurs.
- Intake AC-003 → Spec-AC-04. Run the same command with `TEST-004`. It must exit 0 after a real `SIGKILL` of the process between durable answer acceptance and the spec write, and recovery must write exactly one rule from that accepted answer without asking again.
- Intake AC-003 → Spec-AC-05. Run the same command with `TEST-005`. It must exit 0 after a real `SIGKILL` between the durable spec write and effect acknowledgement, then replay competing deliveries. The draft must contain one rule and retain its unrelated sentinel text byte-for-byte; an edited marked rule and a frozen spec must each refuse replacement.
- Intake AC-002 → Spec-AC-06. Run the same command with `TEST-006`. It must exit 0 when a fixture intake uses the real AAI entrypoint, saves the resolved draft, and invokes the ordinary orchestration dispatch: the returned next role is Planning for that same ref and spec path, not a second decision or an alternate implementation path.
- Companion obligations → Spec-AC-07. Run the same command with `TEST-007`, and `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-prompt-diet.sh`. Both must exit 0: any new `.aai/**` file is classified in `.aai/system/PROFILES.yaml`, and any added `.aai/*.prompt.md` bytes have an accurately measured `JUSTIFIED_ADDITIONS` entry and updated TEST-012 checkpoint.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a clear applicable rule exists in project specifications, requirements, or consistent importer and test behavior, intake SHALL cite available sources in one draft rule and SHALL ask no row-error question. | done | [`docs/ai/tdd/spec-csv-intake-decision/intake.log`](../ai/tdd/spec-csv-intake-decision/intake.log) (direct, no RED log required) | — | TEST-001 |
| Spec-AC-02 | WHEN applicable sources conflict, intake SHALL cite the conflict and SHALL leave the rule unresolved until one operator answer wins. | done | [`docs/ai/tdd/spec-csv-intake-decision/intake.log`](../ai/tdd/spec-csv-intake-decision/intake.log) (direct, no RED log required) | — | TEST-002 |
| Spec-AC-03 | WHEN the policy is missing, either original chat or local panel SHALL accept one bound choice and SHALL continue the original intake with the choice's valid and mixed batch semantics. | done | [`docs/ai/tdd/spec-csv-intake-decision/intake.log`](../ai/tdd/spec-csv-intake-decision/intake.log) (direct, no RED log required) | — | TEST-003 |
| Spec-AC-04 | WHEN the decision process dies after acceptance and before the draft write, restart SHALL reuse the accepted choice and write one rule without another question. | done | [`docs/ai/tdd/spec-csv-intake-decision/intake.log`](../ai/tdd/spec-csv-intake-decision/intake.log) (direct, no RED log required) | — | TEST-004 |
| Spec-AC-05 | WHEN the process dies after the draft write and before acknowledgement, restart and competing deliveries SHALL leave one rule, preserve unrelated text, and refuse replacement of edited or frozen content. | done | [`docs/ai/tdd/spec-csv-intake-decision/intake.log`](../ai/tdd/spec-csv-intake-decision/intake.log) (direct, no RED log required) | — | TEST-005 |
| Spec-AC-06 | WHEN the draft rule is resolved, the same intake ref SHALL advance through the ordinary Planning dispatch with its real spec path. | done | [`docs/ai/tdd/spec-csv-intake-decision/intake.log`](../ai/tdd/spec-csv-intake-decision/intake.log) (direct, no RED log required) | — | TEST-006 |
| Spec-AC-07 | WHEN prompt or new layer files are changed, the profile and prompt-diet checks SHALL pass with the corresponding classification and measured ledger entry. | done | [`docs/ai/tdd/spec-csv-intake-decision/prompt-diet.log`](../ai/tdd/spec-csv-intake-decision/prompt-diet.log) (direct, no RED log required) | — | TEST-007 and prompt-diet suite |

## Implementation plan

- Add one intake decision seam that searches relevant project specifications and requirements, importer code, and tests, returns available source paths and applicability, and distinguishes supported policy, missing policy, and genuine conflict. Fixtures must include a three-source project and a requirement-only project, with actual files rather than precomputed answers.
- Connect the existing dual-surface broker's accepted `atomic` or `partial` value to a local, ref-bound draft writer. Preserve first-winner semantics. Use a deterministic managed rule identity and a conditional write so replay cannot duplicate the rule or overwrite user changes. Persist enough progress to recover at both process-loss boundaries.
- Connect the resolved draft to the existing intake completion and normal Planning handoff. In Codex and Claude flows, keep the same native conversation/session; panel input is an answer value, never a command. Keep generated project content local.
- If implementation adds a `.aai/**` file, classify it in `.aai/system/PROFILES.yaml`. If any `.aai/*.prompt.md` file grows, record the measured delta in `tests/skills/lib/prompt-diet-ledger.sh` and adjust the prompt-diet TEST-012 checkpoint.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/csv-intake-decision.test.mjs | Three-source and requirement-only fixtures: cite actual applicable sources; all-valid and mixed atomic imports; zero question. | — direct strategy | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/csv-intake-decision.test.mjs | Conflicting fixture: source paths reported, one unresolved decision, no silent rule. | — direct strategy | green |
| TEST-003 | Spec-AC-03 | integration | tests/skills/csv-intake-decision.test.mjs | Missing-policy fixture: chat and panel compete; both accepted origins are exercised; partial import and same-session continuation. | — direct strategy | green |
| TEST-004 | Spec-AC-04 | integration | tests/skills/csv-intake-decision.test.mjs | SIGKILL after durable answer and before draft write; restart without a new question. | — direct strategy | green |
| TEST-005 | Spec-AC-05 | integration | tests/skills/csv-intake-decision.test.mjs | SIGKILL after draft write and before acknowledgement; replay, byte-preservation, manual edit and frozen-spec refusals. | — direct strategy | green |
| TEST-006 | Spec-AC-06 | integration | tests/skills/csv-intake-decision.test.mjs | Run the actual intake writer and orchestration dispatch in an isolated AAI fixture; assert Planning ref and path. | — direct strategy | green |
| TEST-007 | Spec-AC-07 | integration | tests/skills/csv-intake-decision.test.mjs | Check new-file profile classification and measured prompt-diet ledger/checkpoint when applicable. | — direct strategy | green |

## Verification

Run the seven declared cases with `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/csv-intake-decision.test.mjs`; expect exit 0 and all seven case names green. Run the prompt-diet suite named above if prompt corpus changes. The test output must identify the fixture paths, policy source, actual spec content, original session/ref, chosen option, all-valid and mixed import counts, both SIGKILL signals, and next dispatch role. Read the resulting draft specs and their unrelated sentinel text, rather than treating a broker effect count as a spec assertion. Record the scoped diff and targeted command exit codes. Independent Validation must judge each declared case and the full relevant suite selection, and report any unavailable native Codex or Claude host check separately.

## Evidence contract

The implementer returns the ref, Spec-AC and TEST IDs, executed commands and exit codes, and scoped diff. Validation supplies an independent report against the same files and commands. The normal Planning continuation is evidenced by the dispatch output naming `csv-intake-decision` and the real draft spec path. The code review uses only the explicit scope above and reports spec compliance and code quality separately.
