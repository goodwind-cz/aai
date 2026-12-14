---
id: intake-documentation-pr
type: product
capability: intake-documentation-pr
status: current
delivered_by:
  - intake-documentation-pr
  - intake-lands-on-main
  - intake-merge-fallback
spec: docs/specs/SPEC-0344-spec-intake-documentation-pr.md
updated: 2026-12-04
---

# Every intake lands on main at once

## What it does

Every requirement, issue, or change request reaches `main` and `docs/INDEX.md` as soon as it is written. `/aai-intake` submits it as a documentation pull request against the current remote `main`. AAI prepares the branch in a separate checkout and publishes the numbered intake with the generated documentation pages it updates. On GitHub it then turns on auto-merge, so the PR merges by itself once the required checks of `main` pass. Where the repository does not allow auto-merge, AAI waits for the PR's checks itself and merges the PR when they pass, so no repository setting is needed. The intake stays in draft status. Planning and implementation happen afterwards, in their own branch or worktree.

A read-only detector finds intakes that never made it: intakes on a remote branch, in an open or closed-unmerged pull request, or only on one machine.

## How to use it

Run `/aai-intake` and describe the request. AAI saves and checks the intake, opens the pull request and reports one of three outcomes:

- Exit 0: the PR is merged, or auto-merge is enabled (`gh pr merge --auto --squash`, pinned to the submitted commit). Nothing else to do.
- Exit 4: the PR is open but not merged. The output names the reason: a failed check, a required review, a refused merge, checks that did not finish in time, `intake.merge: wait`, a PR whose file list holds anything besides the intake and its generated pages, or Azure Repos, which has no auto-merge in this helper. The PR waits for a human merge.
- Exit 3: no PR was opened, for example with no remote, no `gh`, failed authentication or no network. The intake stays local, and the docs index is regenerated locally.

When GitHub refuses auto-merge (for example because "Allow auto-merge" is off), the helper prints the refusal and then `INTAKE WAIT ...`. It polls the PR's checks: every 15 seconds, or more often for a short cap. When no check is pending, at least one passed and GitHub reports the PR as mergeable (`mergeStateStatus` `CLEAN`, `HAS_HOOKS` or `UNSTABLE`), it merges once with `gh pr merge --squash --match-head-commit <submitted commit>` then re-reads the PR and prints `INTAKE MERGED` only when GitHub reports it merged. A merge queue may only enqueue the PR; one still open at the cap ends with exit 4, `the merge was accepted but the PR did not merge within N min`, marker kept. It never uses `--admin` and never `--auto`, and it never merges a PR GitHub reports as `BLOCKED`, so branch protection still decides, even for an admin token. A PR that stays `BLOCKED` ends at the cap with `branch protection still blocks the merge after N min`; `BEHIND`, `DIRTY` or `DRAFT` end the wait at once. The pending marker is written before the wait starts, so a run stopped while waiting still leaves the intake visibly pending. A PR with no checks at all is merged after a settle window of one minute (or half the cap, if that is shorter). The wait stops early, with exit 4, when a check fails, when branch protection requires a review, or when the PR is closed or its head moves. It also stops when the checks did not finish within the cap: the reason then reads `checks did not finish within N min`.

### The `intake.merge` setting

Each project chooses how the intake PR merges in its own `docs/ai/project-config.yaml`:

```yaml
intake:
  merge: auto              # auto | wait | local
  merge_wait_minutes: 30   # minutes, greater than 0, at most 1440
```

- `auto` (the default, also without the file or the section): auto-merge, and where the host refuses it, wait for the checks and merge.
- `wait`: open the PR only and leave the merge to a human. The run exits 4 with the reason `intake.merge is wait; the PR waits for a human merge` and leaves the pending marker.
- `local`: the same as `/aai-intake --local`.
- `merge_wait_minutes`: how long the helper waits for the checks, default 30. A decimal such as `0.5` is allowed.

An invalid value is an error: the submission refuses with exit 3 and names the key and the allowed values. It never falls back to a default.

Exits 3 and 4 leave a pending marker, so the intake is reported until it reaches `main`. `/aai-intake --submit` still works and means the same as the default. To stay offline on purpose, run `/aai-intake --local`: the intake is saved and indexed locally, and a pending marker is left.

