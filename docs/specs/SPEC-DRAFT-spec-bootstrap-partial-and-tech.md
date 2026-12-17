---
id: spec-bootstrap-partial-and-tech
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: dfba1599e50cd4294b82251bd2b751efc44a690759a7756c9b4cbba8ee323a4b
ceremony_level: 2
user_visible: true
product_doc: docs/product/bootstrap.md
links:
  requirement: bootstrap-partial-and-tech
  intake: docs/issues/CHANGE-0309-bootstrap-partial-and-tech.md
  rfc: null
  pr: []
  commits: []
---

# Bootstrap writes what it can, and points to a one-command technology contract

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0309-bootstrap-partial-and-tech.md` (id `bootstrap-partial-and-tech`).
- Code: `.aai/scripts/aai-bootstrap.mjs` (`preflight`, `writeOutputs`, `renderSummary`, `run`, `OUTPUT_PATHS`, `TECH_SEED_HINT`, `EXIT_CONFLICT`), launchers `.aai/scripts/aai-bootstrap.sh` and `.aai/scripts/aai-bootstrap.ps1` (thin; they pass arguments and the exit code through and need no change).
- Prompts: `.aai/SKILL_BOOTSTRAP.prompt.md` (Safety Rules, Report Results), `.aai/TECH_EXTRACT.prompt.md` (unchanged; the new wrapper runs it).
- Skill trees: `.claude/skills/` (hand-authored source) and the generated mirrors `.agents/skills/`, `.codex/skills/`, `.gemini/skills/` plus their README indexes and `SKILLS.md`, all written by `node .aai/scripts/sync-harness-skills.mjs --write`; the docs hub catalog `docs/SKILL_CATALOG.html` and `docs/skill-catalog-data.json` written by `node .aai/scripts/generate-docs-hub.mjs`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only; Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds no item on bootstrap conflicts, the skill indexes or a technology-contract command.

## Confirmed Scope
Confirmed by: owner, 2026-12-17

### Will do
- A conflict no longer stops the whole bootstrap: non-conflicting files are generated, conflicting ones skipped and listed with guidance (`--force` for just those, or keep them); exit code stays non-zero.
- `.codex/.gemini skills.local/README.md` indexes are regenerated without the marker and without `--force`; a manual edit is detected from content and not overwritten.
- New `/aai-tech` wrapper for TECH_EXTRACT (Claude, Codex, Gemini); with an empty `docs/TECHNOLOGY.md` the bootstrap summary recommends `/aai-tech`, and the aai-bootstrap skill offers a menu "run /aai-tech now" (recommended) / "later".
- Docs, CHANGELOG, tests.

### Won't do
- Filling `docs/TECHNOLOGY.md` automatically without asking.
- Changing hand-written skills (they stay protected).
- Changing TECH_EXTRACT's logic (only a new entry point).

### Behaviour changes
- Bootstrap with a conflict now writes the non-conflicting files (previously it wrote nothing).
- A new `/aai-tech` skill.

## Frontmatter status values
- draft: spec being written, not yet ready for implementation
- implementing: spec frozen, work in flight
- done: all Spec-AC reached terminal status; validation PASS recorded
- deferred: entire spec postponed; explain reason in this section
- rejected: spec was abandoned; explain rationale
- superseded: replaced by a newer spec; set links to the replacement

## Implementation strategy

- Strategy: tdd
- Rationale: every behaviour is decided by the module on a scratch target tree and reproduces deterministically under `node --test`; each TEST is written first and observed failing on the pre-change tree.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/bootstrap-partial-and-tech` on branch `change/bootstrap-partial-and-tech`.
- User decision: worktree
- Base ref: main
- Inline review scope: `.aai/scripts/aai-bootstrap.mjs`, `.aai/scripts/lib/skills-catalog.mjs`, `.aai/SKILL_BOOTSTRAP.prompt.md`, `.claude/skills/aai-tech/SKILL.md` and its generated mirrors and indexes, `SKILLS.md`, `docs/SKILL_CATALOG.html`, `docs/skill-catalog-data.json`, `tests/skills/lib/aai-bootstrap.test.mjs`, `tests/skills/lib/aai-bootstrap-fixtures.mjs`, `tests/skills/lib/install-parity-allowlist.tsv`, `tests/skills/test-aai-bootstrap-node.sh`, `tests/skills/test-aai-bootstrap.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `CHANGELOG.md`, `docs/product/bootstrap.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (partial write). `preflight(root, plan, force)` keeps its signature and its line text; a new exported `conflictPaths(root, plan, force)` returns the conflicting repo-relative paths in write order, and `preflight` maps them to lines. `run` no longer returns before writing when there are conflicts: `writeOutputs` receives the conflict set as `skip` and writes every other planned file (skills, marker, both indexes, the `.gitignore` entries); a skipped path is never opened for writing. The hooks overlay and the platform record run as on a clean run. The summary on stdout gains, after the written and unchanged lists, a block

