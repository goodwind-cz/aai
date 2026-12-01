---
id: spec-docnum-reservation-timeouts
type: spec
number: 326
status: done
frozen_sha256: 7723f5da3e48ab96a0598684c00b71af0c7573414e7fd564738b984a089c3a5a
ceremony_level: 3
links:
  requirement: docnum-reservation-timeouts
  intake: docs/issues/ISSUE-0132-docnum-reservation-timeouts.md
  rfc: null
  pr: []
  commits: []
---

# Portable, bounded document-number reservations

SPEC-FROZEN: true

## Links

- Requirement: docs/issues/ISSUE-0132-docnum-reservation-timeouts.md
- Prior contract: docs/specs/SPEC-0047-spec-doc-number-origin-reservation.md
- Azure contract: docs/specs/SPEC-0320-spec-azure-rejects-doc-number-reservation-push.md
- Technology contract: docs/TECHNOLOGY.md
- This ride addresses `fu-azure-docnum-network-deadline`.
- `fu-azure-docnum-release-orphan` and `fu-docnum-inflight-race-not-collision` stay open: they concern orphan completion and server-side race classification beyond this timeout repair.

## Implementation strategy

- Strategy: loop
- Rationale: this is a port plus an integrated recovery change across both transports. Each new TEST is first run on the unchanged branch and its failing assertion recorded; the implementer then makes one focused pass and records each green run. The two existing failing diagnostics are evidence of the starting defect, not substitutes for the new recovery RED controls.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: the allocator is an L3 protected surface, and the task needs disposable Git transport fixtures.
- User decision: worktree. The owner selected the isolated implementation worktree at `/private/tmp/aai-docnum-reservation-timeouts-worktree`, branch `codex/docnum-reservation-timeouts`; the decision is recorded in STATE.
- Base ref: origin/main at `c6a84707b83691bc93b9d98e2445f7cde697c727` (observed at implementation dispatch).
- Planning clone: `/private/tmp/aai-docnum-reservation-timeouts-intake`.
- Review required: true
- Inline review scope if isolation is overridden: `.aai/scripts/allocate-doc-number.mjs`, `tests/skills/test-aai-doc-number-reservation.sh`, directly affected documentation, and the intake/spec; compare against the pinned origin/main SHA.

## Decisions and boundaries

