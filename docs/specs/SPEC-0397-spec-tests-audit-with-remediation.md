---
id: spec-tests-audit-with-remediation
type: spec
number: 397
status: done
frozen_sha256: 726707673613609dc7234911e4b4c41e0dcb4ecc0f1180f45b580d2e7ecc3907
mutation_gate: v1
ceremony_level: 2
user_visible: true
product_doc: docs/product/tests-audit.md
links:
  requirement: tests-audit-with-remediation
  intake: docs/issues/CHANGE-0312-tests-audit-with-remediation.md
  rfc: null
  pr:
    - 760
  commits: []
---

# /aai-tests-audit: report redundant tests, archive them only with proof

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0312-tests-audit-with-remediation.md` (id `tests-audit-with-remediation`).
- Code: new `.aai/scripts/tests-audit.mjs` (CLI: report, `--propose`, `--approve`, `--apply`, `--verify`, `--status`) and `.aai/scripts/lib/tests-audit-core.mjs` (scan, classification, `decide`, rendering); `.aai/scripts/lib/test-canon-core.mjs` gains the exported read-only `buildTraceability` (the first half of `runPhase1`, which now calls it) and exports `findCoveredCriteria`.
- Reused, unchanged: `.aai/scripts/mutation-gate.mjs` (run by `--verify`), `.aai/scripts/lib/mutation-record.mjs` (`parseRecord`, `canonicalizeMutation`), `.aai/scripts/lib/docs-model.mjs` (`parseTestPlanTable`, `parseFrontmatter`), `.aai/scripts/select-suites.mjs` (`parseSuiteMap`).
- Model: `/aai-docs-audit` (`.aai/SKILL_DOCS_AUDIT.prompt.md`, `.aai/scripts/docs-audit.mjs`).
- Prompt and wrappers: new `.aai/SKILL_TESTS_AUDIT.prompt.md`; hand-authored `.claude/skills/aai-tests-audit/SKILL.md` and the mirrors, indexes and catalog written by `node .aai/scripts/sync-harness-skills.mjs --write` and `node .aai/scripts/generate-docs-hub.mjs`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only; Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds no item on a tests audit, test redundancy or archiving tests.

## Confirmed Scope
Confirmed by: owner, 2026-12-23 (menu answer "Potvrdit a spustit")

### Will do
- Read-only report: orphan, duplicate, stale, never-failing and always-skipping tests, with evidence.
- Test-to-acceptance-criteria traceability (from test-canon phase 1).
- Approved, batched remediation: merge duplicates, `git mv` to `tests/_archive/` with reason; removal only with proof that criteria and mutations stay covered, else suspect and kept; full sweep and mutation gate after each batch.
- Only the CI wiring changes the moves require.

### Won't do
- Permanent deletion or unapproved changes.
- Canon restructuring or new tests for uncovered criteria.
- Changes to CI job selection.
- Touching tests whose behaviour no criterion describes.

### Behaviour changes
- New manual-only skill `/aai-tests-audit` and its script.
- Approved remediation shrinks `tests/skills/` and adds to `tests/_archive/`.

## Frontmatter status values
- draft: spec being written, not yet ready for implementation
- implementing: spec frozen, work in flight
- done: all Spec-AC reached terminal status; validation PASS recorded
- deferred: entire spec postponed; explain reason in this section
- rejected: spec was abandoned; explain rationale
- superseded: replaced by a newer spec; set links to the replacement

## Implementation strategy

- Strategy: tdd
- Rationale: every behaviour is decided by the script on a fixture repository and reproduces deterministically; each TEST is observed failing on the pre-change tree (no script) and carries a mutation record.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/tests-audit` on branch `change/tests-audit-with-remediation`.
- User decision: worktree
- Base ref: main
- Inline review scope: `.aai/scripts/tests-audit.mjs`, `.aai/scripts/lib/tests-audit-core.mjs`, `.aai/scripts/lib/test-canon-core.mjs`, `.aai/SKILL_TESTS_AUDIT.prompt.md`, `.aai/system/PROFILES.yaml`, `.aai/system/DOCS_AI_CANON.list`, `.claude/skills/aai-tests-audit/SKILL.md` and its generated mirrors (`.agents`, `.codex`, `.gemini`) and indexes, `SKILLS.md`, `docs/SKILL_CATALOG.html`, `docs/skill-catalog-data.json`, `tests/skills/test-aai-test-canon.sh`, `tests/skills/suite-map.yaml`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `CHANGELOG.md`, `docs/product/tests-audit.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (units and classes). A test file is a `tests/**/test-*.sh`, `*.Tests.ps1`, `*.test.mjs` or a `tests/self-hosting/` script, outside `tests/_archive/`, `tests/fixtures/`, `tests/skills/fixtures/`, `tests/skills/results/` and `tests/canonical/`; `tests/skills/test-framework.sh` is the runner, not a test. A unit is a file or a shell `test_*` function in it (heredoc bodies are blanked first, so a fixture suite written by a test is not read as the test's own code). Classes:
- orphan: a `tests/skills/test-aai-*.sh` without a `suites.<name>` row in `tests/skills/suite-map.yaml`; another test file whose basename (or its `*.Tests.ps1` / `*.test.mjs` glob) no file under `tests/`, `.github/workflows/` or `.aai/scripts/` names; a `test_*` function whose name (or, under a `"test_${name}"` dispatch, its suffix) appears nowhere else in its file, unless the file dispatches by `declare -F` / `compgen -A function`.
- duplicate: a `test_*` name defined twice in one file (evidence: both lines); two functions of at least 4 non-comment lines whose bodies match after dropping comments and spacing, replacing the own name and every `TEST-<n>` (evidence: the first location).
- stale: a `.aai/scripts/...` or `.aai/<NAME>.prompt.md` path the test resolves against the checkout (`$PROJECT_ROOT/`, `$..._ROOT/`, `$...REPO.../`, `$SCRIPT_DIR/../../`, `ROOT, '...'`) that does not exist, unless the line or its three neighbours say the path is gone (retired, removed, absent, deleted, no longer, not exist, must not, legacy, `! -e`, `! -f`); a `SPEC|CHANGE|RFC|ISSUE|FEAT|PRD|HOTFIX|TECHDEBT|DEBT|RES|RESEARCH-<nnnn>` id that no file name under `docs/` carries, at or below the highest number of that prefix.
- never-failing: the live v1 mutation records (`mutation-TEST-<n>.txt`, rotated copies ignored) of a (suite, selector) hold no RED and at least one STAYED GREEN.
- always-skipping: in `tests/skills/results/test-*/<suite>.log`, the same `SKIP:` line in every one of at least 2 recorded runs, or a SKIP `.result` in every run.

D2 (traceability). Criteria of a file: every `<spec id>/<AC id>` of a Test Plan row (in `docs/specs`, `docs/issues`, `docs/rfc`) whose File path cell names it, plus the `canon:<domain>/AC-<domain>-<n>` keys the test-canon Phase 1 matrix gives it (`buildTraceability` + `findCoveredCriteria`, read-only). Criteria of a function: the criteria of the Test Plan rows its own mutation records name (`spec_id`, `test_id`). TEST-ids of a finding come from the same sources.

D3 (disposition and proof). `decide(ctx, finding, excludedFiles)`: no criterion -> `untraced` (kept untouched). Otherwise each criterion needs a remaining covering test (a file outside `excludedFiles`, or another function of the same file for a function unit), the unit needs at least one mutation record, and each of its RED records needs a RED record of a remaining test with the same target and canonical mutation. Any gap -> `suspect` with the list of gaps; none -> `remove-candidate` with the proof (criteria and covering tests, mutations and covering records). Amended after code review round 1 (additive, stricter, disclosed): for a file unit every shell `test_*` function in the file must itself have a traced criterion and a mutation record, otherwise the file is `suspect` naming the function, so an untraced function never moves with a proven neighbour; and a Test Plan row whose Status is `deferred`, `dropped` or `rejected` is not coverage (D2). Amended after the PR #760 bot review (additive, stricter): an `INCONCLUSIVE` mutation record is no evidence (a unit whose records are all inconclusive is `suspect`, and each inconclusive record of a unit is a named gap), and `--propose` merges several findings of one file into ONE move item carrying all their ids.

D4 (report). Default run writes exactly `docs/ai/reports/tests-audit-<stamp>.md` and `.json` (or under `--out <dir>`) and nothing else; stdout carries the digest (counts per class, dispositions, NOTE lines, findings table, verdict). `--tdd-dir` and `--results-dir` point at other evidence copies; a missing source is a NOTE naming the class not evaluated. Finding ids are `<class>-<8 hex>` of file, unit and detail, so re-runs give the same ids. Exit 0; usage errors exit 2.

D5 (remediation). `--propose <ids>` writes `docs/ai/tests-audit/batch.json` (`approved: false`), admitting only file-level remove-candidates whose proof holds with every batch file excluded, refusing function-level findings and unproven ones with a reason. `--approve --by <who>` marks it approved and, amended after code review round 1, stores the sha256 of the approved items; `--apply` refuses a batch whose items changed after approval or whose item file differs from the finding's file. `--apply` refuses (exit 3) an unapproved batch, a proof that no longer holds on the current tree, an untracked or modified file, or an earlier batch that is red or applied and unverified; otherwise `git mv` each file to `tests/_archive/<path below tests/>`, inserts after the shebang two comment lines (reason with batch id and approver; original path and covering tests), removes the suite's suite-map row, its `core:` entry and companion edges (an emptied `companions:` key goes too), its `suite-weights.tsv` row and every `tests/skills/lib/*.tsv` row naming the file, prints a NOTE per remaining reference, and appends an `applied` ledger line to `docs/ai/tests-audit/ledger.jsonl`. `--verify [--sweep-cmd <cmd>]` runs the sweep (default `env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 bash tests/skills/test-framework.sh`; amended after the PR #760 bot review: through the canonical dispatcher, `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh`, `aai-run-tests.ps1` on Windows, so the timeout and the process-group reaping apply) and `mutation-gate.mjs --spec` for each spec the batch's criteria name, appends `pass` or `red` with both results, and exits 5 on red. Amended after validation round 1 (additive, disclosed): `--verify` also re-runs on a `red` batch, so a fixed or reverted batch can be re-verified and a green re-run lifts the stop; a spec of the batch that cannot be found counts as red; `--apply` dry-runs every `git mv` before the first move, and a move that still fails is recorded in the ledger as `applied` with the error. `docs/ai/tests-audit` joins `.aai/system/DOCS_AI_CANON.list`.

D6 (skill). `.aai/SKILL_TESTS_AUDIT.prompt.md` (hard rules, process, remediation R1..R5, output format), the `.claude` wrapper and its generated mirrors, `PROFILES.yaml` extended entries for the three new `.aai` files, a diet-ledger entry with the TEST-012 pin moved by the same bytes, the `aai-test-canon` suite-map row widened to the new files, one CHANGELOG entry `## [unreleased] — feat: /aai-tests-audit reports redundant tests and archives them only with proof`, product doc `docs/product/tests-audit.md`.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Intake AC-001, Will do 1 and 2 | Spec-AC-01 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9401_report_classes_and_read_only` | Exit 0. Every planted finding (seven, five classes) is in the JSON with class, file, unit and evidence; TEST-ids from the Test Plan and records; the tree outside the report directory is byte-identical; exactly two report files. RED on the pre-change tree. |
| Intake AC-002, Will do 3 | Spec-AC-02 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9402_removal_needs_recorded_proof` | Exit 0. The redundant suite is remove-candidate with criterion and mutation proof naming alpha; the suspect suite is suspect naming its uncovered criterion; the proposal admits one item and refuses the suspect and the function-level finding. RED on the pre-change tree. |
| Intake AC-003, Will do 3 and 4 | Spec-AC-03 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9403_apply_approved_batch_by_git_mv` | Exit 0. Unapproved apply exits 3 and moves nothing; approved apply leaves the tracked-file count unchanged, stages a rename into `tests/_archive/skills/`, keeps the shebang on line 1, adds the reason and back-link lines, removes the suite-map row and companion edge, the weight row and the pin row, and the map still parses to the three remaining rows. RED on the pre-change tree. |
| Intake AC-004, Will do 3 | Spec-AC-04 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9404_verify_records_and_red_stops` | Exit 0. A proposal before verify exits 3; a red sweep makes `--verify` exit 5 after running the sweep and the mutation gate for the batch spec; the ledger records both; a later proposal exits 3 naming the red batch. RED on the pre-change tree. |
| Intake AC-005 | Spec-AC-05 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9405_rerun_idempotent_archive_ignored` | Exit 0. After a verified batch two re-runs give identical JSON apart from the stamp, no finding names `tests/_archive/` or the moved path, the untouched orphan is still reported. RED on the pre-change tree. |
| Will do 1 (skill), Behaviour changes 1 | Spec-AC-06 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9406_skill_wiring_and_docs` | Exit 0. Four wrapper copies name the prompt; both README indexes and SKILLS.md list the skill; `sync-harness-skills.mjs --check` exits 0; PROFILES lists the three files; DOCS_AI_CANON lists `tests-audit`; one CHANGELOG heading; the product doc names the dispositions, `git mv` and the verify step. RED on the pre-change tree. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `tests-audit.mjs` runs over a repository THEN it SHALL list every orphan, duplicate, stale, never-failing and always-skipping finding with its class, test file, unit, TEST-ids and evidence, AND SHALL write nothing but its one .md and one .json report. | done | docs/ai/tdd/tests-audit-with-remediation/red-9401.log, docs/ai/tdd/tests-audit-with-remediation/green-9401.log, docs/ai/tdd/spec-tests-audit-with-remediation/mutation-TEST-9401.txt | — | |
| Spec-AC-02 | WHEN a finding's criteria and caught mutations are all covered by remaining tests THEN it SHALL be a remove-candidate carrying that proof; OTHERWISE it SHALL be suspect naming each gap, AND `--propose` SHALL admit only proven file-level items. | done | docs/ai/tdd/tests-audit-with-remediation/red-9402.log, docs/ai/tdd/tests-audit-with-remediation/green-9402.log, docs/ai/tdd/spec-tests-audit-with-remediation/mutation-TEST-9402.txt | — | |
| Spec-AC-03 | WHEN `--apply` runs on a batch that is not approved THEN it SHALL exit 3 and move nothing; WHEN the batch is approved THEN each item SHALL be moved by `git mv` into `tests/_archive/` with a reason and back-link header, only its suite-map, weight and pin rows SHALL be removed, AND no file SHALL be deleted. | done | docs/ai/tdd/tests-audit-with-remediation/red-9403.log, docs/ai/tdd/tests-audit-with-remediation/green-9403.log, docs/ai/tdd/spec-tests-audit-with-remediation/mutation-TEST-9403.txt | — | |
| Spec-AC-04 | WHEN a batch was applied THEN `--verify` SHALL run the sweep and the mutation gate and record both in the ledger, AND a red or unverified batch SHALL make every later `--propose` and `--apply` exit 3. | done | docs/ai/tdd/tests-audit-with-remediation/red-9404.log, docs/ai/tdd/tests-audit-with-remediation/green-9404.log, docs/ai/tdd/spec-tests-audit-with-remediation/mutation-TEST-9404.txt | — | |
| Spec-AC-05 | WHEN the report is re-run after remediation THEN two runs SHALL give the same findings apart from the stamp, AND no finding SHALL name a file under `tests/_archive/`. | done | docs/ai/tdd/tests-audit-with-remediation/red-9405.log, docs/ai/tdd/tests-audit-with-remediation/green-9405.log, docs/ai/tdd/spec-tests-audit-with-remediation/mutation-TEST-9405.txt | — | |
| Spec-AC-06 | The skill SHALL have the four harness wrappers, the index and catalog rows, the PROFILES and DOCS_AI_CANON entries, one CHANGELOG heading and the product doc. | done | docs/ai/tdd/tests-audit-with-remediation/red-9406.log, docs/ai/tdd/tests-audit-with-remediation/green-9406.log, docs/ai/tdd/spec-tests-audit-with-remediation/mutation-TEST-9406.txt | — | |

## Disclosure: implementation before freeze

Additive disclosure, recorded with the freeze: implementation began before this spec was frozen. The intake (`docs/issues/CHANGE-0312-tests-audit-with-remediation.md`, submitted through PR #759) had not reached origin/main yet, so the focus could not be set and the spec could not be frozen; the ride built the script, the tests and this draft in its worktree while waiting. Nothing outside the owner-confirmed scope was added. The RED evidence was taken on the pre-change tree (origin/main `cbddc657`, a detached copy carrying only the new suite file), so each TEST was still observed failing without the change; the mutation records were produced on the ride tree. The frozen text below is the contract the existing code and tests are held to by Validation and Code Review.

Scope narrowing, disclosed (code review round 1, D-1; wording corrected in round 2, NB-6): Will do 3 "merge duplicates" is NOT delivered by the script. Every duplicate finding is function-level (a shadowed or body-identical `test_*` function), and the script reports it for a manual merge and never edits a suite, because a function merge is a test edit that cannot be a `git mv` and the confirmed scope forbids deleting test code. Only whole files that are proven remove-candidates (orphan, stale, never-failing or always-skipping at file level) can be archived. The owner's merge direction signs this narrowing.

## Implementation plan

Engine in `lib/tests-audit-core.mjs` (`scan`, `decide`, `renderMarkdown`, helpers), CLI in `tests-audit.mjs`, the `buildTraceability` split in `test-canon-core.mjs`, the prompt and wrapper, then the generators. Tests are new functions in the existing `tests/skills/test-aai-test-canon.sh` (no new suite; the suite owns the shared matrix), each building its own fixture repository with one planted finding per class and running the real script with the fixture as cwd.

Seams:
- S1 test-canon Phase 1 to tests-audit: `runPhase1` now calls `buildTraceability`; TEST-001..TEST-020 of the same suite stay green (proposal and report unchanged).
- S2 mutation records written by `mutation-run.mjs` to the never-failing class and the proof: the fixture records use the v1 shape `parseRecord` accepts; TEST-9401 and TEST-9402 read them.
- S3 the suite-map edit to `select-suites.mjs`: TEST-9403 parses the edited map with the real `parseSuiteMap`.
- S4 `--verify` to `mutation-gate.mjs`: TEST-9404 runs the real gate on the fixture spec and reads its exit code from the ledger.

Edge cases: a framework suite in `core:` and named as a companion; a shebang-less archived file (header goes on line 1); a `.mjs` file gets `//` comments; a missing `docs/ai/tdd` or results directory is a NOTE, never an error.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9401 | Spec-AC-01 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9401_report_classes_and_read_only`: fixture with one planted finding per class; report run; asserts the seven findings with evidence and TEST-ids, the tree digest outside the report directory unchanged, two report files. RED pre-change: no script. | sed:s/if \(recs\.some\(\(x\) => x\.verdict === 'RED'\)\) continue;/if (true) continue;/ in .aai/scripts/lib/tests-audit-core.mjs drops the never-failing class | green |
| TEST-9402 | Spec-AC-02 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9402_removal_needs_recorded_proof`: dispositions and proofs of the redundant and suspect suites; proposal of three ids admits one. RED pre-change: no script. | sed:s/if \(missing\.length\) return \{ disposition: 'suspect'/if (false) return { disposition: 'suspect'/ in .aai/scripts/lib/tests-audit-core.mjs admits an unproven test | green |
| TEST-9403 | Spec-AC-03 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9403_apply_approved_batch_by_git_mv`: unapproved apply refused; approved apply moves by `git mv`, header, wiring rows, map parses. RED pre-change: no script. | sed:s/if \(b\.approved_items_sha256 !== itemsDigest\(b\)\) refuse/if (false) refuse/ in .aai/scripts/tests-audit.mjs applies a batch edited after its approval (the unapproved-batch refusal now has two independent guards, so the round-1 mutation of the first one alone stays green) | green |
| TEST-9404 | Spec-AC-04 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9404_verify_records_and_red_stops`: proposal before verify refused; red sweep recorded with the mutation gate result, exit 5; later proposal refused. RED pre-change: no script. | sed:s/if \(e\.status === 'red'\) refuse/if (false) refuse/ in .aai/scripts/tests-audit.mjs lets a batch follow a red one | green |
| TEST-9405 | Spec-AC-05 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9405_rerun_idempotent_archive_ignored`: verified batch, two re-runs compared, archive never reported. RED pre-change: no script. | sed:s/const EXCLUDED_PREFIXES = \['tests\/_archive\/', /const EXCLUDED_PREFIXES = [/ in .aai/scripts/lib/tests-audit-core.mjs scans the archive | green |
| TEST-9406 | Spec-AC-06 | inspection | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9406_skill_wiring_and_docs`: wrappers, indexes, `sync-harness-skills.mjs --check`, PROFILES, DOCS_AI_CANON, CHANGELOG, product doc. RED pre-change: no wrapper. | sed:s/SKILL_TESTS_AUDIT\.prompt\.md first/SKILL_TESTS_AUDT.prompt.md first/ in .claude/skills/aai-tests-audit/SKILL.md breaks the pointer | green |

Updated existing assertions (not new rows): the TEST-012 pin of `tests/skills/test-aai-prompt-diet.sh` moves 95683 -> 98732 with the new ledger entry; `test-aai-layer-profiles.sh` and `test-aai-harness-shims.sh` cover the new files through their live-tree checks.

Material untested risk: the classification heuristics (D1) are tuned on this repository; a test that resolves scripts through another variable name is not checked for staleness (safe side: no finding), and a function dispatched in a way the scan does not recognise could be reported as an orphan (it is still untraced or suspect, never removable without proof). Function-level findings are never remediated by the script. The real full sweep run by `--verify` is exercised only through `--sweep-cmd` in tests.

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree; logs under `docs/ai/tdd/tests-audit-with-remediation/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-test-canon.sh`, `test-aai-prompt-diet.sh`, `test-aai-layer-profiles.sh`, `test-aai-harness-shims.sh` and `test-aai-hygiene-pack.sh` pass whole.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- One real report over this repository (read-only) presented to the owner before any batch.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/tests-audit-with-remediation/`, mutation records per TEST, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.

### Evidence by strategy

| Strategy     | Evidence this spec may demand                                   |
|--------------|-----------------------------------------------------------------|
| tdd / hybrid | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the full verification matrix — unchanged |
| loop         | per-TEST-xxx green runs; RED-proof observed, storage optional    |
| direct       | targeted regression tests green (exit codes) plus the scoped diff — NO stored RED artifact, NO matrix beyond the declared versions |
| untested     | the recorded strategy rationale plus the scoped diff — no test suites demanded for the scope itself |

## Amendment (five-old-follow-ups)

Additive, post-freeze (2026-12-30), not signed. D3 and Spec-AC-02 make a
finding with full proof a `remove-candidate`. A test file that is no shell file now stays
`suspect` with any proof, because its single tests are not traced.
