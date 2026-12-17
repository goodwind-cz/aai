# Code review: bootstrap-partial-and-tech

```yaml
review:
  scope: git diff 2a76165f..e7d397b4 (branch change/bootstrap-partial-and-tech, HEAD e7d397b4; 2a76165f = merge base with origin/main)
  spec: docs/specs/SPEC-DRAFT-spec-bootstrap-partial-and-tech.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/aai-bootstrap.mjs:847-866 (run: conflictPaths -> skip set -> writeOutputs, Not written block, stderr, EXIT_CONFLICT), :707-708 (writeFileIfChanged skip before any open), :626 (renderSummary block); TEST-9310 rerun exit 0" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/aai-bootstrap.mjs:695-699 (conflictPaths: [] with force, iterates planned paths only); TEST-9311 rerun exit 0" }
      - { ac: Spec-AC-03, call: compliant,
          citation: ".aai/scripts/aai-bootstrap.mjs:647-690 (renderLegacyIndex, isGeneratedIndex, regenerableIndex); TEST-9312 rerun exit 0. Note: the AC's 'current layout without the marker line' case never reaches isGeneratedIndex in a run (its heading is a managed mark, :632-634) - see B1/B2" }
      - { ac: Spec-AC-04, call: compliant,
          citation: ".claude/skills/aai-tech/SKILL.md + 3 byte-identical mirrors, .codex/.gemini README rows, SKILLS.md row, docs/skill-catalog-data.json entry, .aai/scripts/lib/skills-catalog.mjs:37-39; TEST-9313 rerun exit 0; sync-harness-skills.mjs --check exit 0 (43/43); harness-shims test_3133/4130/4139 exit 0" }
      - { ac: Spec-AC-05, call: compliant,
          citation: ".aai/scripts/aai-bootstrap.mjs:591,628 (TECH_SKILL_HINT second block line, first line unchanged); .aai/SKILL_BOOTSTRAP.prompt.md closing '## Technology contract' section; TEST-9314 rerun exit 0" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "CHANGELOG.md:33 (one heading), docs/product/bootstrap.md names Not written, skills.local/README.md, /aai-tech; TEST-9315 rerun exit 0. Content accuracy of the index paragraph is a quality finding (B1)" }
      - { ac: confirmed-scope, call: compliant,
          citation: "every changed path maps: aai-bootstrap.mjs, SKILL_BOOTSTRAP -> Will do 1-3; skills-catalog.mjs, HARNESS_SKILLS.yaml (comment), aai-tech wrappers, codex/gemini READMEs, SKILLS.md, SKILL_CATALOG.html, skill-catalog-data.json -> Will do 3; CHANGELOG, USER_GUIDE, product doc, spec, INDEX.md -> Will do 4 (docs); tests/** -> Will do 4 (tests); decisions.jsonl, roadmap.yaml, EVENTS.jsonl -> ride ledgers/telemetry. Behaviour changes lines 1-2 cover the partial write and /aai-tech" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: docs/product/bootstrap.md, line: 33,
          issue: "New user docs promise that a hand-edited skills.local/README.md is kept and listed; for the current-layout index (the one this generator writes) the edit is overwritten with exit 0, with or without the marker line, because its heading '# AAI Dynamic Skills (<Agent>)' matches MANAGED_MARKS and the run never asks isGeneratedIndex. Same false claim in CHANGELOG.md:42 and docs/USER_GUIDE.md:362.",
          failure_scenario: "bootstrap once (current index written) -> user appends a note to .codex/skills.local/README.md trusting the docs -> rerun bootstrap -> note gone, exit 0, no Not written block. backed-by: repro docs/ai/reviews/review-bootstrap-partial-and-tech-20261217T141313Z-repro-edited-index.sh (exit 1 = reproduced; observed exit 1 for both variants)" }
      - { rank: BLOCKING, file: tests/skills/lib/aai-bootstrap.test.mjs, line: 2126,
          issue: "Test named 'a manual addition and the other agent stay untouched and are listed as conflicts' asserts only the legacy layout; the sibling unit case (:2117) asserts isGeneratedIndex(current layout + added line) === false, a branch unreachable from run(). The name claims a protection the current layout does not have.",
          failure_scenario: "same input as B1: a current-layout index with an added line is overwritten by run() while TEST-9312 stays green. backed-by: repro docs/ai/reviews/review-bootstrap-partial-and-tech-20261217T141313Z-repro-edited-index.sh" }
      - { rank: NON-BLOCKING, file: .aai/scripts/aai-bootstrap.mjs, line: 850,
          issue: "After a partial write, the manifest (AAI_DYNAMIC_SKILLS.md 'Generated Skills'), both discovery indexes and the summary 'Ready-to-use commands' list a KEPT hand-written skill with the command bootstrap planned, not the one the kept file runs. Before this change the run stopped first, so no such record was written.",
          failure_scenario: "owner's downstream case: hand-written aai-test-unit running pytest + package.json -> run exits 1, kept file untouched, but manifest, .codex/.gemini indexes and summary say '/aai-test-unit -> npm test'. Repro: docs/ai/reviews/review-bootstrap-partial-and-tech-20261217T141313Z-repro-kept-skill-listed.sh (exit 1)" }
      - { rank: NON-BLOCKING, file: tests/skills/lib/install-parity-allowlist.tsv, line: 39,
          issue: "BS-02 rows accept any 'missing' divergence under .claude/skills/**, .codex**, .gemini**, docs/ai** and .gitignore for sh:node and sh:ps1; spec D6 says 'exactly the files the module writes'. BS-02 parity can no longer see a module regression in that scenario.",
          failure_scenario: "a future module change that drops the Gemini index or writes a stray docs/ai file in the conflict case passes BS-02 (K21 writes/keeps and TEST-9310 still guard the named files)" }
      - { rank: NON-BLOCKING, file: docs/skill-catalog-data.json, line: 0,
          issue: "generate-docs-hub.mjs only knows .aai/SKILL_*.prompt.md, so the aai-tech card has promptFile null, Goal '-', and the note 'script-first skill' - wrong metadata for a prompt wrapper (degradedCount 27 -> 28). skills-catalog.mjs got the non-SKILL_ prompt fix; the docs-hub generator did not.",
          failure_scenario: "a user browsing docs/SKILL_CATALOG.html reads aai-tech as a script-first skill with no prompt file" }
  cannot_verify:
    - { claim: "the legacy '<Agent> local skills index' layout matches what downstream agent-run bootstraps actually wrote (byte-exact wording, stamp format with seconds and Z, table shape)",
        closes_with: "one real downstream .codex/.gemini skills.local/README.md run through isGeneratedIndex; the layout has no source in this repo's history (git log -S 'discovery anchor for' finds only e7d397b4)" }
    - { claim: "the ps1 launcher passes exit 1 through after a partial write on Windows",
        closes_with: "TEST-3955 / BS-02 ps1 leg on the Windows CI job" }
    - { claim: "an agent following SKILL_BOOTSTRAP shows the now/later menu only when the Technology contract block is printed, and 'now' runs TECH_EXTRACT",
        closes_with: "an agent-run /aai-bootstrap transcript on a template-seed tree" }
    - { claim: "Codex, Gemini and .agents harnesses discover and invoke /aai-tech",
        closes_with: "a live invocation in each harness" }
    - { claim: "full sweep 153/2/1 with the aai-live-serve flake green on rerun (validation report)",
        closes_with: "not rerun here (no full sweep by brief); the validation report's sweep log" }
  overall: fail
```

