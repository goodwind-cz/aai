# Code review: question-is-a-menu-guard

```yaml
review:
  scope: git diff origin/main...HEAD (683bd141..96ca5af3, branch feat/question-is-a-menu-guard)
  spec: docs/specs/SPEC-DRAFT-spec-question-is-a-menu-guard.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/AGENTS.md rule 2 and .aai/ROLE_COMMON.md OPERATOR INTERACTION; TEST-9601" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/menu-guard.mjs:118-128,189-192; TEST-9603, TEST-9606" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/menu-guard.mjs:166-188 (exclusive claim before the block); TEST-9603, TEST-9604, TEST-9605" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/menu-guard.mjs:75-93,132-164; TEST-9602, TEST-9604, TEST-9605; see N2" }
      - { ac: Spec-AC-05, call: compliant, citation: "tests/skills/fixtures/menu-guard-samples.mjs and the spec table, compared by TEST-9602; the own-history row is under cannot_verify" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/templates/hooks/settings-hooks.json Stop, .aai/scripts/codex-hook.mjs:84-88, product doc Limits; TEST-9605, TEST-9606; see N3" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/scripts/menu-guard.mjs:143-144 (1 MiB read), TEST-9607 (see N1), sweep2.rc = 0 at this HEAD" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps, table below" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/lib/menu-guard.test.mjs, line: 178,
          issue: "The hostile messages of TEST-9607 never reach the matching stage",
          failure_scenario: "Each text ends in a one-item list, so lastList returns null before any MARKERS, PICK or question pattern runs. A later pattern with exponential backtracking would pass this test and hang the Stop hook." }
      - { rank: NON-BLOCKING, file: .aai/scripts/menu-guard.mjs, line: 46,
          issue: "The 'co ... mám' and 'kter... máme' forms also match questions that introduce a report",
          failure_scenario: "A final message 'Co mám hotové?' followed by '1. sestavení / 2. testy' is sent back although it asks nothing; one needless turn." }
      - { rank: NON-BLOCKING, file: docs/product/question-is-a-menu-guard.md, line: 40,
          issue: "The list of places where the check is not active leaves out hosted and remote Claude Code sessions",
          failure_scenario: "CLAUDE_INTERACTIVE (menu-guard.mjs:132) admits four entrypoints. The Claude Code 2.1.356 binary also holds the strings remote_mobile, remote_desktop and ssh-remote next to them (read as strings, not seen in a session). A user of such a session with the overlay gets no check and no document says so." }
  cannot_verify:
    - { claim: "192 asks, 21 missed, 1 false hit in 2301 own-history messages", closes_with: "a repeatable labelled set; it is private and not committed" }
    - { claim: "The guard works in a live Codex session", closes_with: "one interactive Codex run with the trusted Stop hook" }
    - { claim: "Claude Code desktop and VS Code use the listed entrypoint values, and hosted sessions use others", closes_with: "CLAUDE_CODE_ENTRYPOINT read in each kind of session" }
    - { claim: "Claude Code sends last_assistant_message on every normal turn; if it leaves it out when a turn ends without text, the user sees a needless 'could not be read' notice", closes_with: "a captured Stop payload of a turn without final text" }
    - { claim: "The live list, notice, menu sequence of 2026-12-25", closes_with: "a recorded session; the spec only states it" }
    - { claim: "Behaviour on Windows", closes_with: "a run there" }
  overall: pass
```

security_relevant: true

The marker carries over from validation of this ref (Stop hook guard with a claim file). None of the three findings here opens a security hole.

## Scope and method

- The worktree is on the feature branch at 96ca5af32f2b6792281d1e30c8249f42c77d7ff8. The only uncommitted file is `docs/ai/EVENTS.jsonl` (ride events). `git diff --check` is clean.
- The whole diff was read. The dispatch did not coach on findings.
- Reviewer model: claude-opus-5-6. STATE records the same model for planning, implementation and remediation. The context was separate; the model was not. Validation ran on claude-sonnet-5-5.

## Commands run

| Check | Result |
|---|---|
| `test-aai-menu-guard.sh` | pass, TEST-9601 to TEST-9607 |
| `test-aai-hooks-overlay.sh` | pass |
| `test-aai-operator-experience.sh` (ship continuation of codex-hook) | pass |
| Merge of the old overlay, then the new one, in a scratch folder | 4 hooks added, then 1 added and 4 already present; no duplicate. The upgrade path in the product doc holds. |
| 20 hand-made messages (CRLF, headings, nested lists, quotes, letters) | as promised apart from N2 and known kinds of miss |
| 21 repeated units in lead, item and tail, up to the 16 KiB window | none above 40 ms |
| TEST-9607 on a copy that burns 3 s when the matching stage sees more than 500 characters | the test still passes; the positive control took 3007 ms (N1) |

The full sweep was not repeated; its record is in the validation evidence.

## Confirmed Scope map

| Paths | Will do item |
|---|---|
| `.aai/AGENTS.md`, `.aai/ROLE_COMMON.md`, prompt ledger, prompt-diet and merge-cleanup numbers | Complete the rule |
| `menu-guard.mjs`, `codex-hook.mjs`, `settings-hooks.json`, `PROFILES.yaml` | Add the guard |
| menu-guard suite, test module and samples, hooks-overlay suite, suite map, weights, hygiene and suite-select numbers, `skill-suite.yml` limit | Tests and registration of the guard |
| product doc, USER_GUIDE, CHANGELOG, INDEX, spec, EVENTS, decisions | Documents and ride records of both items |

Won't do is respected: one block per prompt, options are not judged, nothing installs the hooks. Codex projects that already registered `codex-hook.mjs` for Stop get the check with the update; the changelog and product doc say so.

Deviations from the frozen spec: two measurement amendments, both in `decisions.jsonl`, without owner sign-off. Promise and scope did not change.

## Findings and dispositions

- **N1, P3, TEST-9607 does not reach the patterns.** The current patterns were fast in the probe above, so nothing bites now. Fix: end the hostile text with a two-item list and also put the unit in the lead, an item and a tail under 800 characters. Recommended: remediate in tree if the branch is touched again; otherwise
  accepted residual: TEST-9607 bounds the clean-up and list search, not the matching patterns; probed by hand at review, no slow case.
- **N2, P3, a report introduced by "Co mám hotové?" is sent back.** It costs one short turn, which Confirmed Scope and the product doc accept in general.
  accepted residual: a rhetorical question with "mám" or "máme" before a report can cost one needless turn.
- **N3, P3, hosted and remote sessions are missing from the limits.** Recommended: remediate in tree with one line in the product doc and spec-side list, for example "Claude Code sessions started from the web, a phone or another host". The spec is frozen, so its line needs a disclosed amendment; the product doc alone is enough for users.

No BLOCKING finding.

## Next steps

The orchestrator records the three dispositions. A change limited to the product doc does not touch the reviewed code.
