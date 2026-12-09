# Code Review: nested-ride-stalls-on-background-child

```yaml
review:
  scope: "git diff e19768e3..447b648f (base origin/main e19768e32f116e024580e437309f7dffaf97b213, head 447b648f73cb0e1b863443a1865136ee9a4d4b91)"
  spec: docs/specs/SPEC-0352-spec-nested-ride-stalls-on-background-child.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: "tests/skills/test-aai-downstream-autopilot.sh:315-345 TEST-5470 rc 0 (3 units); .aai/SKILL_SHIP.prompt.md:147-149, .aai/ROLE_COMMON.md:133-134; red-TEST-5470 log names ROLE_COMMON and SKILL_SHIP" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/SUBAGENT_PROTOCOL.md:31-42 '## Nested dispatch' after 'When to decompose'; TEST-5471 rc 0; no harness tool names" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "pointers in SKILL_SHIP:149, ROLE_COMMON:134, SKILL_LOOP:352-353, SKILL_ISSUES:58-59; tests/skills/suite-map.yaml:587-589; TEST-5472 rc 0 via real select-suites.mjs" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "prompt-diet-ledger.sh +451 entry; test-aai-prompt-diet.sh want_growth 80304; TEST-3278 +370 term; test-aai-prompt-diet.sh rc 0, TEST-3278 rc 0 (383105 B <= 383127 B); byte deltas re-measured 139/116/115/81" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "CHANGELOG.md:33 heading; TEST-5473 rc 0" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "env -u AAI_ROLE bash tests/skills/test-aai-downstream-autopilot.sh rc 0, TEST-4137 pins single-line" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/SUBAGENT_CONTRACT.md, line: 3,
          issue: "The new rule covers 'a role that spawns its own helpers' and 'a sweep it started', but it lives only in SUBAGENT_PROTOCOL.md, which SUBAGENT_CONTRACT.md line 3 classes as orchestrator-only. The per-dispatch payload (SUBAGENT_CONTRACT) and VALIDATION.prompt.md carry no pointer, so a dispatched Validation role never reads it.",
          failure_scenario: "A ride waits in the foreground on its Validation subagent. That subagent starts the 30-70 min full sweep through its harness's background facility and ends its turn. The ride gets a result block with no verdict, the same stall class one level down. Today only dispatch-prompt prose prevents this (this review's own dispatch had to say 'never end your turn while it is still running')." }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-downstream-autopilot.sh, line: 335,
          issue: "TEST-5470 scans only .aai/*.md and .aai/system/*.md (as Spec-AC-01 says), but its log line claims 'every' exception. .aai/workflow, .aai/roles, .aai/routines, .aai/templates and the harness skill wrappers are not scanned.",
          failure_scenario: "Someone adds an unqualified 'may end the turn on an in-flight dispatch' line to .aai/workflow/WORKFLOW.md or .aai/routines/*.md. TEST-5470 stays green. A reviewer-run scan of every tracked non-docs *.md today finds only the 3 qualified units, so nothing bites yet." }
  cannot_verify:
    - { claim: "A real nested harness (Claude Code Agent, Codex spawn_agent, Gemini) obeys the foreground rule and no longer stalls",
        closes_with: "A live /aai-issues fan-out with two rides that each reach their PR without a manual resume" }
    - { claim: "A dispatched ride can tell reliably whether it is the 'top-level session' or 'itself a dispatched agent' (no deterministic signal is named, e.g. AAI_ROLE)",
        closes_with: "An observed ride transcript at spawn depth >= 1 that picks the foreground branch on its own" }
    - { claim: "The full 148-suite sweep is green (taken from validation r2, detached proof 2ea9262a with a tree equal to the publication HEAD; not re-run by this review)",
        closes_with: "validation r2 report run id test-20261209-142422, or the CI run on the PR head" }
  overall: pass
```

security_relevant: false

