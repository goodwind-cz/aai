# Code Review — nested-wait-in-subagent-contract

```yaml
review:
  scope: "origin/main..HEAD (base c7d2736ec95f02cb6a3327c360e363f8a8ab879e, head c7a15fa3) on fix/nested-wait-in-subagent-contract"
  spec: docs/specs/SPEC-0358-spec-nested-wait-in-subagent-contract.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/SUBAGENT_CONTRACT.md:9 (plain line after 'These bind YOU', 81 lines, 5 HAZ lines); TEST-5474 re-run rc 0; hygiene test_080/081/083 rc 0; role-output TEST-010/020 rc 0" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/VALIDATION.prompt.md:209 c2 'Windows; wait for it in the foreground (SUBAGENT_CONTRACT.md).' after the sweep command; TEST-5475 rc 0" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "TEST-5476 rc 0 (real canon.mjs build for all 6 CANON.yaml roles, line once each); this reviewer's own dispatch payload carries the line" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "tests/skills/suite-map.yaml:590-591; TEST-5477 rc 0 (real select-suites.mjs)" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "TEST-5478 rc 0; guard row, bite via mutation-TEST-5478.txt; diff adds no pointer to IMPLEMENTATION/REMEDIATION/SKILL_CODE_REVIEW/SKILL_TDD" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "VALIDATION 27655 -> 27709 = +54 B measured by reviewer (wc -c vs origin/main); ledger entry 54, TEST-012 want_growth 81635 -> 81689, TEST-3837 '+ 54', TEST-3278 '+ 54' dated 2026-12-10; test-aai-prompt-diet.sh rc 0, test_3278 rc 0" }
      - { ac: Spec-AC-07, call: compliant,
          citation: "CHANGELOG.md:33 own '## [unreleased] — fix: ...' heading; TEST-5479 rc 0" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: docs/ai/decisions.jsonl, line: 3838,
          issue: "follow_up_status for fu-nested-wait-in-subagent-contract cites source cc60332bce20a0285c3e15608cf0e53be962a7d6, a pre-rebase commit no branch contains; the fix commit on the branch is 670e9fb3",
          failure_scenario: "after git gc (or in any fresh clone, which never fetches the dangling object) a reader resolving the close's source sha gets 'unknown revision'; the provenance link is dead though the content it names is equivalent to 670e9fb3" }
  cannot_verify:
    - { claim: "A real dispatched harness role, given this payload, actually stays in the foreground for a 70-minute sweep instead of backgrounding it",
        closes_with: "an observed dispatched Validation ride that runs its full sweep and returns its verdict in the same turn (live telemetry, not a repo test); spec records this as residual risk" }
    - { claim: "TEST-5478 guards only the words 'background' and 'without waiting'; other backgrounding phrasings in role prompts are not detected",
        closes_with: "none required; spec residual risk, the contract line reaches every role regardless" }
  overall: pass
```

security_relevant: false

## Scope and spec

Scope: `git diff origin/main..HEAD` in `/Users/ales/Projects/aai-worktrees/nested-wait-in-subagent-contract`, 6 commits, 14 files. Working tree clean at preflight; `worktree.user_decision: undecided`, `inline_review_scope: null`, so the explicit dispatch range was used. It covers the STATE `code_review.scope` path list plus append-only telemetry (EVENTS, test-runs, decisions) and the regenerated `docs/INDEX.md`.
Spec: `docs/specs/SPEC-0358-spec-nested-wait-in-subagent-contract.md` (frozen, ceremony 2). `spec-lint` rc 0, `mutation-gate` GATE PASS 9 rows, rc 0.
The dispatch did not coach: it set no expected findings, pre-rated no severity and excluded no area.

## AC table walk

All seven Spec-AC rows are compliant (see the block above). I checked the evidence independently:
- Re-ran `test-aai-downstream-autopilot.sh` (whole suite, TEST-5470..5479) rc 0, `test-aai-prompt-diet.sh` rc 0 (TEST-012 at 81689, TEST-3837, TEST-4134), `test-aai-suite-reuse.sh test_3278_canon_wording` rc 0 (384490 of 384512 B), `test-aai-role-output.sh` rc 0, hygiene-pack test_080/081/083 rc 0 and `test-aai-recheck.sh` rc 0 (TEST-2715). Logs are in the dispatch scratch `ride/cr-logs/`.
- Byte deltas measured against origin/main: VALIDATION +54 B, SUBAGENT_CONTRACT +282 B (outside the prompt glob, as the spec says). Every credit equals 54.
- RED logs for 5474/5475/5476/5477/5479 each record rc=1. The guard-prechange log for 5478 is present.

Deviations from the frozen spec: none found. The contract line is word-for-word the Scope item 1 text, sits at the specified position, adds no blank line and is not a bullet. The VALIDATION clause is word-for-word Scope item 2. The suite-map globs are in the specified order and place. No pointer was added to the four role prompts that have no backgrounding wording.

## Findings

NB-1 (NON-BLOCKING, P3): `docs/ai/decisions.jsonl:3838`. The follow-up close names `cc60332b`, which is the commit from before the rebase. Its content matches 670e9fb3, but no branch contains it. In a fresh clone or after gc the source link is dead.
Recommended disposition: (a) remediate in tree with `node .aai/scripts/follow-ups.mjs close --id fu-nested-wait-in-subagent-contract --resolved-by nested-wait-in-subagent-contract --source 670e9fb36ad6196d61aae05542c1cb9bed159f51 --correct` (flag shape from the usage text; `--why` deliberately omitted because it rewrites the decision text). If that ledger write would cost a re-sweep, use (d):
accepted residual: P3 provenance precision only — the cited commit is a genuine commit holding the same fix, the squash merge orphans the branch sha in the same way, and nothing was claimed that did not happen.

No other defects. The test code runs under `set -u` without `-e`, and `log_fail` exits, so every `|| log_fail` / `&& log_fail` guard is effective. The role parse handles the role name with a space ("TDD Implementation") through `while read`. Temp output stays under the suite's `$TEST_DIR`, which an EXIT trap removes.

## cannot_verify

1. Runtime behaviour of a real dispatched harness. The rule is prompt text, so only an observed dispatched ride can show it holds.
2. TEST-5478 covers only two phrasings. This is disclosed in the spec.

## Next steps

The orchestrator records the NB-1 disposition. After that the scope is ready for the PR ceremony.
