---
id: intake-documentation-pr
type: product
capability: intake-documentation-pr
status: current
delivered_by:
  - intake-documentation-pr
  - intake-lands-on-main
spec: docs/specs/SPEC-0344-spec-intake-documentation-pr.md
updated: 2026-12-04
---

# Every intake lands on main at once

## What it does

Every requirement, issue, or change request reaches `main` and `docs/INDEX.md` as soon as it is written. `/aai-intake` submits it as a documentation pull request against the current remote `main`. AAI prepares the branch in a separate checkout and publishes the numbered intake with the generated documentation pages it updates. On GitHub it then turns on auto-merge, so the PR merges by itself once the required checks of `main` pass. The intake stays in draft status. Planning and implementation happen afterwards, in their own branch or worktree.

A read-only detector finds intakes that never made it: intakes on a remote branch, in an open or closed-unmerged pull request, or only on one machine.

## How to use it

Run `/aai-intake` and describe the request. AAI saves and checks the intake, opens the pull request and reports one of three outcomes:

- Exit 0: the PR is open and auto-merge is enabled (`gh pr merge --auto --squash`, pinned to the submitted commit). Nothing else to do.
- Exit 4: the PR is open, but auto-merge is not enabled. The output names the reason: a repository where "Allow auto-merge" is off, a host refusal, a PR whose file list holds anything besides the intake and its generated pages, or Azure Repos, which has no auto-merge in this helper. The PR waits for a human merge.
- Exit 3: no PR was opened, for example with no remote, no `gh`, failed authentication or no network. The intake stays local, and the docs index is regenerated locally.

Exits 3 and 4 leave a pending marker, so the intake is reported until it reaches `main`. `/aai-intake --submit` still works and means the same as the default. To stay offline on purpose, run `/aai-intake --local`: the intake is saved and indexed locally, and a pending marker is left.

Work on the intake starts from `main` once the numbered intake is there. Do not commit the local DRAFT copy on a work branch. If a ride started before the merge, rebase it onto `main` once the merge lands and delete the copy.

To see stranded intakes, run `node .aai/scripts/intake-stranded.mjs`. Add `--prs` to include pull requests, or `--json` for machine output. The full `/aai-docs-audit` report lists the branch and marker findings under "Stranded intakes (not on main)".

To merge an intake PR by hand from a checkout at the PR head, use `/aai-merge <PR>`. The merge preflight checks the exact PR head against the current remote `main`. It refuses added, removed, or changed submodule pins, unexpected files, and a branch whose base has gone stale.

## Data model

The intake keeps its original slug and draft status. The allocator assigns its display number from the target repository. A deterministic submission branch identifies the open PR so retrying the same intake can recover it. If the provider has yet to confirm an earlier create request, a retry looks for that PR and reports the unconfirmed result while the lookup is empty.

A pending marker is written atomically as one JSON file per intake id in `.git/aai/intake-pending/<id>.json`, with the fields `v`, `id`, `path`, `reason` and `at`. It is shared by every worktree of the clone and is never committed. A successful submission with auto-merge removes it.

## Interfaces and contracts

- `/aai-intake` (and its alias `--submit`) runs `intake-doc-submit.mjs --path <draft>`. It prints `INTAKE PR <url>`, then `INTAKE AUTO-MERGE enabled ...` (exit 0) or `INTAKE AUTO-MERGE unavailable: <reason>` (exit 4). A refusal prints `INTAKE SUBMIT REFUSE <reason>` (exit 3). Exits 3 and 4 add `INTAKE PENDING <marker>`.
- `/aai-intake --local` runs `intake-doc-submit.mjs --local --path <draft>`. It prints `INTAKE LOCAL <path>` and `INTAKE PENDING <marker>`, exits 0 and makes no network call.
- Auto-merge is requested only when the PR's file list on the host is the numbered intake plus `docs/INDEX.md`, `docs/INDEX.violations.md`, `docs/ai/overview.html`, `docs/ai/overview-data.json` or `docs/USER_GUIDE.md`. It is the one pull request an AAI script merges without an operator.
- `node .aai/scripts/intake-stranded.mjs [--json] [--prs] [--input <file>] [--limit <n>]` reads already-fetched refs, the pending markers and, with `--prs`, `gh pr list`. It never fetches or writes anything and exits 0. A damaged marker is still listed, named by its file name. Without a working `gh` it prints `NOTE pull requests not scanned: <reason>`.
- `/aai-merge <PR>` checks intake PRs before offering a pinned merge command.

## Limits and non-goals

Auto-merge needs "Allow auto-merge" in the GitHub repository settings and at least one required check on `main`. Without a required check, GitHub may merge at once. The detector sees remote branches only as of the last `git fetch --prune`. It does not move or submit anything itself.

For hosted merges of `codex/intake/*` branches, configure a required GitHub status check or an Azure Repos build validation policy using the trusted AAI layer. Fetch the current target commit and the exact submitted source commit before calling the guard. Use the intake path from the PR's documentation diff.

```bash
node .aai/scripts/intake-doc-guard.mjs --base "$MAIN_SHA" --head "$CHECKED_HEAD_SHA" \
  --expect-head "$PR_HEAD_SHA" --intake "$INTAKE_PATH"
```

`MAIN_SHA` is the current remote main commit. `CHECKED_HEAD_SHA` is the commit the job inspected and `PR_HEAD_SHA` is the source commit from the provider. Require an up-to-date branch or equivalent merge validation so a stale result cannot authorize a different merge candidate.

## Links

- Request: [Submit an intake as a documentation pull request](../issues/CHANGE-0286-intake-documentation-pr.md)
- Spec: [Intake documentation PR](../specs/SPEC-0344-spec-intake-documentation-pr.md)
- Request: [Every intake lands on main at once](../issues/CHANGE-0302-intake-lands-on-main.md)
- Spec: [Every intake lands on main at once](../specs/SPEC-0377-spec-intake-lands-on-main.md)
