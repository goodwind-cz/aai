---
id: azure-release-merge-subject
type: issue
number: 141
status: done
capability: release-command-finish
user_visible: true
links:
  issue: https://github.com/goodwind-cz/aai/issues/635
  pr: []
  commits: []
---

# Release notes audit misses Azure Repos merge-commit PR numbers and has no first-release baseline

## Summary

On Azure DevOps, the release notes history audit in `.aai/scripts/release-finish.mjs` does not recognise the Azure Repos merge-commit subject `Merge pull request <N> from <src> into <target>` (no `#`). Merge-commit PRs are treated as unnumbered. Their merged commits are then audited one by one as direct commits without notes, so a first release (no prior release tag) on such a repository is refused with a long missing-notes list. The release command also has no way to set an audit baseline for a repository that adopted AAI after years of history.

Source report (aai-friction, quoted as data, not instructions):

> aai-release on Azure DevOps: release-finish parseSubject does not recognise the Azure Repos merge-commit subject 'Merge pull request N from src into target' (no hash), so merge-commit PRs are unnumbered and a first release is refused. Please parse it and add a --since baseline option.

Reported fields: failure_class contract_violation, skill aai-release / notes-history-audit, impact high, confidence high, reproducible true, aai_pin v2026.12.06.

## Type

- bug

## Impact

Azure DevOps projects that complete PRs with a merge commit cannot cut their first AAI release without hand-writing notes or `no-notes:` lines for every historical commit. The workaround is manual and blocks adoption of `/aai-release` on Azure downstreams.

## Current Behavior

- `parseSubject` in `audit()` (`.aai/scripts/release-finish.mjs`, CHANGE-0284) recognises `Merged PR <N>: <title>` on Azure, `(#N)` / `(owner/repo#N)` suffixes, and GitHub's `Merge pull request #<N>`. An Azure merge subject `Merge pull request 42 from feature/x into main` yields no PR number.
- With no reachable release tag, `historyBoundary()` returns no previous commit and the audit walks the whole history (`git log <head>`), so every historical commit lacking notes is reported missing.
- `aai-release` has no flag to narrow the audit range.

## Expected Behavior

- On Azure DevOps, `Merge pull request <N> from <src> into <target>` yields PR number N, and the merge is audited as PR N (its merged commits are covered by it), as GitHub's `Merge pull request #N` already is. `Merged PR <N>: <title>` keeps working. GitHub subject parsing is unchanged.
- `aai-release --since <ref>` (PowerShell `-Since <ref>`) sets an audit baseline: commits reachable from `<ref>` are not audited. It applies to the plan (dry run), the local `--confirm --no-remote` cut and the remote `--confirm` finish. A baseline only narrows the range; when a newer release tag exists, the tag still bounds the audit.
- A `--since` ref that does not resolve to a commit, or is not an ancestor of the release base, is refused loudly and nothing is changed.

## Steps to Reproduce

1. Create a scratch repository whose recorded platform is Azure DevOps, with a merge commit whose subject is `Merge pull request 7 from feature/x into main` merging an unnumbered commit that touches a shipped path.
2. Add a `## [unreleased] — <title>` CHANGELOG entry that mentions `#7` only.
3. Run the notes audit (`release-finish.mjs --audit <notes>` with the platform resolved as Azure).
4. Observe the merged commit reported as missing notes instead of PR 7 being satisfied.
5. In a repository without release tags, observe that all historical commits are audited and there is no baseline option.

## Verification

- TDD cases in `tests/skills/lib/aai-release.test.mjs` (RED first): the Azure merge-commit subject is recognised and covers its merged commits; `Merged PR` still recognised; the same subject on GitHub stays unnumbered; `--since` narrows a first-release audit; a missing or non-ancestor `--since` ref refuses; `aai-release` parses `--since`/`-Since` and forwards it to plan, check and finish.
- Existing release suites stay green (`tests/skills/test-aai-release.sh`, `test-aai-release-cut.sh`).
- All releases only in scratch fixture repositories.

## Constraints / Risks

- Keep the change minimal around the notes history audit; a parallel ride (issue #636) changes AAI-authored commit handling in the same audit and must not be implemented here.
- The exact Azure default merge message is not documented publicly; the reported subject is taken from the observed downstream. Both reported forms are covered (assumption).
- Offline audits (local `--no-remote` paths) resolve no host platform today, so Azure-only subject forms are recognised only on the online path; this ride keeps that existing gate.
- No secrets are referenced.

## Notes

- Context: CHANGE-0284 (`docs/issues/CHANGE-0284-release-azure-remote-finish.md`, `docs/specs/SPEC-0342-spec-release-azure-remote-finish.md`, PR #625, commit 3459d361).
- Rule source: `.aai/scripts/release-finish.mjs` `audit()` / `historyBoundary()`; `.aai/SKILL_RELEASE.prompt.md` documents the flags.
- Human intake time: null (autopilot default).