security_relevant: false

## Scope

- Diff: `git diff 2a76165f..e7d397b4`, branch `change/bootstrap-partial-and-tech`, worktree `/Users/ales/Projects/aai-worktrees/bootstrap-partial-and-tech` (STATE `worktree.user_decision` is `undecided`, the spec records `worktree`; the dispatch named the range explicitly). Working tree had only pre-existing telemetry edits (`docs/ai/EVENTS.jsonl`, `docs/ai/tests/test-runs.jsonl`).
- Spec: `docs/specs/SPEC-DRAFT-spec-bootstrap-partial-and-tech.md` (frozen, Confirmed Scope present). Intake: `docs/issues/CHANGE-0309-bootstrap-partial-and-tech.md`.
- Dispatch prompt: it listed areas to look at but did not rate severity, predict findings or exclude areas. No coaching recorded. Full scope reviewed.

## What I ran (read-only on code)

- `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9310_partial_write` … `test_9315_docs`: all six exit 0.
- `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap.sh`: exit 0.
- `env -u AAI_ROLE bash tests/skills/test-aai-harness-shims.sh` for `test_3133_live_catalog_lists_all_wrappers`, `test_4130_live_wrappers_carry_pointer`, `test_4139_docs_hub_catalog_carries_descriptions`: each exit 0.
- `node .aai/scripts/sync-harness-skills.mjs --check`: 43/43 OK. `spec-lint --path <spec>`: LINT PASS. `spec-amend list --strict`: exit 0 (the skills-catalog amendment is `unsigned-tracked` under `fu-amend-spec-bootstrap-partial-and-tech`).
- Two repros in scratch temp dirs (files below), both exit 1 = reproduced.

