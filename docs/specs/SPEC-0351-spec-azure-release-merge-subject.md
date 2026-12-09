---
id: spec-azure-release-merge-subject
type: spec
number: 351
status: done
mutation_gate: v1
frozen_sha256: d18efc9938906c887301a5b049dea6801e171968f2070f8e5b76a4d3f354ab20
ceremony_level: 2
links:
  requirement: azure-release-merge-subject
  intake: docs/issues/ISSUE-0141-azure-release-merge-subject.md
  rfc: null
  pr: []
  commits: []
---

# Azure merge-commit PR numbers and a --since baseline for the release notes audit

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0141-azure-release-merge-subject.md` (GitHub issue #635).
- Prior art: `docs/specs/SPEC-0342-spec-release-azure-remote-finish.md` (CHANGE-0284, PR #625).
- Technology contract: `docs/TECHNOLOGY.md`.

## Implementation strategy

- Strategy: tdd
- Rationale: The change alters which commits a release-blocking audit inspects and adds a flag that crosses four modules (aai-release.mjs grammar, release-cut.mjs plan/check, release-finish.mjs audit and journal). Each behavior is observable through the real CLI against scratch Git repositories, so every TEST row is observed RED on the pre-change tree before the production edit.

## Isolation and review

- Worktree recommendation: optional
- Worktree rationale: The ride already runs in a dedicated worktree (`fix/azure-release-merge-subject`) created from origin/main; a nested worktree adds no isolation.
- User decision: undecided
- Base ref: main
- Worktree branch/path: `fix/azure-release-merge-subject` at `/Users/ales/Projects/aai-worktrees/azure-release-merge-subject`.
- Inline review scope: `.aai/scripts/release-finish.mjs`, `.aai/scripts/release-cut.mjs`, `.aai/scripts/aai-release.mjs`, `.aai/scripts/aai-release.sh`, `.aai/scripts/aai-release.ps1`, `.aai/SKILL_RELEASE.prompt.md`, `tests/skills/lib/aai-release.test.mjs`, `tests/skills/test-aai-release-cut.sh`, `docs/USER_GUIDE.md`, `docs/product/release-command-finish.md`, `CHANGELOG.md`, and this ride's intake and spec.

## Acceptance Criteria Mapping

- Intake expected behavior 1 (Azure merge subject) maps to Spec-AC-01 and Spec-AC-02.
- Intake expected behavior 2 (`--since` baseline) maps to Spec-AC-03, Spec-AC-05 and Spec-AC-06.
- Intake expected behavior 3 (missing ref refuses) maps to Spec-AC-04.
- Regression and companion obligations map to Spec-AC-07.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the release platform is Azure DevOps and a merge commit has the subject `Merge pull request <N> from <src> into <target>`, the notes audit SHALL attribute the merge and the commits it merged to PR N, so notes citing `#N` leave the plan with no NAMED missing-notes item; `Merged PR <N>: <title>` subjects SHALL still be attributed to PR N. | done | TEST-5411 pass; mutation reddens it (docs/ai/reports/VALIDATION-20261209-0158-azure-release-merge-subject.md) | — | Observed through `aai-release --dry-run` against the Azure host fixture. |
| Spec-AC-02 | WHEN the platform is not Azure DevOps, the hashless subject SHALL stay unnumbered (its merged commits audited individually) and GitHub's `Merge pull request #<N> from <src>` SHALL still yield PR N. | done | TEST-5412 pass; corrected mutation cell reddens it (docs/ai/reports/VALIDATION-20261209-0158-azure-release-merge-subject.md) | — | Regression guard: green before and after. |
| Spec-AC-03 | WHEN `--since <ref>` is given to the plan or to a local `--confirm --no-remote` cut, commits reachable from the baseline SHALL NOT be audited, so a first release whose only unnoted shipped commits precede the baseline plans with no NAMED item and cuts with exit 0, while the same run without `--since` names them and the cut refuses with exit 20; a release tag newer than the baseline SHALL still bound the audit. | done | TEST-5413 pass; newer tag still bounds (docs/ai/reports/VALIDATION-20261209-0158-azure-release-merge-subject.md) | — | Baseline only narrows the range. |
| Spec-AC-04 | WHEN the `--since` ref does not resolve to a commit, or is not an ancestor of the release base, the plan and the local cut SHALL refuse with exit 20 and a `REFUSED: since` line naming the ref, and the local cut SHALL create no release branch. | done | TEST-5414 pass; unknown, tree and unrelated refs refuse exit 20, no branch (docs/ai/reports/VALIDATION-20261209-0158-azure-release-merge-subject.md) | — | Loud refusal, nothing changed. |
| Spec-AC-05 | WHEN a remote `--confirm --since <ref>` finishes on Azure DevOps, the baseline SHALL be resolved to a commit SHA and journaled, the release SHALL finish with the verified annotated tag, a resume without `--since` SHALL reuse the journaled baseline, and a resume with a `--since` that resolves to a different commit SHALL refuse `identity` with exit 20. | done | TEST-5415 pass incl. Resume-line assertions; resumeSince mutation reddens it (docs/ai/reports/VALIDATION-20261209-0158-azure-release-merge-subject.md) | — | Journal key is additive; a journal without it loads unchanged. |
| Spec-AC-06 | WHEN `aai-release` parses arguments, `--since <ref>` and `--since=<ref>` (and under the PowerShell launcher `-Since <ref>` and `-Since:<ref>` in any letter case) SHALL set the baseline, a missing value SHALL refuse with exit 1, the usage SHALL name the flag, and the baseline SHALL be forwarded to the plan, the local check and the remote finish. | done | TEST-5416 pass; sh and ps1 spellings (docs/ai/reports/VALIDATION-20261209-0158-azure-release-merge-subject.md) | — | Launchers stay thin pass-throughs. |
| Spec-AC-07 | WHEN the change is complete, the existing release suites and the prompt-diet floor SHALL pass with exit 0. | done | aai-release, aai-release-cut, aai-prompt-diet rc 0; full sweep test-20261209-013353 rc 0 (docs/ai/reports/VALIDATION-20261209-0158-azure-release-merge-subject.md) | — | Includes the SKILL_RELEASE prompt corpus growth accounting. |

