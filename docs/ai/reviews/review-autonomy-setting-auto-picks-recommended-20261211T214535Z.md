# Code Review: autonomy-setting-auto-picks-recommended (round 1)

```yaml
review:
  scope: "git diff 93d428f4..4d0544c4 (branch change/autonomy-setting-auto-picks-recommended, worktree /Users/ales/Projects/aai-worktrees/autonomy-setting)"
  spec: docs/specs/SPEC-0371-spec-autonomy-setting-auto-picks-recommended.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "round-budget.mjs:28 ROUND_CAP_BASE=ROUND_BUDGET_DEFAULT; orchestration-dispatch.mjs:1201-1213 non-enumerable round_budget; TEST-7300 PASS (cmp of three outputs)" }
      - { ac: Spec-AC-02, call: compliant, citation: "round-budget.mjs:66-69 roundCap base, :72-77 configuredBase, :93-97 resetGate default from <root>/docs/ai; TEST-7301 PASS" }
      - { ac: Spec-AC-03, call: compliant, citation: "orchestration-dispatch.mjs:280-305 autoSplitLogged + roundCapStop high branch; autonomy.mjs:97-102,124-146; TEST-7302 PASS; reviewer probe: split -> not_run -> rule 11 Validation -> FAIL again -> set-human-input" }
      - { ac: Spec-AC-04, call: compliant, citation: "autonomy.mjs:31 WORKTREE_PICK (required absent), :103-108, :127-135 set-worktree; TEST-7303 PASS" }
      - { ac: Spec-AC-05, call: compliant, citation: "autonomy.mjs:32-35,109-111; SKILL_INTAKE.prompt.md:81-82; SKILL_SHIP.prompt.md:53-55; TEST-7304 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "autonomy.mjs:28 closed STOPS, :93-95 exit 2 before any write; TEST-7305 PASS; reviewer probe merge/__proto__ exit 2" }
      - { ac: Spec-AC-07, call: compliant, citation: "project-config.mjs:100-117,167-179,222-226,313-328; TEST-7306 PASS" }
      - { ac: Spec-AC-08, call: compliant, citation: "ride-status.mjs:167-188,236-247; autonomy.mjs:150-160; TEST-7307 PASS" }
      - { ac: Spec-AC-09, call: compliant, citation: "SKILL_LOOP.prompt.md:349-350; SKILL_HITL.prompt.md:156-164; PROFILES.yaml:288; TEST-7308 PASS; TEST-012, test_090, TEST-3410, TEST-4037 PASS" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/orchestration-dispatch.mjs, line: 301,
          issue: "focus ref interpolated unquoted into a shell command string the orchestrator executes; the ref comes from readScalar (line 1016) with no shape check",
          failure_scenario: "STATE edited outside state.mjs with current_focus.ref_id 'a-b;touch${IFS}PWNED' plus two round_reset lines under autonomy: high -> dispatch returns 'node .aai/scripts/autonomy.mjs decide --stop review_round_cap --ref a-b;touch${IFS}PWNED --round 2/2'; ORCHESTRATION step 3 runs it and the shell executes touch PWNED" }
      - { rank: NON-BLOCKING, file: .aai/scripts/autonomy.mjs, line: 127,
          issue: "l3_worktree writes STATE (set-worktree, rationale autonomy-high) before the ledger append; an append failure leaves an auto-pick in STATE with no decisions.jsonl line",
          failure_scenario: "docs/ai/decisions.jsonl not writable (EACCES/ENOSPC) under autonomy: high -> set-worktree succeeds, appendFileSync throws, exit 1 'could not append'; STATE.worktree.user_decision=worktree stays, nothing is logged, contrary to 'every auto-pick is logged'" }
      - { rank: NON-BLOCKING, file: .aai/SKILL_LOOP.prompt.md, line: 349,
          issue: "the relay covers only a decide that printed AUTO-PICKED; a decide exiting 3 at the cap raises no human_input",
          failure_scenario: "dispatch --root reads autonomy: high but autonomy.mjs decide runs with a cwd whose config is standard or malformed (or the file is edited between the two) -> exit 3 NOT-PICKED, ORCHESTRATION step 3 STOPs, no HITL block; the next ticks re-emit the same command until the stagnation guard (3 ticks) escalates" }
  cannot_verify:
    - { claim: "The ROUND-CAP SPLIT procedure (file one intake, spec-amend add --signoff none, set-validation/set-code-review not_run) produces a reduced scope that closes", closes_with: "one dogfood ride reaching the cap under autonomy: high, or a fixture driving the three prompt steps end to end" }
    - { claim: "An auto-split ride can still open its PR: spec-amend add --signoff none files a fu-amend-* follow-up, and nothing-left-behind gates by follow-up id prefix", closes_with: "nothing-left-behind run on a fixture holding a fresh fu-amend-* item for the ref" }
    - { claim: "CI shard bound: timeout-minutes 27 and the 512 s fallback weight for aai-autonomy hold on hosted runners", closes_with: "a hosted skill-suite run on this branch (TEST-4039 there)" }
    - { claim: "Downstream installs: state.mjs now imports lib/project-config.mjs transitively through round-budget.mjs (both are core in PROFILES.yaml)", closes_with: "test-aai-install-parity or a scratch aai-sync install running state.mjs reset-block" }
    - { claim: "Full-sweep regressions outside the targeted suites", closes_with: "validation round 2 full sweep (running in a separate checkout; not run by this reviewer)" }
  overall: pass
```

