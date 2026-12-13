```yaml
review:
  scope: "git diff origin/main...a6f32a8f6e7be6b1545994540a4c5ff0fd90638f (base f5242b5d, branch change/intake-confirmed-scope)"
  spec: docs/specs/SPEC-0378-spec-intake-confirmed-scope.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/INTAKE_COMMON.md:107-119 block before METRICS (121); TEST-7700 PASS" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/SKILL_INTAKE.prompt.md:48-50 between STEP 2.5 (41) and STEP 2.6/2.65/3; TEST-7701 PASS" }
      - { ac: Spec-AC-03, call: compliant, citation: "seven .aai/templates/*_TEMPLATE.md sections (before Notes, or at end for RELEASE/RESEARCH); TEST-7702 PASS" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-7703 PASS (real docs-audit --check --strict and --intake-file over pending, confirmed, section-less fixtures)" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/SKILL_SHIP.prompt.md:45-48, 69-70; defaults 1 and 5 lines unchanged; TEST-7704 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/PLANNING.prompt.md:135-139; .aai/templates/SPEC_TEMPLATE.md:47-48; TEST-7705 PASS" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/VALIDATION.prompt.md:176-180; .aai/SKILL_CODE_REVIEW.prompt.md:81-84; 245 lines; TEST-7706 PASS" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/ROLE_COMMON.md:115-122; IMPLEMENTATION:24; REMEDIATION:21; AUTONOMOUS_LOOP:109-110; real unattended-gate classify HITL-1 exit 3 park/scope; TEST-7707 PASS" }
      - { ac: Spec-AC-09, call: compliant, citation: "docs/USER_GUIDE.md:424, 829, 2189-2190; README.md:31; CHANGELOG.md:33; TEST-7708 PASS" }
      - { ac: Spec-AC-10, call: compliant, citation: "tests/skills/lib/prompt-diet-ledger.sh:311 (+3654, re-measured per file with /usr/bin/wc -c); test-aai-prompt-diet.sh TEST-012 comment and want_growth 91884; suite-map row; TEST-7709 PASS; aai-prompt-diet suite rc=0" }
      - { ac: confirmed-scope, call: compliant, citation: "all 45 changed paths mapped below; no unmapped path" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/SKILL_CODE_REVIEW.prompt.md, line: 81,
          issue: "The review confirmed-scope rule says 'map every changed path to a Will do item or a Behaviour changes line' without the allowance VALIDATION step 3b carries ('a test, evidence or generated file maps to the item it supports').",
          failure_scenario: "Any ride whose diff carries docs/INDEX.md, docs/ai/EVENTS.jsonl, docs/ai/tests/test-runs.jsonl or docs/ai/decisions.jsonl (every ride does): a literal reviewer marks those paths unmapped, the row goes non-compliant and the PR is blocked, while Validation on the same diff passes; the two gates disagree on the same rule." }
  cannot_verify:
    - { claim: "Agents actually stop at STEP 2.55 and do not auto-answer the scope question under autopilot / autonomy: high",
        closes_with: "an observed /aai-intake and /aai-ship transcript, or the deterministic gate the owner put out of scope (spec residual risk 2)" }
    - { claim: "Planning copies the section verbatim and Validation/Review map paths correctly (prose-to-prose seam S4)",
        closes_with: "the next rides' specs and review reports carrying the copied section and a confirmed-scope ac_walk row" }
    - { claim: "skill-suite.yml timeout-minutes 32 suffices on CI for the worst shard",
        closes_with: "a green skills-selected-sharded CI run on the PR head (TEST-4039 models it locally)" }
  overall: pass
```

# Code review — intake-confirmed-scope

- Scope: `git diff origin/main...a6f32a8f` (base f5242b5d), worktree `/Users/ales/Projects/aai-worktrees/intake-confirmed-scope`, branch `change/intake-confirmed-scope`. 45 files, +842/-21.
- Spec: `docs/specs/SPEC-0378-spec-intake-confirmed-scope.md` (frozen, with four recorded amendments in `docs/ai/decisions.jsonl`, one owner-signed for the CI timeout).
- Validation report read: `docs/ai/reports/VALIDATION-20261213T144405Z-intake-confirmed-scope.md` (PASS).
- Dispatch prompt: no coaching (no expected findings, no severity pre-rating, no scope exclusion).

security_relevant: false

## Preflight

`git status --porcelain` in the worktree: only `docs/ai/EVENTS.jsonl` modified (telemetry after head, outside the reviewed range). Review scope is the explicit ref range. `git ls-files -ci --exclude-standard`: empty (no gitignored artifacts committed).

## AC table walk

All ten Spec-AC rows compliant; citations in the block above. Commands run by the reviewer:

- `env -u AAI_ROLE bash tests/skills/test-aai-intake-confirmed-scope.sh` — all ten functions PASS.
- `env -u AAI_ROLE bash tests/skills/test-aai-prompt-diet.sh` — rc=0 (TEST-012, TEST-2824, TEST-3837, TEST-4134 arithmetic holds).
- Per-file byte deltas against f5242b5d with `/usr/bin/wc -c`: INTAKE_COMMON 953, SKILL_INTAKE 153, SKILL_SHIP 405, PLANNING 350, VALIDATION 386, SKILL_CODE_REVIEW 313, ROLE_COMMON 526, IMPLEMENTATION 168, REMEDIATION 240, INTAKE_* 20 each (x8). Sum 3654 = ledger lead; 88230 + 3654 = 91884 = want_growth; 953 + 526 = 1479 merge-cleanup/prompt-diet out-of-glob term. Ceiling 4000 respected.
- CLI flags named in the new ROLE_COMMON wording exist: `state.mjs set-human-input` accepts `--question --reason --option` (state.mjs:262), `spec-amend.mjs add --signoff owner --authority` (spec-amend.mjs:1082, 1275).
- The spec's `## Confirmed Scope` equals the intake's except for the one "Copied unchanged" preamble line (awk extract + diff).
- Evidence present: `docs/ai/tdd/intake-confirmed-scope/{red-all,green-suite}.log`, ten `mutation-TEST-77xx.txt` records.