```
Not written (unmarked files kept):
- <path>
Choices: keep these files as they are, or rerun with --force to replace exactly these files.
```

and stderr carries `ERROR: bootstrap left unmarked files untouched; the other files were generated.` (dry run: `ERROR: bootstrap would leave unmarked files untouched; the other files would be generated.`), one `- <path> exists and is not marked as AAI-generated; rerun with --force to replace it` line per path, then `Keep these files, or rerun with --force only if replacing exactly these files is intentional.` The exit code is `EXIT_CONFLICT` (1) whenever the set is non-empty, also when the hooks overlay was refused (that refusal keeps its own stderr lines); without conflicts the exit codes are unchanged (0, or 3 for a refused hooks overlay). The dry run reports the same split and writes nothing.

D2 (force stays narrow). `--force` empties the conflict set exactly as today: the planned paths only (generated skill paths, the marker, the two indexes). A hand-written skill under a name bootstrap does not plan is never read or written, with or without `--force`.

D3 (index regeneration). For `.codex/skills.local/README.md` (agent `Codex`) and `.gemini/skills.local/README.md` (agent `Gemini`) a file that holds no managed mark is not a conflict when its content is a rendering bootstrap produces, decided by a new exported `isGeneratedIndex(agent, text)`. The decision re-renders and compares strings; only these volatile values are taken from the file: the run timestamp and the list of skill rows (name, and for the current layout the flattened command). Two renderings are recognised:
- the current `renderIndex(agent, plan, now)` layout, with or without its `<!-- AAI-DYNAMIC-FILE:START ... -->` line and the blank line after it;
- the legacy layout an agent-run `/aai-bootstrap` wrote before the generator existed: heading `# <Agent> local skills index`, the three-line discovery-anchor paragraph, `Generated by \`/aai-bootstrap\` on <UTC timestamp>.`, `## Dynamic skills`, a two-column Markdown table of `aai-*` skills and their `.claude/skills/<name>/SKILL.md` paths, and the closing `See \`.claude/skills/AAI_DYNAMIC_SKILLS.md\` for the generation manifest.` line.
CRLF line ends are read as LF and trailing newlines are ignored; any other byte difference (an added, removed or edited line, the other agent's name) keeps the file a conflict. A file that already holds a managed mark is handled as today.

D4 (`/aai-tech`). New hand-authored `.claude/skills/aai-tech/SKILL.md` whose description ends `Run by reading .aai/TECH_EXTRACT.prompt.md first.` and whose body tells the agent to read `.aai/TECH_EXTRACT.prompt.md` and follow it exactly, with the missing-file sentence the other wrappers carry. `node .aai/scripts/sync-harness-skills.mjs --write` generates the `.agents`, `.codex` and `.gemini` copies, both README indexes and the `SKILLS.md` row; `node .aai/scripts/generate-docs-hub.mjs` refreshes the catalog. The SKILLS.md row needs one generator change: `lib/skills-catalog.mjs` `codexCell` also accepts a wrapper whose body reads an existing `.aai/<name>.prompt.md` other than `SKILL_<NAME>` (today it only knows `SKILL_<NAME>` prompts and `node .aai/scripts/*.mjs` wrappers, so aai-tech would be left out as if it were a project-generated skill). `.aai/TECH_EXTRACT.prompt.md` is not edited. No new `.aai/**` file, so no `PROFILES.yaml` entry.

D5 (summary and skill menu). The Technology contract block keeps its first line (the `TECH_SEED_HINT` text that `/aai-doctor` CAT-05 shares, TEST-4126) and gains a second line `- Recommended: run /aai-tech to fill it now (it runs .aai/TECH_EXTRACT.prompt.md).` `.aai/SKILL_BOOTSTRAP.prompt.md` gains a closing section `## Technology contract` that, only when the summary printed the Technology contract block, ends the skill with one menu of two options: `Run /aai-tech now (Recommended)` and `Later`; "now" follows `.aai/TECH_EXTRACT.prompt.md`, "later" ends the skill. Its Safety Rules say a conflict skips only the listed files. The prompt growth gets a diet-ledger entry and the TEST-012 pin moves by the same amount.

D6 (parity). The frozen bash reference still refuses everything on a conflict. Corpus case K21 records that divergence (`knownDivergence`: reference exit 1 with no output, module exit 1 with the other files written), and `tests/skills/lib/install-parity-allowlist.tsv` gains accepted rows for scenario BS-02 covering exactly the files the module writes and the reference does not.

D7 (docs). `CHANGELOG.md` gains one entry `## [unreleased] — feat: bootstrap writes what it can and recommends /aai-tech`; new product doc `docs/product/bootstrap.md` (capability `bootstrap`) describes the partial write, the index regeneration and `/aai-tech`.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Intake AC-001, Will do 1 | Spec-AC-01 | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9310_partial_write` | Exit 0. One unmarked planned skill, other files absent: the other planned files exist, the unmarked file is byte-identical, stdout lists it under Not written with both choices, stderr names it, exit 1; the dry run prints the same split and leaves the tree unchanged. RED on the pre-change tree. |
| Intake AC-002 | Spec-AC-02 | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9311_force_narrow` | Exit 0. With `--force` the listed paths are replaced and an unplanned hand-written skill is byte-identical; without `--force` no unmarked file changes. RED on the pre-change tree. |
| Intake AC-003, Will do 2 | Spec-AC-03 | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9312_index_regeneration` | Exit 0. Legacy-layout and unmarked current-layout indexes (LF and CRLF) are regenerated with exit 0; a copy with one added line, and a Gemini text at the Codex path, stay byte-identical and are listed as conflicts. RED on the pre-change tree. |
| Intake AC-004, Will do 3 | Spec-AC-04 | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9313_aai_tech_wrapper` | Exit 0. Four wrapper copies exist and name `.aai/TECH_EXTRACT.prompt.md`; both skill README indexes, `SKILLS.md` and the catalog JSON list `aai-tech`; `sync-harness-skills.mjs --check` exits 0; the prompt-diet TEST-012 passes. RED on the pre-change tree. |
| Intake AC-005, Will do 3 | Spec-AC-05 | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9314_tech_recommendation` | Exit 0. Template seed: the summary block names `/aai-tech`; generated contract: no block; SKILL_BOOTSTRAP holds the menu with both options, "now" marked Recommended. RED on the pre-change tree. |
| Intake AC-006, Will do 4 | Spec-AC-06 | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9315_docs` | Exit 0. One CHANGELOG heading; the product doc names the partial write, the index regeneration and `/aai-tech`. RED on the pre-change tree. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a planned skill path holds an unmarked file and the other planned files are absent THEN a run SHALL write every other planned file, leave that file byte-identical, list it on stdout under `Not written (unmarked files kept):` with the `Choices:` line naming keep and `--force`, name it on stderr, and exit 1; AND the dry run SHALL print the same Not written block and `[dry-run]` lines for the other files, exit 1, and leave the tree unchanged. | done | docs/ai/tdd/bootstrap-partial-and-tech/red-9310.log, docs/ai/tdd/bootstrap-partial-and-tech/green-9310.log, docs/ai/tdd/spec-bootstrap-partial-and-tech/mutation-TEST-9310.txt | — | |
| Spec-AC-02 | WHEN `--force` is passed THEN only the planned paths SHALL be replaced and a hand-written skill under an unplanned name SHALL stay byte-identical; WHEN it is not passed THEN no unmarked file (planned skill, marker, index with a manual line) SHALL change. | done | docs/ai/tdd/bootstrap-partial-and-tech/red-9311.log, docs/ai/tdd/bootstrap-partial-and-tech/green-9311.log, docs/ai/tdd/spec-bootstrap-partial-and-tech/mutation-TEST-9311.txt | — | |
| Spec-AC-03 | WHEN an index holds no managed mark and its content is the legacy layout or the current layout without the marker line (LF or CRLF, any timestamp and skill rows) THEN a run without `--force` SHALL regenerate it and exit 0; WHEN such a file has one added line or names the other agent THEN it SHALL stay byte-identical and be listed as a conflict. | done | docs/ai/tdd/bootstrap-partial-and-tech/red-9312.log, docs/ai/tdd/bootstrap-partial-and-tech/green-9312.log, docs/ai/tdd/spec-bootstrap-partial-and-tech/mutation-TEST-9312.txt | — | |
| Spec-AC-04 | `.claude`, `.agents`, `.codex` and `.gemini` `skills/aai-tech/SKILL.md` SHALL exist with a description ending `Run by reading .aai/TECH_EXTRACT.prompt.md first.`; both skill README indexes, `SKILLS.md` and `docs/skill-catalog-data.json` SHALL list `aai-tech`; `sync-harness-skills.mjs --check` SHALL exit 0; AND the prompt-diet TEST-012 SHALL pass. | done | docs/ai/tdd/bootstrap-partial-and-tech/red-9313.log, docs/ai/tdd/bootstrap-partial-and-tech/green-9313.log, docs/ai/tdd/spec-bootstrap-partial-and-tech/mutation-TEST-9313.txt | — | |
| Spec-AC-05 | WHEN `docs/TECHNOLOGY.md` is the template seed THEN the summary SHALL end with the Technology contract block whose lines are the unchanged seed hint and a line naming `/aai-tech`; WHEN the contract is generated THEN neither line SHALL appear; AND `.aai/SKILL_BOOTSTRAP.prompt.md` SHALL hold a menu with `Run /aai-tech now (Recommended)` and `Later`. | done | docs/ai/tdd/bootstrap-partial-and-tech/red-9314.log, docs/ai/tdd/bootstrap-partial-and-tech/green-9314.log, docs/ai/tdd/spec-bootstrap-partial-and-tech/mutation-TEST-9314.txt | — | |
| Spec-AC-06 | `CHANGELOG.md` SHALL hold exactly one line `## [unreleased] — feat: bootstrap writes what it can and recommends /aai-tech` (or that title under a dated heading after a release); AND `docs/product/bootstrap.md` SHALL name the partial write, the index regeneration and `/aai-tech`. | done | docs/ai/tdd/bootstrap-partial-and-tech/red-9315.log, docs/ai/tdd/bootstrap-partial-and-tech/green-9315.log, docs/ai/tdd/spec-bootstrap-partial-and-tech/mutation-TEST-9315.txt | — | |

## Implementation plan

Module: add `conflictPaths`, `isGeneratedIndex` (with a private legacy renderer), a `skip` option in `writeOutputs`, the Not written block in `renderSummary`, the second Technology contract line, and the new `run` flow. Prompt: SKILL_BOOTSTRAP Safety Rules line and the closing Technology contract menu. Wrapper: `.claude/skills/aai-tech/SKILL.md`, then the two generators. Tests: new node cases in `tests/skills/lib/aai-bootstrap.test.mjs` (TEST-9310 to 9314) driven by new functions in `tests/skills/test-aai-bootstrap-node.sh`; the existing TEST-3947 conflict case, TEST-4125 block cases and the `test-aai-bootstrap.sh` conflict case are updated to the new contract; K21 gets its `knownDivergence`; the BS-02 allowlist rows are added.

Seams:
- S1 module to the frozen reference (parity corpus K21, install-parity BS-02): the divergence is recorded, not hidden; TEST-3949/3952 and TEST-3956 stay green.
- S2 bootstrap summary to `/aai-doctor` CAT-05 (the shared seed hint): the first block line is unchanged, so `test-aai-doctor.sh test_4126_doctor_bootstrap_agree` stays green.
- S3 the `.claude` source to the generated mirrors and catalogs: TEST-9313 runs the real `sync-harness-skills.mjs --check`.
- S4 the indexes the module writes to the indexes it later accepts: TEST-9312 feeds `renderIndex` output with the marker line removed back to a run.

Edge cases: a directory at a planned path stays no conflict; an index that already holds a managed mark is rewritten as today; an index whose legacy table lists zero skills is still a rendering.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9310 | Spec-AC-01 | integration | tests/skills/lib/aai-bootstrap.test.mjs | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9310_partial_write`: K01 fixture plus an unmarked `aai-build` skill; real run and dry run through `run()`; asserts written files, byte-identical conflict, stdout block, stderr lines, exit 1, dry-run tree unchanged. RED pre-change: exit 1 with nothing written. | sed:s/const skip = new Set\(conflicts\);/const skip = null;/ in .aai/scripts/aai-bootstrap.mjs turns the partial write back into a refusal | green |
| TEST-9311 | Spec-AC-02 | integration | tests/skills/lib/aai-bootstrap.test.mjs | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9311_force_narrow`: unmarked planned skill, unmarked marker, unplanned `aai-custom` skill; without `--force` all three byte-identical; with `--force` the planned two replaced and `aai-custom` byte-identical. RED pre-change: the no-force run writes nothing else, so the asserted written files are absent. | sed:s/if \(skip.has\(rel\)\) return;/if (false) return;/ in .aai/scripts/aai-bootstrap.mjs overwrites an unmarked file without --force | green |
| TEST-9312 | Spec-AC-03 | integration | tests/skills/lib/aai-bootstrap.test.mjs | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9312_index_regeneration`: legacy layout (LF, CRLF, zero rows), current layout without marker line regenerated with exit 0; one added line and a Gemini text at the Codex path stay byte-identical with exit 1. RED pre-change: legacy layout refused. | sed:s/return isGeneratedIndex\(agent, text\);/return false;/ in .aai/scripts/aai-bootstrap.mjs refuses a generated index again | green |
| TEST-9313 | Spec-AC-04 | inspection | tests/skills/test-aai-bootstrap-node.sh | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9313_aai_tech_wrapper`: four wrapper files and their pointer, the README indexes, SKILLS.md and catalog JSON rows, `sync-harness-skills.mjs --check` exit 0, `test-aai-prompt-diet.sh test_012_growth_sum_matches_ledger` exit 0. RED pre-change: no wrapper. | sed:s/TECH_EXTRACT.prompt.md first/TECH_EXTRAC.prompt.md first/ in .claude/skills/aai-tech/SKILL.md breaks the pointer | green |
| TEST-9314 | Spec-AC-05 | integration | tests/skills/lib/aai-bootstrap.test.mjs | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9314_tech_recommendation`: template seed ends the summary with both block lines in normal and dry-run mode; generated contract prints neither; SKILL_BOOTSTRAP holds the menu with both options. RED pre-change: no `/aai-tech` line. | sed:s/Recommended: run \/aai-tech/Recommended: run TECH_EXTRACT/ in .aai/scripts/aai-bootstrap.mjs drops the command name | green |
| TEST-9315 | Spec-AC-06 | inspection | tests/skills/test-aai-bootstrap-node.sh | `env -u AAI_ROLE bash tests/skills/test-aai-bootstrap-node.sh test_9315_docs`: one CHANGELOG heading; product doc names `Not written`, `skills.local/README.md` and `/aai-tech`. RED pre-change: neither present. | sed:s/feat: bootstrap writes what it can and recommends/feat: bootstrap writes/ in CHANGELOG.md breaks the heading | green |

Updated existing assertions (not new rows): TEST-3947 (the conflict run now writes the other files), TEST-4125 (the block gains its second line), `test-aai-bootstrap.sh` `test_no_overwrite_without_force` (stderr text), K21 corpus case and the BS-02 allowlist rows (S1).

Material untested risk: the Windows launcher passes the exit code through unchanged (TEST-3955 already covers exit codes 0 to 3 through the ps1 launcher); the legacy layout is recognised from the one layout seen in downstream installs, so an agent-written index in any other wording stays a conflict (safe side: kept, listed, never overwritten).

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree; logs under `docs/ai/tdd/bootstrap-partial-and-tech/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-bootstrap-node.sh`, `test-aai-bootstrap.sh`, `test-aai-doctor.sh test_4126_doctor_bootstrap_agree`, `test-aai-prompt-diet.sh` and `test-aai-harness-shims.sh` pass whole.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0; `node .aai/scripts/docs-audit.mjs --check --strict` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/bootstrap-partial-and-tech/`, mutation records per TEST, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.

### Evidence by strategy

| Strategy     | Evidence this spec may demand                                   |
|--------------|-----------------------------------------------------------------|
| tdd / hybrid | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the full verification matrix — unchanged |
| loop         | per-TEST-xxx green runs; RED-proof observed, storage optional    |
| direct       | targeted regression tests green (exit codes) plus the scoped diff — NO stored RED artifact, NO matrix beyond the declared versions |
| untested     | the recorded strategy rationale plus the scoped diff — no test suites demanded for the scope itself |
