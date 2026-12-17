# Code review (round 2): bootstrap-partial-and-tech

```yaml
review:
  scope: git diff 2a76165f..52464723 (branch change/bootstrap-partial-and-tech, HEAD 52464723; 2a76165f = merge base with origin/main)
  spec: docs/specs/SPEC-DRAFT-spec-bootstrap-partial-and-tech.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/aai-bootstrap.mjs run() conflictPaths -> skip set -> writeOutputs, Not written block, stderr forms, EXIT_CONFLICT; writeFileIfChanged returns on skip.has(rel) before any read/write; TEST-9310 rerun exit 0" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/aai-bootstrap.mjs conflictPaths: [] with force, iterates planned paths only; TEST-9311 rerun exit 0" }
      - { ac: Spec-AC-03, call: compliant,
          citation: ".aai/scripts/aai-bootstrap.mjs renderLegacyIndex/isGeneratedIndex/regenerableIndex; TEST-9312 rerun exit 0 incl. the new run-level case 'an index with the AAI heading is managed output and is rewritten, hand edits included' (tests/skills/lib/aai-bootstrap.test.mjs:2140)" }
      - { ac: Spec-AC-04, call: compliant,
          citation: ".claude/skills/aai-tech/SKILL.md + .agents/.codex/.gemini mirrors, README rows, SKILLS.md row, docs/skill-catalog-data.json, .aai/scripts/lib/skills-catalog.mjs codexCell (disclosed amendment); TEST-9313 rerun exit 0; sync-harness-skills.mjs --check 43/43" }
      - { ac: Spec-AC-05, call: compliant,
          citation: ".aai/scripts/aai-bootstrap.mjs TECH_SKILL_HINT second block line, TECH_SEED_HINT unchanged; .aai/SKILL_BOOTSTRAP.prompt.md '## Technology contract' menu; TEST-9314 and test-aai-doctor.sh test_4126 rerun exit 0" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "CHANGELOG.md:33 single heading; docs/product/bootstrap.md names Not written, skills.local/README.md, /aai-tech and now describes the index behaviour accurately (B1 fixed); TEST-9315 rerun exit 0" }
      - { ac: confirmed-scope, call: compliant,
          citation: "every changed path maps: aai-bootstrap.mjs, SKILL_BOOTSTRAP -> Will do 1-3; skills-catalog.mjs, HARNESS_SKILLS.yaml comment, aai-tech wrappers, codex/gemini READMEs, SKILLS.md, SKILL_CATALOG.html, skill-catalog-data.json -> Will do 3; CHANGELOG, USER_GUIDE, product doc, spec, INDEX.md -> Will do 4 docs; tests/** -> Will do 4 tests; round-1 review report + two repro scripts under docs/ai/reviews -> review evidence for Will do 4; decisions.jsonl, roadmap.yaml, EVENTS.jsonl -> ride ledgers/telemetry" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-bootstrap-node.sh, line: 805,
          issue: "The TEST-9312 log_pass line still says 'a manual addition or the other agent stays untouched and is listed' without the legacy-layout qualifier the round-1 B2 fix put on the node case name; it is the text recorded in the green-9312 evidence log.",
          failure_scenario: "a reader of the suite output or docs/ai/tdd/bootstrap-partial-and-tech/green-9312.log takes it as proof that a hand edit to any index is kept; for a current-layout index (AAI heading) the edit is replaced with exit 0, as the new TEST-9312 run-level case itself pins" }
  cannot_verify:
    - { claim: "the legacy '<Agent> local skills index' layout matches what downstream agent-run bootstraps actually wrote",
        closes_with: "one real downstream .codex/.gemini skills.local/README.md run through isGeneratedIndex" }
    - { claim: "the ps1 launcher passes exit 1 through after a partial write on Windows",
        closes_with: "TEST-3955 / BS-02 ps1 leg on the Windows CI job" }
    - { claim: "an agent following SKILL_BOOTSTRAP shows the now/later menu only when the Technology contract block is printed, and 'now' runs TECH_EXTRACT",
        closes_with: "an agent-run /aai-bootstrap transcript on a template-seed tree" }
    - { claim: "Codex, Gemini and .agents harnesses discover and invoke /aai-tech",
        closes_with: "a live invocation in each harness" }
    - { claim: "full sweep green (validation round 2)",
        closes_with: "not rerun here (brief forbids a full sweep); docs/ai/reports/VALIDATION-20261217T150500Z-bootstrap-partial-and-tech.md" }
  overall: pass
```

