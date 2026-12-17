---
id: intake-documentation-pr
type: product
capability: intake-documentation-pr
status: current
delivered_by:
  - intake-documentation-pr
  - intake-lands-on-main
  - intake-merge-fallback
  - intake-push-to-main
spec: docs/specs/SPEC-0344-spec-intake-documentation-pr.md
updated: 2026-12-17
---

# Every intake lands on main at once

## What it does

Every requirement, issue, or change request reaches `main` and `docs/INDEX.md` as soon as it is written. `/aai-intake` prepares one commit in a separate checkout of the current remote `main`: the numbered intake plus the generated documentation pages it updates, nothing else. By default (`intake.merge: push`) it pushes that commit straight to `main`, which takes seconds and needs no pull request. When `main` refuses the push (branch protection, a ruleset or a missing permission), AAI opens a documentation pull request with the same commit instead. On GitHub it then turns on auto-merge, so the PR merges by itself once the required checks of `main` pass. Where the repository does not allow auto-merge, a background process waits for the PR's checks and merges the PR when they pass, so the agent does not wait and no repository setting is needed. The intake stays in draft status. Planning and implementation happen afterwards, in their own branch or worktree.

A read-only detector finds intakes that never made it: intakes on a remote branch, in an open or closed-unmerged pull request, or only on one machine.

## How to use it

Run `/aai-intake` and describe the request. AAI saves and checks the intake, pushes it or opens the pull request, and reports one of three outcomes:

- Exit 0: the intake was pushed to `main` (`INTAKE PUSHED main <commit> <path>`), or the PR is merged, auto-merge is enabled (`gh pr merge --auto --squash`, pinned to the submitted commit), or a background process will merge it (`INTAKE MERGE deferred ...`). Nothing else to do.
- Exit 4: the PR is open but not merged. The output names the reason: a failed check, a required review, a refused merge, checks that did not finish in time, `intake.merge: wait`, a PR whose file list holds anything besides the intake and its generated pages, or Azure Repos, which has no auto-merge in this helper. The PR waits for a human merge.
- Exit 3: no PR was opened, for example with no remote, no `gh`, failed authentication or no network. The intake stays local, and the docs index is regenerated locally.

### Push first

With `intake.merge: push` (the default) the helper pushes the intake commit with a plain `git push` to `refs/heads/main`: never `--force`, never `--force-with-lease`, so a commit someone else pushed is never overwritten. It decides from the push result alone. It does not read GitHub's branch protection or rulesets API, which answers HTTP 403 on a private repository on GitHub's free plan; such a 403 is never an error here.

- Accepted: it prints `INTAKE PUSHED main <commit> <path>` and exits 0. No PR, no CI run for the intake itself.
- Rejected as `non-fast-forward` (someone pushed to `main` meanwhile): it fetches `main` once, numbers the intake again (a concurrent intake of the same type may have taken the number), regenerates the pages and pushes once more. A second rejection falls back to the PR, built again on the newest `main`.
- Refused for any other reason: it prints `INTAKE PUSH refused (<reason>): <git's text>` and falls back to the PR. The reason is `protected` for a refusal by the remote (GitHub `GH006` protected branch, `GH013` rulesets, Azure `TF402455`, any pre-receive refusal), `permission` for HTTP 403 or "Permission denied", and `unknown` for anything else. It never retries or forces a refused push.

On the PR fallback, when GitHub refuses auto-merge, the helper does not wait. It writes the pending marker (`waiting in the background for the checks of PR #<n>, then merge`), starts a detached process of itself, prints `INTAKE MERGE deferred: a background process waits for the checks of PR #<n>, then merges (log <file>)` and exits 0. The background process waits exactly as `intake.merge: auto` does below (same checks, same cap, same pinned merge) and removes the marker when the PR merged, or rewrites it with the reason. Its output goes to `.git/aai/intake-pending/<id>.log`. If it is stopped (a reboot), the marker stays, so `intake-stranded`, the docs audit and aai-live keep showing the intake; submitting it again resumes from the existing branch and PR.

An unprotected `main` therefore gets the intake without any CI run. The local checks ran before the push (the allocator and the intake guard below), but downstream projects should run `docs-audit` and the doc-numbering guards on `main` itself, for example in a CI job on every push to `main`. This repository does (the doc-numbering guards job).

### Waiting for the checks (`intake.merge: auto`)