Work on the intake starts from `main` once the numbered intake is there. Do not commit the local DRAFT copy on a work branch. If a ride started before the merge, rebase it onto `main` once the merge lands and delete the copy.

To see stranded intakes, run `node .aai/scripts/intake-stranded.mjs`. Add `--prs` to include pull requests, or `--json` for machine output. The full `/aai-docs-audit` report lists the branch and marker findings under "Stranded intakes (not on main)". An intake already decided in `docs/ai/decisions.jsonl` is not stranded: a `type: "decision"` record whose `source_path` equals the intake's path and whose `source_branch` equals its branch (for a pull request, the head branch) acknowledges it. Acknowledged intakes leave the list, the report and the aai-live panel; `--json` carries them under `acknowledged` (id, path, source, where, verdict). A pending marker is never acknowledged, and a malformed decisions line is skipped.

To merge an intake PR by hand from a checkout at the PR head, use `/aai-merge <PR>`. The merge preflight checks the exact PR head against the current remote `main`. It refuses added, removed, or changed submodule pins, unexpected files, and a branch whose base has gone stale.

## Data model

The intake keeps its original slug and draft status. The allocator assigns its display number from the target repository. A deterministic submission branch identifies the open PR so retrying the same intake can recover it. If the provider has yet to confirm an earlier create request, a retry looks for that PR and reports the unconfirmed result while the lookup is empty.

A pending marker is written atomically as one JSON file per intake id in `.git/aai/intake-pending/<id>.json`, with the fields `v`, `id`, `path`, `reason` and `at`. It is shared by every worktree of the clone and is never committed. A successful submission with auto-merge removes it.

## Interfaces and contracts

- `/aai-intake` (and its alias `--submit`) runs `intake-doc-submit.mjs --path <draft>`. It prints `INTAKE PR <url>`, then `INTAKE AUTO-MERGE enabled ...` (exit 0) or `INTAKE AUTO-MERGE unavailable: <reason>`. After a host refusal it prints `INTAKE WAIT ...` and then `INTAKE MERGED ...` (exit 0) or `INTAKE MERGE unavailable: <reason>` (exit 4). Other refusals end with exit 4 at once. A refusal prints `INTAKE SUBMIT REFUSE <reason>` (exit 3). Exits 3 and 4 add `INTAKE PENDING <marker>`.
- `/aai-intake --local` runs `intake-doc-submit.mjs --local --path <draft>`. It prints `INTAKE LOCAL <path>` and `INTAKE PENDING <marker>`, exits 0 and makes no network call.
- Auto-merge is requested, and the helper's own merge is reachable, only when the PR's file list on the host is the numbered intake plus `docs/INDEX.md`, `docs/INDEX.violations.md`, `docs/ai/overview.html`, `docs/ai/overview-data.json` or `docs/USER_GUIDE.md`. It is the one pull request an AAI script merges without an operator.
- `docs/ai/project-config.yaml` section `intake:` with `merge` (`auto`, `wait` or `local`, default `auto`) and `merge_wait_minutes` (default 30), read by `lib/project-config.mjs` (`intakeSettings`).
- `node .aai/scripts/intake-stranded.mjs [--json] [--prs] [--input <file>] [--limit <n>]` reads already-fetched refs, the pending markers and, with `--prs`, `gh pr list`. It never fetches or writes anything and exits 0. A damaged marker is still listed, named by its file name. Without a working `gh` it prints `NOTE pull requests not scanned: <reason>`.
- `/aai-merge <PR>` checks intake PRs before offering a pinned merge command.

## Limits and non-goals

Host auto-merge needs "Allow auto-merge" in the GitHub repository settings; without it the helper waits and merges itself. Either way, without a required check on `main` the PR can merge before slow checks have started. While the helper waits, `/aai-intake` takes longer, up to `merge_wait_minutes`. The aai-live page lets a submission run for `merge_wait_minutes` plus 10 minutes, so it never ends a wait that is still within the cap; when the PR does not merge it shows why. The detector sees remote branches only as of the last `git fetch --prune`. It does not move or submit anything itself.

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
- Request: [Intake PR merges itself without the "Allow auto-merge" setting](../issues/CHANGE-0303-intake-merge-fallback.md)