security_relevant: true

## Scope and spec

- Scope: `git diff 93d428f4..4d0544c4` over the paths in the dispatch, in worktree `/Users/ales/Projects/aai-worktrees/autonomy-setting` (HEAD 4d0544c4, base origin/main 93d428f4). Ledger lines (`docs/ai/*.jsonl`, `roadmap.yaml`) were read too; they are telemetry.
- Spec: `docs/specs/SPEC-0371-spec-autonomy-setting-auto-picks-recommended.md` (frozen, ceremony 2).
- Dispatch note (anti-gaming): the dispatch listed areas to pay attention to (ref interpolation, all-or-nothing, idempotency, merge/release reach, byte-identical standard, prompt text) and called ledger lines telemetry. It did not name expected findings or rate severity. The full scope was reviewed anyway.

## Evidence run by the reviewer

- `env -u AAI_ROLE bash tests/skills/test-aai-autonomy.sh`: 9/9 PASS (TEST-7300..7308).
- `test-aai-prompt-diet.sh test_012_growth_sum_matches_ledger` rc 0; `test-aai-hygiene-pack.sh test_090_suite_map_pin` rc 0 (151 rows); `test-aai-retired-loop-runner.sh test_3410_diet` rc 0; full `test-aai-suite-select.sh` rc 0 (TEST-4037 and TEST-4039 included); full `test-aai-round-budget.sh`, `test-aai-ride-status.sh`, `test-aai-orchestration-dispatch.sh` rc 0; full `test-aai-project-config.sh` rc 0.
- Scratch probes (fixture roots under the session scratchpad): high cap -> `autonomy_high_split` + decide command; decide logs once; ROUND-CAP SPLIT step (c) -> rule 11 Validation; a second FAIL at the same cap -> `set-human-input` (one split per cap holds); `merge` and `__proto__` stops exit 2 and write nothing; `--recommendation toString` exits 3 (own-property lookup); `autonomy: high # c` is invalid with one NOTE; `autonomy: "high"` and `autonomy:high` parse; `round_budget: 04` parses as 4; a valid key plus an unrelated error gives the malformed NOTE and the defaults; ride-status with no STATE still renders (auto_picked defaults to `[]`).
- Repro of NB-1: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/repro-nb1-ref-injection.sh` (prints the injected command; it does not execute it).

## Owner scope guard

- Merge, release, the L3 pre-merge checkpoint and the L3 review waiver: `autonomy.mjs` admits only three stops (closed frozen list, `includes` on an array, so prototype names are refused); no merge, release, merge-policy, unattended-gate or HITL-9 file reads the setting (TEST-7305 grep). No `decisions.jsonl` reader that grants authority (`merge-policy` hitl_decision, `owner-decision-citations`, `routine-emit` routine_authorization, `unattended-gate` unattended_decision) matches `type: autonomy_decision`. No path found by which `autonomy: high` reaches a merge, a release or a waiver.
- Every auto-pick logged: holds on the success paths; NB-2 is the one failure path where a pick lands in STATE unlogged.

## Spec deviations (listed even where reasonable)

1. Post-freeze amendment: the TEST-7306 and TEST-7307 Mutation cells were changed (escaped parentheses); recorded as `spec_amendment` with `owner_signoff: false`, tracked by `fu-amend-autonomy-setting-auto-pi-c9861c` (P2). Owner sign-off still owed.
2. Files outside the spec's "Inline review scope": `.github/workflows/skill-suite.yml` (timeout 26 -> 27, the validation round 1 remediation), `tests/skills/test-aai-suite-select.sh`, `tests/skills/test-aai-hygiene-pack.sh`, `tests/skills/test-aai-retired-loop-runner.sh`, `docs/USER_GUIDE.md`, `docs/INDEX.md`. All are companion pins or docs; no AC covers the CI timeout. STATE `code_review.scope` also omits `skill-suite.yml` and `test-aai-suite-select.sh`.
3. Product doc wording: "`decisions.auto_picked` in `--json`, only when the ride has picks" — the JSON always carries the key (an empty list without picks); only the text line is conditional. "One line per ref, stop and round" — for `l3_worktree` and `intake_optional` the idempotency key is ref, stop and pick. INFO.

## Findings

### NB-1 (NON-BLOCKING, security) — unquoted ref in the dispatch command
`.aai/scripts/orchestration-dispatch.mjs:301` builds `--ref ${ref}` with no quoting, and the focus ref is read by `readScalar` (line 1016) without the `REF_RE`/`SLUG_RE` check that `state.mjs refFlag` applies on write. Failure scenario in the YAML block above; reproduced. Bite needs a STATE written outside `state.mjs`, and the pre-existing `set-human-input` command already places the same ref inside double quotes (where `$(...)` expands), so this widens an existing surface rather than opening a new class. Recommended disposition: remediate-in-tree — take the high branch only when the ref matches the display or slug shape (else fall back to today's HITL stop), or shape-check the focus ref once in `buildSnapshot`; add one test row.

### NB-2 (NON-BLOCKING) — STATE before ledger in `l3_worktree`
`.aai/scripts/autonomy.mjs:127-145`. Spec D4 fixes this order (set-worktree first, nothing more if it fails), so it is spec-compliant; the reverse failure is unhandled. Recommended disposition: promote to a follow-up (P3) — e.g. append first and drop the line only if set-worktree fails, or print the STATE write in the exit-1 message so the park names it.

### NB-3 (NON-BLOCKING) — no fallback when the cap's decide does not pick
`.aai/SKILL_LOOP.prompt.md:349-350` and ORCHESTRATION step 3. Bounded by the stagnation guard, so a ride cannot run on silently; it costs up to three ticks. Recommended disposition: accepted residual (P3, no observed bite, no false record), or a one-line prompt clause "decide exit != 0: run set-human-input with the round menu".

### INFO
- SKILL_INTAKE "show no menu even on request": under `high` an explicit owner request for the closing questions is overridden; this matches spec D6.
- `autonomy.mjs decide` accepts any `--ref`/`--round` string (no shape check); lines are JSON-escaped and grant nothing, so no failure mode.
- HITL ROUND-CAP SPLIT vs NARROWED GUARDRAIL: consistent — the text says the invoking ride runs the split, not the resolver, so the resolver still writes only `human_input` plus the one mapped target. Step (c) uses `set-validation --status not_run`, which state.mjs permits outside `reset-block` and which does not count a round; this is what makes "the reduced scope gets one fresh check" and "the same cap again parks" hold (verified by probe).

## Warning dispositions (H6)

- NB-1: remediate-in-tree (recommended).
- NB-2: promote to follow-up, suggested id `fu-autonomy-worktree-unlogged-pick` (P3) — suggested, not filed.
- NB-3: accepted residual: stagnation guard bounds a non-picking decide at the cap to three ticks before HITL; no observed bite, no false record.

## Next steps

Orchestrator records the dispositions (decisions.jsonl / follow-up), optionally remediates NB-1, and merges this verdict with validation round 2.