When GitHub refuses auto-merge (for example because "Allow auto-merge" is off), the helper prints the refusal and then `INTAKE WAIT ...`. It polls the PR's checks: every 15 seconds, or more often for a short cap. When no check is pending, at least one passed and GitHub reports the PR as mergeable (`mergeStateStatus` `CLEAN`, `HAS_HOOKS` or `UNSTABLE`), it merges once with `gh pr merge --squash --match-head-commit <submitted commit>` then re-reads the PR and prints `INTAKE MERGED` only when GitHub reports it merged. A merge queue may only enqueue the PR; one still open at the cap ends with exit 4, `the merge was accepted but the PR did not merge within N min`, marker kept. It never uses `--admin` and never `--auto`, and it never merges a PR GitHub reports as `BLOCKED`, so branch protection still decides, even for an admin token. A PR that stays `BLOCKED` ends at the cap with `branch protection still blocks the merge after N min`; `BEHIND`, `DIRTY` or `DRAFT` end the wait at once. The pending marker is written before the wait starts, so a run stopped while waiting still leaves the intake visibly pending. A PR with no checks at all is merged after a settle window of one minute (or half the cap, if that is shorter). The wait stops early, with exit 4, when a check fails, when branch protection requires a review, or when the PR is closed or its head moves. It also stops when the checks did not finish within the cap: the reason then reads `checks did not finish within N min`.

### The `intake.merge` setting

Each project chooses how the intake PR merges in its own `docs/ai/project-config.yaml`:

```yaml
intake:
  merge: push              # push | auto | wait | local
  merge_wait_minutes: 30   # minutes, greater than 0, at most 1440
```

- `push` (the default, also without the file or the section): push the intake commit straight to `main`; where `main` refuses it, open the PR, request auto-merge and, where the host refuses that, merge from a background process.
- `auto`: always open the PR; auto-merge, and where the host refuses it, wait for the checks in the foreground and merge.
- `wait`: open the PR only and leave the merge to a human. The run exits 4 with the reason `intake.merge is wait; the PR waits for a human merge` and leaves the pending marker.
- `local`: the same as `/aai-intake --local`.
- `merge_wait_minutes`: how long the helper (with `auto`) or its background process (with `push`) waits for the checks, default 30. A decimal such as `0.5` is allowed.

An invalid value is an error: the submission refuses with exit 3 and names the key and the allowed values. It never falls back to a default.

Exits 3 and 4 leave a pending marker, so the intake is reported until it reaches `main`. `/aai-intake --submit` still works and means the same as the default. To stay offline on purpose, run `/aai-intake --local`: the intake is saved and indexed locally, and a pending marker is left.

Work on the intake starts from `main` once the numbered intake is there. Do not commit the local DRAFT copy on a work branch. If a ride started before the merge, rebase it onto `main` once the merge lands and delete the copy.

To see stranded intakes, run `node .aai/scripts/intake-stranded.mjs`. Add `--prs` to include pull requests, or `--json` for machine output. The full `/aai-docs-audit` report lists the branch and marker findings under "Stranded intakes (not on main)". An intake already decided in `docs/ai/decisions.jsonl` is not stranded: a `type: "decision"` record whose `source_path` equals the intake's path and whose `source_branch` equals its branch (for a pull request, the head branch) acknowledges it. Acknowledged intakes leave the list, the report and the aai-live panel; `--json` carries them under `acknowledged` (id, path, source, where, verdict). A pending marker is never acknowledged, and a malformed decisions line is skipped.

To merge an intake PR by hand from a checkout at the PR head, use `/aai-merge <PR>`. The merge preflight checks the exact PR head against the current remote `main`. It refuses added, removed, or changed submodule pins, unexpected files, and a branch whose base has gone stale.

## Data model

The intake keeps its original slug and draft status. The allocator assigns its display number from the target repository. A deterministic submission branch identifies the open PR so retrying the same intake can recover it. If the provider has yet to confirm an earlier create request, a retry looks for that PR and reports the unconfirmed result while the lookup is empty.

A pending marker is written atomically as one JSON file per intake id in `.git/aai/intake-pending/<id>.json`, with the fields `v`, `id`, `path`, `reason` and `at`. It is shared by every worktree of the clone and is never committed. A successful submission with auto-merge removes it.

## Interfaces and contracts

