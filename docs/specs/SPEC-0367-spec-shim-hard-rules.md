---
id: spec-shim-hard-rules
type: spec
number: 367
status: done
frozen_sha256: 9fec1642bde03138a038f61a6aea7d0efce847b8866177b3d392f99260d559bd
mutation_gate: v1
ceremony_level: 2
links:
  requirement: shim-hard-rules
  intake: docs/issues/CHANGE-0295-shim-hard-rules.md
  rfc: null
  pr: []
  commits: []
---

# Project hard rules rendered by aai-sync into a marked region of every agent shim, kept across syncs, capped at 3072 bytes

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0295-shim-hard-rules.md` (upstream issue #671 and its analysis comment).
- Code: `.aai/scripts/aai-sync.mjs` (`stepRootShims`, `stepCopilot`, `stepFile` for `.cursor/rules/aai.mdc`, `runSteps` refusals before any write, `copyReplace`, `writeManaged`, `extractCopilotOverrides`).
- Shim sources: `.aai/system/HARNESS_SHIMS.md` and `.aai/system/HARNESS_SKILLS.yaml` `shims:` (unchanged; the region is added in the target only).
- Canon: `.aai/AGENTS.md`, `.aai/SUBAGENT_PROTOCOL.md` "Work-item brief handoff".
- Parity pins that read the sync: `tests/skills/lib/aai-sync.test.mjs` (module against the frozen bash and PowerShell twins), `tests/skills/test-aai-harness-shims.sh`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none.

## Implementation strategy

- Strategy: tdd
- Rationale: the render, strip and insert functions are pure, and the sync is a child process over scratch directories; each case is written first and observed failing on the pre-change tree.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride runs in its own fresh clone on branch `change/shim-hard-rules`.
- User decision: undecided
- Base ref: main
- Inline review scope: `.aai/scripts/aai-sync.mjs`, `.aai/AGENTS.md`, `.aai/SUBAGENT_PROTOCOL.md`, `README.md`, `CHANGELOG.md`, `docs/product/shim-hard-rules.md`, `tests/skills/test-aai-shim-hard-rules.sh`, `tests/skills/lib/shim-hard-rules.test.mjs`, `tests/skills/suite-map.yaml`, `tests/skills/suite-weights.tsv`, `tests/skills/test-aai-prompt-diet.sh`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (the file). The project-owned file is `docs/ai/project-overrides/hard-rules.md`, beside the existing `copilot-instructions.project.md` override. The sync never writes it. `loadHardRules(target)` answers `absent` (no entry), `empty` (only whitespace), `ok` with the body, or `refused` with one line. The body is the text with a leading BOM, every CR, the leading blank lines and the trailing whitespace removed. Refused: not a regular file (a link included), more than 3072 bytes, bytes that are not UTF-8 or hold NUL, a line that starts `<!-- AAI-HARD-RULES:START` or equals `<!-- AAI-HARD-RULES:END -->`.

D2 (the region). `renderHardRulesRegion(body)` is the START line `<!-- AAI-HARD-RULES:START (rendered by aai-sync from docs/ai/project-overrides/hard-rules.md; edit that file, then run /aai-update) -->`, the heading `## Hard rules (project-owned; read first, re-read after context compaction)`, three generic lines (re-read `.aai/AGENTS.md` and `docs/knowledge/LEARNED.md` after context compaction and on a new ad-hoc request; any repository change, however it is phrased, goes through the AAI path; carry this block verbatim into every sub-agent brief), a blank line, the body and the END line, each ended by LF.

D3 (placement). `insertHardRulesRegion(bytes, region)` first strips every region, then inserts the region and one blank line after an opening frontmatter block (`---` to `---`) and its blank lines, then after a first `# ` title line and the blank line after it. With no title the region goes at that point. `stripHardRulesRegion(bytes)` removes each START line through the first END line after it, and the one blank line after it. An unterminated START is left as it is. Both work on bytes (latin1 view), so the bytes around the region are kept exactly. The region text is UTF-8.