1. Keep the existing unique per-attempt reservation commit and empty-expected create-only leases. A singleton default push omits `--atomic`; a coupled default push keeps `--atomic`. Azure selection stays with the current platform adapter and its coupled claims stay sequential.
2. `AAI_DOCNUM_NETWORK_TIMEOUT_MS` is an integer 1..300000, default 30000 ms. Invalid values warn and use 30000. Apply it separately to every allocator Git push, fetch and `ls-remote`, including Azure claim and release. Local Git plumbing has no network deadline. A 500 ms setting against a 3.5 s fixture must return each individual call within 2000 ms; the operation can take longer if it needs multiple bounded calls.
3. A push timeout is an unknown remote outcome. Query the exact attempted refs with a separately bounded remote lookup. A ref at this attempt's unique SHA is owned; an absent ref is unclaimed; a ref at another SHA is foreign. A lookup failure, malformed/incomplete response, or inability to prove every member's state is inconclusive. Never turn timeout text, a partial `stale info` line, or an inconclusive lookup into a collision or an automatic next-number retry.
4. Default singleton: own SHA means confirmed reservation; absence means a non-collision provisional result; foreign SHA means collision, eligible for the existing capped next-number retry. For a default atomic family, all own means success, all absent means non-collision provisional, foreign without own means collision; any mixed or inconclusive state is a non-collision failure with the affected refs named. The default atomic server should never leave a partial family, but recovery must report it if observed.
5. Azure sequential: after each failed or timed-out claim, reconcile that exact ref before classifying it. Add a confirmed owned ref to this attempt's claim set; release owned claims on any partial family failure in reverse order. Before each release, confirm the ref still points at this attempt's SHA. Delete only with the existing SHA lease. A release timeout requires another bounded lookup: confirmed absence counts as released; own SHA is an unreleased orphan and must be named; foreign SHA must never be deleted; inconclusive state must be named. A family retries the next number only for a confirmed foreign claim after all this attempt's claims are confirmed released. Otherwise return a non-collision provisional result with actionable, redacted diagnostics.
6. Preserve the existing D4 provisional marker and `--reserve` completion path. An unresolved timeout cannot remove `number_reserved: false` or claim success. Mask URL userinfo and omit Git LFS advisory text in all new recovery diagnostics. Do not copy #535 wholesale, change #535, alter SPEC-0255, or expand this ride to the two unrelated registry defects named above.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification command and decisive observable |
|-------------|---------|----------------------------------------------|
| R1 singleton portability | Spec-AC-01 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh test_201_singleton_non_atomic` exits 0; one ref exists and second claimant cannot steal it. |
| R2 coupled transport | Spec-AC-02 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh test_202_coupled_atomic` exits 0; both refs appear together or neither does. |
| R3 deadline config and calls | Spec-AC-03 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh test_204_network_deadlines` exits 0; every stalled push, lookup and fetch is at most 2000 ms with a 500 ms override, and invalid override reports 30000 ms. |
| R3 Azure claim/release | Spec-AC-04 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh test_535_azure_network_deadline` exits 0; each stalled claim and release is at most 2000 ms. |
| R4 timeout reconciliation | Spec-AC-05 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh test_536_timeout_reconcile` exits 0; owned, absent, foreign and inconclusive outcomes are distinct, with no blind retry. |
| R4 Azure ownership and rollback | Spec-AC-06 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh test_537_azure_rollback_reconcile` exits 0; only refs at this attempt's SHA are deleted and uncertain releases are reported. |
| R2/R4 caller seam | Spec-AC-07 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh test_538_provisional_completion_seam` exits 0; unresolved timeout leaves marker, confirmed owned reservation removes it through `--reserve`. |
| R2 redaction and regression | Spec-AC-08 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh test_539_transport_regression` exits 0; Azure selection, collision cap, rollback and redaction remain valid. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a singleton is reserved on a non-atomic server the allocator SHALL create exactly one create-only claim without atomic push. | done | docs/ai/tdd/docnum-reservation-timeouts/green-multi-pushurl-final.log | — | — |
| Spec-AC-02 | WHEN a default coupled family is reserved the allocator SHALL claim all refs atomically or claim none. | done | docs/ai/tdd/docnum-reservation-timeouts/green-multi-pushurl-final.log | — | — |
| Spec-AC-03 | WHEN allocator network Git calls stall the allocator SHALL enforce the configured per-call deadline and report invalid settings. | done | docs/ai/tdd/docnum-reservation-timeouts/green-multi-pushurl-final.log | — | — |
| Spec-AC-04 | WHEN Azure sequential claim or release stalls the allocator SHALL bound that push by the same per-call deadline. | done | docs/ai/tdd/docnum-reservation-timeouts/green-multi-pushurl-final.log | — | — |
| Spec-AC-05 | WHEN a reservation push times out the allocator SHALL classify exact remote refs by this attempt's SHA before success, collision or retry. | done | docs/ai/tdd/docnum-reservation-timeouts/green-multi-pushurl-final.log | — | — |
| Spec-AC-06 | WHEN an Azure family is partly claimed the allocator SHALL release only confirmed owned refs with a SHA lease and report uncertain outcomes. | done | docs/ai/tdd/docnum-reservation-timeouts/green-multi-pushurl-final.log | — | — |
| Spec-AC-07 | WHEN a timeout remains unresolved the allocation and completion paths SHALL preserve a provisional marker until ownership is confirmed. | done | docs/ai/tdd/docnum-reservation-timeouts/green-multi-pushurl-final.log | — | — |
| Spec-AC-08 | WHEN transport diagnostics are emitted the allocator SHALL retain platform selection, redact URL userinfo and name release failures. | done | docs/ai/tdd/docnum-reservation-timeouts/green-multi-pushurl-final.log | — | — |

## Implementation plan

- Route network Git calls through one bounded operation helper, including both existing transport paths. Keep local object and ref plumbing separate.
- Add exact-ref reconciliation for ambiguous push outcomes and reuse it during Azure partial rollback. Keep the create-only and SHA lease rules at the remote boundary.
- Keep `reserveAtomic` and the allocation/`--reserve` callers' result contract coherent: success only after full ownership proof, collision only after proof and safe cleanup, otherwise provisional with a named diagnostic.
- Use disposable local bare repos and Git shims for stalls, after-send timeouts, lost lookups, foreign replacements and lease refusal. No live Azure access is required; that remains a residual integration risk.

## Test Plan

