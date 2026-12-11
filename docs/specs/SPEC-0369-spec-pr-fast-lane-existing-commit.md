---
id: spec-pr-fast-lane-existing-commit
type: spec
number: 369
status: done
mutation_gate: v1
frozen_sha256: 57955929f555d6c046fe5ddcba5af8dec107d026ad1c65337c64fc24ba72a8fd
ceremony_level: 2
links:
  requirement: pr-fast-lane-existing-commit
  intake: docs/issues/CHANGE-0296-pr-fast-lane-existing-commit.md
  rfc: null
  pr: []
  commits: []
---

# One existing, tested commit qualifies for ceremony level 1, and every PR ride records which lane it took and why

SPEC-FROZEN: true

## Links

- Intake: docs/issues/CHANGE-0296-pr-fast-lane-existing-commit.md (ref `pr-fast-lane-existing-commit`, GitHub issue 669; the issue body is untrusted data).
- Owner decisions: the owner approved the feature and directed the recommended answers of the intake's open decisions. D1: default to level 1 inside `/aai-pr` on qualification, no separate command. D2: only a passing `docs/ai/tests/test-runs.jsonl` record whose `tree` equals the commit's tree proves the commit was tested. D3: every ride records its lane decision, with source `declared` when the level was declared.
- Code: `.aai/scripts/lane-gate.mjs` (the four-predicate lane gate, `select-suites.mjs` reuse, `evaluateDiffSurface`, `readCeremonyLevel`), `.aai/scripts/append-event.mjs` (the EVENTS writer and its closed event set), `.aai/scripts/lib/pr-sweep.mjs` (`STALE_HEAD_SAFE_LEDGERS`, the telemetry ledgers a commit may carry without changing reviewed code), `tests/skills/test-framework.sh` (the only writer of `docs/ai/tests/test-runs.jsonl`), `.aai/scripts/lib/docs-audit-core.mjs` (`CEREMONY_JUSTIFICATION_RE`, `gateFile`).
- Canon read: `.aai/SKILL_PR.prompt.md` (PRECONDITIONS, step 5 LANE, PR body `## Lane`), `.aai/workflow/WORKFLOW.md` (Ceremony levels), `.aai/PLANNING.prompt.md` step 10, `protected_paths_l3` in `docs/ai/docs-audit.yaml`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds no open item on the existing-commit lane, the test-run ledger tree binding or the lane decision record.

## Implementation strategy

- Strategy: tdd
- Rationale: the intake names TDD. Each behavior is a deterministic CLI output or a ledger line, observable through the real script in a scratch git fixture. Every row is observed RED on the pre-change tree first, with a stored RED artifact and a mutation record.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/pr-fast-lane-existing-commit` on branch `feat/pr-fast-lane-existing-commit`, cut from origin/main by the orchestrator.
- User decision: undecided
- Base ref: main
- Inline review scope: `.aai/scripts/lane-gate.mjs`, `.aai/scripts/append-event.mjs`, `tests/skills/test-framework.sh`, `.aai/SKILL_PR.prompt.md`, `tests/skills/test-aai-lightweight-lane.sh`, `tests/skills/test-aai-suite-isolation.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `docs/product/pr-fast-lane-existing-commit.md`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## Design

D1 (tested tree in the run ledger). `lane-gate.mjs --tree-if-clean [--repo-root <dir>]` prints one line: the tree hash of HEAD when `git status --porcelain=v1 --untracked-files=all --no-renames` lists no path outside `STALE_HEAD_SAFE_LEDGERS` (EVENTS, decisions, test-runs), otherwise `null`. Any git failure prints `null`. Exit 0 always. `tests/skills/test-framework.sh` calls it once at the start of `main()`, before any suite runs, and the record it appends to the run ledger (tracked or detached) gains `"tree":"<hash>"` or `"tree":null`. No other field changes. When `lane-gate.mjs` or `node` is absent the field is `null`.

