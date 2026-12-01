---
id: spec-watch-ci-pre-execution-block
type: spec
number: 328
status: done
frozen_sha256: 12401d0bfc4ef00ed943d503c17f6de94de76d2eed286e84e01f094ef5fa4aea
ceremony_level: 1
links:
  requirement: docs/issues/ISSUE-0133-watch-ci-pre-execution-block.md
  rfc: null
  pr: []
  commits: []
---

# Diagnose GitHub Actions billing blocks before job execution

SPEC-FROZEN: true

## Links
- Requirement: docs/issues/ISSUE-0133-watch-ci-pre-execution-block.md (GitHub issue 609)
- Shared current-head reader: .aai/scripts/lib/github-checks.mjs
- Diagnostic CLI: .aai/scripts/watch-ci.mjs
- Owning product doc: docs/product/release-command-finish.md
- Technology contract: docs/TECHNOLOGY.md
- Registry items closed by this scope: none.
- `fu-merge-preflight-checks-not-started` stays open: merge-cleanup preflight owns a separate refusal code and remedy; this scope changes only watcher diagnostics.
- `fu-platform-adapter-watch-ci` stays open: migrating the watcher to the platform adapter and supporting Azure is a separate provider surface.
- GitHub API evidence: https://docs.github.com/en/rest/checks/runs (list check-run annotations) and https://docs.github.com/en/rest/actions/workflow-jobs (get a job, including `head_sha`, `steps`, and `check_run_url`).

Ceremony justification: one existing diagnostic surface (`watch-ci`) gains terminal-failure detail through its existing current-head reader; the check buckets, exit codes, release and merge decisions stay the same. No protected L3 path is touched. One targeted native integration suite, registered in its existing shell selector, crosses the CLI, shared reader, and synthetic GitHub transport.

## Implementation strategy
- Strategy: direct
- Rationale: this is a bounded diagnostic addition with one existing test fixture and no new gate. Add focused behavioral regression tests and observe the new positive assertion fail against the pre-change watcher before repair; direct evidence requires focused green runs and the scoped diff, without a stored RED artifact or full TDD matrix. STATE has no intake-sourced strategy choice for this ref.

## Isolation and review
- Worktree recommendation: not_needed
- Worktree rationale: implementation is already assigned an isolated checkout and touches one reader, one CLI, one native test file, and one product document in sequence. Do not create another worktree for this scope.
- User decision: undecided
- Base ref: current isolated checkout base
- Worktree branch/path: existing `/private/tmp/aai-609.fdXLsd` checkout
- Inline review scope: `.aai/scripts/watch-ci.mjs`, `.aai/scripts/lib/github-checks.mjs`, `tests/skills/lib/current-head-ci.test.mjs`, `tests/skills/test-aai-current-head-ci.sh`, `docs/product/release-command-finish.md`, `docs/specs/SPEC-0328-spec-watch-ci-pre-execution-block.md` (or its numbering-only restamp).
- Code review required: true.

## Scope and evidence rule
Only an authenticated, current-head, selected terminal failed GitHub Actions check may be called a pre-execution billing block. A check-run annotation `message` must contain the exact sentence, "The job was not started because recent account payments have failed or your spending limit needs to be increased." The corresponding workflow job must corroborate that no steps ran. The job's `head_sha` and `check_run_url` must bind to the selected head and check-run id; accept only the GitHub Actions app identity. Read annotations only as an opt-in enrichment after the selected set is terminal and contains a failure; request job detail only for an exact matching annotation. Keep the existing before/after PR-head bracket around those reads. Cap each optional request at 10 seconds and do not retry it; timeout follows the ordinary failure fallback. An incomplete, unavailable, malformed, contradictory, or merely suggestive enrichment yields the ordinary failed-check diagnostic for that check. A PR head change still degrades through the shared reader's current-head refusal.

