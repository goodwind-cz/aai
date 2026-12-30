---
id: release-command-finish
type: product
capability: release-command-finish
status: current
delivered_by:
  - CHANGE-0213
  - release-command-finish
  - release-one-shot-finish
  - release-same-version-recovery
  - current-head-ci-reader
  - release-rollup-dry-run
  - release-on-node
  - release-publish-on-node
  - release-azure-remote-finish
  - azure-release-merge-subject
  - release-promote-target
  - promo-target-side-pin
  - azure-pr-write-transport
  - watch-ci-partial-check-list
spec: docs/specs/SPEC-0233-spec-release-command-finish.md
updated: 2026-12-30
---

# Complete and resume a release

## What it does

The release command prepares a release PR, merges its bound head after the host’s checks or branch policies allow it, verifies publication, and cleans up safely. Repeating confirmation with the same explicit version resumes unfinished stages. Hosted proof: ps1-quality runs 39016764123, 39020377328 and 39022783097 passed on Windows PowerShell 5.1, Windows pwsh 7 and Linux (20 consecutive native-capture repetitions, no skips); the worktree-identity probe passed on win32.

## How to use it

Use Git, Node.js and the authenticated CLI for the target repository. Use GitHub CLI for GitHub or Azure CLI with the `azure-devops` extension for Azure Repos.

```sh
bash .aai/scripts/aai-release.sh --dry-run --version v1.2.3
bash .aai/scripts/aai-release.sh --confirm --version v1.2.3
```

PowerShell uses `powershell -NoProfile -File .aai/scripts/aai-release.ps1 -Version v1.2.3 -Confirm`, or `pwsh` with the same parameters. Omit confirmation to preview; dry-run wins even alongside confirmation. Versions default to UTC CalVer `vYYYY.MM.DD`; `AAI_RELEASE_DATE` pins the date. Resume with the exact explicit version printed in the failure's executable resume command.

Remote preview reads the authoritative base SHA but never fetches missing objects. If its object is unavailable, follow the printed fetch-before-preview remedy, then preview again. Confirm may fetch missing objects without changing tracking refs or FETCH_HEAD, and audits that exact remote snapshot before preparing release mutations. The audit derives its previous-release boundary from authoritative remote tags and their peeled commits, even when local tag refs are absent. Incomplete or unavailable history refuses; a true first release audits the complete shipped history. Genuine unnoted shipped history refuses; CHANGELOG-only history, proven previous release PRs and valid same-line nonempty `no-notes: <reason>` markers are exempt under the existing notes classifier. A shipped PR counts as noted when its `#N` or title is in the rolled notes, or when an `## [unreleased] — <title>` heading it added is present (rewritten to the version) among the rolled headings, so slug-cited headings need no `#N`. Only tags matching `v?[0-9]` are release boundaries; tags that do not peel to a commit are ignored.

`--since <ref>` (PowerShell `-Since <ref>`) sets an audit baseline for a repository that adopts AAI on existing history: commits reachable from the baseline are not audited, so a first release does not need notes for history that predates it. The baseline only narrows the audit; a newer release tag still bounds it. The plan names the baseline and the commit it resolved to. A ref that does not resolve to a commit, or is not an ancestor of the release base, refuses `since` with exit 20 and changes nothing. The remote finish journals the resolved commit, a resume without `--since` reuses it (also when a moved base is re-cut), and a resume naming a different baseline refuses `identity`.

`--no-remote` / `-NoRemote`, or `AAI_RELEASE_NO_REMOTE=1`, makes a local cut with a named remote-finish skip. GitHub repositories without `release.yml` receive a manual-tagging skip after merge.

## Promote the release to a target branch (opt-in)

A project whose main branch differs from its release branch (for example develop and main) can have each finished release promoted to that target. Promotion is off unless the project-owned file `docs/ai/release-config.yaml` turns it on. AAI never writes that file, and `/aai-update` never touches it. The file holds keys at column 0:

```yaml
promote: on               # off | on (default off; an absent file is off)
promote_target: main      # any valid branch name, e.g. master or develop (default main)
promote_source:           # empty = the release base, the branch the release PR merges into
promote_submodules: on    # on | off (default on)
```

