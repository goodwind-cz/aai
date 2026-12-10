---
id: spec-azure-pr-write-transport
type: spec
number: null
status: implementing
frozen_sha256: b728860f2ddbcc32f3753e95f61994fea60a521f3bce0b5c6c1d795da47fff94
mutation_gate: v1
ceremony_level: 2
links:
  requirement: azure-pr-write-transport
  intake: docs/issues/ISSUE-DRAFT-azure-pr-write-transport.md
  rfc: null
  pr: []
  commits: []
---

# Azure release writes: create, edit and complete the PR through the repository-scoped REST endpoint

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-DRAFT-azure-pr-write-transport.md` (GitHub issue #656).
- Specs whose Azure release write path this scope changes: `docs/specs/SPEC-0342-spec-release-azure-remote-finish.md`, `docs/specs/SPEC-0351-spec-azure-release-merge-subject.md`. Their decisions about head binding, squash completion and policy handling stay as they are; only the transport changes.
- Product doc: `docs/product/release-command-finish.md` (section "Azure Repos publication").
- Technology contract: `docs/TECHNOLOGY.md`.
- Registry items closed by this scope: none. `fu-azure-server-pinned-completion` concerns the operator merge executor in `.aai/scripts/platform.mjs` (`az repos pr update`), which this scope does not touch. `fu-azure-live-proof-on-adoption` stays open: no test here calls a live Azure endpoint.

## Implementation strategy

- Strategy: tdd
- Rationale: the defect has a deterministic reproduction once the test double models the Azure CLI's location choice. TEST-6590, TEST-6591 and TEST-6592 are written first and observed failing on the pre-change tree (the stub refuses POST and PATCH on the project-level `pullRequests` location, as the real CLI does). TEST-6593 and TEST-6594 (docs and changelog) fail before their edits.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in the dedicated worktree `/Users/ales/Projects/aai-worktrees/azure-pr-write-transport` on branch `fix/azure-pr-write-transport`.
- User decision: worktree (caller-provided)
- Base ref: main
- Inline review scope: `origin/main...fix/azure-pr-write-transport`. In scope:
  - `.aai/scripts/lib/platform-adapter.mjs`, `.aai/scripts/release-finish.mjs` (the Azure refusal hint)
  - `tests/skills/lib/aai-release.test.mjs`, `tests/skills/lib/intake-doc-pr.test.mjs`
  - `tests/skills/test-aai-release-finish.sh`, `tests/skills/test-aai-release-cut.sh`
  - `docs/product/release-command-finish.md`, `CHANGELOG.md`
  - the intake and this spec
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3` (`docs/ai/docs-audit.yaml`). The change alters the host calls every Azure consumer's release and intake-documentation PR make. The full pipeline applies.

## Decisions

### D1: the cause, verified

`az devops invoke` takes an area and a resource name, not a location id. The extension (`azext_devops/dev/team/invoke.py`) scans every resource location whose area and resource name match and keeps one by version; the route parameters play no part in the choice. The Git area publishes more than one location named `pullRequests`: the repository-scoped one (Create `POST` and Update `PATCH`, `{project}/_apis/git/repositories/{repositoryId}/pullrequests[/{pullRequestId}]`) and the project-level one (Get Pull Request By Id, `GET {project}/_apis/git/pullrequests/{pullRequestId}`). When the CLI picks the project-level location, every POST and PATCH fails with "does not support http method", and every GET works. That matches the report. The release fixture and the intake-doc fixture accepted any `devops invoke` POST or PATCH, so neither modelled the failure.

### D2: the transport is `az rest` with an explicit repository-scoped URL

`write()` in `azureRelease()` runs:

```text
az rest --method <post|patch> --url <orgUrl>/<projectId>/_apis/git/repositories/<repositoryId>/pullrequests[/<n>] --url-parameters api-version=7.1 --resource 499b84ac-1321-427f-aa17-267ca6975798 --headers Content-Type=application/json --body @request.json --output json
```

