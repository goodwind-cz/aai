---
id: spec-live-update-windows-timeout
type: spec
number: 346
status: done
frozen_sha256: bebeaa49ed29cf595aeb4cd596552f28e00447964f994b0a9d0a3589d66c70e2
ceremony_level: 1
links:
  requirement: live-update-windows-timeout
  intake: docs/issues/ISSUE-0137-live-update-windows-timeout.md
  rfc: null
  pr: []
  commits: []
---

# Bound Windows live update receipt observation

SPEC-FROZEN: true

## Links
- Requirement: docs/issues/ISSUE-0137-live-update-windows-timeout.md
- Existing behavior: docs/specs/SPEC-0345-spec-live-update-catalog.md, Spec-AC-03 through Spec-AC-06
- Native Windows controlled failure: https://github.com/goodwind-cz/aai/actions/runs/47522087568/job/145680474341; original observer expired at 10,005 ms with the receipt running, and the same receipt reached `done`/0 at 16,704 ms (`/private/tmp/aai-windows-update-controlled-windows-red.log`)
- Technology contract: docs/TECHNOLOGY.md
- Registry items closed by this scope: none

Ceremony justification: one existing Node integration test file changes its observation deadline and fixture synchronization; no production code, schema, public behavior, or protected surface changes. Independent validation and code review remain required.

## Implementation strategy
- Strategy: direct
- Rationale: two main Windows failures and a controlled native Windows run show the 10-second receipt observation expiring while the updater is running; the same receipt completed successfully at 16,704 ms. A focused test harness correction with targeted regression runs is sufficient. There is no intake-sourced strategy choice in STATE.

## Isolation and review
- Worktree recommendation: not_needed
- Worktree rationale: this PR-bound task already has an isolated shipping worktree; the change is one test file. Controlled slow-fixture probes use one disposable scratch copy, never the shipping tree.
- User decision: undecided
- Base ref: main
- Worktree branch/path: existing /private/tmp/aai-windows-update-ship.BlYKu7
- Inline review scope: tests/skills/live-project-update.test.mjs and this spec against main.
- Code review required: true

## Scope
Change only `tests/skills/live-project-update.test.mjs`. Give TEST-003/004's terminal update receipt polling a 20,000 ms deadline, retaining the existing 10,000 ms default for every other receipt, server startup, and readiness check and the target scenario's 35,000 ms outer test timeout. Report the deadline and last observed receipt on timeout. In TEST-003/004, use the existing fixture `sync-gate` to hold the real updater while the first two HTTP starts race through `Promise.all`; assert the returned receipt is running, then release the gate in `finally` and assert one completed sync. Keep the existing source SHA, checkout, stale-input, auto-lock, linked-worktree, and canonical-checkout assertions. Do not permanently add slow fixture sleeps or change production code or unrelated panel-stop tests.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Healthy update terminal receipt under Windows startup variance | Spec-AC-01 | `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/live-project-update.test.mjs` and the native Windows dashboard step in `.github/workflows/skill-suite.yml` | TEST-003/004 reports pass; actual receipt is `done` with code 0 and pin equals checked upstream SHA. A controlled temporary 11,000 ms fixture delay reddens the original 10,000 ms observer and passes with the 20,000 ms observer. Timeout output names 20,000 ms and last receipt. |
| Serialized explicit HTTP starts and preserved refusal boundaries | Spec-AC-02 | The same platform-specific commands against `tests/skills/live-project-update.test.mjs` | While `sync-gate` holds the actual updater, the first two concurrent starts return HTTP 202 with one receipt ID; history shows `running`; after gate release, `sync-calls` has exactly one line. Existing forged/stale source, lock, linked and canonical refusals still pass. |

## Constitution deviations
None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a healthy real fixture update finishes after the former 10-second receipt budget, TEST-003/004 SHALL observe `done`, exit code 0 and the checked source SHA within a receipt-specific 20-second deadline and its unchanged 35-second outer bound; timeout diagnostics SHALL include the bound and last receipt. | done | TEST-001, `docs/ai/reports/VALIDATION-20261205T130611Z-live-update-windows-timeout.md` | — | Readiness polling retains its 10-second default. |
| Spec-AC-02 | WHEN two valid HTTP update starts race while the fixture sync is gated, TEST-003/004 SHALL observe one running receipt and then one terminal receipt with exactly one sync after release, retaining existing refusal assertions. | done | TEST-002, `docs/ai/reports/VALIDATION-20261205T130611Z-live-update-windows-timeout.md` | — | Release the gate in `finally`. |