## AC table walk

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | `run` no longer returns before writing; `writeFileIfChanged` returns on `skip.has(rel)` before any read or write; the summary block and the three stderr forms match D1 byte for byte (TEST-9310 asserts the full stderr). Exit 1 takes precedence over 3, as D1 says. |
| Spec-AC-02 | compliant | `conflictPaths` returns `[]` with `--force` and only iterates planned paths, so an unplanned `aai-custom` is never read (TEST-9311). |
| Spec-AC-03 | compliant | Legacy layout (LF, CRLF, zero rows) is regenerated; an added line and the other agent's text stay conflicts (TEST-9312). The AC's condition "holds no managed mark" is never met by a current-layout file, so that half is vacuous in a run. See B1/B2. |
| Spec-AC-04 | compliant | Four identical wrapper copies; indexes, SKILLS.md and the catalog JSON list `aai-tech`; harness check exit 0; TEST-012 at 94515. |
| Spec-AC-05 | compliant | The seed hint line is unchanged (S2 / TEST-4126 seam holds), second line added; the prompt's closing section holds both menu options. |
| Spec-AC-06 | compliant | One CHANGELOG heading; the product doc names all three. Accuracy: B1. |
| confirmed-scope | compliant | Every changed path maps to a Will do item or a ride ledger (mapping in the YAML block). |

TEST-xxx evidence: TEST-9310..9315 exist at the paths in the Test Plan and pass on HEAD (rerun above).

Deviations from the frozen spec (none changes a verdict):
1. The diff touches paths that are not in the spec's "Inline review scope" list: `docs/USER_GUIDE.md`, `.aai/system/HARNESS_SKILLS.yaml` (comment only), `tests/skills/test-aai-harness-shims.sh` (42 -> 43 counts, independent pointer regex accepts `TECH_EXTRACT`), plus the ride ledgers (`docs/INDEX.md`, `docs/ai/roadmap.yaml`, `docs/ai/decisions.jsonl`, `docs/ai/EVENTS.jsonl`). All fit the Confirmed Scope (docs and tests, the `/aai-tech` wrapper), but the spec's list does not name them.
2. `.aai/scripts/lib/skills-catalog.mjs` is a post-freeze contract amendment. It is disclosed in D4 and in decisions.jsonl, and still waits for owner sign-off (`fu-amend-spec-bootstrap-partial-and-tech`, P2, open).
3. D6 asks for allowlist rows "covering exactly the files the module writes"; the rows are directory globs (N2).
4. The Test Plan says the current layout without its marker line is regenerated with exit 0. The test checks that only through `isGeneratedIndex` directly. In a run, the file is regenerated because of the `AAI Dynamic Skills` managed mark, not because of D3.

## Findings

### B1 (BLOCKING): the docs promise the index keeps a manual edit, but the current layout loses it
- Where: `docs/product/bootstrap.md:29-35` ("the current one, or the older ... If you edited an index by hand (added a line, changed a sentence), it is kept and listed like any other unmarked file"); `CHANGELOG.md:42` ("an index with a manual edit stays a conflict"); `docs/USER_GUIDE.md:361-362` ("regenerated without `--force` unless you edited them").
- Cause: `MANAGED_MARKS` (`.aai/scripts/aai-bootstrap.mjs:632-634`) contains `AAI Dynamic Skills`, and every current-layout index starts with `# AAI Dynamic Skills (<Agent>)`. So `isManagedFile` is true and `conflictPaths` (:696-699) never reaches `regenerableIndex`. The current-layout branch of `isGeneratedIndex` (:675-680) can't be reached from `run`. That matches spec D3 ("A file that already holds a managed mark is handled as today"), but not the new docs.
- Failure scenario: bootstrap once, then append a line to `.codex/skills.local/README.md` (or also delete the marker line), then rerun. The edit is overwritten, the exit is 0 and nothing is listed. In practice this is the most common index layout from now on.
- backed-by: repro `docs/ai/reviews/review-bootstrap-partial-and-tech-20261217T141313Z-repro-edited-index.sh` (observed: both variants "DEFECT - hand edit overwritten, exit 0").
- Fix, within the frozen spec: reword the three docs. Hand edits are detected only in the older agent-written `<Agent> local skills index` layout. An index that carries the AAI heading or marker is always regenerated, and that replaces any edits in it. Changing the code instead would contradict D3 and corpus K23, so it would need an amendment.