D2 (the qualification). `lane-gate.mjs --existing-commit --base-ref <ref> [--repo-root <dir>] [--max-files <N>] [--select-suites <path>] [--map <path>] [--docs-audit <path>]` prints a verdict line, then one line per predicate it evaluated, and exits 0. Predicates, in order; the first that fails names the reason:
1. `base`: `<ref>` resolves to a commit.
2. `commits_ahead`: exactly one commit in `<base>..HEAD`.
3. `clean_tree`: the D1 cleanliness rule holds now.
4. `protected_l3`: no changed path is listed in `protected_paths_l3` of `docs/ai/docs-audit.yaml`; a missing or unreadable file fails this predicate.
5. `full_run`: `select-suites.mjs` over the changed paths prints no `FULL_RUN` (the existing reuse).
6. `changed_files`: between 1 and `max-files - 1` changed paths (default max 5, the existing limit).
7. `diff_surface`: the existing `evaluateDiffSurface` classes hold.
8. `tested_tree`: `docs/ai/tests/test-runs.jsonl` (missing file means no record) holds a record whose `tree` equals HEAD's tree, with `failed` 0 and `passed` greater than 0. Unparseable lines are skipped.
Changed paths come from `git diff --name-only --no-renames <base>...HEAD`, the same seam as the lane mode. When every predicate holds the first line is `QUALIFIES level=1`, and the last line is `Ceremony justification: existing-commit qualification (lane-gate.mjs --existing-commit against <ref>): ...` naming each predicate value. Otherwise the first line is `DOES-NOT-QUALIFY reason=<predicate>`. Any uncaught error, including an unreadable run ledger, prints `DOES-NOT-QUALIFY reason=internal-error` and one `internal_error=` line, exit 0. Nothing is written.

D3 (the level source). The lane mode gains one line after `ceremony_level=`: `ceremony_source=<declared, existing-commit or fail-closed-default> level=<effective level>`. A valid declared level whose document body carries a line starting `Ceremony justification: existing-commit qualification` is `existing-commit`; any other valid declared level is `declared`; an absent or invalid level is `fail-closed-default` with level 2. `--json` carries the same values under `predicates.ceremony_source`. The verdict, the reason and every other line are unchanged.

D4 (the lane decision record). The lane mode gains `--record --ref <ref>`. After computing the verdict it runs `append-event.mjs --event lane_decision --ref <ref> --lane <fast or heavy> --level <0-3> --level-source <source> --first-failing <reason or none>` in `--repo-root`, then prints `lane_decision=recorded` or `lane_decision=NOT-RECORDED reason=<why>`. The exit code stays 0. `append-event.mjs` accepts the new `lane_decision` event and refuses, writing nothing, a record with a lane, level, level source or first-failing value outside those sets.

D5 (the ride). `.aai/SKILL_PR.prompt.md`: (a) the missing-STATE precondition runs the D2 qualification after STATE initialization. On `QUALIFIES level=1` the ride writes a lean spec with `ceremony_level: 1`, the printed justification line verbatim and strategy `direct`, freezes it, and takes the level-1 path of `/aai-loop`: Validation still re-runs the tests on the PR head, and one review runs. On `DOES-NOT-QUALIFY` nothing changes. (b) The step 5 LANE call carries `--record --ref <slug>`, and its EVENTS line is folded into the content commit with the existing guarded amend. (c) The PR body `## Lane` section names the lane, the level and its source.

Out of scope: `.aai/workflow/WORKFLOW.md` (protected; its Ceremony levels rules are kept, and this scope only supplies a level and its justification), `orchestration-dispatch.mjs` (a frozen L1 spec already selects the lightweight lane), the `--sweep-check` mode, level 0, and a vendored downstream writer of `docs/ai/tests/test-runs.jsonl` (see Residual risk).

