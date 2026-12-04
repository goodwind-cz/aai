---
id: spec-intake-documentation-pr
type: spec
number: 344
status: done
frozen_sha256: b64203d5379cc409a9d44383b53995003f426ffe84e80135819efd0fbad7ecb0
ceremony_level: 2
links:
  requirement: docs/issues/CHANGE-0286-intake-documentation-pr.md
  pr: []
  commits: []
---

# Submit a numbered intake through a documentation pull request

SPEC-FROZEN: true

## Links

- Requirement: docs/issues/CHANGE-0286-intake-documentation-pr.md
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy

- Strategy: loop
- Rationale: One implementation pass must join intake, Git isolation, host publication and directed merge. Integration tests first observe the unsafe pre-change result as RED, then exercise the real Git and CLI boundaries after implementation. No intake-sourced strategy choice is recorded in STATE.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: This ride is already in its own clean, disposable checkout; the feature itself creates a separate detached worktree for each submitted intake. No further implementation worktree is needed.
- User decision: inline
- Base ref: origin/main
- Inline review scope: `.aai/SKILL_INTAKE.prompt.md`, `.aai/SKILL_MERGE.prompt.md`, `.aai/INTAKE_COMMON.md`, new `.aai/scripts/intake-doc-*.mjs` and supporting library files, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-intake.sh`, a focused intake-PR suite, `tests/skills/lib/prompt-diet-ledger.sh`, `docs/product/intake-documentation-pr.md`, and this intake/spec pair. Review the exact base-to-head diff; exclude unrelated dirty files.

## Constitution deviations

None.

## Acceptance Criteria Mapping

- AC-001 maps to Spec-AC-01, Spec-AC-02 and Spec-AC-03.
- AC-002 maps to Spec-AC-04, Spec-AC-05 and Spec-AC-06.
- AC-003 maps to Spec-AC-07, Spec-AC-08 and Spec-AC-09.

For Spec-AC-02 through Spec-AC-09, the named command is `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh` against the disposable repository fixture; the observable is the corresponding `TEST-00N PASS` line and exit 0. For Spec-AC-01 the named command is `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake.sh` against its fixture; the observable is a passing local-intake case and exit 0. For the prompt corpus and profile companions, the named commands are the existing prompt-diet and layer-profiles suites below, each with exit 0. The suite log is the evidence artifact in `docs/ai/tdd/spec-intake-documentation-pr/`.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | WHEN ordinary `/aai-intake` runs without `--submit`, the system SHALL save a local unnumbered draft without a network fetch, push or PR creation. | done | docs/ai/validation/intake-documentation-pr/full-intake.log | — | TEST-001 |
| Spec-AC-02 | WHEN `/aai-intake --submit` has saved and checked a draft, the system SHALL fetch `origin/main`, create an isolated detached worktree at the fetched commit, and leave the author's HEAD, index, tracked changes and untracked files byte-identical. | done | docs/ai/validation/intake-documentation-pr/final-focused.log | — | TEST-002 |
| Spec-AC-03 | WHEN the submitted draft is numbered, the system SHALL invoke the existing allocator for only that draft using the isolated checkout and fetched base, then regenerate only available, tracked documentation companions through installed helpers. | done | docs/ai/validation/intake-documentation-pr/final-focused.log | — | TEST-003 |
| Spec-AC-04 | WHEN a valid numbered draft is submitted, the system SHALL push one dedicated branch and return one open documentation PR targeting `main`; the document's frontmatter status SHALL remain `draft`. | done | docs/ai/validation/intake-documentation-pr/final-focused.log | — | TEST-004 |
| Spec-AC-05 | WHEN submission is retried for the same intake after an uncertain push or PR-create result, the system SHALL recover the matching branch/PR by repository, base, head and intake identity, returning its URL without creating a duplicate PR; an ambiguous or mismatched match SHALL refuse. | done | docs/ai/validation/intake-documentation-pr/final-focused.log | — | TEST-005 |
| Spec-AC-06 | WHEN the configured host is GitHub or Azure Repos, submission SHALL use the existing platform resolution and corresponding PR command shape; unknown host, missing authentication or unavailable CLI SHALL fail with an actionable report and no publication. | done | docs/ai/validation/intake-documentation-pr/final-focused.log | — | TEST-006 |
| Spec-AC-07 | WHEN an intake branch contains a Git gitlink transition (mode `160000` on either side), an out-of-scope path, or a non-draft submitted intake, the standalone guard SHALL exit nonzero before publication and before a directed merge. | done | docs/ai/validation/intake-documentation-pr/final-focused.log | — | TEST-007 and TEST-008 |
| Spec-AC-08 | WHEN directed merge preflight evaluates a PR, the guard SHALL inspect the fetched PR head against the current fetched `origin/main`; it SHALL refuse if that base is not an ancestor of the head, or if the head changed after validation, before any merge command is offered. | done | docs/ai/validation/intake-documentation-pr/final-focused.log | — | TEST-009 |
| Spec-AC-09 | WHEN a hosted browser merge bypasses `/aai-merge`, the product documentation SHALL supply the same standalone guard's CI command and require that check in GitHub branch protection or Azure branch policy before claiming hosted-merge enforcement; the implementation SHALL make no branch-policy writes. | done | docs/ai/validation/intake-documentation-pr/final-focused.log | — | TEST-010 |

## Implementation plan

- Add an explicit `--submit` path after ordinary intake has produced an accepted draft. The local path and its existing post-save checks remain the default. Submit by running installed helper modules by absolute path with the isolated checkout as `cwd`; downstream `.aai/` may be ignored and absent from its tree. Do not make `aai-update` a per-intake prerequisite.
- Fetch `origin/main` before branch creation. Create a unique detached worktree at that exact commit, copy only the accepted draft into it, and give the branch a stable intake-derived identity. Use the existing allocator with one `--path`, `--base-ref origin/main` and its normal reservation logic. A provisional or failed number reservation must stop publication until the reservation is confirmed. Run the installed index helper explicitly; run overview/user guide companions only if their targets are tracked and their helpers are available. Stage only the numbered draft and changed generated companions.
- Implement one portable guard CLI callable in the pre-push path, `/aai-merge` preflight and CI. It compares immutable Git commits using `git diff --raw -z --no-renames`, checks both file modes for gitlinks, and admits only the exact numbered intake path plus the fixed generated-page allowlist. It verifies the submitted document still has `status: draft`, the current base is an ancestor of the head, and the head matches the PR head being judged. Refuse unreadable refs or Git failures. Never decide from a textual name-only diff or the author's worktree.
- Resolve the host through the existing platform adapter, and use the ordinary PR command forms for GitHub and Azure Repos. Query by stable branch and verify repository, target and intake identity before recovering a PR. Treat uncertain host outcomes as a recovery/read step, not permission to create a second PR. Return the URL only after a read confirms the PR is open.
- Add the guard to the directed merge preflight before it prints a merge command. Document the CI integration for hosted merges and the repository-owner step of making that check required. This scope does not configure branch protection or policy, and does not change the generic merge flow for other PRs.
- Companion obligations: any added bytes in `.aai/*.prompt.md` require a measured `JUSTIFIED_ADDITIONS` entry and TEST-012 checkpoint true-up in `tests/skills/lib/prompt-diet-ledger.sh`; every new `.aai/**` file needs an entry in `.aai/system/PROFILES.yaml`.
- Registry items closed by this scope: none. Existing intake, allocator and merge follow-ups found by `follow-ups.mjs list` concern separate defects or broader ceremonies.

## Test Plan

Run the new tests against disposable Git repositories and fake `gh`/`az` executables. Record each new test's failing pre-change result in `docs/ai/tdd/spec-intake-documentation-pr/` before implementation; green evidence alone is insufficient. Use one real cross-boundary run for each seam rather than only mocking the guard function.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-intake.sh | Existing local intake saves an unnumbered draft while fake network/host commands remain unused. | — loop strategy | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/test-aai-intake-doc-pr.sh | Submit from a dirty, ahead/behind author checkout; compare HEAD, index tree, tracked bytes and untracked bytes before/after, and assert isolated worktree starts at fetched main. | — loop strategy | green |
| TEST-003 | Spec-AC-03 | integration | tests/skills/test-aai-intake-doc-pr.sh | Real allocator numbers only the selected draft; installed helper calls work when `.aai/` is ignored in the target; tracked generated pages are current and no unrelated draft enters the commit. | — loop strategy | green |
| TEST-004 | Spec-AC-04 | integration | tests/skills/test-aai-intake-doc-pr.sh | Fake GitHub publication receives one push/create, verifies `main` target and returned open PR URL; inspect the committed numbered draft's `status: draft`. | — loop strategy | green |
| TEST-005 | Spec-AC-05 | integration | tests/skills/test-aai-intake-doc-pr.sh | Retry after ambiguous create/push; matching PR is reused once and same-branch wrong-repo/base/head cases refuse without a second create. | — loop strategy | green |
| TEST-006 | Spec-AC-06 | integration | tests/skills/test-aai-intake-doc-pr.sh | Fake Azure CLI gets its existing command form; unknown host and absent CLI fail without push or PR creation. | — loop strategy | green |
| TEST-007 | Spec-AC-07 | integration | tests/skills/test-aai-intake-doc-pr.sh | Real Git fixtures add, delete and retarget gitlinks, including a submodule path otherwise allowed; guard refuses every mode-160000 transition before fake push. | — loop strategy | green |
| TEST-008 | Spec-AC-07 | integration | tests/skills/test-aai-intake-doc-pr.sh | Exact allowed path succeeds; nearest invalid extra path and changed `status: done` refuse, including a generated-page lookalike. | — loop strategy | green |
| TEST-009 | Spec-AC-08 | integration | tests/skills/test-aai-intake-doc-pr.sh | Through directed merge preflight, valid current-base/head passes; advance main or swap the PR head, then assert refusal and zero merge writes. | — loop strategy | green |
| TEST-010 | Spec-AC-09 | contract | tests/skills/test-aai-intake-doc-pr.sh | Read hosted-merge documentation and execute its CI command on valid and gitlink fixture commits; verify required-check instructions for both hosts and zero policy-write commands. | — loop strategy | green |
| TEST-011 | Spec-AC-01 | contract | tests/skills/test-aai-prompt-diet.sh | Existing prompt-diet TEST-012 checkpoint and justified-addition ledger match the measured prompt corpus after intake/merge prompt edits. | — loop strategy | green |
| TEST-012 | Spec-AC-03 | contract | tests/skills/test-aai-layer-profiles.sh | Existing profile classification check recognizes every new `.aai/**` helper file. | — loop strategy | green |

Residual risk: branch policy can be changed outside this tool, and an unprotected hosted merge can bypass CI. The documented required-check setup is the operator's external control. Live Azure-host verification is deferred until a project with an Azure remote adopts the path; fake CLI integration exercises the current adapter contract.

## Verification

- Run `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh` and assert 12 declared tests pass; keep the per-test output under `docs/ai/tdd/spec-intake-documentation-pr/`.
- Run `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake.sh` and assert the ordinary intake suite passes.
- Run `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-prompt-diet.sh` and `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-layer-profiles.sh`; assert both exit 0.
- Review `git diff --name-status origin/main...HEAD` and the guard's decision over exact immutable base/head commits. All Spec-AC rows must reach terminal status with evidence; independent Validation and Code Review decide PASS.

## Evidence contract

For each Spec-AC, link its TEST rows, command, exit code and `docs/ai/tdd/spec-intake-documentation-pr/` log. Record the pre-change failing observation for every newly authored behavioral test, then its passing run. Review the exact base-to-head diff and immutable commit SHAs. Validation and Code Review produce their own reports; no implementation claim alone is a PASS verdict.