## Scope and spec
- Scope: `git diff e19768e3..447b648f` in worktree `/Users/ales/Projects/aai-worktrees/nested-dispatch-wait` (branch `fix/nested-dispatch-wait`). The review covered the full listed path set plus the ledger appends.
- Spec: `docs/specs/SPEC-0352-spec-nested-ride-stalls-on-background-child.md` (frozen, ceremony 2, tdd). Intake: `docs/issues/ISSUE-0142-nested-ride-stalls-on-background-child.md`.
- Coaching check: the dispatch characterized no findings and excluded no area.

## Commands run by this review (env -u AAI_ROLE, worktree HEAD 447b648f)
| Command | rc |
|---|---|
| `bash tests/skills/test-aai-downstream-autopilot.sh` (whole suite) | 0 |
| `bash tests/skills/test-aai-prompt-diet.sh` | 0 |
| `bash tests/skills/test-aai-suite-reuse.sh test_3278_canon_wording` | 0 (383105 B, baseline 383127 B) |
| `bash tests/skills/test-aai-merge-cleanup.sh TEST-2923` | 0 |
| `bash tests/skills/test-aai-retired-loop-runner.sh test_3410_diet` | 0 |
| `node .aai/scripts/mutation-gate.mjs --spec <spec>` | 0 (GATE PASS, 7 rows, degraded=0) |
| `node .aai/scripts/spec-lint.mjs --path <spec>` | 0 |
| Byte deltas vs e19768e3: SKILL_SHIP +139, SKILL_LOOP +116, SKILL_ISSUES +115, ROLE_COMMON +81 (SUBAGENT_PROTOCOL +749, outside both globs) | match ledger/pins |
| Ledger prefix check: EVENTS.jsonl, decisions.jsonl, tests/test-runs.jsonl base blobs are byte-exact prefixes of head | ok |
| `git ls-files -ci --exclude-standard` (gitignored artifacts committed) | empty |
| The TEST-5470 scanner over every tracked non-`docs/` `*.md` (wrappers included), widened to `in-flight (dispatch|child|subagent|role)` | 3 units, all qualified |

## Deviations from the frozen spec
- Scope item 6 amendment: additive with disclosure, class `measurement`, two records in decisions.jsonl (13:46:47Z, 14:23:08Z). It adds credits to TEST-013 (ride-state-handoff), TEST-2824, TEST-4134, TEST-2923 and TEST-3410. Each one equals the measured delta. It is disclosed, and no AC row changed.
- Intake "Expected behavior" allows "or it uses a mechanism that is proven to resume it". The spec picked the foreground rule only. That is within intake latitude, and Planning decided it.

## Findings and recommended dispositions (H6)
1. NON-BLOCKING (P2): `.aai/SUBAGENT_CONTRACT.md:3` / `.aai/VALIDATION.prompt.md` do not reach dispatched roles that background their own sweep. Recommended disposition: **(b) promote to follow-up**, suggested id `fu-nested-wait-in-subagent-contract`. Fix: add one line to the SUBAGENT_CONTRACT Standing payload pointing to SUBAGENT_PROTOCOL.md "Nested dispatch" (or a short "never end your turn while a sweep you started runs" rule), and extend the TEST-5472 pointer list. This is outside the frozen scope, so it should not be remediated in this tree.
2. NON-BLOCKING (P3): TEST-5470 corpus is narrower than its log claims. Recommended disposition: **(d) accepted residual** (or remediate in tree by widening the glob to `.aai/**/*.md`). accepted residual: TEST-5470 scans .aai/*.md and .aai/system/*.md as Spec-AC-01 defines; a reviewer scan of all tracked non-docs markdown found no unqualified unit, so nothing bit and no false record exists.

INFO (no gate):
- The scanner's `turn` test is a substring match, so `return` also matches. This widens detection, which is the safe direction.
- TEST-5473 `grep -cxF ... || true` correctly yields `0` on absence.

## cannot_verify
See the block above: three entries. They cover real nested-harness behavior, how a ride detects that it is top-level, and the full sweep (inherited from validation r2).

## Next steps
- The orchestrator records finding 1 as a follow-up and finding 2 as an accepted residual (quote the line above in `code_review.notes`).
- Stage this report with the scope's commit (SPEC-0013 H4).
