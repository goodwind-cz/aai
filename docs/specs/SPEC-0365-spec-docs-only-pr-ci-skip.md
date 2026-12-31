---
id: spec-docs-only-pr-ci-skip
type: spec
number: 365
status: done
frozen_sha256: 328a53bb24414f74e74e7cdcb51155711a1e1dbcb7362b564313dff7ebdbc54b
mutation_gate: v1
ceremony_level: 2
links:
  requirement: docs-only-pr-ci-skip
  intake: docs/issues/CHANGE-0293-docs-only-pr-ci-skip.md
  rfc: null
  pr: []
  commits: []
---

# A documentation-only pull request skips the release dry-run and the self-hosting smoke, and the gate accepts the skip

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0293-docs-only-pr-ci-skip.md` (measured on docs PR #658, run 48553905287).
- Code: `.aai/scripts/select-suites.mjs` (`parseSuiteMap`, `loadContext`, `matchesGlob`, the diff seam), `tests/skills/suite-map.yaml`, `.github/workflows/skill-suite.yml` (jobs `select`, `release-dry-run`, `self-hosting-smoke`, `gate`).
- Reader discovery: `.aai/scripts/release-dry-run.mjs` `discover()` (every tracked changelog reader and helper owner lives under `tests/`).
- Pins that read the changed jobs: `tests/skills/test-aai-hygiene-pack.sh` `node22_compat_findings` (exact smoke `if:` line), `tests/skills/lib/release-first.test.mjs` TEST-006 (every gate expression must have a value), `tests/skills/test-aai-ci-carry-forward.sh` TEST-1726 (the non-PR and `ci-full` branches of the `select` step stay byte-identical to a base commit), `tests/skills/lib/ci-body-recheck.test.mjs` TEST-005.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds no open item on docs-only CI scheduling.

## Implementation strategy

- Strategy: tdd
- Rationale: the decision is a pure function of a path list plus a workflow table that the suites already execute as bash. Each new test is written first and observed failing on the pre-change tree.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/docs-only-pr-ci-skip` on branch `fix/docs-only-pr-ci-skip`.
- User decision: undecided
- Base ref: main
- Inline review scope: `.aai/scripts/select-suites.mjs`, `tests/skills/suite-map.yaml`, `.github/workflows/skill-suite.yml`, `tests/skills/test-aai-suite-select.sh`, `tests/skills/test-aai-hygiene-pack.sh`, `tests/skills/lib/release-first.test.mjs`, `tests/fixtures/select-suites/pr-658.txt`, `docs/product/ci-test-impact-selection.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (the list). `tests/skills/suite-map.yaml` gains a top-level `docs_only_globs:` list, parsed by `parseSuiteMap` like `inert_globs:`. An absent list is empty. Entries: `docs/issues/**`, `docs/specs/**`, `docs/rfc/**`, `docs/decisions/**`, `docs/analysis/**`, `docs/product/**`, `docs/INDEX.md`, `docs/ai/overview.html`, `docs/ai/overview-data.json`, `docs/ai/factory-report.html`, `docs/ai/factory-report-data.json`, `docs/SKILL_CATALOG.html`, `docs/skill-catalog-data.json`, `docs/ai/EVENTS.jsonl`, `docs/ai/METRICS.jsonl`, `docs/ai/decisions.jsonl`, `docs/ai/tests/test-runs.jsonl`. `CHANGELOG.md` is deliberately absent.

D2 (the decision). `select-suites.mjs --docs-only` (with `--base-ref <ref>` or `--files-from <path>`) prints exactly one line and exits 0:
- `DOCS_ONLY true reason=all-docs paths=<n>` when the changed list is non-empty, no path is in `protected_paths_l3`, and every path matches a `docs_only_globs` entry;
- otherwise `DOCS_ONLY false reason=<r>` with `r` one of `protected-l3 path=<p>`, `not-docs path=<p>` (the first such path in diff order), `empty-diff`, `no-docs-only-globs`, `internal-error path=<detail>`.
It reuses `loadContext` (map parse, core and companion validation, the live `protected_paths_l3` read), `matchesGlob`, and the same `git diff --name-only --no-renames <base>...HEAD` seam. Every failure, including an uncaught exception, answers `false`. With no `--docs-only` flag every existing mode is byte-for-byte unchanged.

D3 (the workflow output). The `select` job gains a step `docs-only` after the `select` step (the `select` step itself is not edited, TEST-1726). It writes `docs_only=<true|false>` to `GITHUB_OUTPUT` and prints one line `docs_only=<true|false> reason=<...>`. It answers `false` on any event other than `pull_request`, when the PR carries the `ci-full` label, and whenever the selector's output is not exactly one line starting `DOCS_ONLY true ` with exit 0. Event name, label flag and base ref reach the script through `env:`, never inline. The job exposes `docs_only: ${{ steps.docs-only.outputs.docs_only }}`.

D4 (the jobs). `release-dry-run` gains `needs: select` and `if: github.event_name == 'pull_request' && needs.select.outputs.docs_only != 'true'`. `self-hosting-smoke` gets `if: needs.select.outputs.mode != 'body-reuse' && needs.select.outputs.docs_only != 'true'`. A missing output is the empty string, which is not `'true'`, so both jobs run.

D5 (the gate). The aggregate `gate` job prints `docs_only=<value>`. When `docs_only` is `true`: the event must be `pull_request`, and `release-dry-run` and `self-hosting-smoke` must both be `skipped`. Otherwise the existing requirements stand: on a pull request `release-dry-run` must succeed, and outside body reuse `self-hosting-smoke` must succeed. Every other line of the gate is unchanged.

D6 (docs). `docs/product/ci-test-impact-selection.md` and the workflow header comment describe the docs-only decision, its list, and the tradeoff: the release dry-run runs on pull requests only, so a documentation change that breaks it surfaces on the next non-documentation pull request.

D7 (release notes). The workflow is not vendored downstream (`aai-sync.mjs` ships only `.github/copilot-instructions.md`). The new selector flag has no downstream caller. The PR body carries a `no-notes:` line and `CHANGELOG.md` is not edited.

Out of scope: `native-worktree-seed` (1m23s on PR #658, shorter than the selected suite job), the other workflows (`docs-numbering.yml` runs 1m9s of document guards that docs can break, `ps1-quality.yml` and `ci-portable-docs.yml` are path-filtered, `close-gate.yml` and `release.yml` do not run on pull requests), and any change to `mode`, `suites`, shards, body reuse or carry forward.

Companion obligations: none. No `.aai/*.prompt.md` bytes and no new `.aai/**` file.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| AC-001 docs-only list answers true | Spec-AC-01 | `bash tests/skills/test-aai-suite-select.sh test_6590_docs_only_true` | Exit 0. A fixture map and the real map each answer `DOCS_ONLY true reason=all-docs paths=<n>` for docs-only lists, including the PR #658 manifest. RED pre-change. |
| AC-002 any other path answers false | Spec-AC-02 | `bash tests/skills/test-aai-suite-select.sh test_6591_docs_only_false_names_path` | Exit 0. CHANGELOG, `.aai`, `.github`, `tests`, `scripts`, root file and protected-L3 cases answer `false` naming the path. RED pre-change. |
| AC-003 selector errors fail closed | Spec-AC-03 | `bash tests/skills/test-aai-suite-select.sh test_6592_docs_only_errors_fail_closed` | Exit 0. Every error case answers exactly one `DOCS_ONLY false` line with exit 0; default mode output is unchanged. RED pre-change. |
| AC-004 no changelog reader is docs-only | Spec-AC-04 | `bash tests/skills/test-aai-suite-select.sh test_6593_no_reader_is_docs_only` | Exit 0. No path from `release-dry-run.mjs` `discover()` on the real repository matches the real `docs_only_globs`. RED pre-change (no list). |
| AC-005 the select job exposes a fail-closed decision | Spec-AC-05 | `bash tests/skills/test-aai-suite-select.sh test_6594_select_job_docs_only_step` | Exit 0. The real step script, run against the real selector in a git fixture and against a stub, prints the decision line and writes `true` only for a docs-only diff. RED pre-change. |
| AC-006 the jobs skip and the gate accepts only a consistent skip | Spec-AC-06 | `bash tests/skills/test-aai-suite-select.sh test_6595_jobs_and_gate_docs_only` | Exit 0. Both `if:` lines are pinned, and the real gate script passes and fails per the truth table. RED pre-change. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `select-suites.mjs --docs-only --files-from <list>` reads a non-empty list whose every path matches `docs_only_globs` and none is protected-L3 THEN it SHALL print exactly `DOCS_ONLY true reason=all-docs paths=<n>` and exit 0, for a fixture map and for the real map with `tests/fixtures/select-suites/pr-658.txt`. | done | docs/ai/reports/VALIDATION-20261210T150610Z-docs-only-pr-ci-skip.md, docs/ai/reports/VALIDATION-20261210T152242Z-docs-only-pr-ci-skip.md, docs/ai/tdd/docs-only-pr-ci-skip/red-6590.log, docs/ai/tdd/docs-only-pr-ci-skip/green-6590.log, docs/ai/tdd/spec-docs-only-pr-ci-skip/mutation-TEST-6590.txt | — | |
| Spec-AC-02 | WHEN the list adds `CHANGELOG.md`, `.aai/scripts/x.mjs`, `.github/workflows/skill-suite.yml`, `tests/skills/test-aai-x.sh`, `scripts/x.sh` or `package.json` THEN it SHALL print `DOCS_ONLY false reason=not-docs path=<that path>`, AND a docs path listed in `protected_paths_l3` SHALL print `DOCS_ONLY false reason=protected-l3 path=<that path>`. | done | docs/ai/reports/VALIDATION-20261210T150610Z-docs-only-pr-ci-skip.md, docs/ai/reports/VALIDATION-20261210T152242Z-docs-only-pr-ci-skip.md, docs/ai/tdd/docs-only-pr-ci-skip/red-6591.log, docs/ai/tdd/docs-only-pr-ci-skip/green-6591.log, docs/ai/tdd/spec-docs-only-pr-ci-skip/mutation-TEST-6591.txt | — | |
| Spec-AC-03 | WHEN the map is missing or malformed, has no `docs_only_globs`, `--files-from` is unreadable, `--base-ref` does not resolve, or the list is empty THEN `--docs-only` SHALL print exactly one line starting `DOCS_ONLY false reason=` and exit 0, AND the default mode output for the same list SHALL equal the pre-change output. | done | docs/ai/reports/VALIDATION-20261210T150610Z-docs-only-pr-ci-skip.md, docs/ai/reports/VALIDATION-20261210T152242Z-docs-only-pr-ci-skip.md, docs/ai/tdd/docs-only-pr-ci-skip/red-6592.log, docs/ai/tdd/docs-only-pr-ci-skip/green-6592.log, docs/ai/tdd/spec-docs-only-pr-ci-skip/mutation-TEST-6592.txt | — | |
| Spec-AC-04 | No reader or helper owner that `release-dry-run.mjs` `discover()` returns on the real repository SHALL match an entry of the real `docs_only_globs`, AND the real list SHALL be non-empty with every entry under `docs/`. | done | docs/ai/reports/VALIDATION-20261210T150610Z-docs-only-pr-ci-skip.md, docs/ai/reports/VALIDATION-20261210T152242Z-docs-only-pr-ci-skip.md, docs/ai/tdd/docs-only-pr-ci-skip/red-6593.log, docs/ai/tdd/docs-only-pr-ci-skip/green-6593.log, docs/ai/tdd/spec-docs-only-pr-ci-skip/mutation-TEST-6593.txt | — | |
| Spec-AC-05 | The `select` job SHALL expose output `docs_only` from step `docs-only`; the step script SHALL print one line starting `docs_only=` and write `docs_only=true` only when the event is `pull_request`, the `ci-full` label is absent, and the selector exits 0 with exactly one line starting `DOCS_ONLY true `; in a git fixture it SHALL write `true` for a docs-only commit and `false` for a commit that adds `CHANGELOG.md`. | done | docs/ai/reports/VALIDATION-20261210T150610Z-docs-only-pr-ci-skip.md, docs/ai/reports/VALIDATION-20261210T152242Z-docs-only-pr-ci-skip.md, docs/ai/tdd/docs-only-pr-ci-skip/red-6594.log, docs/ai/tdd/docs-only-pr-ci-skip/green-6594.log, docs/ai/tdd/spec-docs-only-pr-ci-skip/mutation-TEST-6594.txt | — | |
| Spec-AC-06 | `release-dry-run` SHALL carry `needs: select` and `if: github.event_name == 'pull_request' && needs.select.outputs.docs_only != 'true'`; `self-hosting-smoke` SHALL carry `if: needs.select.outputs.mode != 'body-reuse' && needs.select.outputs.docs_only != 'true'`; the gate script SHALL exit 0 for `docs_only=true` with both jobs skipped, and non-zero when `docs_only=true` and either job ran or the event is not `pull_request`, and when `docs_only` is `false` or empty and either job is skipped or failed. | done | docs/ai/reports/VALIDATION-20261210T150610Z-docs-only-pr-ci-skip.md, docs/ai/reports/VALIDATION-20261210T152242Z-docs-only-pr-ci-skip.md, docs/ai/tdd/docs-only-pr-ci-skip/red-6595.log, docs/ai/tdd/docs-only-pr-ci-skip/green-6595.log, docs/ai/tdd/spec-docs-only-pr-ci-skip/mutation-TEST-6595.txt | — | |

## Implementation plan

Add `docs_only_globs` parsing and the list (D1), the `--docs-only` mode with its own verdict helper and onError branch (D2), the `docs-only` step and output (D3), the two `if:` lines and `needs: select` (D4), the gate lines (D5), docs (D6). Update the existing exact pins that read the changed lines: the smoke `if:` line in `node22_compat_findings` and the gate values map in `release-first.test.mjs` TEST-006.

Test design: TEST-6590 to TEST-6593 call the real selector with `--files-from` over a scratch map (fixture cases) or the real repository root (real-map cases). TEST-6594 extracts the real `docs-only` step script from the workflow, substitutes nothing (all inputs arrive by `env:`), and runs it with bash in two settings: a scratch git repository holding copies of the real selector, its `lib/cli-pipe-guard.mjs`, the real `suite-map.yaml` and `docs-audit.yaml`, with `refs/remotes/origin/main` at the base commit; and a scratch directory with a stub selector that prints a configured output and exit code. TEST-6595 extracts the real gate script, substitutes each `${{ ... }}` expression from a value table, and runs it with bash.

Seams: the diff seam to the decision (TEST-6592 bad base ref, TEST-6594 real git); the selector's printed line to the workflow step's parse (TEST-6594); the step's output to the job `if:` and the gate (TEST-6595 executes the gate with the same output values); the reader discovery to the list (TEST-6593). The job-level `if:` is evaluated by GitHub Actions only; TEST-6595 pins its text, and the PR's own CI run is the live evidence that `docs_only=false` keeps both jobs running.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6590 | Spec-AC-01 | integration | tests/skills/test-aai-suite-select.sh | `bash tests/skills/test-aai-suite-select.sh test_6590_docs_only_true`: fixture map and real map answer true for docs-only lists, including the PR #658 manifest. RED pre-change: the flag is unknown and the default selection prints. | sed:s/docsVerdict\(true, 'all-docs'/docsVerdict(false, 'all-docs'/ in .aai/scripts/select-suites.mjs answers false for a docs-only list | green |
| TEST-6591 | Spec-AC-02 | integration | tests/skills/test-aai-suite-select.sh | `bash tests/skills/test-aai-suite-select.sh test_6591_docs_only_false_names_path`: each non-docs path and a protected-L3 docs path answer false naming the path. RED pre-change. | sed:s/return docsVerdict\(false, 'not-docs', p\);/continue;/ in .aai/scripts/select-suites.mjs lets a non-docs path through | green |
| TEST-6592 | Spec-AC-03 | integration | tests/skills/test-aai-suite-select.sh | `bash tests/skills/test-aai-suite-select.sh test_6592_docs_only_errors_fail_closed`: missing map, ghost core, no list, unreadable list, bad base ref, empty list each print one false line with exit 0; default output unchanged. RED pre-change. | sed:s/docsVerdict\(false, 'empty-diff'\)/docsVerdict(true, 'empty-diff')/ in .aai/scripts/select-suites.mjs answers true for an empty diff | green |
| TEST-6593 | Spec-AC-04 | inspection | tests/skills/test-aai-suite-select.sh | `bash tests/skills/test-aai-suite-select.sh test_6593_no_reader_is_docs_only`: `discover()` readers and owners against the real list. RED pre-change: the real map has no list. | sed:s/^  - docs\/analysis\/\*\*$/  - tests\/skills\/\*\*/m in tests/skills/suite-map.yaml puts every reader into the list | green |
| TEST-6594 | Spec-AC-05 | integration | tests/skills/test-aai-suite-select.sh | `bash tests/skills/test-aai-suite-select.sh test_6594_select_job_docs_only_step`: real step script over the real selector in a git fixture (docs-only commit true, CHANGELOG commit false) and over a stub (non-PR, ci-full, rc 1, two lines, false line, empty output all false). RED pre-change: no step. | sed:s/"\$rc" -eq 0 && /true && / in .github/workflows/skill-suite.yml trusts a true line from a failed selector | green |
| TEST-6595 | Spec-AC-06 | integration | tests/skills/test-aai-suite-select.sh | `bash tests/skills/test-aai-suite-select.sh test_6595_jobs_and_gate_docs_only`: the two `if:` lines and `needs: select`, and the gate truth table. RED pre-change. | sed:s/docs-only PR ran the release dry-run"; exit 1/docs-only PR ran the release dry-run"/ in .github/workflows/skill-suite.yml accepts a docs-only run that still ran the dry-run | green |