D4 (the sync). The six shims are `AGENTS.md`, `CLAUDE.md`, `CODEX.md`, `GEMINI.md`, `.github/copilot-instructions.md` and `.cursor/rules/aai.mdc`; `SKILLS.md` is not a shim and is unchanged. `runSteps` loads the file after the existing checks and before the first write. A refusal prints the line on stderr and exits 1, and nothing is written. `empty` prints `  NOTE docs/ai/project-overrides/hard-rules.md is empty; no hard-rules block is rendered`. Each shim is written from the source as before, then `applyHardRules` inserts the region and prints `  HARD-RULES <shim> (<n> bytes from docs/ai/project-overrides/hard-rules.md)`. Without hard rules it writes nothing more, and when the target held a region before the sync it prints `  NOTE removed the hard-rules block from <shim> (docs/ai/project-overrides/hard-rules.md is absent or empty)`. The local-change test of `stepRootShims` and the shipped-shim test of `stepCopilot` compare the source with the target minus its region. The Copilot override extraction reads the target minus its region. The Cursor rule keeps its copy-replace step and gets the region after it.

D5 (canon). `.aai/AGENTS.md` gains a section "Project hard rules (survive context compaction)": the two generic rules for every project, then the file, its cap, the region in every agent shim, and "edit the file, never the region". The section is kept short because the file is loaded every session; it takes `.aai/AGENTS.md` from 23865 to 24428 bytes, so `AGENTS_MD_CEILING` in `tests/skills/test-aai-prompt-diet.sh` (TEST-769) is raised from 24000 to 25000 with a comment naming this spec. `.aai/SUBAGENT_PROTOCOL.md` "Work-item brief handoff" gains one paragraph: when the file exists, every dispatch `INPUT` and every ad-hoc sub-agent brief carries its text verbatim at the top.

D6 (docs). `README.md` sync scope list gains one bullet. `docs/product/shim-hard-rules.md` is the product doc. `CHANGELOG.md` gains an unreleased `feat:` entry with the migration for hand-pasted blocks.

Out of scope: generating the rules from LEARNED entries, injecting them in `canon.mjs build`, a separate render or check command, any change to the shipped shim fragments (`HARNESS_SHIMS.md`) or the Copilot shipped-hash list.