Deviations from the frozen spec text (all covered by recorded amendments): the eight `INTAKE_*.prompt.md` SHARED POLICY lines were edited (amendment 14:33:30Z) although D2, the Out-of-scope paragraph and residual risk 1 still say they are not; INTAKE_COMMON says `run no submission` instead of D1's `run no --submit` (same amendment); four bookkeeping test files (amendment 12:04:55Z); `skill-suite.yml` timeout 31 -> 32 (owner-signed 13:00:50Z). INFO: D2, the Out-of-scope paragraph and residual risk 1 now read stale against the amended Surface list; no behaviour impact.

## confirmed-scope row (every changed path)

| Path(s) | Maps to |
|---|---|
| `.aai/INTAKE_COMMON.md`, `.aai/SKILL_INTAKE.prompt.md`, eight `.aai/INTAKE_*.prompt.md` | Will do 1, 2, 5 |
| seven `.aai/templates/{CHANGE,ISSUE,REQUIREMENT,RFC,RESEARCH,RELEASE,TECHDEBT}_TEMPLATE.md` | Will do 1, 5; Behaviour "New intake docs ... carry a Confirmed Scope section" |
| `.aai/templates/SPEC_TEMPLATE.md`, `.aai/PLANNING.prompt.md` | Will do 2; Behaviour "new specs carry" |
| `.aai/SKILL_SHIP.prompt.md` | Will do 2, 4; Behaviour "/aai-ship asks one confirmation question" |
| `.aai/VALIDATION.prompt.md`, `.aai/SKILL_CODE_REVIEW.prompt.md` | Will do 3; Behaviour "one more blocking check" |
| `.aai/ROLE_COMMON.md`, `.aai/IMPLEMENTATION.prompt.md`, `.aai/REMEDIATION.prompt.md`, `.aai/system/AUTONOMOUS_LOOP.md` | Will do 4; Behaviour "roles park on a HITL question" |
| `.github/workflows/skill-suite.yml` | Behaviour "Added 2026-12-13, owner ... timeout-minutes 31 -> 32" |
| `README.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md` | Will do 5 (user docs, CHANGELOG heading) |
| `tests/skills/test-aai-intake-confirmed-scope.sh`, `suite-map.yaml`, `suite-weights.tsv`, `lib/prompt-diet-ledger.sh`, `test-aai-prompt-diet.sh`, `test-aai-hygiene-pack.sh`, `test-aai-suite-select.sh`, `test-aai-merge-cleanup.sh` | Will do 5 (tests and governance entries) |
| `docs/issues/CHANGE-0304-intake-confirmed-scope.md`, `docs/specs/SPEC-0378-spec-intake-confirmed-scope.md` | Will do 2 (scope stored in intake, carried into spec) |
| `docs/INDEX.md` (generated), `docs/ai/EVENTS.jsonl`, `docs/ai/decisions.jsonl`, `docs/ai/tests/test-runs.jsonl`, `docs/ai/roadmap.yaml` (ship-append) | Ride telemetry / generated companions supporting the items above (Validation 3b's generated/evidence allowance; roadmap entry disclosed in the Surface list). See NB-1: the review prompt's own wording lacks this allowance. |

No unmapped path. HAZ-LEDGER: the five `decisions.jsonl` lines and the `EVENTS.jsonl` / `test-runs.jsonl` lines are pure appends after the base content.

## Findings

### NB-1 (NON-BLOCKING) — `.aai/SKILL_CODE_REVIEW.prompt.md:81`
The new review rule demands every changed path map to a Will do item or a Behaviour changes line, but omits the parenthetical VALIDATION step 3b carries (`a test, evidence or generated file maps to the item it supports`). Failure scenario: every ride's diff carries `docs/INDEX.md` and append-only ledgers; a literal reviewer marks them unmapped, the `confirmed-scope` row goes non-compliant and the PR is blocked while Validation passes on the same diff. This review applied Validation's allowance to stay consistent.
Recommended disposition: remediate-in-tree (add the same parenthetical; the prompt is at 245 of 250 lines, so it fits on the existing lines or one new line, with a matching diet-ledger byte credit), or promote to follow-up ref `fu-review-confirmed-scope-generated-paths` (suggested, not filed) at P3.

### INFO
- `tests/skills/test-aai-suite-select.sh:2469` log text says "ten unsampled suites" while the asserted list has eleven entries (it said "nine" over ten before this diff; inherited miscount, log text only).
- `SKILL_SHIP.prompt.md:48` "unattended refuses it" is prose; `unattended-gate.mjs preflight` does not check `Confirmed by: pending`. Consistent with the owner's Won't do (no deterministic script gate).

## cannot_verify

See the block above: agent obedience to the confirmation stop (prose rule), the Planning-to-Review prose seam, and the CI shard timeout on hosted runners.

## Warning dispositions (H6)

- NB-1: reviewer recommends remediate-in-tree; orchestrator records the chosen artifact.

## Next steps

Orchestrator records NB-1's disposition, then proceeds to the PR step.
