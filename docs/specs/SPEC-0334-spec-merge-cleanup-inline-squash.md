---
id: spec-merge-cleanup-inline-squash
type: spec
number: 334
status: done
frozen_sha256: 87e189fa7a559b8ac609db773093cc6827d678fcb14fa72b84a751dbd449dbeb
ceremony_level: 2
links:
  requirement: merge-cleanup-inline-squash
  intake: docs/issues/ISSUE-0134-merge-cleanup-inline-squash.md
  rfc: null
  pr: []
  commits: []
---

# Finish merge cleanup for inline squash merges

SPEC-FROZEN: true

## Links

- Intake issue: `docs/issues/ISSUE-0134-merge-cleanup-inline-squash.md` and GitHub issue 614.
- Existing contracts: `docs/specs/SPEC-0218-spec-directed-merge-and-post-merge-cleanup.md` and `docs/specs/SPEC-0222-spec-merge-cleanup-delete-remote-branch.md`.
- Technology contract: `docs/TECHNOLOGY.md`.
- Registry items closed by this scope: none.

The linked-worktree hidden-edit defect concerns worktree removal. Existing stale product descriptions of amendment signing concern a separate workflow. Both remain outside the scope of issue 614.

## Implementation strategy

- Strategy: loop
- Rationale: One focused integration change spans the provider read-back, the Git checkout and ref transitions, and the cleanup report. The existing suite has disposable Git repositories and provider fixtures for each boundary.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The dedicated branch already runs in a standalone clone and the suite creates disposable repositories. Another linked worktree adds no isolation for this ride.
- Base ref: `main`.
- Inline review scope: `.aai/scripts/merge-cleanup.mjs`, `.aai/scripts/lib/merge-outcomes.mjs` as needed, `tests/skills/test-aai-merge-cleanup.sh`, the intake and this spec, `docs/product/directed-merge-and-post-merge-cleanup.md`, and `CHANGELOG.md`.

## Acceptance Criteria Mapping