## Implementation plan

- `release-finish.mjs`: in `audit()` `parseSubject`, add the Azure-only hashless merge form beside `Merged PR`; title is the subject (as for GitHub's merge form). Add `--since <ref>` to `parseArgv`; resolve it with `git rev-parse --verify <ref>^{commit}` (refuse `since` when absent) and require `merge-base --is-ancestor <since> <head>` (refuse `since` when not). The audit log range excludes both the previous release tag and the baseline (`git log <head> ^<tag> ^<since>`). On a fresh `--confirm`, store `since` (SHA or null) in the journal; `journalShape` accepts an absent, null or full-SHA `since`. On resume, a supplied baseline must equal the journaled one, else refuse `identity`; an omitted one uses the journal.
- `release-cut.mjs`: accept `--since <ref>` for `plan` and `check` and pass it to the audit subprocess; the plan names the baseline in its Preconditions.
- `aai-release.mjs`: parse `--since`/`--since=` and PowerShell `-Since`/`-Since:`; refuse a missing value with exit 1; add it to both usage heads; forward it to plan, check and finish.
- Launcher header comments, `.aai/SKILL_RELEASE.prompt.md` usage, `docs/USER_GUIDE.md`, the product doc and a CHANGELOG `## [unreleased] — <title>` entry document the flag. Prompt-diet accounting per the ledger rules if the corpus outgrows headroom.
- Out of scope: issue #636 (AAI-authored commits in the audit); recognising Azure subjects on offline (`--no-remote`) audits, which never resolve the host platform today.

Registry items closed by this scope: none (scanned `node .aai/scripts/follow-ups.mjs list`; the release items there concern unlogged-PR wording, release markers and adapter prose, not the audit range or Azure merge subjects).

## Test Plan

Rows TEST-5411..5416 live in `tests/skills/lib/aai-release.test.mjs`; `tests/skills/test-aai-release-cut.sh` runs each through its own `test_541x_*` selector, and its `test_5417_azure_regression` selector re-runs the existing Azure `Merged PR` case for TEST-5417. Direct command per row: `node --test --test-name-pattern TEST-541x tests/skills/lib/aai-release.test.mjs`. RED observations are recorded under `docs/ai/tdd/azure-release-merge-subject/`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-5411 | Spec-AC-01 | integration | tests/skills/test-aai-release-cut.sh | Azure fixture with a no-ff merge `Merge pull request 7 from feature/x into main` over an unnumbered shipped commit plus a `Merged PR 8:` squash, notes citing both numbers; `--dry-run` prints no NAMED item. | sed:s/if\(azureMergeCommit\)return/if(false)return/ in release-finish.mjs drops the Azure merge-commit attribution | pending |
| TEST-5412 | Spec-AC-02 | integration | tests/skills/test-aai-release-cut.sh | Non-Azure offline audit: the hashless subject leaves its merged commit named as unnumbered; a `Merge pull request #9 from owner/branch` merge cited as `#9` is satisfied. | sed:s/azure\?subject.match\(AZURE_MERGE_SUBJECT\):null/subject.match(AZURE_MERGE_SUBJECT)/ in release-finish.mjs applies the Azure form on every platform | pending |
| TEST-5413 | Spec-AC-03 | integration | tests/skills/test-aai-release-cut.sh | Tagless repo with an unnoted legacy shipped commit, a baseline, and noted later work: plan and local cut with `--since` pass; without it the plan names the legacy commit and the cut exits 20; a newer release tag still bounds the audit. | sed:s/\[history.previous,since\]/[history.previous]/ in release-finish.mjs ignores the baseline in the audit range | pending |
| TEST-5414 | Spec-AC-04 | integration | tests/skills/test-aai-release-cut.sh | `--since` of an unknown ref and of an unrelated orphan commit: plan and local cut exit 20 with `REFUSED: since`, and no `chore/release-*` branch exists. | sed:s/if\(!sinceCommit\)refuse/if(false)refuse/ in release-finish.mjs loses the unresolved-baseline refusal | pending |
| TEST-5415 | Spec-AC-05 | integration | tests/skills/test-aai-release-cut.sh | Azure fixture remote `--confirm --since`: interrupted after the push, the journal holds the baseline SHA; resume with another baseline refuses `identity`; resume without it finishes with the verified tag. | sed:s/if\(since&&record.since!==since\)refuse/if(false)refuse/ in release-finish.mjs accepts a different baseline on resume | pending |
| TEST-5416 | Spec-AC-06 | unit | tests/skills/test-aai-release-cut.sh | parseArgs forms for sh and ps1, missing-value refusal, usage text, and recorded forwarding of the baseline to plan, check and finish argv. | sed:s/a === '--since' /a === '--since-x' /g in aai-release.mjs stops parsing the flag | pending |
| TEST-5417 | Spec-AC-07 | integration | tests/skills/test-aai-release-cut.sh | Run `bash tests/skills/test-aai-release.sh`, `bash tests/skills/test-aai-release-cut.sh` and `bash tests/skills/test-aai-prompt-diet.sh`; each exits 0. | sed:s/const azure=isAzure\(\);/const azure=false;/ in release-finish.mjs reddens the existing Merged PR case of the release suite | pending |

Seams crossed: `aai-release.mjs` argv to `release-cut.mjs` and `release-finish.mjs` (TEST-5416 asserts the produced argv, TEST-5413/5414 run the real chain); the finish journal written by one run and read by the resume (TEST-5415); the platform adapter's Azure resolution feeding the audit's subject parser (TEST-5411 via the real adapter and az fixture).

Residual risk: the exact Azure Repos default merge message is not documented publicly; the reported downstream subject is the evidence. A live Azure round trip is not run; the existing open registry item for a live Azure proof on first adoption still tracks it.

## Verification

- Per row: `node --test --test-name-pattern TEST-541x tests/skills/lib/aai-release.test.mjs` exits 0 with at least one passing test; RED logs for TEST-5411, 5413, 5414, 5415, 5416 captured on the pre-change tree.
- TEST-5417: the three Bash suites exit 0 under `env -u AAI_ROLE`.

## Evidence contract

- Implementation: RED and GREEN logs per TEST row under `docs/ai/tdd/azure-release-merge-subject/`, changed file list, reconciled AC and Test Plan tables.
- Validation: independent re-run of all TEST rows and the three suites; check that GitHub subject parsing and journals without `since` are unchanged.
- Review: AC walk over the review scope; refusal paths change nothing; the baseline cannot widen the audit.
