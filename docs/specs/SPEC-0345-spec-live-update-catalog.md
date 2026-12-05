---
id: spec-live-update-catalog
type: spec
number: 345
status: done
frozen_sha256: d73e6a3ff15b45ee0deefe71dddaf25975e518ae81c2e7ec46afcfd40bf04df4
ceremony_level: 2
links:
  requirement: local-project-control-dashboard
  intake: docs/issues/CHANGE-0287-live-update-catalog.md
  rfc: null
  pr: []
  commits: []
---

# Check and run AAI updates from the Live skill catalog

SPEC-FROZEN: true

## Links

- Requirement: `docs/requirements/PRD-0002-local-project-control-dashboard.md` AC-010, AC-013, AC-014
- Intake: `docs/issues/CHANGE-0287-live-update-catalog.md` AC-001 through AC-003
- Technology contract: `docs/TECHNOLOGY.md`
- Registry items closed by this scope: none. Existing updater follow-ups concern its own CLI, PowerShell quoting and local source branch behavior; this catalog does not change those contracts.

## Implementation strategy

- Strategy: direct
- Rationale: The action joins existing drift and updater entry points to an existing catalog and receipt store. Targeted integration tests exercise the real subprocess and HTTP boundaries; the current audit suite supplies regression coverage. Observe each new assertion fail against the pre-change tree before accepting its green run, with the RED exit and cause in the test run log; direct strategy does not require stored RED artifacts.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: This scope is already in a fresh isolated independent Git checkout at `/private/tmp/aai-live-update-ship.R87hdh`, with its own branch and no user changes. No second checkout is needed for review isolation.
- User decision: undecided
- Base ref: df04e64b
- Worktree branch/path: existing `/private/tmp/aai-live-update-ship.R87hdh`
- Inline review scope: `.aai/scripts/aai-update.mjs`, `.aai/scripts/lib/live-project-skills.mjs`, `.aai/scripts/lib/live-project-skill-worker.mjs`, `.aai/scripts/lib/live-project-routes.mjs`, `.aai/scripts/lib/live-project-panel.js`, `.aai/scripts/lib/live-control.css`, `tests/skills/live-project-control.test.mjs`, `tests/skills/live-project-update.test.mjs`, `tests/skills/test-aai-update-node.sh`, `tests/skills/test-aai-live-serve.sh`, `docs/USER_GUIDE.md`, `docs/product/live-agent-dashboard-served-locally.md`, and any new helper or suite registration needed for these paths.
- Code review required: true

## Scope

Expose an installed `aai-update` catalog action for the selected checkout. Discovery reads its installed AAI pin and invokes that checkout's installed `.aai/scripts/layer-drift.mjs --json` in a bounded subprocess. It is separate from `/data.json` and the normal board poll, cached for a finite interval, and read-only. Report `current`, `update_available`, or `unavailable` with an observed check time and known pin/upstream commits. A failed probe never presents `current` and never invokes the session hook's `update-check.mjs` or its auto mode.

Accept a single explicit operator click to run the selected checkout's installed `.aai/scripts/aai-update.mjs`. The server chooses all executable paths and flags. The only source offered is the same trusted project pin source checked for availability: a credential-free HTTPS canonical repository or a usable machine-local checkout path, as supported by the installed updater. A local `file:` URL stamped after sync resolves to the same usable local checkout for a read-only drift probe; convert a verified absolute local checkout path to a `file:` URL for apply so the updater clones it and does not switch the source checkout's branch. Do not accept a browser command, source URL, ref, force flag, or shell fragment. Bind the checked source, ref and upstream SHA to the action and reject a stale or changed discovery result before launch. Add an optional expected-source-SHA pre-sync guard to the canonical Node updater, leaving ordinary CLI calls unchanged, so a source that moves between revalidation and materialization refuses before sync. The runner must not silently update a different upstream than the one the operator saw. Run Git without terminal prompts. Canonical and linked checkout refusals remain authoritative in the updater, with a preflight in the catalog to keep the button unavailable and explain why.