When it is on, a confirmed release is merged and tagged on its base as before. Then, in the workspace and in each direct submodule whose remote has both the source and the target branch, the target branch is brought to the released commit:
- by fast-forward when the target is behind;
- otherwise by a merge commit `chore(release): promote <version> to <target>` that carries a `no-notes:` line.

Each push carries one branch with `--force-with-lease=refs/heads/<target>:<observed head>`, the same on GitHub and Azure Repos, which has no atomic multi-ref push. Submodules are pushed first. Every matching pin is then verified as reachable from its submodule's target branch, and the workspace is pushed last. The tag stays on the release merge, and the run verifies that the target branch contains it.

The dry-run lists the source and target branches, the mode of each repository (fast-forward, merge, up-to-date or unknown), the push order and the tag. It reads local refs and objects, plus one read-only `git ls-remote` of the target branch on origin. That probe is what shows a missing target as `- Promotion: BLOCKED (promotion-target-missing — …)`; if it fails (for example offline), the dry-run falls back to local data. The dry-run fetches nothing and writes no ref, object or FETCH_HEAD. A submodule whose mode local data cannot show reads `unknown until --confirm (no fetch in preview)`. That covers a submodule without a checkout or without the pinned commit, and a checkout with no local `origin/<source>` or `origin/<target>` ref (a single-branch clone, or a branch created after the last fetch). Whether a submodule is skipped is decided only by `--confirm`, which reads its remote's branches.

When the target equals the release base (a single-branch project), the run prints `promotion: target <branch> is the release branch — nothing to promote (tag <version> already on it)`, pushes nothing and exits 0.

Refusals exit 20 with a named cause:
- `promotion-config`: an unknown or repeated key, a value other than on or off, an invalid branch name, or a source that is not the release base. Checked before any release write.
- `promotion-target-missing`: the target branch does not exist on origin. Checked before any release write.
- `promotion-conflict`: merging the release into the target conflicts; the paths are named, and nothing is pushed in any repository.
- `promotion-pin-off-source`: a pin is on neither its submodule's source nor its target branch. A pin already on the submodule's target, such as a hotfix bump on the target that the workspace merge keeps, is only verified and never pushed.
- `promotion-pin-unreachable`: a pin is not reachable from its submodule's target branch, for example with `promote_submodules: off`.
- `promotion-push`: a rejected lease or a host rejection such as branch protection. The message lists the completed and pending branches.
- `promotion-identity`: a promotion merge commit is needed, but no Git identity is configured. The name comes from `GIT_COMMITTER_NAME`, else `user.name`, and the email from `GIT_COMMITTER_EMAIL`, else `user.email` (any config level); promotion refuses when either is missing. Git would fall back to an auto-detected host identity such as `user@host.local`; promotion refuses instead, because the merge lands on a shared branch. Checked before any push.
- `promotion-submodule-config`: a pinned submodule has a missing or ambiguous `.gitmodules` URL in the promoted tree, or a relative URL climbs above the origin URL. Checked before any push. The dry-run shows a missing or ambiguous URL as a BLOCKED line; a relative URL that climbs above the origin is found only at `--confirm`.
- `promotion-git`: a Git step of the promotion failed, for example `ls-remote` or `fetch` against an unreachable remote. The first error line is printed with URLs redacted.
- `promotion-verify`: after the pushes, the remote target does not contain the release merge, or the published tag does not peel to it.

A refusal leaves the merged and tagged release intact. Rerunning the same `--version --confirm` re-reads the remote branches, skips any that already contain their commit and never overwrites one. Out of scope are promotion through a pull request (for a target that forbids direct pushes) and submodules nested inside submodules (their pins stay covered by the existing pin check).

## Local paths: plan, dry-run and local cut

The plan preview, `--dry-run` and the local cut (`--confirm --no-remote`) of both `aai-release.sh` and `aai-release.ps1` now call one Node module, `.aai/scripts/release-cut.mjs` (`plan`, `check` and `roll` commands). It rolls `CHANGELOG.md` through the same `lib/release-rollup.mjs` the remote finish uses, runs the unlogged-PR audit (`release-finish.mjs --audit`, unchanged) and renders the plan. The scripts keep their names, flags, environment variables, the remote `--confirm` hand-off and every other step; the two former copies of the rollup (an awk program and a PowerShell function) are gone.

