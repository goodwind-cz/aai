---
id: platform-portable-pr
type: product
capability: platform-portable-pr
status: current
delivered_by:
  - CHANGE-0085
  - git-platform-detected-at-bootstrap
  - azure-pr-description-over-limit
  - azure-watch-ci
spec: docs/specs/SPEC-0103-spec-platform-portable-pr.md
updated: 2026-12-29
---

# Platform-portable PR ceremony

## What it does

Bootstrap records which git host the project lives on (GitHub, Azure DevOps,
unknown or none) once, and `/aai-merge` follows that record: a directed
merge and the post-merge cleanup now work on Azure DevOps as well as on
GitHub, without ever calling `gh` there.


The PR ceremony (`/aai-pr`, `/aai-ship`) now works beyond GitHub. A
deterministic probe classifies the origin remote and the ceremony
branches accordingly; where reviewer bots do not exist, the factory's own
independent code review takes their place — quality is never silently
skipped on any git host.

## How to use it

- Nothing changes on GitHub. On Azure Repos the ceremony uses `az repos`
  commands; on any other host GENERIC MODE runs the internal review and
  hands the merge to you with an explicit message.
- Probe manually: `node .aai/scripts/pr-platform.mjs` (add `--json` for
  machine output; embedded credentials are always masked).
- Bootstrap writes `platform:` into `docs/ai/pr-config.yaml` and reports
  whether that host's CLI is signed in (`gh auth status`, or `az account
  show` plus the azure-devops extension). Record or re-record by hand:
  `node .aai/scripts/platform.mjs record` (`--force` to replace a value
  that no longer matches `origin`; without it a mismatch is reported, never
  overwritten).
- `/aai-merge <n>` on Azure DevOps prints and runs
  `node <repo>/.aai/scripts/platform.mjs merge --pr <n> --expect-head <sha> --operator-merge`
  instead of `gh pr merge`; everything after the merge (base sync,
  worktree and branch removal) is the same as on GitHub.

## Data model

- Probe output: `PLATFORM <github|azure|unknown|none> remote=<sanitized>`;
  `--json` = `{platform, remote}` (sanitized only).
- `docs/ai/pr-config.yaml` gains `platform: <github|azure|unknown|none>`
  next to `reviewer_bots`. A project with no recorded value keeps working:
  an Azure origin is treated as Azure, anything else as GitHub.

## Interfaces and contracts

- A recorded platform that no longer matches `origin` makes `/aai-merge`
  refuse before any read or write: `REFUSE platform_mismatch recorded=<r>
  detected=<d> re-record: node .aai/scripts/platform.mjs record --force`.
  A recorded `unknown` or `none` refuses `platform_generic`; merge in the
  host's own UI.
- Azure merge exit codes: 0 merged; 3 refused (nothing completed); 4
  completion still pending (re-run `/aai-merge <n>`); 5 `head_race_lost`,
  naming the expected and the merged head (stop; the owner's direction does
  not cover a head they did not name).

- Reviewer-fallback: on a platform without reviewer bots, an internal
  SKILL_CODE_REVIEW dispatch on the final PR diff is REQUIRED before any
  merge-readiness claim; findings are published as PR threads with
  closing replies; the PR records "internal review substituted for
  absent bot layer".
- GENERIC MODE ends with: "platform PR API unavailable — internal review
  substituted, merge is yours"; findings live in docs/ai/reports/ + spec
  dispositions. The agent-never-merges boundary is unchanged everywhere.

## PR description limits

- The host caps a PR description: Azure Repos at 4000 characters, GitHub at
  65536 (counted as UTF-16 code units, so emoji count twice). Every PR
  create and description edit through the platform adapter (the release PR,
  the intake documentation PR and `/aai-pr` on Azure) is fitted first.
- A body within the limit is sent unchanged. A longer one keeps its
  Summary, Review status, Lane, Contract amendments, Links, any
  `no-notes:` line and the attribution footer, and moves whole sections in
  this order until it fits: Test evidence, Spec-AC / TEST evidence, Scope.
- The moved text is posted as one PR thread on Azure (status closed, so it
  never counts as an unresolved review thread) or one PR comment on GitHub,
  and the description names it. If that post fails, the PR is still
  written and its description says the text could not be posted.
- A body whose kept sections alone are over the limit is refused before
  any host call, with the platform, the limit and the length named.
- `/aai-pr` on Azure creates the PR with
  `node .aai/scripts/platform.mjs pr-create --title <t> --base <b> --head <h> --body-file <f>`
  and edits its body only with `platform.mjs pr-edit --pr <n> --body-file <f>`. They
  print `PR <url>` or `EDITED <n>`, then `OVERFLOW posted <location>` or
  `OVERFLOW not_posted <reason>` when sections moved; exit 3 is a refusal
  with nothing written, exit 1 a failed host write.

## CI watch on Azure DevOps

- After the pull request is open, `/aai-pr` on Azure waits for its checks, as
  it does on GitHub. By hand:
  `node .aai/scripts/watch-ci.mjs [--pr <n>] [--required] [--max-wait-seconds <s>]`.
  Without `--pr` it takes the one open pull request of the current branch.
- Exit codes: 0 passed; 5 failed, naming the failing checks; 3 could not
  tell, with the reason; 2 wrong arguments. It waits one hour at most, also
  when the pull request has no checks at all.
- The checks are the build validation policies, the status check policies and
  the statuses that other services post on the pull request. `--required`
  keeps the policies marked Required.
- A status check policy settles by its own state. When a service posts "not
  applicable" but the policy does not say so, the wait goes on, at most to the
  deadline.
- Reviewer, comment and work item policies are not CI. A missing approval
  neither holds the wait nor fails it.
- A result counts only for the latest push. A build must have built the
  current head, and a status must be posted for the current iteration. A
  status posted without an iteration gives exit 3 from the second push on.
  This can include the GitHub Advanced Security checks: Microsoft's guide says
  not to require an iteration for them.
- A required build that is started by hand gives exit 3 until somebody runs it
  for the latest push. A draft pull request starts no build, so it gives exit
  3 as well.
- Tested only against simulated answers, not against a real Azure DevOps project.

## Limits

- Azure has no head-pinned merge flag. `/aai-merge` checks the PR head
  immediately before completion and re-reads it afterwards, so a push in
  between is detected and reported, not prevented.
- Only `/aai-merge` uses the recorded platform so far. Merge lanes, the PR preflight, the close ceremony, release and the merge hook
  still call `gh` directly; they move over in later rides. The merge hook
  does not yet gate the Azure merge command.
- GitHub Enterprise hosts are recorded as `unknown`, which puts `/aai-merge`
  into generic mode there; keep or restore the unrecorded state until that
  is fixed.
- Not yet proven against a live Azure DevOps organisation or on a real
  Windows host. That includes the description count (assumed UTF-16 code
  units, the .NET string length) and the overflow thread payload.

- Azure command forms are doc-verified; the live round trip (incl. thread
  publication via `az devops invoke --resource pullRequestThreads`) is
  the Spec-AC-06 evidence contract at first Azure adoption (Review-By
  2026-08-15). GitLab/Bitbucket adapters are future variants.
- A GitHub repo with reviewer bots disabled keeps the empty-sweep
  shortcut (frozen-spec design; recorded hardening candidate R1).
