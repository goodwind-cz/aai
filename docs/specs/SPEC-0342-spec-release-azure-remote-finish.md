---
id: spec-release-azure-remote-finish
type: spec
number: 342
status: done
frozen_sha256: 091f768ff55a3c84b0030595852eb50b58409d721a1532ad912fe3c3a9708b29
ceremony_level: 2
created: 2026-12-04
updated: 2026-12-04
links:
  requirement: release-azure-remote-finish
  intake: docs/issues/CHANGE-0284-release-azure-remote-finish.md
  rfc: null
  pr: []
  commits: []
---

# Finish aai-release on Azure DevOps

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0284-release-azure-remote-finish.md`.
- Technology contract: `docs/TECHNOLOGY.md`.
- Existing release adapter contract: `docs/specs/SPEC-0282-spec-release-publish-on-node.md`.

## Implementation strategy

- Strategy: loop
- Rationale: One implementation pass should exercise the coherent release transaction through the Node entry point with real Git repos and a recorded host boundary. Observe the targeted cases failing before changing production code and run the complete verification matrix afterward.

## Isolation and review

- Worktree recommendation: optional
- Worktree rationale: This multi-surface change is already isolated on a dedicated branch in an independent clone. A nested Git worktree adds no further isolation for implementation.
- User decision: undecided
- Base ref: main
- Worktree branch/path: `codex/release-azure-remote-finish` in the independent clone.
- Inline review scope: `main` to `codex/release-azure-remote-finish`, including the working-tree edits to release scripts, their existing test harness, and the linked documentation and evidence for this ref.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01 and Spec-AC-02.
- Intake AC-002 maps to Spec-AC-03 and Spec-AC-04.
- Intake AC-003 maps to Spec-AC-05 and Spec-AC-06.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `aai-release --dry-run` targets Azure Repos, the plan SHALL describe the Azure PR and Git-tag path with no writes to the checkout or remote refs and no GitHub CLI calls. | done | `docs/ai/validation/release-azure-remote-finish-round3/aai-release-cut.log` | — | Explicit recorded platform and origin detection remain governed by the existing platform adapter. |
| Spec-AC-02 | WHEN approved remote finish targets Azure Repos, it SHALL bind a unique PR to the expected repository, source branch, target branch, and confirmed commit, request policy-respecting squash completion bound server-side to that source commit, and proceed only after verifying the completed PR's merge SHA. | done | `docs/ai/validation/release-azure-remote-finish-round3/aai-release-cut.log` | — | On ambiguous lookup, moved head, or refused completion, preserve recovery evidence and do not publish. |
| Spec-AC-03 | WHEN the verified merge contains submodule gitlinks, the finish SHALL check that each pinned commit can be obtained from the URL configured for its path at that commit, including Git-relative URLs, before publishing the tag. | done | `docs/ai/validation/release-azure-remote-finish-round3/aai-release-cut.log` | — | Check the release tree, not the current checkout or local submodule cache. Descend into nested modules in the fetched revisions when present. |
| Spec-AC-04 | WHEN a configured remote cannot supply a pinned submodule commit or the path-to-URL metadata is invalid, the finish SHALL stop with the affected path and revision and keep the release tag absent on the remote. | done | `docs/ai/validation/release-azure-remote-finish-round3/aai-release-cut.log` | — | Avoid echoing authentication material in error output. |
| Spec-AC-05 | WHEN the pin gate succeeds, finish SHALL publish a create-only annotated version tag with the rolled notes, verify that it peels to the completed PR's merge SHA, and recover from a failed or interrupted run without creating a second PR or replacing a conflicting published tag. | done | `docs/ai/validation/release-azure-remote-finish-round3/aai-release-cut.log` | — | Resume can reuse a matching already-published tag after verifying identity and notes. |
| Spec-AC-06 | WHEN release targets GitHub, an unsupported host, or `--no-remote`, the established release and refusal behavior SHALL continue to pass the existing release suite. | done | `docs/ai/validation/release-azure-remote-finish-round3/aai-release-cut.log` | — | Update old test scenarios whose premise equated Azure with an unsupported host. |

## Implementation plan

- Reuse the release cut, confirmation, journal, and cleanup paths. Keep hosting calls in the platform adapter. Reuse Azure CLI setup and identity normalization for discovery; use Azure's PR Update API with `lastMergeSourceCommit`, squash, no policy bypass, and no server-side source deletion to preserve the release journal's invariant. Handle list pagination so a hidden match cannot authorize a duplicate PR.
- Identify the actual merged Git object and validate ancestry from the target branch. Check exact gitlink OIDs from the immutable merge tree against their configured remotes in isolated temporary Git storage, without checking out or running submodule content. Treat explicit failures as retryable where the journal already allows recovery. Use Git's relative URL semantics against the parent's origin, including nested parents.
- Annotate the Git tag on the merge SHA and verify its remote peeled target. Honor existing destination tags, recovery claims, version rules, and cleanup leases. Leave GitHub workflow publication and the local-only cutoff unchanged. Update the existing product guide for release completion.
- Close `fu-release-azure-remote-finish` once the delivery PR has merged.

## Test Plan

The existing Bash launcher's default full suite must run the new Node cases alongside its current GitHub and local tests. TEST-5401 through TEST-5405 also have direct Node commands. Use the corresponding exact ID as `--test-name-pattern` and confirm that at least one assertion-bearing test passed. TEST-5406 records the full Bash release-cut regression run.

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
|---------|---------|------|----------------------|-------------|--------|
| TEST-5401 | Spec-AC-01 | integration | tests/skills/lib/aai-release.test.mjs | Invoke the actual Node CLI with a recorded Azure target and real temporary Git origin. Assert the Azure plan, stable checkout and refs, and zero `gh` calls. | green |
| TEST-5402 | Spec-AC-02 | integration | tests/skills/lib/aai-release.test.mjs | Drive real release finish and adapter with an Azure endpoint/CLI fixture. Record exact-head completion, squash, and policy behavior. Correct identity reaches merge; mismatched head or rejected policy leaves tag absent. | green |
| TEST-5403 | Spec-AC-03 | integration | tests/skills/lib/aai-release.test.mjs | Release from real temporary Git remotes with a published pinned commit and relative submodule URL. Verify the advertised annotated tag peels to the merge object. | green |
| TEST-5404 | Spec-AC-04 | integration | tests/skills/lib/aai-release.test.mjs | Keep the pin only in local Git storage or remove the path's configuration. Assert a concrete diagnostic and no tag ref on origin. Include a nested unreachable pin probe when exercising recursive traversal. | green |
| TEST-5405 | Spec-AC-05 | integration | tests/skills/lib/aai-release.test.mjs | Interrupt after merge or tag push and resume via the same release journal. Assert one PR, one annotated remote tag at the bound SHA with rolled notes, and refusal to replace a different tag. | green |
| TEST-5406 | Spec-AC-06 | integration | tests/skills/test-aai-release-cut.sh | Run the existing release-cut suite including GitHub workflow and local-only cases. Cover an explicitly unsupported remote finish through the existing unsupported-platform selector. | green |

Residual risk: The automated proof uses real Git and an Azure host fixture. A live Azure policy/authorization round trip requires a disposable authorized Azure project. Report that evidence boundary without publishing a test version to an active repository.

## Verification

- Run `node --test --test-name-pattern TEST-54xx tests/skills/lib/aai-release.test.mjs` for TEST-5401 through TEST-5405. Each command exits 0 with a nonzero passing-test count; record command and observable outcome for each case.
- For TEST-5406 run `bash tests/skills/test-aai-release-cut.sh`. Run `bash tests/skills/test-aai-platform-adapter.sh` and `bash tests/skills/test-aai-release.sh` for existing platform and release coverage. Record any environment-driven launcher skips.
- Observe targeted cases failing on the pre-change production files. Capture per-case green proof, current diff scope, and final run exit codes under the ride's evidence paths.

## Evidence contract

- Implementation: report per-TEST green runs with paths to concrete evidence and the changed files. Reconcile the Spec-AC and Test Plan tables.
- Validation: independently re-run targeted cases and full suites, verifying the remote refs and recorded Azure calls across the seam. Return an admissible `aai-outcome-v1` report.
- Review: walk the ACs and the review scope, including failure/retry interleavings, exact-head and target identity, secret redaction, and unintended writes.