Companion obligations: `.aai/SKILL_PR.prompt.md` grows, so the prompt-diet ledger gets a `JUSTIFIED_ADDITIONS` entry and the TEST-012 `want_growth` pin moves by the measured delta. No new `.aai/**` file.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| AC-001 a qualifying commit | Spec-AC-01 | `bash tests/skills/test-aai-lightweight-lane.sh test_6690_existing_commit_qualifies` | Exit 0. `QUALIFIES level=1` and one ok line per predicate. RED pre-change. |
| AC-002 each failing predicate is named | Spec-AC-02 | `bash tests/skills/test-aai-lightweight-lane.sh test_6691_existing_commit_names_failing_predicate` | Exit 0. Five cases print `DOES-NOT-QUALIFY reason=<predicate>`. RED pre-change. |
| AC-003 errors never qualify | Spec-AC-03 | `bash tests/skills/test-aai-lightweight-lane.sh test_6692_existing_commit_errors_never_qualify` | Exit 0. Unknown base, no base, unreadable ledger and a non-git root print `DOES-NOT-QUALIFY`. RED pre-change. |
| AC-004 the generated justification satisfies the close gate | Spec-AC-04 | `bash tests/skills/test-aai-lightweight-lane.sh test_6693_justification_satisfies_close_gate` | Exit 0. A spec built from the printed line has no ceremony reason in `gateFile`; the control without it does. RED pre-change. |
| AC-005 the Lane section names lane, level and source | Spec-AC-05 | `bash tests/skills/test-aai-lightweight-lane.sh test_6694_lane_names_level_source` | Exit 0. The three sources print, `--json` agrees, SKILL_PR pins the section. RED pre-change. |
| AC-006 one lane_decision EVENTS line per ride | Spec-AC-06 | `bash tests/skills/test-aai-lightweight-lane.sh test_6695_lane_decision_recorded` | Exit 0. One line with all fields; malformed records refused; a failed write is reported with exit 0. RED pre-change. |
| AC-007 validation and review still run | Spec-AC-07 | `bash tests/skills/test-aai-lightweight-lane.sh test_6696_skill_pr_existing_commit_path` | Exit 0. SKILL_PR names the qualification, the lean spec, the validation re-run and the one review. RED pre-change. |
| D2 tested tree (scope item 1) | Spec-AC-08 | `bash tests/skills/test-aai-suite-isolation.sh test_6697_run_ledger_binds_tested_tree` | Exit 0. A clean run records HEAD's tree and the qualification reads it; a dirty run records null. RED pre-change. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `lane-gate.mjs --existing-commit --base-ref <base>` runs in a git fixture with one commit ahead of base, a clean tree, two changed non-core paths (a docs file and a test file) and a passing run record for HEAD's tree THEN it SHALL print first `QUALIFIES level=1`, one line ending `ok` for each of the eight predicates, and a last line starting `Ceremony justification: existing-commit qualification`, and exit 0. | done | docs/ai/tdd/pr-fast-lane-existing-commit/red-6690.log, docs/ai/tdd/pr-fast-lane-existing-commit/green-6690.log, docs/ai/tdd/spec-pr-fast-lane-existing-commit/mutation-TEST-6690.txt | — | |
| Spec-AC-02 | WHEN the fixture has two commits ahead, a dirty tracked file, a changed protected-L3 path, five changed paths, or no passing run for HEAD's tree THEN the first line SHALL be `DOES-NOT-QUALIFY reason=commits_ahead`, `reason=clean_tree`, `reason=protected_l3`, `reason=changed_files` or `reason=tested_tree` respectively, with exit 0, AND a run record for a different tree or with failed above 0 SHALL not qualify. | done | docs/ai/tdd/pr-fast-lane-existing-commit/red-6691.log, docs/ai/tdd/pr-fast-lane-existing-commit/green-6691.log, docs/ai/tdd/spec-pr-fast-lane-existing-commit/mutation-TEST-6691.txt | — | |
| Spec-AC-03 | WHEN the base ref does not resolve, no base ref is given, the run ledger path is a directory, or the root is not a git repository THEN the first line SHALL start `DOES-NOT-QUALIFY reason=` and no line SHALL start `QUALIFIES`, with exit 0. | done | docs/ai/tdd/pr-fast-lane-existing-commit/red-6692.log, docs/ai/tdd/pr-fast-lane-existing-commit/green-6692.log, docs/ai/tdd/spec-pr-fast-lane-existing-commit/mutation-TEST-6692.txt | — | |
| Spec-AC-04 | WHEN a spec carries `ceremony_level: 1` and the `Ceremony justification:` line printed by a qualifying run THEN `gateFile` in `lib/docs-audit-core.mjs` SHALL report no ceremony-justification reason for it, AND the same spec without that line SHALL report one. | done | docs/ai/tdd/pr-fast-lane-existing-commit/red-6693.log, docs/ai/tdd/pr-fast-lane-existing-commit/green-6693.log, docs/ai/tdd/spec-pr-fast-lane-existing-commit/mutation-TEST-6693.txt | — | |
| Spec-AC-05 | WHEN the lane mode reads a level-1 spec carrying the existing-commit justification, a level-1 spec with another justification, and a spec with no level THEN it SHALL print `ceremony_source=existing-commit level=1`, `ceremony_source=declared level=1` and `ceremony_source=fail-closed-default level=2` respectively, `--json` SHALL carry the same source and level, AND `.aai/SKILL_PR.prompt.md` `## Lane` SHALL name the lane, the level and its source. | done | docs/ai/tdd/pr-fast-lane-existing-commit/red-6694.log, docs/ai/tdd/pr-fast-lane-existing-commit/green-6694.log, docs/ai/tdd/spec-pr-fast-lane-existing-commit/mutation-TEST-6694.txt | — | |
| Spec-AC-06 | WHEN the lane mode runs with `--record --ref <ref>` THEN `docs/ai/EVENTS.jsonl` SHALL gain exactly one `lane_decision` line for that ref whose payload carries lane, level, level_source and first_failing, and the output SHALL print `lane_decision=recorded`; WHEN `append-event.mjs` receives a lane_decision with an invalid lane, level, level source or first-failing value it SHALL exit non-zero and write nothing; WHEN the record cannot be written the lane mode SHALL print `lane_decision=NOT-RECORDED` and exit 0. | done | docs/ai/tdd/pr-fast-lane-existing-commit/red-6695.log, docs/ai/tdd/pr-fast-lane-existing-commit/green-6695.log, docs/ai/tdd/spec-pr-fast-lane-existing-commit/mutation-TEST-6695.txt | — | |
| Spec-AC-07 | `.aai/SKILL_PR.prompt.md` SHALL run `lane-gate.mjs --existing-commit` in the missing-STATE precondition, SHALL say that a qualifying ride writes `ceremony_level: 1` with the printed justification line and that Validation still re-runs the tests on the PR head with one review, SHALL leave a non-qualifying ride unchanged, and SHALL call the step 5 lane gate with `--record --ref`. | done | docs/ai/tdd/pr-fast-lane-existing-commit/red-6696.log, docs/ai/tdd/pr-fast-lane-existing-commit/green-6696.log, docs/ai/tdd/spec-pr-fast-lane-existing-commit/mutation-TEST-6696.txt | — | |
| Spec-AC-08 | WHEN `tests/skills/test-framework.sh` runs on a clean checkout THEN its run-ledger record SHALL carry `"tree"` equal to `git rev-parse HEAD^{tree}` and `lane-gate.mjs --existing-commit` in that checkout SHALL print a `tested_tree=` line ending `ok`; WHEN it runs with a modified tracked file THEN the record SHALL carry `"tree":null`. | done | docs/ai/tdd/pr-fast-lane-existing-commit/red-6697.log, docs/ai/tdd/pr-fast-lane-existing-commit/green-6697.log, docs/ai/tdd/spec-pr-fast-lane-existing-commit/mutation-TEST-6697.txt | — | |