Reuse the local skill receipt database with an explicit skill discriminator and a backwards-compatible migration. Keep the docs audit path read-only and its existing receipts readable. A durable, detached runner owns an update to completion independently of the panel process; killing or reloading the panel does not terminate an update. Persist started/finished times, terminal state, exit code, bounded output and reason. Detect a truly lost runner without treating a surviving updater child as completed, and distinguish failure from interruption. A held checkout skill lease prevents a concurrent audit and update; if the session hook auto-updater has a running lock, catalog update refuses or waits without a second sync. Do not replay an update automatically after restart. On success, invalidate discovery, display the new pin/revision, and identify when a panel restart is required. On failure or interruption, show the recorded diagnostic and a safe manual next step.

Show a compact indicator, version detail, action, eligibility reason and restart guidance in English and Czech. Existing catalog favorites and history remain usable. Document the update's effect, source and explicit checkpoint, and what to inspect or restart after success.

## Acceptance Criteria Mapping

- PRD AC-010 and intake AC-001 map to Spec-AC-01 and Spec-AC-02.
- PRD AC-010, AC-013 and intake AC-002 map to Spec-AC-03 and Spec-AC-04.
- PRD AC-010, AC-013 and intake AC-003 map to Spec-AC-05 and Spec-AC-06.
- PRD AC-014 and intake AC-001 through AC-003 map to Spec-AC-07.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | WHEN an eligible fixture pin is equal to, behind, or unreachable from its trusted source, the catalog SHALL show current, update available, or unavailable respectively, with observed check time and known commit values; a check starts zero syncs. | done | TEST-001, `docs/ai/reports/VALIDATION-20261205T020948Z-live-update-catalog.md` | — | — |
| Spec-AC-02 | WHEN the board is polled repeatedly, update discovery SHALL remain a separate cached, bounded read with no update-check auto mode, and an unavailable probe SHALL not block active board runs. | done | TEST-002, `docs/ai/reports/VALIDATION-20261205T020948Z-live-update-catalog.md` | — | — |
| Spec-AC-03 | WHEN the operator clicks Update AAI for a checked eligible checkout, the server SHALL invoke one installed Node updater against that checkout and exactly the checked trusted source/ref/SHA; stale, untrusted or browser-supplied execution inputs SHALL launch zero updates. | done | TEST-003, `docs/ai/reports/VALIDATION-20261205T020948Z-live-update-catalog.md` | — | — |
| Spec-AC-04 | WHEN a canonical, linked, or concurrently occupied checkout is selected, the action SHALL refuse with a reason and launch zero catalog updaters; a repeated valid start SHALL return the first receipt and launch one updater. | done | TEST-004, `docs/ai/reports/VALIDATION-20261205T020948Z-live-update-catalog.md` | — | — |
| Spec-AC-05 | WHEN a real fixture updater succeeds, fails, or loses its runner, skill history SHALL retain the correct terminal state, start/end time, exit code when observed, bounded output and reason after reload; an audit receipt SHALL remain readable. | done | TEST-005, `docs/ai/reports/VALIDATION-20261205T020948Z-live-update-catalog.md` | — | — |
| Spec-AC-06 | WHEN the panel exits during an update, the updater SHALL continue under durable ownership and yield one terminal receipt; no restart SHALL replay it, and success SHALL refresh the displayed pin and restart guidance. | done | TEST-006, `docs/ai/reports/VALIDATION-20261205T020948Z-live-update-catalog.md` | — | — |
| Spec-AC-07 | WHEN an operator opens the catalog in Czech or English, the update entry SHALL show localized state, known revision detail, eligibility reason, explicit action, history and next-step guidance; documentation SHALL describe source, checkpoint and restart. | done | TEST-007, `docs/ai/reports/VALIDATION-20261205T020948Z-live-update-catalog.md` | — | — |

## Implementation plan

