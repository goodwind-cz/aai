---
id: intake-documentation-pr
type: product
capability: intake-documentation-pr
status: current
delivered_by:
  - intake-documentation-pr
spec: docs/specs/SPEC-0344-spec-intake-documentation-pr.md
updated: 2026-12-04
---

# Submit an intake for review

## What it does

Submit a requirement, issue, or change request as a documentation pull request against the current remote `main`. AAI prepares the branch in a separate checkout and publishes the numbered intake with the generated documentation pages it updates. The intake stays in draft status so implementation can start independently later.

## How to use it

Ask Codex to run `/aai-intake --submit` and describe the request. AAI saves and checks the intake, then returns the pull request URL. Submission uses the project's configured GitHub or Azure Repos access. Plain `/aai-intake` still saves a local draft.

Review the published intake. From a checkout at the PR head, use `/aai-merge <PR>` for a directed merge. The merge preflight checks the exact PR head against the current remote `main`. It refuses added, removed, or changed submodule pins, unexpected files, and a branch whose base has gone stale.

## Data model

The intake keeps its original slug and draft status. The allocator assigns its display number from the target repository. A deterministic submission branch identifies the open PR so retrying the same intake can recover it. If the provider has yet to confirm an earlier create request, a retry looks for that PR and reports the unconfirmed result while the lookup is empty.

## Interfaces and contracts

- `/aai-intake --submit` submits the accepted intake artifact and reports the confirmed open PR.
- `/aai-merge <PR>` checks intake PRs before offering a pinned merge command.

## Limits and non-goals

For hosted merges of `codex/intake/*` branches, configure a required GitHub status check or an Azure Repos build validation policy using the trusted AAI layer. Fetch the current target commit and the exact submitted source commit before calling the guard. Use the intake path from the PR's documentation diff.

```bash
node .aai/scripts/intake-doc-guard.mjs --base "$MAIN_SHA" --head "$CHECKED_HEAD_SHA" \
  --expect-head "$PR_HEAD_SHA" --intake "$INTAKE_PATH"
```

`MAIN_SHA` is the current remote main commit. `CHECKED_HEAD_SHA` is the commit the job inspected and `PR_HEAD_SHA` is the source commit from the provider. Require an up-to-date branch or equivalent merge validation so a stale result cannot authorize a different merge candidate.

## Links

- Request: [Submit an intake as a documentation pull request](../issues/CHANGE-0286-intake-documentation-pr.md)
- Spec: [Intake documentation PR](../specs/SPEC-0344-spec-intake-documentation-pr.md)
