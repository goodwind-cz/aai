---
id: state-suite-ci-baseline
type: issue
number: 166
status: done
user_visible: false
links:
  rfc: smaller-node-core-and-faster-feedback
  pr:
    - TBD
  commits: []
---

# Measure a completed aai-state suite in CI

## Summary

GitHub's green full suite can report `aai-state` as skipped. In the RFC-0017 nightly reference and PR #755 it exited 42. A paired run on main `06acd6a3` reproduced this with no `docs/ai/STATE.yaml`; with the canonical template initialized in the isolated checkout the suite completed normally. The `suite-weights.tsv` entry remains an unsampled fallback.

## Type

- Bug in CI test coverage and baseline measurement.

## Impact

The historical skip cannot support a suite timing or show that the guarded state cases reached completion. The issue leaves phase 0 of RFC-0017 without a successful hosted measurement for this suite.

## Current and expected behavior

The framework should initialize a missing canonical `STATE.yaml` in the disposable checkout used by `aai-state`. A state already seeded from the caller is preserved. The change applies to selected and full framework runs through their common execution path. The source checkout and other suite checkouts retain their existing files. The hosted baseline records the actual suite result, duration, runner, and commit. A skipped run contributes no success timing.

## Reproduction and verification

- Run the framework with `--skill aai-state` from a checkout without local state; inspect its named suite result and exit code. Repeat after the change and require an isolated `PASS`.
- Run a fixture with the state suite and a neighboring suite. Verify initialization is limited to the intended checkout.
- On hosted CI, record the suite's `PASS` line and elapsed time with the run URL. Reconcile RFC-0017 phase 0 with that evidence.

## Confirmed Scope
Confirmed by: user in chat, 2026-12-20

### Will do
- Initialize missing state for `aai-state` in its disposable test checkout and verify isolation with a regression test.
- Record a completed hosted CI baseline and reconcile phase 0 of RFC-0017 with the observed result.

### Won't do
- Changes to production state behavior, pricing, unrelated test suites, or the rest of the RFC rollout.

### Behaviour changes
- Fresh isolated framework runs can execute the state guard cases without requiring a developer's saved state.
- The baseline will distinguish `PASS` from `SKIP` and keep any timing claim tied to its run.