- Extend installed skill classification and the typed route with a dedicated update discovery response. Keep the board poll independent. Spawn the installed drift script with a finite wall bound and response/output cap; cache per real checkout path and pin/source identity, including unavailable results.
- Resolve the project pin source on the server. Admit only credential-free HTTPS and a real local checkout, including a valid local `file:` URL from a previous sync. Keep source/ref/observed SHA together in a server-side snapshot and verify that binding at click time. For a local checkout, pass a clone-style `file:` URL to the installed Node updater; probe the resolved local path. Pass the snapshot SHA in a server-owned expected-source argument; the updater compares the materialized source HEAD before any sync. Use fixed argv and target cwd, without shell interpolation or `--force`, and disable terminal Git prompts. Existing CLI calls without the new argument retain their behavior.
- Expand the receipt schema and worker dispatch by skill. Migrate old SQLite schema additively. Use a checkout-scoped lease across audit and update lifetime, and check the existing auto-update running lock before starting. Keep the updater under a durable process owner separate from the panel; persist terminal outcome before releasing the lease. Reconcile only genuinely dead ownership, without killing a live updater.
- Render the update state and action in the existing catalog. Recheck after success and supply restart/inspection guidance. Add English and Czech text and user guide material.
- Seams: `layer-drift` JSON to route to browser; pin source and SHA to updater argv; route to runner and shared SQLite receipt; panel termination to durable child; update-check lock to catalog lease; docs audit receipts to migrated history; updater's post-sync pin to renewed availability. Tests below cross those real boundaries.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-001 | Spec-AC-01 | integration | `tests/skills/live-project-update.test.mjs` | Real fixture `layer-drift --json` from equal, behind and unreachable pin sources through discovery; assert three states, commits/time when known and zero sync calls. RED: absent route/entry on base. | — | green |
| TEST-002 | Spec-AC-02 | integration | `tests/skills/live-project-update.test.mjs` | Poll board while a fixture run is active and discovery is slow/offline; assert board latency remains bounded, cache avoids repeat probes, no `update-check` or sync call. RED: no separate cached check on base. | — | green |
| TEST-003 | Spec-AC-03 | integration | `tests/skills/live-project-update.test.mjs` | HTTP explicit click against a disposable vendored checkout and local upstream invokes the real installed Node updater; assert resulting pin equals checked SHA. Change upstream/pin between check and click and inject command/source/ref/force fields; assert zero launch. Move source after click but before materialization; assert updater refuses before sync. RED: no update launch or expected SHA guard on base. | — | green |
| TEST-004 | Spec-AC-04 | integration | `tests/skills/live-project-update.test.mjs` | Target canonical and linked fixtures and race two clicks; assert refusal/one receipt. Hold an audit lease and the existing auto-update running lock separately; assert zero overlapping syncs and reason. RED: no update eligibility on base. | — | green |
| TEST-005 | Spec-AC-05 | integration | `tests/skills/live-project-update.test.mjs` | Run success and failure fixture updaters through receipt commit, reopen SQLite, assert terminal fields and output cap; seed an old audit row and assert migration/history plus old audit suite. RED: old schema lacks update typed receipt. | — | green |
| TEST-006 | Spec-AC-06 | integration | `tests/skills/live-project-update.test.mjs` | Stop panel while a fixture update is active, restart it, assert child completion, one receipt and no relaunch; post-sync recheck shows new pin and guidance. Kill runner in a separate fixture and assert interrupted rather than failed/success. RED: update runner absent on base. | — | green |
| TEST-007 | Spec-AC-07 | e2e | `tests/skills/live-project-control.test.mjs` | Browser-visible catalog states in English/Czech include blocked reason, action, history and guidance; inspect user guide for source/checkpoint/restart. RED: update control absent on base. | — | green |

## Verification

- Run targeted integration tests through `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/live-project-update.test.mjs`; exit 0 and TEST-001 through TEST-006 green. Observe a pre-change failing exit and explanation for each assertion before accepting green.
- Run browser state tests through `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/live-project-control.test.mjs`; exit 0 and TEST-007 green.
- Run the existing audit regression through `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/live-project-control.test.mjs`; existing audit cases green, including old receipts after migration.
- Run `node .aai/scripts/spec-lint.mjs --path docs/specs/SPEC-0345-spec-live-update-catalog.md`; exit 0. Keep targeted green test results and an independent validation report under `docs/ai/reports/` with fixture identities, commands, exit codes and observed state. Where browser automation cannot run, Validation must record the uncovered UI risk instead of claiming it.
- PASS requires each TEST row green, every Spec-AC terminal with evidence, actual installed updater invocation in the local fixture, and no new automatic sync path.

## Evidence contract

Each test run names `live-update-catalog`, its Spec-AC/TEST link, command, exit code, evidence path and tested diff SHA/range. Direct strategy requires targeted green regression runs and scoped diff; RED observations establish test sensitivity but are not a stored-artifact gate. Independent Validation records its own boundary and old-audit regression evidence. Code Review covers all implementation and documentation paths above plus any new helper or test registration.