- `<orgUrl>`, `<projectId>` and `<repositoryId>` come only from the bound repository (`repoView`): the organization URL built from the origin, and the two UUIDs the discovery verified. No free text enters the URL.
- `--resource` is the Azure DevOps Entra resource id, so `az rest` requests a token for Azure DevOps instead of ARM.
- `api-version` goes through `--url-parameters`, so the URL carries no `?`. Every argument matches `AZ_SAFE_ARG`, and the Windows launcher accepts it unchanged.
- The body file stays in the per-call temporary directory, mode 0600, removed in `finally`; `--body @request.json` reads it relative to that directory.
- `<n>` must be a positive safe integer. Anything else fails closed without a spawn.

Payloads do not change. Create sends `sourceRefName`, `targetRefName`, `title` and `description`. Edit sends `description`. Complete sends `status: completed`, `lastMergeSourceCommit: { commitId: <journal head> }` and `completionOptions: { mergeStrategy: squash, bypassPolicy: false, deleteSourceBranch: false }`. The server compares `lastMergeSourceCommit` with the source head at completion, so the merge stays bound to the exact head with no read-then-write race on our side.

Rejected:
- `az repos pr update --status completed --squash true`: it has no `lastMergeSourceCommit` precondition. A head re-read before the call leaves a race that the REST PATCH does not have.
- `az repos pr create` for create and `az rest` only for complete: two transports for one write group, with two output shapes. One transport keeps one refusal path.

### D3: what does not change

- Discovery and reads: `az repos show`, the organization-level `devops invoke --resource repositories` GET used for names the Windows launcher cannot carry, `az repos pr list`, `az repos pr show`, and the `pullRequestThreads` GET in `reviewThreads`.
- The refusals. A failed write still returns a non-zero status, and `release-finish.mjs` still refuses `azure-command`. Its message now names `az rest --method <method>` instead of `az devops invoke --area`, and its hint names `az login` before the extension and repository access (amended after review NB-1).
- Authentication. `az rest` uses the `az login` session. The release finish runs no Azure sign-in check before its push (`release-finish.mjs` calls `authStatus` only off Azure), so a setup with only an `az devops login` personal access token passes the reads, pushes the release branch, and then refuses `azure-command` at the PR write. The refusal fails closed and the same version resumes after `az login`; the hint names `az login`, and the product doc says so. An Azure sign-in check before the push is left to a follow-up (amended after review NB-1).

### D4: the test doubles model the location choice

Both Azure fixtures that answer the adapter's writes now behave like the CLI: `devops invoke --area git --resource pullRequests` with any method but GET exits 1 with the CLI's error. `az rest` is accepted only for the repository-scoped URL of the bound repository, with `--resource` set to the Azure DevOps id; a project-level URL with POST or PATCH is refused the same way. The release fixture's existing cases (TEST-5402 and the rest) run against that double unchanged in intent.

## Scope

1. `.aai/scripts/lib/platform-adapter.mjs`: `azureRelease().write()` per D2, with the Azure DevOps resource id as a named constant and a one-line comment that names the location trap. `.aai/scripts/release-finish.mjs`: the Azure `azure-command` hint names `az login` (D3).
2. `tests/skills/lib/aai-release.test.mjs`:
   - `azureTransport` models the location choice (D4) and reads the request body from `--body @file`;
   - the `creations` helper reads the method from either transport;
   - new TEST-6590 (adapter contract, posix and win32 launchers) and TEST-6591 (a confirmed Azure release over the modelled CLI).
3. `tests/skills/lib/intake-doc-pr.test.mjs`: TEST-006's Azure `az` stub models the location choice and the assertion expects `rest` with `post`; the case title also carries TEST-6592.
4. `tests/skills/test-aai-release-finish.sh`: wrappers `test_6590_adapter_write_contract`, `test_6591_azure_release_rest_writes`, `test_6592_intake_doc_azure_rest` and `test_6593_azure_transport_doc`, registered in `main()`; the header names this spec.
5. `tests/skills/test-aai-release-cut.sh`: `test_6594_changelog_entry` (this suite is the release dry-run reader), and the pinned case partition of TEST-6481 gains the five new names (67 in all).
6. `docs/product/release-command-finish.md`: the Azure section names the transport and the sign-in it needs.
7. `CHANGELOG.md`: one entry `## [unreleased] — fix: Azure release PRs are created, edited and completed through the repository-scoped REST endpoint`.