security_relevant: false

## Scope

- Diff: `git diff 2a76165f..52464723`, branch `change/bootstrap-partial-and-tech`, worktree `/Users/ales/Projects/aai-worktrees/bootstrap-partial-and-tech`. The working tree had only telemetry edits (`docs/ai/EVENTS.jsonl`, `docs/ai/tests/test-runs.jsonl`), outside the range.
- Spec: `docs/specs/SPEC-DRAFT-spec-bootstrap-partial-and-tech.md` (frozen, Confirmed Scope present, one disclosed amendment adding `lib/skills-catalog.mjs` to D4).
- Round 1: `docs/ai/reviews/review-bootstrap-partial-and-tech-20261217T141313Z.md` (FAIL: B1, B2). Remediation commit: `52464723`.
- Dispatch prompt: it relayed the round-1 findings and the dispositions already recorded. It did not pre-rate new findings or exclude areas, so no coaching is recorded. I reviewed the full range, not only the remediation commit.

## What I ran (read-only on code)

- `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh` with `test_9310_partial_write`, `test_9311_force_narrow`, `test_9312_index_regeneration`, `test_9313_aai_tech_wrapper`, `test_9314_tech_recommendation` and `test_9315_docs`: all exit 0.
- `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap.sh`: exit 0.
- `env -u AAI_ROLE bash tests/skills/test-aai-doctor.sh test_4126_doctor_bootstrap_agree`: exit 0 (S2 seam).
- `node .aai/scripts/sync-harness-skills.mjs --check`: OK, 43 wrappers. `spec-lint --path <spec>`: LINT PASS. `spec-amend list --strict`: exit 0.
- `test-aai-harness-shims.sh` was not rerun because `52464723` does not touch it. Round 1 ran test_3133, test_4130 and test_4139 and all exited 0.

## B1 / B2 re-check

- **B1 fixed.** `docs/product/bootstrap.md:28-37`, `CHANGELOG.md:39-42` and `docs/USER_GUIDE.md:361-364` now say the following. Only the older `<Agent> local skills index` layout is regenerated without a marker, and an edited copy of that layout stays a conflict. An index that carries the AAI heading or marker is always rewritten, and hand edits in it are replaced. This matches the code: `MANAGED_MARKS` (`aai-bootstrap.mjs:632-634`) contains both `AAI Dynamic Skills` and `FILE_MARKER`, so either one makes `isManagedFile` true. The product doc's "Limits" line ("two known layouts") is still consistent, because an index with neither the heading nor the marker can only be regenerated through `isGeneratedIndex`.
- **B2 fixed.** The node case is renamed to `a manual addition to the legacy layout and the other agent stay untouched ...` (`tests/skills/lib/aai-bootstrap.test.mjs:2126`). A new run-level case (:2140) checks both a marked index and an index without the marker line that carries a hand edit. Each one is rewritten, the edit is gone, the marker is present, nothing is listed and the exit is 0. This pins the behaviour the docs now describe. I confirmed the case runs inside `test_9312_index_regeneration` (`run_node_tests TEST-9312`).

## AC table walk

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | Partial write, Not written block, three stderr forms, exit 1 precedence over 3; TEST-9310 |
| Spec-AC-02 | compliant | `conflictPaths` empty with `--force`, only planned paths iterated; TEST-9311 |
| Spec-AC-03 | compliant | Legacy LF/CRLF/zero rows regenerated; an edited copy or the other agent's copy is kept; a current-layout index is rewritten because of its heading (now pinned at run level); TEST-9312 |
| Spec-AC-04 | compliant | Four wrapper copies, indexes, SKILLS.md, catalog JSON, harness check, TEST-012 at 94515; TEST-9313 |
| Spec-AC-05 | compliant | Seed hint unchanged plus the `/aai-tech` line; the prompt menu; TEST-9314, TEST-4126 |
| Spec-AC-06 | compliant | One CHANGELOG heading; product doc names all three and is now accurate; TEST-9315 |
| confirmed-scope | compliant | Mapping in the YAML block; no unannounced path |

