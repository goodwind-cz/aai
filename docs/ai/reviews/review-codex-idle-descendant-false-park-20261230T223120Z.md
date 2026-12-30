```yaml
review:
  scope: "origin/main...HEAD on fix/codex-idle-descendant-false-park (committed diff, 12 files)"
  spec: docs/specs/SPEC-DRAFT-spec-codex-idle-descendant-false-park.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "codex-rollout.mjs:118-132 (activity), :287, :373-377; TEST-3491, 3492, 3493 pass; mutants (drop not_started exclusion, drop task_started detection) fail 3493/3491" }
      - { ac: Spec-AC-02, call: compliant, citation: "codex-rollout.mjs:376-377 (degraded + descendants_not_started); codex-usage.mjs:125-128 (JSON + no_model_call= in line); TEST-3491/3492 assert both" }
      - { ac: Spec-AC-03, call: compliant, citation: "codex-rollout.mjs:131-132 closed allow-list, malformed/partial/non-object set activity; TEST-3494 (9 line kinds, malformed, partial, non-object, second copy, two children) pass; mutant 'turn || !BEFORE_TURN' -> '!BEFORE_TURN' fails 3494" }
      - { ac: Spec-AC-04, call: compliant, citation: "codex-usage.mjs:20-22, 101-105; TEST-3495 (late usage ok, silent fresh 24..50 s, old log and reached limit < 5 s); mutants '< FRESH_MS' -> '< 0' and WAIT_STEPS=0 fail 3495" }
      - { ac: Spec-AC-05, call: compliant, citation: "docs/product/telemetry.md rule paragraphs + CHANGELOG.md one entry; TEST-3496 pass. Wording matches code (see N3 for one nuance)" }
      - { ac: confirmed-scope, call: compliant, citation: "every path maps to the one Will do item: the two scripts and the test, product doc + CHANGELOG (user_visible docs), the intake and spec drafts; docs/INDEX.md, overview.*, EVENTS.jsonl, decisions.jsonl are generated or ledger writes. No unannounced extra. Budget limits and the Claude side are untouched." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-codex-usage.sh, line: 826, issue: "TEST-3494 log_pass text and function claim 'any sign of work' while the test asserts a listed set of line kinds", failure_scenario: "A reader takes the test as proof of the whole negative; the guarantee actually comes from the closed allow-list BEFORE_TURN in codex-rollout.mjs:20, of which the test covers the complement only through nine sample rows plus an unknown type" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/codex-rollout.mjs, line: 287, issue: "observe/attribute JSON gains undocumented fields (not_started, last_line_ms on a root with no usage; descendant_last_line_ms on descendant_unavailable)", failure_scenario: "A consumer that diffs or schema-checks 'observe --json' output sees new keys; attribute bound to a single idle child still returns unavailable no_usage_events plus not_started:true, i.e. a known zero is reported as unknown there (unchanged exit, honest but inconsistent with the budget path)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/codex-usage.mjs, line: 101, issue: "wait decision uses only the FIRST lost descendant (findIndex)", failure_scenario: "Two lost descendants, the first old and the second fresh: no wait, exit 4 although the second may record usage in seconds; reverse order: a 25 s wait spent for a silent old one hidden behind it is not possible, but a fresh first one makes the wait cost 25 s while the second stays lost. Conservative (never wrongly 'within'), cost only" }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-codex-usage.sh, line: 877, issue: "TEST-3495 spends about 35 s of real time; the suite grew from about 10 s to 46 s", failure_scenario: "CI Windows Git Bash is slower per node spawn; the 24..50 s window and 5 s ceilings have margin (poll at 5 s steps, usage written at 7 s is read at 10 s, freshness 60 s), but a loaded runner could stretch it. No observed failure; wait time is inherent to Spec-AC-04" }
    notes: "No BLOCKING finding. Hard limit holds: unknown usage is never counted as zero; the exit-3 lower-bound path is unchanged and a reached limit skips the wait."
  cannot_verify:
    - { claim: "The measured order of lines in real Codex logs (context before request, usage last; the 23 s / 4.4 s / 54 idle sub-agents figures) holds for other Codex versions and machines", closes_with: "run the reader on logs of another machine/CLI version via a node script that prints counts only; the spec names this as residual risk" }
    - { claim: "Real Codex writes a usage line within the 25 s wait for every healthy first turn", closes_with: "an AAI_CODEX_SMOKE=1 run with a live sub-agent, or a distribution over more logs" }
    - { claim: "Linux CI and Windows Git Bash timing of TEST-3495 (24..50 s window)", closes_with: "CI runs on both legs; locally only macOS was run (suite 46 s, all pass)" }
    - { claim: "Behaviour when two budget checks run while a descendant starts its first request between task_started and the first written line (a request in flight counted as zero for that instant)", closes_with: "not testable from synthetic logs; inherent to the log-only design, named in the spec residual risk" }
```

# Code review: codex-idle-descendant-false-park

Scope: `git diff origin/main...HEAD`; spec `SPEC-DRAFT-spec-codex-idle-descendant-false-park`; earlier contract SPEC-0258 D5, D7, D8, D10, D11. Formed from the diff first, then the spec.

## What I ran
- `env -u AAI_ROLE bash tests/skills/test-aai-codex-usage.sh`: all 25 tests pass, 46 s, TEST-3121 skipped (opt-in).
- Mutations on a scratch copy of the committed tree (tracked files untouched): removing the `not_started` exclusion fails TEST-3491 and 3493; disabling `task_started` detection fails 3491; dropping the `res.turn` clause fails 3494 (a compaction inside a turn gives exit 0); `< FRESH_MS` -> `< 0` and `WAIT_STEPS = 0` fail 3495. The tests fail for the right reason.

## Findings
Callers: `attribute` and `observe --descendants` now return an ok observation with `degraded: [descendant_not_started]` for an idle descendant, so the append-run note carries `usage_degraded=descendant_not_started` (asserted in TEST-3491). A thread-bound `attribute` on a single idle child is unchanged (unavailable, exit 4). Wait loop: bounded at 5 steps of 5 s, skipped when the lower bound already reaches the limit or the last line is 60 s old or more, a missing or zero timestamp skips it, a future timestamp only waits to the same bound. Each tick re-reads the whole tree (6 reads worst case, once per check, only in the fresh case). `Atomics.wait` on the main thread is valid in Node and portable to Windows; SIGINT still kills the process. Race with a half-written line: a partial tail counts as activity, so it stays unknown and the next tick re-reads.

NB1 (test name overpromises, TEST-3494): disposition remediate-in-tree, reword to the listed signs plus 'closed allow-list'.
NB2 (extra JSON fields): disposition accepted residual: new fields on an error/unavailable branch, no consumer reads them, no false record; document or drop `last_line_ms` from root observations.
NB3 (first lost descendant only): disposition accepted residual: conservative, cost only, no false 'within'. Docs say "its last line", singular, which matches the first-lost behaviour; fine.
NB4 (35 s test): disposition accepted residual: inherent to the 25 s wait AC.

Documentation matches code: the budget line suffix, the 60 s / 25 s numbers, exit 4 vs 3 at the lower bound, and the residual-risk paragraph on a prompted-then-dead sub-agent. SPEC-0258 itself is not edited; the amendment exists as two ledger records (the first is superseded by the second, whose text matches the code), owner sign-off owed per `fu-amend-*`, as the spec discloses. The spec table still shows `planned`; the orchestrator stamps terminal statuses at close.

security_relevant: false