Do not change check buckets or settlement: a confirmed blocked check remains `fail`, watcher exit remains 5, and ordinary failures in the same settled set remain visible by name. A confirmed block tells the operator to resolve account billing or the Actions spending limit before rerunning jobs; it must not suggest blind same-head retry. Passing/pending paths and release's default `readCurrentChecks` call make no annotation/job-detail requests. Do not modify merge/release policy or prompt corpus.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable |
|-------------|---------|--------------|------------|
| Intake AC-001 | Spec-AC-01 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-current-head-ci.sh test_609` | Confirmed current-head failed Actions job prints a separate billing/spending-limit pre-execution diagnostic naming its check and remedy; watcher exits 5. |
| Intake AC-002 | Spec-AC-02 | Same focused command | Mixed settled checks retain each ordinary failed name and the confirmed blocked name; incomplete, unavailable or noncorroborating evidence reports ordinary failure for the affected check, with exit 5. |
| Intake AC-002 | Spec-AC-03 | Same focused command | Head movement during enrichment produces degraded exit 3, not a confirmed billing diagnosis; unselected/older/foreign check evidence cannot classify the selected check. |
| Intake constraints | Spec-AC-04 | Same focused command | Passing and pending watcher polls and release's ordinary current-head read make zero annotations/job-detail requests; release buckets and watcher exit codes remain unchanged. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a selected failed current-head GitHub Actions check has the explicit billing annotation and a same-head, same-check job with zero steps, the watcher SHALL name the check as blocked before execution, state the billing remedy, and exit 5. | done | docs/ai/reports/VALIDATION-20261201T183737Z-watch-ci-pre-execution-block.md | — | TEST-6091 |
| Spec-AC-02 | WHEN settled checks mix confirmed blocks with ordinary failures, or enrichment is absent or inconclusive, the watcher SHALL keep every failed check visible and classify only the proven block. | done | docs/ai/reports/VALIDATION-20261201T183737Z-watch-ci-pre-execution-block.md | — | TEST-6092 |
| Spec-AC-03 | WHEN the PR head changes or evidence belongs to another check or provider, the watcher SHALL refuse the changed head or retain an ordinary failure, never claim a current-head billing block. | done | docs/ai/reports/VALIDATION-20261201T183737Z-watch-ci-pre-execution-block.md | — | TEST-6093 |
| Spec-AC-04 | WHEN no selected terminal failure needs classification or release reads checks, enrichment SHALL make zero annotation/job-detail requests and SHALL leave existing check buckets and settlement unchanged. | done | docs/ai/reports/VALIDATION-20261201T183737Z-watch-ci-pre-execution-block.md | — | TEST-6094 |

## Implementation plan
- Extend `readCurrentChecks` with an opt-in, terminal-failure-only diagnostic field on selected checks. Keep default release callers unaffected and the enrichment inside its PR-head identity bracket. Read complete annotation pages for the explicit GitHub billing sentence first. Only then request job metadata for the selected Actions check and validate head/check identity and `steps: []`. On any enrichment uncertainty, omit the field rather than fail or relabel the check.
- Have `watch-ci` request the enrichment and render confirmed blocked names separately from ordinary failed names at settled failure. Fetch job detail only after a selected check's annotation contains the explicit phrase. Keep exit 5. Tell the operator to repair billing or raise the spending limit before rerunning. Preserve existing pending, all-skipped, cancel, and degraded behaviors.
- Extend the existing synthetic `gh` transport in `tests/skills/lib/current-head-ci.test.mjs` with job and annotation responses and exact request logging. Register one `test_609` selector in `tests/skills/test-aai-current-head-ci.sh` and its `ALL_TESTS` list so hosted CI executes the new tests. Test through the real watcher CLI and release reader. Update only the owning product document with the operator-facing interpretation.

## Test Plan

Each row executes `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-current-head-ci.sh test_609` from the repository root. The shell selector runs the four `TEST-609*` native tests and is registered in `ALL_TESTS`. Tests use synthetic transport fixtures without credentials or a real billing block. Direct strategy: first observe the positive assertion fail on the pre-change watcher; record that exit and reason in the implementation handoff, then require the same focused command green after the change.

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
|---------|---------|------|----------------------|-------------|--------|
| TEST-6091 | Spec-AC-01 | integration | tests/skills/lib/current-head-ci.test.mjs | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-current-head-ci.sh test_609`; exact annotation, bound zero-step job, named block and remedy, exit 5. | green |
| TEST-6092 | Spec-AC-02 | integration | tests/skills/lib/current-head-ci.test.mjs | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-current-head-ci.sh test_609`; mixed confirmed and ordinary failures, missing/403/malformed annotations, job with executed step, and absent or altered phrase all retain failure names and exit 5. | green |
| TEST-6093 | Spec-AC-03 | integration | tests/skills/lib/current-head-ci.test.mjs | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-current-head-ci.sh test_609`; moving head returns 3 and wrong check id, head, app or stale selected observation cannot yield billing classification. | green |
| TEST-6094 | Spec-AC-04 | integration | tests/skills/lib/current-head-ci.test.mjs | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-current-head-ci.sh test_609`; passing/pending watcher and release read assert zero enrichment requests and preserve release buckets and watcher exits. | green |

## Verification
- RED observation: run the focused command after adding the positive fixture assertion but before source changes. The test must reach the watcher and fail because no billing diagnostic appears; a fixture or transport error is not behavioral RED. Record command, exit, and failing assertion in the implementation handoff. No stored RED artifact is required by direct strategy.
- GREEN: rerun the same focused command. Exit 0 means all four named tests passed; read their output and request logs. Run the existing shell suite once with `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-current-head-ci.sh` to catch shared-reader and selector regression. Scope validation to these commands plus a targeted CLI probe; do not infer a live GitHub billing incident was exercised.
- Evidence: focused and suite command outputs with exit codes, the scoped diff, and an independent Validation report citing Spec-AC and TEST IDs. The test harness's exact transport-call log proves the lazy read and identity seams.

## Evidence contract
Direct strategy requires focused regression green output and exit, the existing current-head suite green output and exit, and the scoped diff. Validation records the exact commands, outputs and verdict in one `aai-outcome-v1` report. The synthetic transport crosses selected check identity, job/annotation responses, watcher diagnostic, and release's default reader; no live billing account or remote merge is claimed.