Companion obligations: `.aai/AGENTS.md` and `.aai/SUBAGENT_PROTOCOL.md` are outside the diet suite's live `.aai/*.prompt.md` glob, so no `JUSTIFIED_ADDITIONS` line is needed; the AGENTS.md ceiling is raised as in D5. No new `.aai/**` file, so no `PROFILES.yaml` row.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| AC-001 absent file leaves shims as shipped | Spec-AC-01 | `bash tests/skills/test-aai-shim-hard-rules.sh test_6640_absent_unchanged` | Exit 0. Six shims equal the source; a stale region is removed with a NOTE and no conflict. RED pre-change (stale region kept, no NOTE). |
| AC-002 the region is rendered after the title | Spec-AC-02 | `bash tests/skills/test-aai-shim-hard-rules.sh test_6641_render` | Exit 0. One region per shim at title line + 2, generic lines and file text, the rest equals the source. RED pre-change. |
| AC-003 preserved and idempotent | Spec-AC-03 | `bash tests/skills/test-aai-shim-hard-rules.sh test_6642_preserved` | Exit 0. Re-sync byte-stable, no conflict, edit replaces, Copilot overrides kept apart. RED pre-change. |
| AC-004 the cap and the refusals | Spec-AC-04 | `bash tests/skills/test-aai-shim-hard-rules.sh test_6643_cap_and_refusals` | Exit 0. 3073 bytes exit 1 and an unchanged target; 3072 accepted; marker refused; empty NOTE. RED pre-change. |
| AC-005 shim size budget | Spec-AC-05 | `bash tests/skills/test-aai-shim-hard-rules.sh test_6644_size_budget` | Exit 0. Every shim carries the region and stays under 8192 bytes with a file at the cap. RED pre-change (no region). |
| AC-006 helpers | Spec-AC-06 | `bash tests/skills/test-aai-shim-hard-rules.sh test_6645_helpers` | Exit 0. Title, frontmatter, no title, CRLF, two regions, unterminated START, UTF-8, idempotent insert. RED pre-change (no exports). |
| AC-007 canon text | Spec-AC-07 | `bash tests/skills/test-aai-shim-hard-rules.sh test_6646_canon` | Exit 0. AGENTS.md rules and SUBAGENT_PROTOCOL paragraph. RED pre-change. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the target has no `docs/ai/project-overrides/hard-rules.md` THEN the sync SHALL write all six shims equal to the source and print no `HARD-RULES` text, AND a region left in a shim SHALL be removed with a NOTE that names the shim and the file and SHALL NOT be recorded as a conflict. | done | docs/ai/tdd/shim-hard-rules/red-6640.log, docs/ai/tdd/shim-hard-rules/green-6640.log | — | |
| Spec-AC-02 | WHEN the file holds rules THEN every shim SHALL hold exactly one START and one END line, the START at the line after the title and its blank line, the region SHALL hold the three generic lines and end with the file text, one blank line SHALL follow it, and the shim without the region and that blank line SHALL equal the source, AND one `HARD-RULES <shim>` line SHALL be printed per shim. | done | docs/ai/tdd/shim-hard-rules/red-6641.log, docs/ai/tdd/shim-hard-rules/green-6641.log | — | |
| Spec-AC-03 | WHEN the sync runs again with the same file THEN no shim byte SHALL change and no conflict SHALL be recorded for the six shims, AND an edited file SHALL replace the region, AND a Copilot shim with a project-overrides region SHALL keep it while the override file holds only the override, AND a shipped Copilot shim with a region SHALL NOT produce an override file. | done | docs/ai/tdd/shim-hard-rules/red-6642.log, docs/ai/tdd/shim-hard-rules/green-6642.log | — | |
| Spec-AC-04 | WHEN the file is 3073 bytes THEN the sync SHALL exit 1 with a stderr line naming the file, `3073 bytes`, the 3072 cap and `nothing was written`, and the target SHALL be unchanged, AND 3072 bytes SHALL be accepted, AND a file holding the END marker line SHALL exit 1 naming the marker with the target unchanged, AND a whitespace-only file SHALL render no region and print a NOTE naming the file as empty. | done | docs/ai/tdd/shim-hard-rules/red-6643.log, docs/ai/tdd/shim-hard-rules/green-6643.log | — | |
| Spec-AC-05 | WHEN the file is exactly 3072 bytes THEN every shim SHALL carry the region AND be smaller than 8192 bytes. | done | docs/ai/tdd/shim-hard-rules/red-6644.log, docs/ai/tdd/shim-hard-rules/green-6644.log | — | |
| Spec-AC-06 | `insertHardRulesRegion` SHALL place the region after a title, after a frontmatter title, or at the top with no title, SHALL be idempotent, and `stripHardRulesRegion` SHALL undo it, remove CRLF regions and two regions, leave an unterminated START, and keep UTF-8 text; `HARD_RULES_MAX_BYTES` SHALL be 3072. | done | docs/ai/tdd/shim-hard-rules/red-6645.log, docs/ai/tdd/shim-hard-rules/green-6645.log | — | |
| Spec-AC-07 | `.aai/AGENTS.md` SHALL hold a line with "after context compaction", "re-read", `.aai/AGENTS.md` and LEARNED, the phrase "however it is phrased", and the file path; `.aai/SUBAGENT_PROTOCOL.md` SHALL name the file and say "verbatim". | done | docs/ai/tdd/shim-hard-rules/red-6646.log, docs/ai/tdd/shim-hard-rules/green-6646.log | — | |

## Implementation plan

Add the hard-rules section to `aai-sync.mjs` (D1 to D3), wire `stepRootShims`, `stepCopilot` and a `stepCursorRule` wrapper (D4), load the file in `runSteps` before the first write, then the canon (D5) and docs (D6).

Test design: `tests/skills/lib/shim-hard-rules.test.mjs` builds a source layer under an own scratch root (`sync-reference.mjs` `createOwnScratch`): the real `aai-sync.mjs`, its four libs, the six real shims, `README.md`, the Copilot shipped-hash list and `RUNTIME_IGNORE.list`. It runs the sync as a node child with every `GIT_` and `AAI_` variable removed into a target under the same root. TEST-6645 imports the module's exports. `tests/skills/test-aai-shim-hard-rules.sh` runs the cases per TEST id and fails when none passed.

