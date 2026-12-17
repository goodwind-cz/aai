---
id: spec-release-cut-suite-split
type: spec
number: 359
status: done
frozen_sha256: 097097a0e91d671b207a39b699fd8d9e7639dcd0ac43d5b71d96706c86f8b3c2
ceremony_level: 1
links:
  requirement: release-cut-suite-split
  intake: docs/issues/ISSUE-0147-release-cut-suite-split.md
  rfc: null
  pr: []
  commits: []
---

# Split the release-cut suite so each release dry-run reader stays under its bound

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0147-release-cut-suite-split.md`
- Bound: `.aai/scripts/release-dry-run.mjs` (`DEFAULT_READER_TIMEOUT_SECONDS=900`, reader discovery in `discover()`), job `release-dry-run` in `.github/workflows/skill-suite.yml`.
- Prior art: `docs/specs/SPEC-0321-spec-release-dry-run-reader-timeout.md` (the earlier raise to 900 s), `docs/specs/SPEC-0281-spec-release-on-node.md`, `docs/specs/SPEC-0282-spec-release-publish-on-node.md`, `docs/specs/SPEC-0351-spec-azure-release-merge-subject.md`, `docs/specs/SPEC-0353-spec-release-promote-target.md`, `docs/specs/SPEC-0355-spec-promo-target-side-pin.md`.
- Technology contract: `docs/TECHNOLOGY.md` (Bash 3.2 compatible suites, Node stdlib only).
- Registry items closed by this scope: none (`node .aai/scripts/follow-ups.mjs list` holds no item on the release-cut suite runtime or the dry-run reader bound).

Ceremony justification: test infrastructure only. Cases move between two suite files with unchanged bodies and TEST ids; the wiring files that every new suite touches are updated. No production script, workflow, schema or `protected_paths_l3` path changes. Independent validation and code review stay required.

## Implementation strategy

- Strategy: direct
- Rationale: the change moves existing cases and adds two guard cases. The guards (TEST-6481, TEST-6482) are observed failing on the pre-change tree, where the second suite does not exist; the runtime claim (TEST-6480) is observed against the pre-change measurement of 584 s.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `fix/split-release-cut-suite` at `/Users/ales/Projects/aai-worktrees/split-release-cut-suite`.
- User decision: undecided
- Base ref: main
- Worktree branch/path: `fix/split-release-cut-suite` at `/Users/ales/Projects/aai-worktrees/split-release-cut-suite`.
- Inline review scope: `tests/skills/test-aai-release-cut.sh`, `tests/skills/test-aai-release-finish.sh`, `tests/skills/suite-map.yaml`, `tests/skills/suite-weights.tsv`, `tests/skills/lib/cd-subshell-leak-baseline.tsv`, `tests/skills/test-aai-hygiene-pack.sh`, `tests/skills/test-aai-suite-select.sh`, `docs/issues/ISSUE-0147-release-cut-suite-split.md`, `docs/specs/SPEC-0359-spec-release-cut-suite-split.md`, against main.
- Code review required: true

## Scope

D1 (split). `tests/skills/test-aai-release-cut.sh` keeps the cases of SPEC-0281 (TEST-3462..3478) and SPEC-0282 with its launcher follow-ups (TEST-3520..3538, TEST-4026..4028, TEST-4041, TEST-4164, TEST-4168). A new suite `tests/skills/test-aai-release-finish.sh` (suite name `aai-release-finish`) takes the release-finish cases: the Azure cases of SPEC-0351 and SPEC-0342 (TEST-5401..5405, TEST-5411..5417) and the promotion cases of SPEC-0353 and SPEC-0355 (TEST-6457, TEST-6459..6462). Each moved function keeps its name, TEST id and body byte for byte. The new suite carries only the preamble and helpers its cases use (logging, dependency check, fixture directory, `run_ar_tests`).

D2 (local measurement before the change, per case, in seconds). The kept cases sum to about 292 s and the moved cases to about 234 s; the whole suite ran 584 s. On hosted CI the whole suite reached the 900 s bound; the larger half is about 55 % of it.

D3 (old selectors keep working). Frozen specs name commands such as `bash tests/skills/test-aai-release-cut.sh test_6459_target_side_pin`. When `test-aai-release-cut.sh` is called with one argument that is not a function it defines, it runs `test-aai-release-finish.sh` with that same argument and returns its exit status. A name neither suite defines still fails.

D4 (wiring). `tests/skills/suite-map.yaml` gains an `aai-release-finish` row with the release-finish globs (`.aai/scripts/aai-release.mjs`, `.aai/scripts/aai-release.sh`, `.aai/scripts/aai-release.ps1`, `.aai/system/PROFILES.yaml` (the three inputs TEST-6457 reads; added after freeze on review finding NB-1), `.aai/scripts/release-finish.mjs`, `.aai/scripts/lib/platform-adapter.mjs`, `.aai/scripts/pr-platform.mjs`, `.aai/scripts/lib/release-submodule-pins.mjs`, `.aai/scripts/lib/release-promotion.mjs`, `.aai/scripts/lib/release-rollup.mjs`, `.aai/scripts/release-cut.mjs`, `.aai/SKILL_RELEASE.prompt.md`, `docs/product/release-command-finish.md`, `tests/skills/lib/aai-release.test.mjs`, both suite files, `tests/skills/suite-map.yaml`, `tests/skills/suite-weights.tsv`), and the `aai-release-cut` row lists the new suite file. `tests/skills/suite-weights.tsv` gains `aai-release-finish` as `fallback unsampled (new suite; no successful hosted observation)` at the measured maximum, as `auditWeights` requires; TEST-4037's fallback list names it. The hygiene-pack suite-row pin moves from 148 to 149. `tests/skills/lib/cd-subshell-leak-baseline.tsv` is re-recorded with `check-cd-subshell-leak.mjs --record`. No reader list changes. The release dry-run selects a reader by its text naming CHANGELOG. `test-aai-release-cut.sh` stays a reader. The new suite reads no CHANGELOG and names none, so it is not a reader; every node case it runs lives in `tests/skills/lib/aai-release.test.mjs`, which the dry-run already runs as a reader of its own (amended after freeze: the frozen text assumed the new suite would be discovered).

D5 (bound unchanged). `DEFAULT_READER_TIMEOUT_SECONDS` stays 900 and the workflow job is not edited.

Out of scope: speeding up individual cases (TEST-4027 and TEST-4041 each spend about 85 s in pwsh), the duplicated regression reruns of TEST-5417 and TEST-6461, and the frozen specs' Test Plan File path cells, which keep naming `tests/skills/test-aai-release-cut.sh` (D3 keeps their commands working; the relocation table below records where each moved id now lives).

Changelog: none; internal test infrastructure. The commit and PR body carry `no-notes: test infrastructure only; no shipped surface changes`.

Companion obligations: none. No `.aai/*.prompt.md` bytes and no new `.aai/**` file.

### Relocation table

| TEST ids | From | To |
|----------|------|----|
| TEST-5401..5405, TEST-5411..5417 | `tests/skills/test-aai-release-cut.sh` | `tests/skills/test-aai-release-finish.sh` |
| TEST-6457, TEST-6459..6462 | `tests/skills/test-aai-release-cut.sh` | `tests/skills/test-aai-release-finish.sh` |

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Expected behavior: each reader finishes well under the bound | Spec-AC-01 | `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-release-cut.sh` and the same for `tests/skills/test-aai-release-finish.sh`, each timed | Both exit 0; each wall time is at most 400 s locally (pre-change whole suite 584 s, RED). |
| Expected behavior: no case lost or duplicated | Spec-AC-02 | `bash tests/skills/test-aai-release-cut.sh test_6481_split_partition` | The two suites define disjoint test function sets whose union is the 55 pre-split names plus the two new guards; each suite's main calls each of its own functions exactly once; a moved name run through `test-aai-release-cut.sh` reaches the finish suite. RED pre-change: the finish suite is absent. |
| Constraint: the new suite is wired like the old one | Spec-AC-03 | `bash tests/skills/test-aai-release-finish.sh test_6482_finish_wiring`, plus `bash tests/skills/test-aai-hygiene-pack.sh test_090_suite_map_pin`, `bash tests/skills/test-aai-suite-select.sh` (whole suite: TEST-4037 and TEST-4039; TEST-4039 needs the suite's own setup, corrected after freeze), `bash tests/skills/test-aai-release-cut.sh test_3475_wiring`, `bash tests/skills/test-aai-release-cut.sh test_3533_wiring` | select-suites selects `aai-release-finish` for its globs; one positive weight row and its sample line; `release-dry-run.mjs --list` prints READER lines for `test-aai-release-cut.sh` and `tests/skills/lib/aai-release.test.mjs` and none for the new suite, whose text names no CHANGELOG; the nested-suite lint, the cd-subshell checker and the registration checker pass. RED pre-change: no `aai-release-finish` row. |
| Expected behavior: the CI job passes | Spec-AC-04 | `gh pr checks <pr>` and the log of job "release dry-run (complete tracked changelog readers)" | The job succeeds at the PR head; no reader logs `timeout`. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the suites run locally, each of `test-aai-release-cut.sh` and `test-aai-release-finish.sh` SHALL pass within 400 s. | done | TEST-6480, `docs/ai/reports/VALIDATION-20261210T034230Z-release-cut-suite-split.md` (cut 292 s, finish 234 s, rc 0), `docs/ai/reports/VALIDATION-20261210T032312Z-release-cut-suite-split.md` | — | Pre-change whole suite 584 s. |
| Spec-AC-02 | WHEN the split is complete, every pre-split case SHALL run exactly once across the two suites with its name and TEST id unchanged, and old selectors SHALL still reach moved cases. | done | TEST-6481, `docs/ai/reports/VALIDATION-20261210T032312Z-release-cut-suite-split.md` (55 cases, 0 lost, 0 duplicated, bodies byte-identical), `docs/ai/reports/VALIDATION-20261210T034230Z-release-cut-suite-split.md` | — | — |
| Spec-AC-03 | WHEN the new suite is added, it SHALL be wired into suite-map, weights, the hygiene pin, the cd-subshell baseline and the lints, and the release dry-run SHALL keep `test-aai-release-cut.sh` and `tests/skills/lib/aai-release.test.mjs` as readers. | done | TEST-6482, TEST-4037, TEST-4039, test_090, TEST-3475, TEST-3533, `docs/ai/reports/VALIDATION-20261210T034230Z-release-cut-suite-split.md`; full sweep test-20261210-025933 rc 0 | — | Review NB-1 remediated (3 globs). |
| Spec-AC-04 | WHEN CI runs on the PR, the release dry-run job SHALL pass with the 900 s bound unchanged. | done | TEST-6483: PR #652 head f941d416, job "release dry-run (complete tracked changelog readers)" pass in 16m42s (run 48466859837, job 148880965303), 0 `timeout` lines in its log; verified 2026-12-17 | — | Checked after merge from the PR head CI record. |

## Implementation plan

Copy the release-finish cases into the new suite with the minimal preamble, delete them from the old suite and its main, add the forwarding branch to the old suite's selector, add the two guard cases, then update the wiring files and re-record the cd-subshell baseline. Run the selected suites plus CORE, then time both suites.

Seams: suite file -> suite-map row -> select-suites (TEST-6482, TEST-3475, TEST-3533); suite file -> suite-weights -> auditWeights and the sharded bound (TEST-4037, TEST-4039); suite text -> release-dry-run `discover()` (TEST-6482); frozen spec selector -> forwarding branch -> moved case (TEST-6481).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6480 | Spec-AC-01 | performance | tests/skills/test-aai-release-finish.sh | Time `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-release-cut.sh` and the same for `tests/skills/test-aai-release-finish.sh`; both exit 0 within 400 s each. Pre-change the whole suite took 584 s. | — | pending |
| TEST-6481 | Spec-AC-02 | inspection | tests/skills/test-aai-release-cut.sh | `bash tests/skills/test-aai-release-cut.sh test_6481_split_partition`: disjoint function sets, the pinned union, one call per function in each main, and `bash tests/skills/test-aai-release-cut.sh test_6462_off_source_doc` exits 0 through the forward while an unknown name exits non-zero. | — | pending |
| TEST-6482 | Spec-AC-03 | inspection | tests/skills/test-aai-release-finish.sh | `bash tests/skills/test-aai-release-finish.sh test_6482_finish_wiring`: select-suites, the weight row and sample line, `release-dry-run.mjs --list` READER lines for `test-aai-release-cut.sh` and `tests/skills/lib/aai-release.test.mjs` and none for the new suite, nested-suite lint, cd-subshell checker and registration checker. | — | pending |
| TEST-6483 | Spec-AC-04 | e2e | tests/skills/test-aai-release-finish.sh | `gh pr checks <pr>` shows "release dry-run (complete tracked changelog readers)" passing at the PR head, and its log has no `timeout` line for any reader. | — | pending |

Material untested risk: hosted CI timing varies (the whole suite ranged 341-601 s on main and reached 900 s on PR runs). The larger half is about 55 % of the whole, so a repeat of the worst observed run lands near 500 s.

## Verification

- Run each Test Plan command and record exit codes and wall times in the validation report.
- Run `node .aai/scripts/spec-lint.mjs --path <this spec>`; expect exit 0.
- PASS requires TEST-6480..6482 green locally and TEST-6483 green on the PR head.

## Evidence contract

Direct strategy: targeted green runs on the scoped diff, the pre-change 584 s measurement as the RED reference for TEST-6480, and the pre-change absence of the finish suite as the RED for TEST-6481 and TEST-6482. Independent Validation writes one report; Code Review covers the scoped diff.
