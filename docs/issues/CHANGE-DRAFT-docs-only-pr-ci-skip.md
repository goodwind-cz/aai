---
id: docs-only-pr-ci-skip
type: change
capability: ci-test-impact-selection
number: null
status: draft
links:
  pr: []
  commits: []
---

# A documentation-only pull request skips the release dry-run and the self-hosting smoke

## Summary

- A pull request whose diff is documentation only waits about 20 minutes on two CI jobs that documentation cannot break: `release-dry-run` (about 16 minutes) and `self-hosting-smoke` (about 6 minutes). This change skips both jobs for such a pull request, and the required aggregate job accepts the skip.

## Motivation / Business Value

- Docs PR #658 changed only `docs/issues/CHANGE-0290-aai-attribution-footer.md`, `docs/INDEX.md`, `docs/ai/overview.html` and `docs/ai/overview-data.json`. The selector chose `mode=selected` with the core suites only (2m20s), but the required check still waited for `self-hosting-smoke` (6m2s) and `release-dry-run` (about 16 minutes).
- Intake submissions, close ceremonies of docs, and analysis PRs are frequent. Each one holds a runner for about 22 extra minutes and delays the owner's merge.

## Scope

- In scope:
  - A docs-only decision in `.aai/scripts/select-suites.mjs`, computed from the same suite map, glob matcher, protected-L3 list and diff seam the selector already uses.
  - A `docs_only_globs:` list in `tests/skills/suite-map.yaml` that names the documentation-only paths.
  - A `docs_only` output of the `select` job in `.github/workflows/skill-suite.yml`, with one printed decision line.
  - The `if:` of `release-dry-run` and `self-hosting-smoke`, and the aggregate `gate` job's handling of a skipped job.
  - Tests in the existing homes (`tests/skills/test-aai-suite-select.sh` and the gate-executing tests).
- Out of scope:
  - `native-worktree-seed` (1m23s on PR #658, shorter than the selected suite job, so it does not delay the gate).
  - Any change to how suites are selected (`mode`, `suites`, shards, body reuse, carry forward).
  - Push-to-main, nightly, workflow_dispatch and `ci-full` behaviour.

## Affected Area

- `.aai/scripts/select-suites.mjs`, `tests/skills/suite-map.yaml`, `.github/workflows/skill-suite.yml`, `docs/product/ci-test-impact-selection.md`, and the tests that pin the workflow.

## Desired Behavior (To-Be)

- Documentation-only means every changed path matches `docs_only_globs` and no changed path is in `protected_paths_l3`. The list holds intake docs (`docs/issues/**`), specs (`docs/specs/**`), RFCs (`docs/rfc/**`), decisions (`docs/decisions/**`), analyses (`docs/analysis/**`), product docs (`docs/product/**`), the generated pages (`docs/INDEX.md`, `docs/ai/overview.html`, `docs/ai/overview-data.json`, `docs/ai/factory-report.html`, `docs/ai/factory-report-data.json`, `docs/SKILL_CATALOG.html`, `docs/skill-catalog-data.json`) and the append-only telemetry ledgers (`docs/ai/EVENTS.jsonl`, `docs/ai/METRICS.jsonl`, `docs/ai/decisions.jsonl`, `docs/ai/tests/test-runs.jsonl`).
- Any other path keeps both jobs running. This includes `CHANGELOG.md`, `.aai/**`, `.github/**`, `tests/**`, `scripts/**`, root configuration, and every tracked changelog reader the release dry-run discovers (all of them live under `tests/`).
- The decision fails closed: an unreadable map, a missing list, an empty diff, a git failure, or any other selector error gives `docs_only=false`, and both jobs run.
- Push-to-main, nightly, workflow_dispatch and a pull request labelled `ci-full` give `docs_only=false`.
- The `select` job prints one line `docs_only=<true|false> reason=<...>` and exposes `docs_only` as a job output.
- The aggregate `gate` job requires both jobs to succeed when `docs_only` is not `true`, and requires both jobs to be skipped when it is `true`.

## Acceptance Criteria

- AC-001: For a docs-only path list (intake, spec, RFC, decision, analysis, product doc, generated page, telemetry ledger), `select-suites.mjs --docs-only` prints exactly `DOCS_ONLY true reason=all-docs paths=<n>` and exits 0.
- AC-002: A list that adds `CHANGELOG.md`, a path under `.aai/`, `.github/`, `tests/` or `scripts/`, a root file, or a protected-L3 path under `docs/` prints `DOCS_ONLY false` with a reason that names the first such path.
- AC-003: Every selector error (unreadable or malformed map, no `docs_only_globs`, unreadable `--files-from`, bad `--base-ref`, empty diff) prints `DOCS_ONLY false reason=<...>` and exits 0.
- AC-004: No tracked changelog reader or reader owner that `release-dry-run.mjs` discovers matches `docs_only_globs` in the real repository.
- AC-005: The workflow `select` job exposes `docs_only`, prints the decision line, and sets `docs_only=false` on non-PR events, with the `ci-full` label, and whenever the selector output is not exactly one `DOCS_ONLY true` line.
- AC-006: `release-dry-run` and `self-hosting-smoke` carry `needs.select.outputs.docs_only != 'true'` in their `if:`. The aggregate gate passes when `docs_only=true` and both jobs are skipped, and fails when `docs_only` is not `true` and either job is skipped or failed, or when `docs_only=true` and either job ran.

## Verification

- Command(s) and expected results:
  - `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-suite-select --skill aai-ci-carry-forward --skill aai-release-first --skill aai-hygiene-pack` passes, and the new cases were RED before the change.
  - On the change's own pull request (not docs-only), the `select` job log prints `docs_only=false reason=...` and both jobs run.

## Constraints / Risks

- The release dry-run runs only on pull requests. A documentation change that breaks it is then caught by the next non-documentation pull request, not by the one that caused it. The risk is low because every reader the dry-run executes lives under `tests/`, and AC-004 pins that.
- `protected_paths_l3` is not edited. `.github/workflows/skill-suite.yml` is not an L3 path.
- `tests/skills/test-aai-ci-carry-forward.sh` TEST-1726 pins the non-PR and `ci-full` branches of the `select` step against a base commit, so the decision goes into a new step and leaves that step unchanged.
- Secrets preflight: not applicable (no secret referenced).

## Notes

- Project rule: `.aai/scripts/select-suites.mjs` header: "FAIL-OPEN by design ... any script-internal error ... degrades to FULL_RUN". The docs-only decision follows the same rule: on doubt it never narrows coverage, so it answers `false`.
- Project rule: `.github/workflows/skill-suite.yml` lines 30-33: `mode=full` on push-to-main, nightly, workflow_dispatch and the `ci-full` label; the selector is consulted only on `pull_request`.
- Source: owner request of 2026-12-10, measured on docs PR #658 (run 48553905287).
- Implementation mode: TDD (autopilot default for a multi-surface CI change).
- Human intake time: null (autopilot default).