Deviations from the frozen spec. These are unchanged from round 1, and none changes the verdict:
1. Paths outside the spec's "Inline review scope" list: USER_GUIDE, the HARNESS_SKILLS.yaml comment, test-aai-harness-shims.sh, the ride ledgers and the round-1 review artifacts. All of them map to the Confirmed Scope.
2. The `lib/skills-catalog.mjs` amendment is disclosed. Owner sign-off is still owed under `fu-amend-spec-bootstrap-partial-and-tech` (P2, open).
3. D6 asks for exact-file allowlist rows, but the rows are directory globs. This is round-1 N2, already recorded as an accepted residual.
4. The current-layout half of `isGeneratedIndex` cannot be reached from `run` (INFO, as in round 1).

## Findings

### N4 (NON-BLOCKING): the TEST-9312 pass line still makes the claim B2 removed from the case name
- Where: `tests/skills/test-aai-bootstrap-node.sh:805`: `log_pass "TEST-9312: legacy and unmarked current-layout indexes are regenerated without --force; a manual addition or the other agent stays untouched and is listed"`.
- Failure scenario: this line is the TEST-9312 claim that ends up in suite output and in `docs/ai/tdd/bootstrap-partial-and-tech/green-9312.log` (line 5). It says a manual addition stays untouched without saying "legacy layout". For a current-layout index the opposite happens, and the new run-level case pins it. Someone reading the evidence would conclude that hand edits are protected for every index.
- Why NON-BLOCKING and not B2-class: the test identifiers themselves are accurate. These are the shell function `test_9312_index_regeneration` and the node case names, which were fixed in 52464723. This is a summary string in the shell harness. No backing check fails.
- Recommended disposition: (a) remediate in-tree. Reword it to, for example, `... a manual addition to the legacy layout, or the other agent's index, stays untouched and is listed; an index with the AAI heading is rewritten`. It is a one-line string change with no code effect, so it needs no further review round. (d) accepted residual is not available because the line leaves a false record.

### Earlier findings (already dispositioned, re-checked, no change)
- N1 (kept skill listed with the planned command) -> follow-up `fu-bootstrap-kept-skill-manifest` (P3), present in `docs/ai/decisions.jsonl`.
- N2 (BS-02 allowlist globs): `accepted residual: P3 assurance-strength; the K21 corpus (writes/keeps) and TEST-9310 pin the exact written and kept files, BS-02 rows only widen what parity tolerates in one scenario, no observed bite, no false record.`
- N3 (docs-hub card shows aai-tech as script-first) -> follow-up `fu-docs-hub-non-skill-prompt` (P3), present in `docs/ai/decisions.jsonl`.

No new code defects. The only change since round 1 is docs, tests and review artifacts. I re-read the module hunks (`conflictPaths`, `isGeneratedIndex`, `regenerableIndex`, `writeOutputs` skip, the `run` flow) and found nothing beyond round 1.

## cannot_verify
See the YAML block: the legacy layout's fidelity to real downstream files, Windows ps1 exit pass-through, the agent's menu behaviour, harness discovery of `/aai-tech`, and the full sweep (not rerun here).

## Warning dispositions (H6), for the orchestrator to record
- N1: follow-up `fu-bootstrap-kept-skill-manifest` (recorded).
- N2: accepted residual (line quoted above).
- N3: follow-up `fu-docs-hub-non-skill-prompt` (recorded).
- N4: remediate in-tree (reword the log_pass line at tests/skills/test-aai-bootstrap-node.sh:805) before the PR. If it is not reworded, promote it to a P3 follow-up instead.

## Next steps
1. Reword the N4 log_pass line, or file a P3 follow-up for it.
2. Record `set-code-review` pass and proceed to PR. The owner sign-off on the skills-catalog amendment is still open (`fu-amend-spec-bootstrap-partial-and-tech`).