## Implementation plan
Add an optional deadline argument to the existing `waitFor` helper and `done()` wrapper, then pass 20,000 ms only at TEST-003/004's call to `done()`. All other callers keep 10,000 ms. Include elapsed/deadline and last value in the failure message. In the first TEST-003/004 scenario, create `sync-gate` before the existing `Promise.all` pair, assert the pair and running receipt while gated, and release the gate in `finally` before awaiting `done()`. Avoid changing the timing of the first-click race or unrelated scenarios.

Seams: served HTTP start -> worker lease -> installed updater -> persistent history receipt -> test observer; source discovery SHA -> updater pin -> post-sync discovery; two HTTP starts -> one checkout-scoped lease -> one sync call. TEST-001 and TEST-002 cross those real boundaries without mocking the server, worker, updater, or SQLite history.

## Test Plan
Every row names an executable command. The baseline Windows failures and controlled 11,000 ms temporary fixture delay establish that the former deadline can fail; the delay is removed from the shipping test. The changed assertions must pass on the shipping test and in native Windows CI. No claim is made about a stuck updater beyond the finite 20-second receipt and 35-second outer test bounds.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-001 | Spec-AC-01 | integration | tests/skills/live-project-update.test.mjs | `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/live-project-update.test.mjs`; assert real TEST-003/004 terminal `done`, code 0, exact checked SHA, and finite 20,000 ms receipt bound. In one disposable scratch copy only, hold healthy fixture completion past 10 seconds using an 11,000 ms delay and compare old observer failing with new observer passing. Native Windows uses the dashboard step command in `.github/workflows/skill-suite.yml`. | — | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/live-project-update.test.mjs | `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/live-project-update.test.mjs`; assert simultaneous starts return one receipt while real sync gate is held, running receipt while gated, one completed sync after release, and retained source/refusal checks. Native Windows uses the dashboard step command in `.github/workflows/skill-suite.yml`. | — | green |

## Verification
- Run `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/live-project-update.test.mjs`: all existing cases pass, including TEST-003/004 and TEST-005/006. Record the command, exit, TEST IDs and tested diff in validation evidence.
- Run a controlled pre-change RED in the dispatched scratch copy: temporarily set fixture sync delay to 11,000 ms and use the original 10,000 ms receipt observer. Expected failure is `terminal update receipt` with latest row `running`, empty output and null code. Run the same delayed fixture with the 20,000 ms receipt observer: expected terminal `done`/0 before the 35-second outer bound. The shipping file contains no 11,000 ms sleep.
- Run the native Windows dashboard step in `.github/workflows/skill-suite.yml`: `& .aai/scripts/aai-run-tests.ps1 node --test tests/skills/live-project-control.test.mjs tests/skills/live-project-platform.test.mjs tests/skills/live-project-update.test.mjs`; inspect PR CI at the exact head SHA and record TEST-003/004 outcome. Normal native Windows CI plus the controlled delay comparison decide the Windows regression claim.
- Run `node .aai/scripts/spec-lint.mjs --path docs/specs/SPEC-0346-spec-live-update-windows-timeout.md`; expect exit 0. Independent Validation records one report and Code Review covers the scoped diff.
- PASS requires both TEST rows green and both Spec-AC rows done with evidence. A stuck updater still fails within the finite test deadlines.

## Evidence contract
Direct strategy requires targeted green test results and a scoped diff. The two original native Windows failures and the controlled scratch RED explain test sensitivity; no stored RED artifact is a freeze gate. Each record names ref ID, TEST and Spec-AC, command, exit, tested tree hash, and result. Native CI evidence must match the PR head SHA. Independent Validation provides the checked `aai-outcome-v1` report; Review records its verdict for the explicit test-file diff.