Seams: the file to the region (TEST-6641, TEST-6643); the region to the conflict test and the Copilot override extraction (TEST-6642); the refusal to the "before any write" order in `runSteps` (TEST-6643 snapshots the target); the canon to the generic lines (TEST-6646). The frozen-twin parity cases of `aai-sync.test.mjs` keep proving that without the file the sync behaves as before.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6640 | Spec-AC-01 | integration | tests/skills/test-aai-shim-hard-rules.sh | `bash tests/skills/test-aai-shim-hard-rules.sh test_6640_absent_unchanged`: absent file equals source; stale region removed with NOTE, no conflict. | sed:s/if \(had\) out\(/if (false) out(/ in .aai/scripts/aai-sync.mjs drops the removal NOTE | green |
| TEST-6641 | Spec-AC-02 | integration | tests/skills/test-aai-shim-hard-rules.sh | `bash tests/skills/test-aai-shim-hard-rules.sh test_6641_render`: one region per shim after the title, generic lines, file text, rest is the source. | sed:s/insertHardRulesRegion\(fs\.readFileSync\(dst\), ctx\.hardRules\.region\)/fs.readFileSync(dst)/ in .aai/scripts/aai-sync.mjs renders no region | green |
| TEST-6642 | Spec-AC-03 | integration | tests/skills/test-aai-shim-hard-rules.sh | `bash tests/skills/test-aai-shim-hard-rules.sh test_6642_preserved`: re-sync stable without conflict, edit replaces, Copilot overrides apart. | sed:s/const differs = carriesRules \? shimDiffersOutsideRegion\(srcFile, dstFile\) : fileDiffers\(srcFile, dstFile\);/const differs = fileDiffers(srcFile, dstFile);/ in .aai/scripts/aai-sync.mjs records the region as a local change | green |
| TEST-6643 | Spec-AC-04 | integration | tests/skills/test-aai-shim-hard-rules.sh | `bash tests/skills/test-aai-shim-hard-rules.sh test_6643_cap_and_refusals`: 3073 refused before any write, 3072 accepted, marker refused, empty NOTE. | sed:s/if \(st\.size > HARD_RULES_MAX_BYTES\)/if (st.size > HARD_RULES_MAX_BYTES + 1)/ in .aai/scripts/aai-sync.mjs accepts 3073 bytes | green |
| TEST-6644 | Spec-AC-05 | integration | tests/skills/test-aai-shim-hard-rules.sh | `bash tests/skills/test-aai-shim-hard-rules.sh test_6644_size_budget`: every shim carries the region and stays under 8192 bytes at the cap. | sed:s/if \(carriesRules\) applyHardRules\(ctx, name, had\);/if (false) applyHardRules(ctx, name, had);/ in .aai/scripts/aai-sync.mjs leaves the root shims without a region | green |
| TEST-6645 | Spec-AC-06 | unit | tests/skills/test-aai-shim-hard-rules.sh | `bash tests/skills/test-aai-shim-hard-rules.sh test_6645_helpers`: render, strip and insert over title, frontmatter, no title, CRLF, two regions, unterminated START, UTF-8. | sed:s/    i = end \+ 1;/    i = end;/ in .aai/scripts/aai-sync.mjs keeps the END line on strip | green |
| TEST-6646 | Spec-AC-07 | inspection | tests/skills/test-aai-shim-hard-rules.sh | `bash tests/skills/test-aai-shim-hard-rules.sh test_6646_canon`: AGENTS.md rules and the SUBAGENT_PROTOCOL paragraph. | sed:s/however it is phrased/whatever it says/ in .aai/AGENTS.md drops the AAI-path wording | green |

Material untested risk: whether a given harness actually re-injects its shim after compaction is outside this repository; the issue's measurement is the evidence for Codex.

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree. Logs go under `docs/ai/tdd/shim-hard-rules/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-shim-hard-rules --skill aai-sync-node --skill aai-harness-shims --skill aai-prompt-diet --skill aai-hygiene-pack` passes.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/shim-hard-rules/`, one mutation record per Test Plan row, and one code review over the inline review scope.