| Intake requirement | Spec-AC | Verification and observable |
|--------------------|---------|-----------------------------|
| Return the clean inline checkout to the synchronized base and finish guarded local cleanup after squash completion. | Spec-AC-01 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-merge-cleanup.sh --test TEST-6141` verifies local `HEAD` names the base at the fetched tip, the squash does not contain the source commit, the exact source ref is gone, and an unrelated branch remains. |
| Preserve local changes and report retention independently of the remote outcome. | Spec-AC-02 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-merge-cleanup.sh --test TEST-6142` verifies staged, unstaged, and ordinary untracked fixture changes are kept. In the remote-delete arm, report and Git agree that local stays and remote is gone, including on retry. |
| Preserve a feature branch whose tip has moved. | Spec-AC-03 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-merge-cleanup.sh --test TEST-6143` verifies the moved tip and checkout stay in place and the report gives the tip mismatch as the local reason. |
| Prove the destination and preserve conflicting local data. | Spec-AC-04 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-merge-cleanup.sh --test TEST-6144` verifies missing or diverged base, base occupancy in a linked worktree, and an ignored-file collision each leave the source checkout and branch intact. |
| Make cleanup repeatable after an interruption. | Spec-AC-05 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-merge-cleanup.sh --test TEST-6145` stops after base sync, then checks successful retry and a no-op repeat, plus a separate retry arm that retains a newly advanced source tip. |
| Preserve PR read-back, remote deletion lease, and archive contracts. | Spec-AC-06 | `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-merge-cleanup.sh --test TEST-6146` verifies an inline cleanup cannot switch on an unmerged PR, an unproven source identity, or a merge commit outside the fetched base. A positive control verifies that local deletion succeeds while a moved remote remains and both outcomes are reported. The full merge-cleanup suite exercises the established archive, linked-worktree, and lease paths. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the clean primary checkout is on the exact source tip of a proven merged same-repository PR and the local base can be safely synchronized, cleanup SHALL switch to and synchronize the base and remove the named local feature ref by comparing against the merged PR source SHA, including a squash whose commit ancestry omits that SHA. | done | docs/ai/validation/aai-614-r4-TEST-6141.log; docs/ai/reports/VALIDATION-test-20261202-223215-merge-cleanup-inline-squash.md | — | Plan identifies the intended switch without modifying local branch refs, the checkout, or the bare origin. |
| Spec-AC-02 | WHEN the inline checkout has local edits, cleanup SHALL leave the checkout, edits and local feature ref in place and name the local retention reason in text and JSON, including when the remote branch was deleted or was already absent. | done | docs/ai/validation/aai-614-r4-TEST-6142.log; docs/ai/reports/VALIDATION-test-20261202-223215-merge-cleanup-inline-squash.md | — | The existing remote lease guards continue to decide the remote action. |
| Spec-AC-03 | WHEN the checked-out feature tip differs from the merged PR source SHA, cleanup SHALL retain the checkout and report the local mismatch with the ref left at its current tip. | done | docs/ai/validation/aai-614-r4-TEST-6143.log; docs/ai/reports/VALIDATION-test-20261202-223215-merge-cleanup-inline-squash.md | — | Applied independently of the remote result. |
| Spec-AC-04 | WHEN the local base is missing, diverged or occupied by another worktree, or the switch and update would overwrite ignored bytes, cleanup SHALL retain the inline checkout and feature ref and explain the blocker. | done | docs/ai/validation/aai-614-r4-TEST-6144.log; docs/ai/reports/VALIDATION-test-20261202-223215-merge-cleanup-inline-squash.md | — | Unrelated and detached checkouts retain their existing handling. |
| Spec-AC-05 | WHEN cleanup is interrupted after returning to and synchronizing the base, a retry SHALL use current Git state to finish safely, report already-absent branches as no-ops, and retain a source ref whose tip changed before deletion. | done | docs/ai/validation/aai-614-r4-TEST-6145.log; docs/ai/reports/VALIDATION-test-20261202-223215-merge-cleanup-inline-squash.md | — | Do not treat journal success as proof of the current ref. |
| Spec-AC-06 | WHEN PR or base ancestry proof fails, cleanup SHALL refuse or retain before the inline switch. WHEN the fetched PR data and local proof permit local deletion but the remote lease proof retains the remote, cleanup SHALL report both outcomes. | done | docs/ai/validation/aai-614-r4-TEST-6146.log; docs/ai/reports/VALIDATION-test-20261202-223215-merge-cleanup-inline-squash.md | — | The same read-back gate and branch scope apply through provider adapters. |

## Implementation plan

- Use the existing merge-cleanup `plan` and `apply` entry points and ordered steps. The extra sync path applies when the primary checkout is on the exact feature branch named by the merged PR, distinct from its base, and the adapter establishes same-repository source identity. The merged commit must be reachable from the fetched base, and the local base must be an existing safe fast-forward candidate. Keep ordinary Git protection for another worktree's branch and ignored collisions when changing the checkout. Preserve the existing base synchronization, archive, and ledger reconciliation paths when already on base.
- At the transition, re-read the full checked-out ref, expected source commit, and checkout safety using current Git state. The local ref may be deleted only when it is off all checked-out worktrees, with an expected-oid comparison. Continue to let the remote proof and lease determine whether to delete the origin branch independently. Keep the existing step IDs. Use the existing step report and kept-outcome conventions to surface each result, with a retained step and a remaining item when the local feature branch is still present. A branch absent before an apply is a no-op for that side.
- Update the existing product capability instructions and changelog to describe the inline case and what an operator sees if the local branch stays. Keep cleanup limited to the named pull request.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-001 | Spec-AC-01 | int | `tests/skills/test-aai-merge-cleanup.sh` | Selector `TEST-6141`. Real bare origin and primary checkout on the exact squash PR source. Run plan and apply, asserting refs and checkout independently of CLI output. Check Azure fixture normalization as well as the existing GitHub path where suitable. | Disable inline branch recognition. | green |
| TEST-002 | Spec-AC-02 | int | `tests/skills/test-aai-merge-cleanup.sh` | Selector `TEST-6142`. Stage, edit, or create a file on the primary checkout. Compare file bytes and index before and after the remote disappears. Verify JSON and text identify the retained local ref and distinguish remote deletion from remote absence on retry. | Treat a remote-only deletion as total completion. | green |
| TEST-003 | Spec-AC-03 | int | `tests/skills/test-aai-merge-cleanup.sh` | Selector `TEST-6143`. Commit on the checked-out source after PR completion. Check the original checkout and new SHA persist and the local reason is distinct from the remote result. | Replace exact source proof with branch-name equality. | green |
| TEST-004 | Spec-AC-04 | int | `tests/skills/test-aai-merge-cleanup.sh` | Selector `TEST-6144`. Use fresh fixtures for missing, diverged and occupied base, and an ignored file that conflicts with the destination. Check Git refs, file bytes, checkout and local retention reason. | Skip the destination eligibility proof or allow Git to overwrite ignored files. | green |
| TEST-005 | Spec-AC-05 | int | `tests/skills/test-aai-merge-cleanup.sh` | Selector `TEST-6145`. Use the existing stop-after-sync seam. Verify first retry convergence, second retry no-op, and moved-tip retention on a separate retry fixture. | Delete the source ref without comparing the current SHA with the merged SHA. | green |
| TEST-006 | Spec-AC-06 | int | `tests/skills/test-aai-merge-cleanup.sh` | Selector `TEST-6146`. Exercise PR read-back refusal and source identity retention, then inspect bare origin after a moved remote is retained while the local exact SHA is removed. | Bypass the merge ancestry proof or remote expected SHA comparison. | green |

## Verification

- Register all new selectors in the full merge-cleanup suite. Observe the targeted regressions failing against the baseline engine before modifying it. Use the real checkout/ref/output assertion as the failure observation. Existing guard arms can act as positive controls.
- Run all named selectors and `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-merge-cleanup.sh` against the implementation. Use the product documentation's inline cleanup path during review. Capture each command, exit, and relevant fixture assertions under `docs/ai/tdd/merge-cleanup-inline-squash/` for the acceptance evidence.
- The fixtures exercise Git and normalized adapter data without external mutations. Live Azure DevOps on Windows remains a residual verification gap when using the local POSIX suite. Git compare-and-delete binds the ref tip atomically. Occupancy and checkout checks have the usual residual interval before a separate process could change Git state outside AAI's scope locks.

## Evidence contract

Record the scope id, Spec-AC and TEST-xxx identifier, command, exit status, evidence path, and available commit or diff range. Record observed baseline failures before counting a green test as evidence. Validation decides delivery readiness after the selectors and full suite run.