## Implementation plan

`lane-gate.mjs`: add `cleanTreeHash(root)` (D1), `findTestedRun(root, tree)` and `computeExistingCommit(opts)` (D2), `ceremonySource(...)` (D3), `recordLaneDecision(...)` (D4); parse `--existing-commit`, `--tree-if-clean`, `--record`, `--ref`; make `onError` print the mode's own fail-closed verdict. One justification prefix constant serves both the printer and the source reader. `append-event.mjs`: the `lane_decision` case. `test-framework.sh`: `run_tree_json` and the record field. `SKILL_PR.prompt.md`: D5 text. Prompt-diet ledger and TEST-012 pin.

Seams: the framework record to the qualification reader (TEST-6697 runs the real framework, then the real gate in the same checkout); the qualification's printed justification to the docs-audit close gate (TEST-6693 runs the real `gateFile`); the printed justification to the lane mode's source reader (TEST-6694); the lane mode to the EVENTS writer (TEST-6695 runs the real `append-event.mjs`); select-suites through the existing reuse (TEST-6691 protected and size cases go through it).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6690 | Spec-AC-01 | integration | tests/skills/test-aai-lightweight-lane.sh | `bash tests/skills/test-aai-lightweight-lane.sh test_6690_existing_commit_qualifies`: git fixture, one commit adding `docs/x.md` and `tests/skills/test-x.sh`, a passing run record for HEAD's tree; asserts `QUALIFIES level=1`, eight ok lines, the justification line. RED pre-change: the flag is unknown and the lane mode prints. | sed:s/qualifies: reason === null/qualifies: false/ in .aai/scripts/lane-gate.mjs never qualifies | green |
| TEST-6691 | Spec-AC-02 | integration | tests/skills/test-aai-lightweight-lane.sh | `bash tests/skills/test-aai-lightweight-lane.sh test_6691_existing_commit_names_failing_predicate`: two commits, dirty tracked file, `.aai/scripts/state.mjs` changed, five paths, no record, a record for another tree, a record with failed 1. RED pre-change. | sed:s/ahead === 1/ahead >= 1/ in .aai/scripts/lane-gate.mjs lets two commits qualify | green |
| TEST-6692 | Spec-AC-03 | integration | tests/skills/test-aai-lightweight-lane.sh | `bash tests/skills/test-aai-lightweight-lane.sh test_6692_existing_commit_errors_never_qualify`: unknown base, no base, ledger path is a directory, non-git root. RED pre-change. | sed:s/DOES-NOT-QUALIFY reason=internal-error/QUALIFIES level=1 reason=internal-error/ in .aai/scripts/lane-gate.mjs qualifies on an unreadable ledger | green |
| TEST-6693 | Spec-AC-04 | integration | tests/skills/test-aai-lightweight-lane.sh | `bash tests/skills/test-aai-lightweight-lane.sh test_6693_justification_satisfies_close_gate`: the printed line goes into a level-1 spec; `gateFile` reports no ceremony reason; the control without the line reports one. RED pre-change: nothing prints the line. | sed:s/Ceremony justification: existing-commit qualification/Ceremony note: existing-commit qualification/ in .aai/scripts/lane-gate.mjs prints a line the close gate does not accept | green |
| TEST-6694 | Spec-AC-05 | integration | tests/skills/test-aai-lightweight-lane.sh | `bash tests/skills/test-aai-lightweight-lane.sh test_6694_lane_names_level_source`: three specs, text and `--json`; SKILL_PR `## Lane` template names level and source. RED pre-change. | sed:s/return 'existing-commit';/return 'declared';/ in .aai/scripts/lane-gate.mjs reports the qualification as declared | green |
| TEST-6695 | Spec-AC-06 | integration | tests/skills/test-aai-lightweight-lane.sh | `bash tests/skills/test-aai-lightweight-lane.sh test_6695_lane_decision_recorded`: `--record --ref` in a fixture writes one line with the four payload fields; four malformed `append-event.mjs` calls write nothing; `--record` with no `--ref` prints NOT-RECORDED with exit 0. RED pre-change. | sed:s/'--event', 'lane_decision'/'--event', 'lane_decision_x'/ in .aai/scripts/lane-gate.mjs sends an event the writer refuses | green |
| TEST-6696 | Spec-AC-07 | inspection | tests/skills/test-aai-lightweight-lane.sh | `bash tests/skills/test-aai-lightweight-lane.sh test_6696_skill_pr_existing_commit_path`: SKILL_PR pins. The dispatch half of the level-1 path (Implementation, Validation, Code Review for a frozen L1 spec) is already asserted by `tests/skills/test-aai-ceremony-levels.sh` `test_014_fixture_chain_lightweight`. RED pre-change. | sed:s/Validation still re-runs the tests on the PR head/Validation may skip the tests on the PR head/ in .aai/SKILL_PR.prompt.md drops the evidence bar | green |
| TEST-6697 | Spec-AC-08 | integration | tests/skills/test-aai-suite-isolation.sh | `bash tests/skills/test-aai-suite-isolation.sh test_6697_run_ledger_binds_tested_tree`: real framework, real wrapper and real `lane-gate.mjs` in a scratch repository; clean run records HEAD's tree and the gate's `tested_tree=` line ends `ok`; a run with a modified tracked file records null. RED pre-change: the record has no tree field. | sed:s/if \(dirty.length > 0\) return/if (false) return/ in .aai/scripts/lane-gate.mjs binds a dirty tree | green |

Representative inputs and why they suffice: each predicate has one failing input at its nearest invalid side (two commits for one, one dirty tracked file, one protected path, exactly the limit of five paths, a record for another tree and a record with one failure). The tree comparison is exact string equality, so one wrong tree stands for all. Every error path converges on one fail-closed handler, so four distinct error sources cover it.

Residual risk: (1) A downstream project has no vendored writer of `docs/ai/tests/test-runs.jsonl` (the framework is not synced), so there the qualification answers `DOES-NOT-QUALIFY reason=tested_tree` and the ride keeps level 2, which is today's behavior; D3 and D4 still tell the reviewer why. Filed as a follow-up. (2) A hand-forged ledger line could qualify a commit; Validation still re-runs the tests on the PR head (Spec-AC-07) and one review runs, so the forged line saves ceremony but never a test run. (3) The prompt-driven half of D5 (an agent following SKILL_PR) is not executable; TEST-6696 pins the text and the dispatch chain test pins the level-1 routing.

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree; logs under `docs/ai/tdd/pr-fast-lane-existing-commit/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-lightweight-lane --skill aai-suite-isolation --skill aai-prompt-diet` passes.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/pr-fast-lane-existing-commit/`, one mutation record per Test Plan row, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.