Out of scope:
- `.aai/scripts/platform.mjs` (operator merge executor) and its `az repos pr update` completion (`fu-azure-server-pinned-completion`).
- Organizations outside `dev.azure.com`; `repoView` binds only those today.
- Personal-access-token writes.

## Acceptance Criteria Mapping

- Intake "create, edit and complete reach the repository-scoped endpoint" maps to Spec-AC-01, Spec-AC-02 and Spec-AC-03.
- Intake "completion stays bound to the exact head" maps to Spec-AC-01 and Spec-AC-02.
- Intake "refusals and GET discovery stay" maps to Spec-AC-01 and Spec-AC-02.
- Intake "a contract test against a stub that rejects non-GET on the project-level location, red before the fix" maps to Spec-AC-01.
- The consumer-visible record maps to Spec-AC-04 and Spec-AC-05.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the Azure release adapter's `prCreate`, `prEdit` and `prMerge` run against a CLI double that refuses every non-GET request on the project-level `pullRequests` location THEN each SHALL exit 0, each argv SHALL equal `rest --method <post or patch> --url https://dev.azure.com/<org>/<projectId>/_apis/git/repositories/<repositoryId>/pullrequests[/<n>] --url-parameters api-version=7.1 --resource 499b84ac-1321-427f-aa17-267ca6975798 --headers Content-Type=application/json --body @request.json --output json`, the complete body SHALL carry `lastMergeSourceCommit.commitId` equal to the given head with squash, no policy bypass and no source-branch delete, no non-GET `devops invoke` SHALL be spawned, every argument SHALL pass the win32 launcher, AND a PR id that is not a positive integer SHALL fail with no spawn. | done | docs/ai/tdd/azure-pr-write-transport/red-6590.log, docs/ai/tdd/azure-pr-write-transport/green-6590.log, docs/ai/tdd/spec-azure-pr-write-transport/mutation-TEST-6590.txt | — | D2, D4. |
| Spec-AC-02 | WHEN a confirmed Azure release runs against the release fixture's CLI double (D4) THEN it SHALL exit 0 with one create and one complete, both sent with `az rest` to repository-scoped URLs, the complete body's `lastMergeSourceCommit` SHALL equal the release branch head the fixture holds, every `devops invoke` call SHALL use GET, AND the existing Azure release cases (TEST-5401 to TEST-5405, TEST-5411, TEST-5415, TEST-6456) SHALL pass against the same double; WHEN the double refuses every `az rest` call as signed out THEN the release SHALL exit 20 with `REFUSED: azure-command — az rest --method post did not succeed; check az login, the Azure DevOps CLI extension and repository access`, create no PR and no tag, AND a resume after sign-in SHALL finish with exit 0. | done | docs/ai/tdd/azure-pr-write-transport/red-6591.log, docs/ai/tdd/azure-pr-write-transport/green-6591.log, docs/ai/tdd/spec-azure-pr-write-transport/mutation-TEST-6591.txt, docs/ai/tdd/azure-pr-write-transport/red-5402.log, docs/ai/tdd/azure-pr-write-transport/green-5402.log, docs/ai/tdd/spec-azure-pr-write-transport/mutation-TEST-5402.txt | — | D3. |
| Spec-AC-03 | WHEN the intake documentation PR is submitted on an Azure origin against a CLI double that refuses non-GET `devops invoke` on `pullRequests` THEN it SHALL exit 0, print the Azure PR URL, and its host log SHALL hold one `rest` call with method `post` and no `--http-method POST`. | done | docs/ai/tdd/azure-pr-write-transport/red-6592.log, docs/ai/tdd/azure-pr-write-transport/green-6592.log, docs/ai/tdd/spec-azure-pr-write-transport/mutation-TEST-6592.txt | — | Second consumer of `prCreate`. |
| Spec-AC-04 | The product doc's Azure section SHALL name `az rest`, the repository-scoped path `_apis/git/repositories/`, and that writes need the `az login` session rather than an `az devops login` token alone. | done | docs/ai/tdd/azure-pr-write-transport/red-6593.log, docs/ai/tdd/azure-pr-write-transport/green-6593.log, docs/ai/tdd/spec-azure-pr-write-transport/mutation-TEST-6593.txt | — | D3. |
| Spec-AC-05 | `CHANGELOG.md` SHALL contain exactly one line `## [unreleased] — fix: Azure release PRs are created, edited and completed through the repository-scoped REST endpoint`, or, after a release rollup, the same title under a dated `## [vYYYY.MM.DD]` heading, with or without a same-day `.N` suffix. | done | docs/ai/tdd/azure-pr-write-transport/red-6594.log, docs/ai/tdd/azure-pr-write-transport/green-6594.log, docs/ai/tdd/spec-azure-pr-write-transport/mutation-TEST-6594.txt | — | Accepts the rolled form. |

