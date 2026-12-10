---
id: tripwire-rc-and-test008-base
type: issue
number: null
status: draft
links:
  pr: []
  commits: []
---

# The test wrapper prints a tripwire FAIL at exit 0, and spec-amend TEST-008 compares against a moving origin/main

## Summary

The validator of the nested-wait ride (PR #651, ISSUE-0146) found two test-infrastructure defects on 2026-12-10. Both are filed as follow-ups in the registry with this intake:

1. `fu-tripwire-fail-with-rc0`: `.aai/scripts/aai-run-tests.sh` prints `AAI-TRIPWIRE FAIL:` and then exits 0.
2. `fu-spec-amend-test008-moving-base`: the live arm of TEST-008 in `tests/skills/test-aai-spec-amend.sh` compares the branch's ledger against the moving `origin/main`. A sweep fails when main moves while it runs.

## Type

- bug

## Impact

- Defect 1: a reader of a sweep log, human or agent, sees `AAI-TRIPWIRE FAIL` next to exit 0 and cannot tell which one to believe. Grepping a log for `TRIPWIRE FAIL` is no evidence of a failed run. The validator of PR #651 had to work out by hand that the run was green. Severity: P2. It costs every validation round in a fresh worktree a manual check.
- Defect 2: a validation sweep goes red on TEST-008 for reasons unrelated to the branch. The validator of PR #651 had to pin `AAI_SPEC_AMEND_BASE_REF` by hand. Severity: P2. It is a false red, and every merge to main can trigger it, because every merge appends to `docs/ai/decisions.jsonl`.

## Current Behavior

- Defect 1, reproduced 2026-12-10 in a fresh worktree on `5785b2b7`:
  `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-constitution`
  prints `Passed: 1 (100%)` and then
  `AAI-TRIPWIRE FAIL: the wrapped command [bash tests/skills/test-framework.sh --skill aai-constitution] changed the shipping repository.`
  `AAI-TRIPWIRE   now:  M docs/ai/tests/test-runs.jsonl`
  `AAI-TRIPWIRE   A suite must run against a fixture, never against PROJECT_ROOT.`
  The exit code is 0.
- Cause of defect 1: the exit code is not lost in a pipeline, a subshell or an early-closing reader. The wrapper's tripwire is report-only by design (SPEC-0137 D2, `.aai/scripts/aai-run-tests.sh` lines 174-183). The framework's own end-of-run append to the tracked `docs/ai/tests/test-runs.jsonl` dirties the tree on every first run in a clean checkout (SPEC-0137 fact 3). That report-only path still prints through `aai_tripwire_report` in `.aai/scripts/lib/repo-tripwire.sh`, which always writes the verb `FAIL`. The framework's real tripwire failures (`tests/skills/test-framework.sh`, `tripwire)` case) do exit 1. So two contracts share one marker: the framework's FAIL is non-zero, and the wrapper's report-only FAIL is zero.
- Defect 2: `tests/skills/test-aai-spec-amend.sh` resolves `BASE_REF` to the symbolic name `origin/main` (lines 114-123). TEST-008 then reads `git show "$BASE_REF:docs/ai/decisions.jsonl"` when the test runs. Linked worktrees share refs, so any `git fetch` in any checkout during the sweep moves that ref. Every merge appends to `docs/ai/decisions.jsonl`, so a branch cut before the merge is now SHORTER than the base. Measured: a branch ledger cut at `f184988b` plus one appended line gives `SHORTER by 992` against the current `origin/main`, and `PREFIX-OK` against the merge-base. The same false red fires without any mid-run move whenever the branch is behind main.

## Expected Behavior

- Defect 1: a tripwire line that says FAIL appears only when the run exits non-zero. The wrapper's documented report-only path stays report-only (its exit code stays the wrapped command's own, per SPEC-0137 D2 and SPEC-0159 D5). It prints a distinct WARN-class marker, so it can never be read as a failure. The opt-in ad-hoc teeth (`AAI_SHIPPING_WRITE_FATAL=1`, exit 12) are a real failure and keep the FAIL marker. The framework's FAIL block and its known-offender WARNING ratchet (SPEC-0137) are unchanged.
- Defect 2: TEST-008's live arm compares against a base fixed once at suite start: the merge-base of `HEAD` and the base ref, resolved to an immutable commit. A later move of `origin/main` cannot change the verdict. The arm still catches a rewrite of a ledger line that existed at the base, so an unrecorded rewrite or amendment still fails.

## Steps to Reproduce

1. Defect 1: in a clean worktree, run `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-constitution; echo rc=$?`. Observe `AAI-TRIPWIRE FAIL` and `rc=0`.
2. Defect 2: on a branch behind `origin/main`, or while another checkout fetches a merge to main, run `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-spec-amend.sh`. Observe `TEST-008: the live ledger is not a pure append over origin/main — SHORTER by <n>`.

## Verification

- A new test arm runs the wrapper in a throwaway repository with a command that dirties a tracked file and exits 0. It asserts exit 0, no `AAI-TRIPWIRE FAIL` line, and the distinct report-only marker naming the path. With `AAI_SHIPPING_WRITE_FATAL=1` on an ad-hoc command it asserts exit 12 and the FAIL marker.
- A new spec-amend arm builds a fixture repository whose base ref moves after the base is resolved. It asserts that the resolved base stays fixed and the prefix verdict stays PREFIX-OK. A rewrite of a base line is still reported as DIVERGES.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh` with the selected suites plus CORE passes. One full sweep with `AAI_TEST_TIMEOUT=3600` runs before close.

## Constraints / Risks

- `aai-run-tests.ps1` has no tripwire of its own. It delegates to `aai-run-tests.sh` (WSL or Git Bash) and propagates its exit code, so it gets the fix by delegation. Parity is checked, and no change is expected there.
- SPEC-0137 Spec-AC-02 (done) wrote the wrapper's block as `AAI-TRIPWIRE FAIL:`, and SPEC-0159 Spec-AC-03 (done) pinned the suite and framework wrapper blocks byte-identical. This fix changes the verb on the wrapper's report-only path, which supersedes that wording. Existing tests that pin the old wording are updated in the same change. The supersession is disclosed in the spec, and the owner signs it on merge.
- No `protected_paths_l3` path is expected to change.
- Secrets preflight: not applicable (no secret referenced).

## Notes

- Project rules: SPEC-0137 D2 (the framework fails the run; the wrapper reports) and fact 3; SPEC-0159 D3/D5 (kind-correct report, opt-in teeth exit 12). The `AAI-TRIPWIRE WARNING:` marker is already the framework's ratchet marker (`tests/skills/test-framework.sh` line 1646).
- Assumption: making the wrapper exit non-zero on suite or framework dirt would reopen a decision SPEC-0137 D2 rejected. The canon keeps the wrapper report-only, so the fix makes its marker honest instead.
- Human intake time: null (autopilot default).
