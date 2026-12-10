# Release Skill - Cut and Finish a Release

## Goal
Roll root `CHANGELOG.md` `[unreleased]` entries, push
`chore/release-<version>`, and finish its operator-confirmed release PR.

## Usage
```bash
/aai-release              # plan only, zero writes
/aai-release --dry-run    # explicit plan; wins over --confirm
/aai-release --version v1 # verbatim version, any scheme
/aai-release --confirm    # cut and finish this release PR
/aai-release --version v1 --confirm # resume this explicit version
/aai-release --confirm --no-remote # local cut; remote finish skipped
/aai-release --since <ref> # audit commits after <ref>
```

`--version` defaults to UTC CalVer `vYYYY.MM.DD` (`AAI_RELEASE_DATE` pins
the date). `--yes` aliases confirm; `AAI_RELEASE_NO_REMOTE=1` aliases
no-remote. Bare/dry-run, including dry-run plus confirm, writes no objects,
refs, FETCH_HEAD, index, files, journal or remote state. Remote preview needs
available objects: if the observed remote base object is missing, relay the
printed fetch-before-preview remedy and stop; do not fetch during preview.

## Instructions
Run in the target repository with the supplied flags.
```bash
.aai/scripts/aai-release.sh
```
```powershell
.aai/scripts/aai-release.ps1
```
Relay a short report: version, plan/cut, branch, PR URL, merge SHA, verified
tag SHA and release URL, cleanup and base sync result. Relay named skips and
refusals verbatim. On failure stop, report completed irreversible steps and
show the exact version-specific resume command; never change flags yourself.
Resume uses durable repository-local metadata and reread remote facts, without
duplicate PRs, merges, tags or releases. A moved base is re-cut: the same
version is re-audited, re-rolled, release-preflighted and pushed under a lease,
keeping its PR. Re-run the same release; never rebase by hand nor delete saved progress.

## Audit and remote snapshot
Resolve the authoritative remote base SHA, not a possibly stale tracking ref
or detached caller HEAD. Confirm can obtain missing objects with no tracking
ref or FETCH_HEAD update. Roll and audit the same verified snapshot before
release branch, commit, push or PR creation. The shared `release-notes-gate.mjs` classifier checks
Git old/new modes as well as paths, including extensionless executables. Genuine
unnoted shipped history refuses; proven CHANGELOG-only, previous release PRs,
and valid same-line nonempty `no-notes: <reason>` history are exempt. Missing
history or required PR metadata never guesses clean.

Recheck the audited remote base before resumed preparation, waiting and merge.
A move seen at merge refuses `base-moved`; the next run re-cuts. `--match-head-commit` pins only
the PR head: a base push between the last observation and GitHub's merge can
enter the merge unseen. No atomic base condition, universal audit of eventual
merge history or publication-prevention guarantee is promised for that race.

## Authorization and safety
- Never add confirm/yes yourself. Owner confirmation authorizes only this
  invocation's release PR: repository, version, base, branch and pushed head.
  Resume must prove the binding again; other PRs retain operator-only merge.
- GitHub waits for required checks. Real pending exit8 reaches the watcher;
  failed, degraded, empty or malformed checks refuse. Squash-merge only the
  bound PR with `--match-head-commit <pushed-head>`. Await `release.yml` and
  verify the peeled tag and release body. Without it, report manual tagging.
- Azure Repos enforces branch policies and binds squash completion to the
  pushed head. Verify recursive submodule pins from their remotes before
  publishing and verifying an annotated tag on the merge SHA.
- Delete the remote branch using an
  expected-head lease and refuse dependent PRs or changed branches. Safely
  fast-forward an available registered base checkout. Preserve unrelated
  dirty/detached/feature caller bytes; never stash/reset/overwrite or prune.
- `--no-remote` makes a local cut. Report when there is no registered base.
  Failed publication can leave a merged PR or tag. Resume the same version.

Azure release confirmation needs Git access and an authenticated Azure CLI with the
`azure-devops` extension. Pending policies leave the PR open for resume.
The tag carries the rolled notes. A missing pin leaves the merged PR intact.

## Promotion (opt-in)
`docs/ai/release-config.yaml`, absent = off: `promote: on|off` (off), `promote_target`
(main, any branch), `promote_source` (empty = release base), `promote_submodules:
on|off` (on). After the tag, matching submodules, then the workspace, move to the
release by fast-forward or a `no-notes:` merge, one leased ref per push; re-run
resumes. Target equal to the base: no-op. Refusals: `promotion-config`,
`promotion-target-missing`, `promotion-conflict`, `promotion-pin-off-source`,
`promotion-pin-unreachable`, `promotion-push`, `promotion-identity`,
`promotion-submodule-config`, `promotion-git`, `promotion-verify`. See
docs/product/release-command-finish.md.

## Exit codes
- exit 1 = bad arguments
- exit 10 = not a git repository
- exit 11 = missing root CHANGELOG.md
- exit 12 = malformed unreleased heading/body
- exit 13 = no rollable entries
- exit 15 = existing tag without bound resumable progress
- exit 14 = release branch exists with unmerged commits.
- exit 8 = finish pending (merge queue or branch policy); relay `PENDING` and the exact resume command, not a failure
- exit 20 = finish refused; relay one named cause and exact version-specific resume. On a remote `--confirm`, 12/13/15 conditions surface as 20 with that cause.