Run each new case first on the unchanged allocator. Store RED stdout/stderr and exit under `docs/ai/tdd/docnum-reservation-timeouts/`; then store the corresponding GREEN run. The old main diagnostics `/private/tmp/aai-535-main-test_201_singleton_non_atomic.log`, `/private/tmp/aai-535-main-test_204_network_deadlines.log`, and candidate Azure log establish three starting failures, but do not cover recovery branches.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-001 | Spec-AC-01 | int | tests/skills/test-aai-doc-number-reservation.sh | Non-atomic singleton succeeds and competing claimant cannot overwrite. | Restore unconditional atomic flag in singleton push; test fails. | green |
| TEST-002 | Spec-AC-02 | int | tests/skills/test-aai-doc-number-reservation.sh | Coupled default success, lease collision and server without atomic support leave zero partial refs. | Omit atomic flag for coupled push; test fails. | green |
| TEST-003 | Spec-AC-03 | int | tests/skills/test-aai-doc-number-reservation.sh | Push, `ls-remote`, base fetch and candidate fetch obey 500 ms override; invalid override warns and uses 30000 ms. | Remove network Git timeout option; test fails. | green |
| TEST-004 | Spec-AC-04 | int | tests/skills/test-aai-doc-number-reservation.sh | Azure first and later claim and release pushes obey 500 ms override. | Send Azure pushes through unbounded `runPush`; test fails. | green |
| TEST-005 | Spec-AC-05 | int | tests/skills/test-aai-doc-number-reservation.sh | Timeout after server creates singleton ref confirms own SHA and succeeds without second push. | Treat every timeout as non-collision; test fails. | green |
| TEST-006 | Spec-AC-05 | int | tests/skills/test-aai-doc-number-reservation.sh | Timeout with confirmed absence stays provisional; foreign SHA may advance; failed or incomplete lookup does not retry. | Classify timeout as collision from stderr; test fails. | green |
| TEST-007 | Spec-AC-05 | int | tests/skills/test-aai-doc-number-reservation.sh | Atomic family timeout requires all refs at own SHA; mixed or inconclusive state is not success. | Accept any owned family ref as success; test fails. | green |
| TEST-008 | Spec-AC-06 | int | tests/skills/test-aai-doc-number-reservation.sh | Azure timed-out claim that landed is included in rollback; foreign replacement is preserved; failed cleanup is named. | Delete claimed ref without SHA ownership check; test fails. | green |
| TEST-009 | Spec-AC-06 | int | tests/skills/test-aai-doc-number-reservation.sh | Timed-out release is checked for absence, own SHA, foreign SHA and lookup failure; no unproved collision retry. | Count every release timeout as successful release; test fails. | green |
| TEST-010 | Spec-AC-07 | e2e | tests/skills/test-aai-doc-number-reservation.sh | `runAllocate` writes provisional marker on uncertainty; `--reserve` clears only after owned ref proof. | Clear marker on timeout without lookup proof; test fails. | green |
| TEST-011 | Spec-AC-08 | int | tests/skills/test-aai-doc-number-reservation.sh | Existing Azure detection, races and rollback plus default collision cap remain green. | Route all remotes through Azure sequential transport; test fails. | green |
| TEST-012 | Spec-AC-08 | int | tests/skills/test-aai-doc-number-reservation.sh | Recovery errors omit URL userinfo and LFS advisory while naming exact failed ref. | Append raw Git stderr to recovery error; test fails. | green |

## Verification

- Run TEST-001..012 through the named single-case commands above or the full `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh`; record per-case RED and GREEN exit, elapsed time and remote refs under `docs/ai/tdd/docnum-reservation-timeouts/`.
- Run `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-numbering.sh` and `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-doc-number-reservation.sh` for allocator integration and established Azure behavior. The full reservation suite must exit 0.
- The seam checks cross the real caller boundary: TEST-005..009 push into a local bare remote then read that remote's actual refs; TEST-010 invokes the allocation and completion CLIs and reads document frontmatter. TEST-012 reads emitted diagnostics. Live Azure ref permissions and server-specific timing remain unverified locally.
- PASS criteria: all 12 new tests green, both named suites exit 0, every AC terminal with a `docs/ai/tdd/` evidence path, and independent L3 Validation plus Code Review pass. No completion claim is made by this spec.

## Evidence contract

- Per test: ref id, Spec-AC, TEST id, unchanged-tree RED command/output/exit, changed-tree GREEN command/output/exit, fixture ref snapshot and elapsed time where relevant, stored under `docs/ai/tdd/docnum-reservation-timeouts/`.
- Validation: independent run report under `docs/ai/reports/` with the exact tree hash and full L3 verdict. Review: scoped dual-verdict report against the same implementation diff.