- `/aai-intake` (and its alias `--submit`) runs `intake-doc-submit.mjs --path <draft>`. With `push` it prints `INTAKE PUSHED main <commit> <path>` (exit 0), or `INTAKE PUSH refused (<reason>): <text>` and continues with the PR; a deferred merge prints `INTAKE MERGE deferred: ...` (exit 0). For a PR it prints `INTAKE PR <url>`, then `INTAKE AUTO-MERGE enabled ...` (exit 0) or `INTAKE AUTO-MERGE unavailable: <reason>`. After a host refusal it prints `INTAKE WAIT ...` and then `INTAKE MERGED ...` (exit 0) or `INTAKE MERGE unavailable: <reason>` (exit 4). Other refusals end with exit 4 at once. A refusal prints `INTAKE SUBMIT REFUSE <reason>` (exit 3). Exits 3 and 4 add `INTAKE PENDING <marker>`.
- `/aai-intake --local` runs `intake-doc-submit.mjs --local --path <draft>`. It prints `INTAKE LOCAL <path>` and `INTAKE PENDING <marker>`, exits 0 and makes no network call.
- Auto-merge is requested, and the helper's own merge is reachable, only when the PR's file list on the host is the numbered intake plus `docs/INDEX.md`, `docs/INDEX.violations.md`, `docs/ai/overview.html`, `docs/ai/overview-data.json` or `docs/USER_GUIDE.md`. It is the one pull request an AAI script merges without an operator.
- `intake-doc-submit.mjs --await-merge <pr> <commit> --path <draft>` is the background process of a deferred merge. It is started by the helper, not by hand. It reports `INTAKE MERGED (merged on the host while waiting)` when the host already merged the PR and fails when the PR was closed unmerged.
- A retry or `--recover` after a push that landed while its caller lost the result (for example aai-live stopped) finds the intake already on `main` (same id, same content as the saved draft), prints `INTAKE PUSHED main <main> <path>` and pushes nothing. aai-live then shows the submission as pushed, not the first run's error.
- The AAI:REF-GUARD `reference-transaction` hook refuses a `refs/heads/main` update without `AAI_GIT_WRITE=1`, except one intake-only commit: a single-commit fast-forward whose only parent is the old `main` and whose diff adds exactly one numbered intake plus the generated pages, checked by `intake-doc-guard.mjs --ref-update <old> <new>` (the same allow-list as the PR guard). So a local `main` fast-forwards onto a pushed intake without `AAI_GIT_WRITE=1`; a creation, a deletion, a second commit or any other path is still refused, and so is every update when node or the guard script is missing. Before it runs the checker the hook compares: `.aai` is a tracked directory in the old `main`; the update changes no `.aai` path in any letter case; the checkout's tracked `.aai` paths equal the old commit's; and none of `.aai`, `.aai/scripts`, `.aai/scripts/lib` or the checker is a symlink. Any difference refuses. A deliberate local setup can bypass it, like `AAI_GIT_WRITE=1`; it guards against accidental writes. Where `.aai/` is gitignored (the usual downstream install) the first comparison fails, so there is no exception: the push itself still delivers the intake to the origin, and a local `main` catches up with `AAI_GIT_WRITE=1 git pull` as before. `/aai-doctor` CAT-17 names the exception.
- `docs/ai/project-config.yaml` section `intake:` with `merge` (`push`, `auto`, `wait` or `local`, default `push`) and `merge_wait_minutes` (default 30), read by `lib/project-config.mjs` (`intakeSettings`).
- `node .aai/scripts/intake-stranded.mjs [--json] [--prs] [--input <file>] [--limit <n>]` reads already-fetched refs, the pending markers and, with `--prs`, `gh pr list`. It never fetches or writes anything and exits 0. A damaged marker is still listed, named by its file name. Without a working `gh` it prints `NOTE pull requests not scanned: <reason>`.
- `/aai-merge <PR>` checks intake PRs before offering a pinned merge command.

## Limits and non-goals

The push path needs push access to `main`; where `main` is protected every intake takes the PR fallback. Host auto-merge needs "Allow auto-merge" in the GitHub repository settings; without it the helper (or its background process) waits and merges itself. Either way, without a required check on `main` the PR can merge before slow checks have started. While the helper waits, `/aai-intake` takes longer, up to `merge_wait_minutes`. The aai-live page lets a submission run for `merge_wait_minutes` plus 10 minutes, so it never ends a wait that is still within the cap; when the PR does not merge it shows why. The detector sees remote branches only as of the last `git fetch --prune`. It does not move or submit anything itself.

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
- Request: [Intake is pushed straight to main](../issues/CHANGE-0308-intake-push-to-main.md)