### B2 (BLOCKING): a TEST-9312 name claims more than it asserts
- Where: `tests/skills/lib/aai-bootstrap.test.mjs:2126` (`a manual addition and the other agent stay untouched and are listed as conflicts`) and the unit assert at :2117 (`isGeneratedIndex(current + 'extra') === false`, labelled "with an added line").
- The test name says a manual addition stays untouched, but only the legacy layout is checked. For the current layout the claim is false in a run (B1 repro). The prompt's rule counts a test name that claims a universal negative over a subset as BLOCKING.
- backed-by: repro `docs/ai/reviews/review-bootstrap-partial-and-tech-20261217T141313Z-repro-edited-index.sh`.
- Fix: rename the case to "a manual addition to the legacy layout ...". Optionally, add a run-level case that pins today's overwrite of a current-layout index, so the documented behaviour is tested.

### N1 (NON-BLOCKING): a kept skill is still listed as generated, with the planned command
- Where: `.aai/scripts/aai-bootstrap.mjs:850` (writeOutputs renders the marker and indexes from the whole `plan`), and `renderSummary` "Ready-to-use commands" (:620-621).
- Failure scenario: the owner's downstream case. A hand-written `aai-test-unit` runs pytest. After the run, `AAI_DYNAMIC_SKILLS.md`, both `skills.local/README.md` files and the summary all say `/aai-test-unit -> ... npm test`. Before this change the run stopped first, so it wrote no such record. Repro: `docs/ai/reviews/review-bootstrap-partial-and-tech-20261217T141313Z-repro-kept-skill-listed.sh` (exit 1).
- Recommended disposition: promote to a tracked follow-up (P3; the fix changes the rendered manifest, index and summary content, which goes beyond D1, so it needs its own scope). This leaves a false record, so (d) accepted residual is not available.

### N2 (NON-BLOCKING): BS-02 allowlist rows are broader than D6
- Where: `tests/skills/lib/install-parity-allowlist.tsv:39-43` (`.claude/skills/**`, `.codex**`, `.gemini**`, `docs/ai**`, `.gitignore`, kind `missing`).
- Failure scenario: a future module regression in the conflict path, such as a dropped Gemini index or a stray `docs/ai` file, passes BS-02. K21 `writes`/`keeps` and TEST-9310 still guard the named files.
- Recommended disposition: `accepted residual: P3 assurance-strength; the K21 corpus and TEST-9310 pin the exact written and kept files, BS-02 rows only widen what parity tolerates in one scenario, no observed bite, no false record.` Alternatively, narrow the rows to the four paths in K21 `writes` plus the platform record.

### N3 (NON-BLOCKING): the docs-hub card calls aai-tech a script-first skill
- Where: `docs/skill-catalog-data.json` / `docs/SKILL_CATALOG.html` aai-tech entry (`promptFile: null`, Goal "—", note "no .aai/SKILL_*.prompt.md reference ... (script-first skill)"). The cause is `.aai/scripts/generate-docs-hub.mjs:20-22,133`, which only recognises `SKILL_*` prompts.
- Failure scenario: the catalog shows `/aai-tech` with no prompt file and a wrong "script-first" label. That is a false record in a committed generated file.
- Recommended disposition: promote to a tracked follow-up, P3. It needs the same non-SKILL_ prompt rule in generate-docs-hub.mjs that skills-catalog.mjs got. The generator is outside the reviewed scope.

INFO (no gate): the current-layout branch of `isGeneratedIndex` is dead code in `run` (only the unit test calls it). It follows spec D3 to the letter, but readers will assume it protects something.

## cannot_verify
See the YAML block: whether the legacy layout matches real downstream files, the ps1 exit pass-through on Windows, the menu behaviour of an agent following SKILL_BOOTSTRAP, `/aai-tech` discovery in each harness, and the full sweep (not rerun).

## Warning dispositions (H6), for the orchestrator to record
- N1: promote to a follow-up ref (P3). It leaves a false record, so (d) is not allowed.
- N2: (d) accepted residual (line quoted above), or narrow the rows in-tree.
- N3: promote to a follow-up ref (P3).

## Next steps
1. Remediate B1 (docs wording in product doc, CHANGELOG entry, USER_GUIDE) and B2 (rename the TEST-9312 case; optionally pin the current-layout overwrite in a run-level case). Rerun TEST-9312, TEST-9315 and both repros; the edited-index repro keeps exiting 1 by design after a docs-only fix, so judge B1 by the reworded docs.
2. Record N1 to N3 dispositions.
3. Re-review (same single pass).