## Implementation plan

Components: one function of the adapter, two test doubles, three new node cases plus one retitled, four suite wrappers, one doc paragraph and the changelog.

Test design:
- TEST-6590 binds an adapter to a fixture whose origin is `https://dev.azure.com/acme/proj/_git/repo`, with an injected runner that models the CLI (D4): `repos show` returns the repository, `devops invoke --resource pullRequests` with GET returns a PR and with any other method returns status 1 and "does not support http method", and `rest` accepts POST and PATCH only on the bound repository-scoped URL with the Azure DevOps `--resource`. It calls `repoView`, then `prCreate`, `prEdit` and `prMerge`, and asserts the exact argv of each, the bodies read from `options.cwd`, and that no non-GET `devops invoke` was attempted. It repeats with `hostPlatform: 'win32'` and asserts that every write argument passed `azSpawnSpec`. `prEdit` with `n` = 0, -1, 1.5 and '1' must return non-zero with no new runner call. RED on the pre-change tree: `prCreate` exits 1.
- TEST-6591 runs `makeAzureFixture()` with `--confirm`. It asserts exit 0, one create and one complete in the double's call log, both `rest` with repository-scoped URLs (`.../pullrequests` for create, `.../pullrequests/1` for complete), the complete body's `lastMergeSourceCommit.commitId` equal to the bare repository's release branch head before the merge, and only GET among `devops invoke` calls. RED on the pre-change tree: exit 20 with `REFUSED: azure-command`.
- TEST-6592 is TEST-006 of `intake-doc-pr.test.mjs` with the D4 double. RED on the pre-change tree: the submission fails.
- TEST-6593 greps the product doc for `az rest`, `_apis/git/repositories/` and `az login`.
- TEST-6594 counts the changelog heading, unreleased or rolled, including a same-day `.N` suffix (the sibling TEST-6565 gets the same widening).

## Test Plan

Every row names a directly executable command. Run suites with `env -u AAI_ROLE`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6590 | Spec-AC-01 | integration | tests/skills/test-aai-release-finish.sh | `bash tests/skills/test-aai-release-finish.sh test_6590_adapter_write_contract`; the adapter's exact write argv against the location-modelling double, posix and win32, head-bound complete body, invalid ids refused with no spawn. RED on the pre-change tree: prCreate exits 1. | sed:s/_apis\/git\/repositories\/\$\{bound\.repositoryId\}\/pullrequests/_apis\/git\/pullrequests/ in .aai/scripts/lib/platform-adapter.mjs sends the writes to the project-level location again | green |
| TEST-6591 | Spec-AC-02 | integration | tests/skills/test-aai-release-finish.sh | `bash tests/skills/test-aai-release-finish.sh test_6591_azure_release_rest_writes`; a confirmed Azure release creates and completes over az rest, bound to the branch head; reads stay GET. RED on the pre-change tree: exit 20, azure-command. | sed:s/_apis\/git\/repositories\/\$\{bound\.repositoryId\}\/pullrequests/_apis\/git\/pullrequests/ in .aai/scripts/lib/platform-adapter.mjs sends the writes to the project-level location again | green |
| TEST-5402 | Spec-AC-02 | integration | tests/skills/test-aai-release-finish.sh | `bash tests/skills/test-aai-release-finish.sh test_5402_azure_exact_head`; the existing exact-head, policy, duplicate, delayed and identity cases pass against the location-modelling double. RED on the pre-change tree: azure-command. | sed:s/'--resource', AZURE_DEVOPS_RESOURCE, // in .aai/scripts/lib/platform-adapter.mjs drops the Azure DevOps token resource | green |
| TEST-6592 | Spec-AC-03 | integration | tests/skills/test-aai-release-finish.sh | `bash tests/skills/test-aai-release-finish.sh test_6592_intake_doc_azure_rest`; the intake documentation PR on Azure is created with az rest POST. RED on the pre-change tree: submission fails. | sed:s/_apis\/git\/repositories\/\$\{bound\.repositoryId\}\/pullrequests/_apis\/git\/pullrequests/ in .aai/scripts/lib/platform-adapter.mjs sends the writes to the project-level location again | green |
| TEST-6593 | Spec-AC-04 | integration | tests/skills/test-aai-release-finish.sh | `bash tests/skills/test-aai-release-finish.sh test_6593_azure_transport_doc`; the product doc names az rest, the repository-scoped path and the az login need. RED on the pre-change tree: absent. | sed:s/through `az rest`/through `az devops invoke`/ in docs/product/release-command-finish.md names the old transport | green |
| TEST-6594 | Spec-AC-05 | integration | tests/skills/test-aai-release-cut.sh | `bash tests/skills/test-aai-release-cut.sh test_6594_changelog_entry`; exactly one matching heading, unreleased or dated. RED on the pre-change tree: no heading. | sed:s/through the repository-scoped REST endpoint/through az devops invoke/ in CHANGELOG.md breaks the heading | green |