Material untested risk: GitHub's own evaluation of a job-level `if:` over a job output is not reproducible locally. TEST-6595 pins the text, and the PR's CI log is the live check for the `false` branch. The `true` branch is first observed live on the next docs-only pull request after merge.

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree. Logs go under `docs/ai/tdd/docs-only-pr-ci-skip/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-suite-select --skill aai-ci-carry-forward --skill aai-release-first --skill aai-hygiene-pack` passes (the carry-forward suite runs `ci-body-recheck.test.mjs`).
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- Live: the PR's `select` job log prints `docs_only=false reason=...`, and `release-dry-run` and `self-hosting-smoke` run.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/docs-only-pr-ci-skip/`, one mutation record per Test Plan row, one independent `VALIDATION-*.md` report, and one code review over the inline review scope that confirms every doubt answers `docs_only=false`.

## Amendment 2026-12-31 (ci-dry-run-shards, unsigned)

A documentation-only pull request now skips three jobs: `release-dry-run`,
`self-hosting-smoke` and `node-floor`, which holds the Node 22 tests that were part of the smoke.
Spec-AC-06 and D5 apply to all three: `node-floor` has the same `if:` line as the smoke, and the
gate requires `skipped` for a documentation-only run and `success` otherwise. Which pull request
counts as documentation only is unchanged.
