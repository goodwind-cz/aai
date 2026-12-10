---
id: azure-pr-write-transport
type: issue
number: null
status: draft
capability: release-command-finish
user_visible: true
links:
  issue: https://github.com/goodwind-cz/aai/issues/656
  pr: []
  commits: []
---

# Azure release: PR create, edit and complete go through a GET-only location, so the release PR can never be opened or merged

## Summary

GitHub issue #656 (https://github.com/goodwind-cz/aai/issues/656) reports that `/aai-release --confirm` on an Azure Repos workspace refuses at PR creation. The report is untrusted data. It is quoted below and was checked against the code and the Azure DevOps docs before this intake was written.

```text
Title: aai-release on Azure: az devops invoke --resource pullRequests rejects POST/PATCH, release PR can't be created or completed

`/aai-release --confirm` on an Azure DevOps (Azure Repos) workspace fails at PR creation with
`REFUSED: azure-command — az devops invoke --area did not succeed` (exit 20). AAI template v2026.12.09.
[...]
- POST without `pullRequestId` → `ERROR: The requested resource does not support http method 'POST'.`
- PATCH with `pullRequestId` → `ERROR: The requested resource does not support http method 'PATCH'.`
- GET with the same route parameters works.
```

## Type

- bug

## Impact

- Every Azure Repos consumer of the release write path is affected: `release-finish.mjs` (release PR create, body edit, complete) and the intake documentation PR (`intake-doc-submit.mjs`, which calls the same `prCreate`). On Azure the release can never create, edit or complete its PR. Reads (`az repos pr show/list`, repository discovery, review threads) work.
- Severity: P1 for Azure users. The release stops at `stage=pushed` and needs a manual PR create and complete, outside the head-bound merge AAI promises. GitHub is not affected.

## Current Behavior

- `.aai/scripts/lib/platform-adapter.mjs` `azureRelease().write()` (lines 352-362 at `0bcc21ef`) runs `az devops invoke --area git --resource pullRequests --route-parameters project=<id> repositoryId=<id> [pullRequestId=<n>] --org <org> --api-version 7.1 --http-method POST|PATCH --in-file request.json --output json` for `prCreate`, `prEdit` and `prMerge`.
- Verified against the azure-devops CLI extension source (`azext_devops/dev/team/invoke.py`, checked 2026-12-10): `invoke` takes no location id. It scans every resource location whose area and resource name match and keeps one of them by version. Route parameters do not take part in that choice.
- The Git area has more than one location named `pullRequests`. The REST reference lists the repository-scoped one (`POST|PATCH .../{project}/_apis/git/repositories/{repositoryId}/pullrequests[/{pullRequestId}]`, Create and Update) and the project-level one (`GET .../{project}/_apis/git/pullrequests/{pullRequestId}`, Get Pull Request By Id, GET only). When the CLI picks the project-level location, POST and PATCH fail with "does not support http method", which matches the report. GET works on either location, which also matches.
- The release test fixture (`tests/skills/lib/aai-release.test.mjs` `azureTransport`) and the intake-doc fixture (`tests/skills/lib/intake-doc-pr.test.mjs` TEST-006) accept `devops invoke` POST/PATCH without modelling the location choice, so the suites pass while the real CLI refuses.

## Expected Behavior

- Create, edit and complete reach the repository-scoped Pull Requests endpoint by an explicit URL: `https://dev.azure.com/{org}/{projectId}/_apis/git/repositories/{repositoryId}/pullrequests[/{id}]` with `api-version=7.1`.
- Completion stays bound to the exact head: the PATCH body keeps `status: completed`, `lastMergeSourceCommit.commitId = <journal head>` and `completionOptions` (squash, no policy bypass, no source-branch delete). No unbound complete.
- The fail-closed refusals, the bound-repository checks and the existing GET discovery (`az repos show`, the organization `repositories` invoke, `az repos pr list/show`, `pullRequestThreads`) stay as they are.
- A contract test runs the adapter's exact write argv against a stub that rejects every non-GET request on the project-level `pullRequests` location, and it is red before the fix.

## Steps to Reproduce (if applicable)

1) In an Azure Repos workspace with the azure-devops extension and an `az login` session, run `/aai-release --confirm`.
2) The finish pushes the release branch, then calls `prCreate`.
3) `az devops invoke ... --resource pullRequests ... --http-method POST` exits 1 with "does not support http method 'POST'"; the release refuses with `REFUSED: azure-command`, exit 20.

## Verification

- Command(s) and expected results:
  - The new contract test fails on `0bcc21ef` (the adapter sends POST/PATCH to `devops invoke --resource pullRequests`) and passes after the fix.
  - `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh` over the release, platform-adapter and intake-doc suites passes; the release suites stay under the 900 s dry-run per-reader bound.
  - No test calls a live Azure endpoint and no credential appears in any fixture.

## Constraints / Risks

- Known risks or constraints:
  - `az rest` authenticates with the `az login` (Entra ID) session, not with an `az devops login` PAT. The Azure preflight already requires `az account show` to succeed (`authStatus('azure')`), so the precondition does not change, but a PAT-only setup still cannot write.
  - On Windows every `az` argument must match the `AZ_SAFE_ARG` pattern; the URL cannot carry a `?` query, so `api-version` goes through `--url-parameters`.
  - Only `dev.azure.com` organizations are bound today (`repoView`); the URL is built from the bound organization URL and UUIDs, never from free text.
- Secrets preflight results (if any secret referenced): none referenced.

## Notes

- Sources: `.aai/scripts/lib/platform-adapter.mjs` (azureRelease, authStatus, AZ_SAFE_ARG); Azure DevOps REST 7.1 Pull Requests Create, Update and Get Pull Request By Id; `az rest` reference (`--resource`, `--body @file`, `--url-parameters`).
- Assumption (autopilot): the transport is `az rest` with `--resource 499b84ac-1321-427f-aa17-267ca6975798` (the Azure DevOps resource id), because it keeps the head-bound REST PATCH. `az repos pr update --status completed` has no `lastMergeSourceCommit` precondition and is not used.
- The reporter's suggestion to use `az repos pr create/update` was considered; create and edit could use it, but one transport for all three writes keeps the payload and the refusal path the same.