Coverage reasoning: one representative per failure class.
- A write reaches a GET-only location: TEST-6590 (adapter boundary), TEST-6591 (release seam), TEST-6592 (intake-doc seam).
- The complete loses its head binding or its completion options: TEST-6590 (exact body) and TEST-6591 (body against the fixture's branch head).
- The token is requested for the wrong resource: TEST-6590 (exact argv) and TEST-5402 (the double refuses a write without the Azure DevOps resource).
- The Windows launcher refuses the new argv: TEST-6590 (win32 pass).
- A malformed PR id reaches a URL: TEST-6590 (no spawn).
- The docs and the changelog record: TEST-6593 and TEST-6594.

Residual risks:
- No test talks to a live Azure DevOps service. The double models the location choice from the CLI source and the REST reference; the first real Azure release is the live proof (`fu-azure-live-proof-on-adoption`).
- `az rest` needs an `az login` session. A personal-access-token-only setup cannot write; it could not before either, and the product doc says so.
- An `az` release that changes how `az rest` reads `--body @file` or `--url-parameters` would be caught only live.

## Verification

- RED: TEST-6590, TEST-6591, TEST-5402, TEST-6592, TEST-6593 and TEST-6594 fail on the pre-change tree. Logs go under `docs/ai/tdd/azure-pr-write-transport/`.
- Mutation: one `node .aai/scripts/mutation-run.mjs` record per Test Plan row with verdict RED, and `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- GREEN: every Test Plan command exits 0. In addition, `env -u AAI_ROLE bash tests/skills/test-aai-release-finish.sh`, `env -u AAI_ROLE bash tests/skills/test-aai-release-cut.sh`, `env -u AAI_ROLE bash tests/skills/test-aai-release.sh` and `env -u AAI_ROLE bash tests/skills/test-aai-intake-doc-pr.sh` each pass whole; the release suites' measured runtimes stay under 900 s.
- Spec: `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- Suites: selected plus CORE each round, and one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- PASS criteria: all TEST rows green with RED or mutation evidence, and all Spec-AC rows terminal with evidence.

## Evidence contract

- Implementation: RED, GREEN and mutation logs under `docs/ai/tdd/azure-pr-write-transport/`, the reconciled AC Status and Test Plan tables, and measured suite runtimes.
- Validation: an independent re-run of each command, and an independent reproduction of the refused POST on the pre-change tree against the double. One `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.
- Review: an AC walk over the inline review scope. Confirm that the reads and refusals are unchanged, that no URL part comes from unbound text, and that the complete stays head-bound.

### Evidence by strategy

| Strategy | Evidence this spec may demand |
|----------|-------------------------------|
| tdd | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the verification above; mutation records prove bite |
