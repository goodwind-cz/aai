---
id: azure-watch-ci
type: change
number: 319
status: done
user_visible: true
capability: platform-portable-pr
links:
  pr:
    - 819
  commits: []
---

# watch-ci waits for the checks of an Azure DevOps pull request

## Summary
- `.aai/scripts/watch-ci.mjs` reads the checks of a pull request on GitHub only and exits 3 (could not tell) for every other remote. On a repository hosted on Azure DevOps it will wait for the pull request's checks and return the same exit codes as on GitHub.

## Motivation / Business Value
- On Azure DevOps the PR ceremony ends without knowing whether CI passed: SKILL_PR runs the watch on GitHub only (follow-up `fu-platform-adapter-watch-ci`).
- Reproduced on main 87b13b73: `watch-ci.mjs` calls `originIsGithub()` and degrades with "origin remote is not a github.com URL".

## Scope
- In scope: reading an Azure pull request's build validation and status checks, the exit code mapping, the `/aai-pr` step for Azure, tests against simulated `az` answers, the product doc.
- Out of scope: GitLab and other platforms, changing branch policies, merging, the Azure path of `release-finish.mjs`.

## Affected Area
- `.aai/scripts/watch-ci.mjs`, `.aai/scripts/lib/platform-adapter.mjs`, `.aai/SKILL_PR.prompt.md`.

## Desired Behavior (To-Be)
- On an Azure DevOps origin `watch-ci.mjs --pr <n>` polls until the checks of the current head settle: 0 passed, 5 failed (names the failing checks), 3 could not tell, 2 usage error.
- Reviewer, comment and work item policies are not CI: they neither hold the wait nor read as a failure.
- Results of an older push never read as those of the current head.
- No checks, an unknown state, a missing `az` or extension, no sign-in or an API error never reads as passed.
- GitHub output and exit codes stay as they are.

## Acceptance Criteria
- AC-001: passed, failed, pending, skipped and undecidable Azure checks give exit codes 0, 5, wait, not a pass on their own, and 3, with failing checks named.
- AC-002: `--required` on Azure watches blocking policies only.
- AC-003: a verdict that belongs to an older push is never reported for the current head.
- AC-004: a pending or rejected reviewer, comment or work item policy changes nothing.
- AC-005: `/aai-pr` on Azure runs the watch at the point where it does on GitHub.
- AC-006: the existing GitHub watch tests pass unchanged.

## Verification
- `bash tests/skills/test-framework.sh --skill <suite>` for the affected suites; one full sweep before close.

## Constraints / Risks
- Verified against simulated `az` answers only, never against a real Azure DevOps project. The product doc, the spec and the report state this limit.
- No secret is referenced; the user's own `az` session is used.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-29

### Will do
- On a repository hosted on Azure DevOps, `watch-ci` waits for the checks of the pull request and returns the same results as on GitHub: 0 passed, 5 failed (names the failing checks), 3 could not tell, 2 usage.
- `/aai-pr` on Azure runs it after the pull request is open, at the point where it does on GitHub.

### Won't do
- GitLab or other platforms.
- Changes to branch policies.
- Merging.

### Behaviour changes
- `/aai-pr` on Azure waits for CI.

## Notes
- Closes follow-up `fu-platform-adapter-watch-ci`.