Changed refusal behaviour, identical on both scripts:

- Exit 12: a malformed `[unreleased]` region, an entry heading with an empty title, an entry with a blank body, a file that is one entry heading line, or a `CHANGELOG.md` that is not valid UTF-8 (`REFUSED: CHANGELOG.md is not valid UTF-8 — never guessing its encoding.`). Exit 13: no rollable entries. Exit 15: tag exists; the tag check now comes before the audit. Exit 20: missing release notes, or an audit failure (the audit's own code is relayed and no plan line is printed). The remote `--confirm` finish refuses the same headings and empty entries with exit 20 and does not check the encoding.
- Refusals are one `REFUSED:` line on stderr, with no bare `MALFORMED` or `ABSENT` token; a refusal on the base branch's `CHANGELOG.md` during the local cut exits 12 or 13 with the specific line instead of `rc=N`.
- Line endings and encoding: a CRLF file is rolled with every byte outside the rolled headings kept, a byte order mark is kept, and a file without a final newline stays without one. Entries interleaved with an older section move, in order, under the fresh `## [unreleased]` scaffold.
- A plan writes no `.aai-release-changelog.*` file into the repository. When the plan's stdout is closed early (for example piped into `head -1`) it prints nothing on stderr and exits 0, or 141 (SIGPIPE) when the reader is already gone before the first write.
- Node missing on the plan or the local cut: one line on stderr, exit 20, nothing on stdout.

The whole command now runs in `.aai/scripts/aai-release.mjs`; `aai-release.sh` and `aai-release.ps1` are permanent thin launchers of it, and the host calls of `release-finish.mjs` run on the `release` group of the GitHub or Azure Repos adapter (`lib/platform-adapter.mjs`).

- `-h` / `--help` print the usage on both launchers; an unknown argument prints `Unknown argument: <a>` and `Run with --help for usage.` and exits 1; `--version` needs a value and `--version=<v>` is accepted; an invalid version refuses with exit 1 before any git write.
- A release branch with unmerged commits exits 14 (12 stays the malformed-CHANGELOG code); a failing git step of the local cut exits 20 with `REFUSED: git-command`; an interrupt during the local cut removes the worktree and exits 130 or 143 through `aai-release.sh` (the PowerShell launcher keeps pwsh's own exit code on a group SIGINT, as before).
- A remote `--confirm` on a platform other than GitHub or Azure Repos, or with a platform record that disagrees with the origin, refuses `release-platform` or `platform-mismatch` with exit 20 before any host call; cut locally with `--no-remote`. The plan names these cases in its blocked publish path.
## Azure Repos publication

On Azure Repos the remote audit (a plan with an origin, and `--confirm`) attributes both PR subject forms Azure writes, `Merged PR <N>: <title>` and the merge-commit form `Merge pull request <N> from <source> into <target>`, to PR N; the commits such a merge brings in count as that PR. The offline local cut (`--confirm --no-remote`) does not resolve the platform, so it audits those subjects as unnumbered. GitHub subjects are read as before.

Azure Repos checks branch policies when completing the PR. The request names the exact approved source commit and uses squash completion. If a policy keeps the PR open, satisfy it and resume the same version.

The command creates, edits and completes the PR through `az rest` on the repository-scoped Pull Requests endpoint, `https://dev.azure.com/<org>/<project id>/_apis/git/repositories/<repository id>/pullrequests`, built only from the ids it bound for the origin. `az devops invoke --resource pullRequests` is not used for writes, because the Azure CLI can resolve it to the project-level location, which accepts only GET. `az rest` signs in with the `az login` (Microsoft Entra ID) session. The release checks no Azure sign-in before it pushes: with only an `az devops login` personal access token, the reads succeed, the release branch is pushed, and the PR write refuses `azure-command`, naming `az login`. Run `az login` and resume the same version. Reads and repository discovery still use `az repos` and GET requests.

After merge, the release command reads the gitlinks and submodule URLs from the merge commit. It checks each pin in fresh Git storage, following relative URLs and nested submodules. If a remote cannot supply a pin, the command reports the path and commit and stops before creating a tag. Publish the missing submodule commit, then resume the same version.

Azure publication is an annotated Git tag with the rolled release notes. The command creates it only when the remote has no tag for the version, then verifies that it points to the exact merge commit. A resume verifies any existing tag against the same merge and notes before cleanup. The Azure integration tests exercise real Git remotes with a simulated Azure CLI.

## Data model

Each version has a JSON journal in the shared Git metadata directory at `aai/releases/<SHA256-of-version>.json`. It binds repository/origin, version, base ref/SHA, release branch/prepared head, PR number, merge SHA, rolled notes, publication URL, temporary worktree and completed stage. Keep it for resume across registered worktrees. An unrelated existing branch or PR does not become authorized by a matching title.

A per-version `.claim` file carries the running confirmation’s PID, host and ownership token. A second confirmation refuses with `release-busy`; normal success and refusal release only their own claim. A killed same-host owner is automatically recovered only when the OS proves its PID is absent; exclusive generation guards serialize recovery. Live, foreign-host and malformed owners remain held. Repeated crashes inside recovery can reach a bounded conservative refusal requiring operator inspection. The durable journal remains intact; no age-based deletion of release authorization occurs.

Registered-base synchronization uses an exclusive token-owned Git index lock, a private index and a prepared expected-old Git ref transaction. A checkout or base-ref move at the mutation boundary refuses rather than advancing a feature branch. A killed same-host helper can recover its own completed private-index update after the recorded worker PID is proven absent; a live worker, changed caller index/data, failed or incomplete native update, unknown Git lock or foreign owner requires conservative refusal and inspection. These temporary files do not replace or delete the durable authorization journal.

The prepared commit changes only `CHANGELOG.md` and `docs/ai/AAI_VERSION.md`. The rolled `CHANGELOG.md` is byte-exact: the base file's BOM, per-line line endings and final-newline state are kept, and the inserted scaffold lines follow the file's line ending. If git attributes (for example `CHANGELOG.md text eol=lf` over a CRLF base) make the committed blob differ from the journaled rollup, the cut refuses with `changelog-normalized` before the head is journaled or pushed. Resume adopts a prepared branch only when its `CHANGELOG.md` equals the journal content byte for byte, and refuses a journal without a PR whose content differs from the rollup of the exact base file. Required remote PR/check/workflow/tag/release facts are reread on resume. Notes comparison normalizes line endings and outer whitespace.

## Interfaces and contracts

- Shell: bare / `--dry-run` previews; `--confirm --version <version>` completes or resumes; `--no-remote` cuts locally.
- PowerShell: `-DryRun`, `-Confirm`, `-Version`, `-NoRemote` mirror the shell behavior.
- GitHub merge: only the bound release PR is squash-merged after required checks pass, with `--match-head-commit`; no auto/admin bypass. Real pending checks wait, and a not-yet-registered required list is re-read for a bounded grace before the empty refusal; errors, empty/malformed or degraded results refuse. Only required checks are read and watched. If the base uses a merge queue, the PR is enqueued and the command exits 8 with `PENDING: merge-queue` and the resume command (not a refusal); resume once the queue merges it.
- Required contexts: once per run, before the checks wait, the engine reads the base branch's required status-check contexts with read access only: classic protection from `gh api repos/<repo>/branches/<base>` and rulesets from `gh api repos/<repo>/rules/branches/<base>`; the required set is their union. After the watcher settles, the engine re-reads the required checks every `AAI_RELEASE_POLL_SECONDS` until every reported check and every required context, matched by exact name, has passed, bounded by `AAI_RELEASE_WAIT_SECONDS`. A context that never reports refuses `required-contexts` naming it; a reported check that is neither pass nor pending refuses `required-checks` at once. A source that cannot be read (for example HTTP 403 or 404) degrades explicitly: one stdout line starting `- Required contexts:` names each source as `UNREADABLE <source> (<reason>)`, and when both are unreadable the engine waits on the reported required checks only, as before. A source that answers with invalid JSON or an unexpected shape is not a degrade; it refuses `required-contexts`. Contexts are matched by name, not by pinned app.
- Policy pending: if `gh pr merge` fails with GitHub's "the base branch policy prohibits the merge" while the PR is still open and not queued, the command exits 8 with `PENDING: merge-policy` and the resume command (journal and PR retained); resume re-reads contexts and checks and merges once the policy is satisfied. Any other merge failure still refuses `github-command`.
- Base sync and the ref guard: the final registered-base fast-forward is one prepared `git update-ref --stdin` transaction. Only that child process receives `AAI_GIT_WRITE=1`, which lets the `AAI:REF-GUARD` hook allow it; the variable is never set on the engine itself, the frontends or any other git call. Repositories without the hook ignore it.
- Closed release PR: a closed PR on the release branch refuses `identity` naming the PR number and the remedy (without a journal, delete the release branch and re-run the same `--version`; with a journal, reopen the PR and re-run the same `--version`).
- Re-cut: when the remote base has moved and the journal-bound release PR is open (or no PR exists yet), the same `--version --confirm` re-audits the new base, rebuilds the rollup, commits a new release head whose only parent is the new base, runs the release-preflight, and force-updates the same release branch with `--force-with-lease` on the journaled head. The same PR is kept, its body gains one `Re-cut:` line per re-cut, and the journal records each re-cut (`recut`, `recuts`). Guards refuse with one named cause each: `head-moved` (remote or local release branch differs from the journal), `identity` (PR closed), `tag-exists`, `base-rewritten` (the new base no longer contains the audited base). A merged PR is never re-cut; if GitHub completed a merge of the previous head while a re-cut head was being pushed, the journal returns to that merged head (the superseded re-cut is recorded in `superseded`) and the release is published for it. A queued PR stays `PENDING: merge-queue`.
- Release-preflight: before every push of a release head the engine runs, in a disposable detached worktree of the release commit, each tracked `tests/**/*.test.mjs` whose content reads `CHANGELOG`. A file that fails there but passes on the base commit refuses `release-preflight` (nothing is pushed; fix the test on the base and re-run the same `--version`); a file that fails on the base too prints `FAILS ON BASE TOO` and does not block; no such file prints `SKIPPED`. Shell and PowerShell suites are not run (CI decides). Bounded by `AAI_RELEASE_PREFLIGHT_SECONDS` (default 900; a value that is not a plain decimal number refuses `arguments`); a timeout counts as a failure. On a timeout the engine kills the whole process group of the test run; on Windows `taskkill /T` reaches only processes still attached to the runner, so a grandchild orphaned by the runner's exit can survive.
- Publication: await successful `release.yml` for the merge SHA; verify the peeled tag SHA and every rolled section in the release body before cleanup.
- Cleanup: expected-head leased deletion refuses moved branches or dependent PRs. Safe registered-base fast-forward preserves unrelated dirty/detached/feature callers; unsafe overlap/divergence refuses, absent base names a skip.
- Audit: commits without a PR number in their subject are classified by their changed paths; a shipped one needs notes it added that survive in the rollup or a `no-notes:` line in its commit message, otherwise `missing-notes` names the commit. Commits merged through a numbered `Merge pull request #N` count as part of PR #N, and on the online path a rebase-merged commit is attributed to its merged PR through GitHub's commit-to-PR lookup; an unnumbered merge commit is skipped and the commits it merged are audited individually (content introduced only by the merge itself is not audited).
- Version: must match `release.yml`'s tag pattern `v?[0-9]…`; anything else refuses `version` before any GitHub call.
- Result: version, PR, merge/tag SHA, release URL, cleanup and sync status. Finish refusal exits 20 with one named cause, completed facts and an explicit resume command; local/parser exit codes are listed in the release skill.
- Wait limits: `AAI_RELEASE_WAIT_SECONDS` defaults to 3600; `AAI_RELEASE_POLL_SECONDS` defaults to 15; `AAI_RELEASE_CHECKS_GRACE_SECONDS` defaults to 60 when unset or blank (how long the first required-checks read waits for GitHub to register checks; an explicit 0 means one read, and a value that is not a plain decimal number refuses `arguments`).

## Current-head CI results

Both the CI watcher and every release required-check read resolve the current PR head twice around complete API pagination, preserve legacy status contexts, and select the newest observation per check name by a consistent workflow-creation/ID/check-ID ordering for Actions jobs, including queued reruns; external checks and legacy statuses use their own consistent identity clocks. Older failure/cancellation waits behind newer pending work and yields to newer success. Newer failure remains failure. An inconsistent head, incomplete pagination, malformed identity or transport error refuses; release also binds its journal head. Required-only filtering, registration grace and merge-queue behavior still apply. A superseded cancelled run does not count: when a run of a workflow ends `cancelled` and a newer run of the same workflow and event exists on the same head, a check that only the cancelled run carries is read as pending while the newer run is unfinished, and refuses closed if the newer run completes without registering it. A failed (not cancelled) run is never superseded this way. The release reads fetch the workflow-run list only when a cancelled run is present. This does not predict a newer run before GitHub registers it and does not retry infrastructure failures.

`watch-ci` reports success only when the check list is complete, not when the checks seen so far have passed. On GitHub it keeps waiting, names what it waits for, and exits 3 at its deadline (one hour by default) while one of these holds:

- A workflow run of the head has not ended, or ended without a result in its checks: cancelled before its first job, waiting for an approval, not able to start.
- A check that the base branch requires has not reported. This includes checks from outside GitHub Actions. If GitHub does not let the account read the required checks (HTTP 403 or 404), a NOTE line says so and the reported checks decide.
- No workflow run of a pull request event exists yet and the same passing list has not been seen on three polls in a row. This adds 30 seconds in a repository without workflows, with path-filtered workflows or with push workflows only.

A failed check still ends the wait with exit 5 as soon as nothing is pending. With `--required` an optional check or run never holds the wait; a new run of the workflow that a required check came from does. The release command uses `--required-reported`, the required checks reported so far, because it waits for missing required contexts itself. An optional check from outside GitHub Actions that has not reported cannot be seen.

When settled checks fail, `watch-ci` can separately name a GitHub Actions check as blocked before execution by account billing or the Actions spending limit. This diagnosis requires GitHub’s exact pre-start billing annotation and a corresponding current-head job with zero steps, bound to that check. Resolve account billing or increase the spending limit before rerunning jobs. The check remains failed and the watcher still exits 5; other failed checks remain visible by name. Missing, malformed, unavailable or contradictory evidence keeps the ordinary failure diagnostic. Optional annotation and job-detail queries share a 10-second total budget without retry; each query, including all its annotation pages, is capped by the remaining budget. Passing or pending polls and release’s default required-check reads make no such requests. A head move during these reads degrades the watcher with exit 3.

Every pull request also runs a read-only CHANGELOG rollup dry-run: it rolls `[unreleased]` the way finish would, then executes every discovered tracked CHANGELOG reader (Node, shell, PowerShell) against ordinary and rolled snapshots. Report destinations inside Git metadata (git-dir, common-dir, worktree `.git` file) are refused before any checkpoint write. A missing tool or baseline failure is nonzero, never a silent skip. The job is required by the skill-suite aggregate on pull requests; it does not publish, push, merge, or tag.

## Limits and non-goals

The payload and history audit use one observed authoritative remote base snapshot. A move observed at the start of a run is re-cut under the same version (see Re-cut); a move observed after the CI wait refuses with `base-moved` and retains progress, and the next run re-cuts. The re-cut re-audits the new base before it pushes, so unaudited history is never absorbed; a merged PR, a published tag or a rewritten base is never re-cut, and repairing those remains a deliberate repair of the retained PR/journal.

GitHub's match-head option pins the PR head only. An external race remains: A base push between the final observation and GitHub merge can enter the merge unseen. There is no atomic base condition or guarantee that every commit at the eventual merge was audited. A failed publication can leave an already merged PR/tag; no rollback or globally atomic release is promised.

Confirmation applies only to this invocation's bound repository/version/base/branch/head and its proven resume, not other PRs. Dry-run writes no objects, refs, FETCH_HEAD, index, files, journal or GitHub state. No live end-to-end release has run yet; the first `/aai-release --confirm` after merge is the live proof. The known gap is tracked as `fu-release-notes-heading-multiset` (two PRs adding a byte-identical heading are covered by one surviving heading).

## Links

- Request: [Release completion change](../issues/CHANGE-0213-release-command-finish.md)
- Spec: [Release completion specification](../specs/SPEC-0233-spec-release-command-finish.md)
- Validation evidence: Pending independent validation for this split scope; evidence paths will be added when produced.
