---
id: spec-azure-watch-ci
type: spec
number: 421
status: done
mutation_gate: v1
frozen_sha256: 8b1fb404d3fb44931a5b261633dc34cc1b880ee5a0917a3254a36594c75e8575
ceremony_level: 2
user_visible: true
product_doc: docs/product/platform-portable-pr.md
links:
  requirement: azure-watch-ci
  rfc: null
  pr:
    - 819
  commits: []
---

# watch-ci reads the checks of an Azure DevOps pull request

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `azure-watch-ci` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md`.
- Changes one clause of `spec-dispatch-state-sweep` Spec-AC-09 ("the platform not github" gives exit 3): it no longer holds for an Azure DevOps origin. It stays in force for every other host.
- Registry items closed by this scope: `fu-platform-adapter-watch-ci`.
- Not closed: `fu-azure-live-proof-on-adoption` stays open: nothing here calls a live Azure organization. `fu-platform-adapter-merge-policy` and `fu-platform-adapter-skill-pr-release` are other surfaces and stay open.

Microsoft's reference, read 2026-12-29 (learn.microsoft.com):

- [S1] `rest/api/azure/devops/policy/evaluations/list` (7.1): one evaluation per policy and pull request; statuses queued, running, approved, rejected, notApplicable, broken; `configuration.isBlocking`, `isEnabled`, `isDeleted`; `context` is "internal context data".
- [S2] `cli/azure/repos/pr/policy`: `az repos pr policy list --id --top --skip`.
- [S3] `azure/devops/repos/git/branch-policies`, "Set build validation": automatic and manual triggers, required and optional, expiration.
- [S4] `rest/api/azure/devops/policy/configurations/list`: type id of Build `0609b952-1397-4640-95ec-e00a01b2c241`, `settings.buildDefinitionId`; `azure/devops/cli/policy-configuration-file`: `settings.displayName`, `settings.manualQueueOnly`.
- [S5] `rest/api/azure/devops/build/builds/list` (7.1): `definitions`, `branchName`, `reasonFilter`, `queryOrder`, `maxBuildsPerDefinition`; build statuses and results.
- [S6] `azure/devops/pipelines/build/variables`: "The Build.SourceVersion commit for a PR build is the merge commit (not the commit on the source branch)".
- [S7] `rest/api/azure/devops/git/commits/get` (`parents`), `git/refs/list` (`filter`), `git/pull-request-iterations/list` (`id`, `sourceRefCommit`).
- [S8] `rest/api/azure/devops/git/pull-request-statuses/list`: states notSet, pending, succeeded, failed, error, notApplicable; optional `iterationId`.
- [S9] `azure/devops/repos/git/pull-request-status`: only the latest status of a context counts; "Posting status to a specific iteration of a PR guarantees that status applies only to the code that was evaluated"; a status policy may accept one account only.
- [S10] `azure/devops/pipelines/repos/azure-repos-git`, "PR triggers": Azure Repos runs pull request pipelines through the build validation policy only; draft pull requests do not trigger a pipeline.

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

## Implementation strategy

- Strategy: tdd
- Rationale: every outcome is visible through the exit code and text of the CLI against a stubbed `az`. The tests were written first and seen failing on the unchanged tree. Disclosure: the reader was drafted before this spec was frozen, to check that the documented reads fit together; the freeze follows that draft.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: another ride is in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `change/azure-watch-ci`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3`.

## Decisions

### D1: which sources are the checks

- Policy evaluations [S1, S2] of the types Build and Status, and pull request statuses [S8]. Azure Repos starts pull request pipelines through build validation only [S10], so the evaluations hold every pull request build; external CI reports through statuses.
- Every other policy type (reviewers, comments, work items, merge strategy) is a person's step or a merge rule. It is ignored in every state: it neither holds the wait, nor fails it, nor counts as a pass.
- The type id of Status is not in Microsoft's reference. A policy is a status check when its type id is `cbdc66da-9728-4af8-aada-9a5a32e4a226` or its settings carry `statusName`.
- A disabled or deleted policy is ignored. A status that a status policy covers is reported once, through the policy.
- Not read: commit statuses and pipelines started by a push to the branch. They are not checks of the pull request.

### D2: how states map

| Source | State | Bucket |
|---|---|---|
| Build policy | approved, and the newest build is of the current head and succeeded or partially succeeded | pass |
| Build policy | rejected, and the newest build is of the current head and failed, was cancelled or partially succeeded | fail |
| Status policy | approved, and the newest status is of the current head and succeeded | pass |
| Status policy | not approved, and the newest status is of the current head and failed or error | fail |
| Status without a policy, current head | succeeded; failed or error; pending or notSet; notApplicable | pass; fail; pending; skipping |
| Either policy | notApplicable | skipping |
| Either policy | broken | unverified |
| Either policy | anything else in the documented set | pending |
| Any | a value outside the documented set | refused at once, exit 3, as on GitHub |

The policy decides and the build or status proves the push; when the two disagree, Azure has not caught up and the wait goes on. `unverified` is new: settled, but it cannot be tied to a result for the current head. When nothing is pending and nothing failed, one unverified check gives exit 3 with its reason. GitHub never produces it.

### D3: a verdict belongs to the current head

- The head is the tip of the source branch, read from the branch itself before and after the checks. A move in between is exit 3, as on GitHub. When the newest iteration of the pull request does not have that commit yet, the push is not registered and the wait goes on.
- Build: the newest build of the policy's pipeline on `refs/pull/<n>/merge` [S5]. It built a merge commit [S6]; the head must be one of that commit's parents [S7]. A build of an older push leaves the check pending. The undocumented evaluation `context` is not used.
- Status with an iteration: current when that iteration has the head commit. An older one leaves a status policy pending, and is dropped when no policy asks for it.
- Status without an iteration: nothing proves its push [S9], so a settled one is unverified. It is current when every iteration has the head commit, which is the case until the second push.

### D4: --required

`--required` keeps the policies with `isBlocking: true` and drops statuses without a policy. No blocking check at all is "no checks reported", never a pass.

### D5: what waiting cannot settle

A build that Azure will not start is not waited for: a policy with `manualQueueOnly`, or a draft pull request [S10], without a build of the current head. Blocking: unverified. Optional: skipping. Everything else waits until the existing deadline.

### D6: failures of the read

`az` missing, no sign-in and a missing extension are named with the shared `hostCliLine` text. Any failed call, an answer that is not JSON or not of the documented shape, a source branch that is gone and a pull request from a fork are exit 3. Policy pages are read until an empty page, so a short page cannot hide a failing policy.

### D7: transport and selection

- All reads go through the Azure release adapter (`repoView` binds the repository, then `az rest --method get` or `az repos pr policy list`). Every argument passes the closed character set of the Windows launcher; a source branch name outside that set is exit 3 on Windows.
- Azure is chosen by the origin URL. The GitHub path and the messages for every other host do not change.
- `--pr` on Azure is a number, anything else is a usage error. Without it, the one open pull request of the current branch is used.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the checks of an Azure pull request settle, `watch-ci.mjs` SHALL exit 0 when at least one passed and none failed, and 5 naming each failed check; WHILE one is pending it SHALL poll until the deadline and then exit 3; skipped checks alone SHALL exit 3. | done | docs/ai/tdd/spec-azure-watch-ci/green-TEST-9881.txt | — | D1, D2 |
| Spec-AC-02 | WHEN `--required` is given on Azure the watch SHALL use blocking policies only, and SHALL exit 3 when there is none. | done | docs/ai/tdd/spec-azure-watch-ci/green-TEST-9882.txt | — | D4 |
| Spec-AC-03 | A build or status of an older push SHALL give neither exit 0 nor exit 5; a settled status that names no push SHALL give exit 3 once a second push exists; a head that moves during the read SHALL give exit 3. | done | docs/ai/tdd/spec-azure-watch-ci/green-TEST-9883.txt | — | D3 |
| Spec-AC-04 | Reviewer, comment and work item policies in any state SHALL change neither the exit code nor the wait; a blocking build that only a person starts, and a draft, SHALL give exit 3 without waiting for the deadline. | done | docs/ai/tdd/spec-azure-watch-ci/green-TEST-9884.txt | — | D1, D5 |
| Spec-AC-05 | No checks, an undocumented state, a broken policy, a malformed or failed read, a missing `az` or extension and no sign-in SHALL each give exit 3 with a reason on stderr, and never exit 0. | done | docs/ai/tdd/spec-azure-watch-ci/green-TEST-9885.txt | — | D2, D6 |
| Spec-AC-06 | On Azure a `--pr` that is not a number SHALL exit 2 without a read; without `--pr` the open pull request of the current branch SHALL be watched; the three Azure origin forms SHALL be recognized; every `az` call SHALL pass the Windows launcher check. | done | docs/ai/tdd/spec-azure-watch-ci/green-TEST-9886.txt and green-TEST-9887.txt | — | D7 |
| Spec-AC-07 | On a GitHub origin and on any other host the output and exit codes SHALL be byte-for-byte those of before. | done | docs/ai/tdd/spec-azure-watch-ci/green-TEST-9888.txt | — | D7 |
| Spec-AC-08 | `.aai/SKILL_PR.prompt.md` SHALL run the watch on GitHub and Azure before step 5d; the product doc SHALL describe the Azure watch and state that it was tested against simulated answers only; the changelog SHALL hold one entry; the prompt growth SHALL be credited in the size ledger. | done | docs/ai/tdd/spec-azure-watch-ci/green-TEST-9889.txt and green-TEST-076.txt | — | Will do item 2 |

Each Spec-AC maps to Will do item 1 except Spec-AC-08, which maps to item 2. Intake AC-001 maps to Spec-AC-01 and 05, AC-002 to 02, AC-003 to 03, AC-004 to 04, AC-005 to 08, AC-006 to 07.

## Implementation plan

- `.aai/scripts/lib/azure-checks.mjs` (new): the reader. `.aai/scripts/lib/platform-adapter.mjs`: five read methods on the Azure release adapter. `.aai/scripts/watch-ci.mjs`: picks the reader, handles `unverified`.
- `.aai/SKILL_PR.prompt.md`, `.aai/system/PROFILES.yaml` (new file), `docs/product/platform-portable-pr.md`, `CHANGELOG.md`.
- `tests/skills/lib/azure-watch-ci.test.mjs` (new), `tests/skills/test-aai-platform-adapter.sh`, `tests/skills/suite-map.yaml`, and the prompt size pins: `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/test-aai-pr-preflight.sh`.
- `docs/ai/decisions.jsonl`: the amendment of `spec-dispatch-state-sweep` and the closed follow-up.

## Test Plan

Each case runs `watch-ci.mjs` as a process with only an `az` stub, node and git on PATH (TEST-9887 uses an injected runner instead). Command for every row: `bash tests/skills/test-aai-platform-adapter.sh <Test ID>`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9881 | Spec-AC-01 | integration | tests/skills/test-aai-platform-adapter.sh | Passed, failed, cancelled, a wait over three polls, the deadline, skipped beside a pass and alone, statuses with and without a policy, two policies on one status. | sed:s/failed: 'fail', error/failed: 'pass', error/ in .aai/scripts/lib/azure-checks.mjs reads a failed status as passed | green |
| TEST-9882 | Spec-AC-02 | integration | tests/skills/test-aai-platform-adapter.sh | Optional failures with and without `--required`; nothing blocking; a blocking failure. | sed:s/const wanted = isBlocking/const wanted = true/ in .aai/scripts/lib/azure-checks.mjs keeps optional builds | green |
| TEST-9883 | Spec-AC-03 | integration | tests/skills/test-aai-platform-adapter.sh | An old pass and an old failure, an old approval beside a new build, statuses of an old iteration and without one, an unregistered push, a head that moves, a missing branch, a fork. | sed:s/return parents\.get\(commit\)\.includes\(head\)/return true/ in .aai/scripts/lib/azure-checks.mjs accepts the build of any push | green |
| TEST-9884 | Spec-AC-04 | integration | tests/skills/test-aai-platform-adapter.sh | Three human policy types in four states beside a pass and alone; manual builds, blocking and optional; a draft. | sed:s/settings\.manualQueueOnly === true/false/ in .aai/scripts/lib/azure-checks.mjs waits for a build nobody starts | green |
| TEST-9885 | Spec-AC-05 | integration | tests/skills/test-aai-platform-adapter.sh | Three sign-in problems; eight reads, each failing, answering HTML and answering another shape; broken, unknown and malformed policies; a failing policy behind a short first page. | sed:s/if \(!records\.length\) return/if (records.length < PAGE) return/ in .aai/scripts/lib/azure-checks.mjs stops at a short page | green |
| TEST-9886 | Spec-AC-06 | integration | tests/skills/test-aai-platform-adapter.sh | Usage error with no read; the pull request of the branch, and none; the ssh and visualstudio.com origins. | sed:s/if \(open\.length !== 1\)/if (open.length > 1)/ in .aai/scripts/lib/azure-checks.mjs accepts a branch without a pull request | green |
| TEST-9887 | Spec-AC-06 | unit | tests/skills/test-aai-platform-adapter.sh | A full read through the Windows launcher form; no argument is refused. | sed:s/definitions=\$\{definition\}/definitions=${definition},0/ in .aai/scripts/lib/platform-adapter.mjs adds a character the launcher refuses | green |
| TEST-9888 | Spec-AC-07 | integration | tests/skills/test-aai-platform-adapter.sh | Exact stdout, stderr and exit code on GitHub (pass, failure, no gh) and on GitLab. Green before the change too: it pins what must not move. The suites aai-current-head-ci and aai-orchestration-dispatch TEST-062 cover the rest unchanged. | sed:s/origin remote is not a github\.com URL/origin is not supported/ in .aai/scripts/watch-ci.mjs changes the message for other hosts | green |
| TEST-9889 | Spec-AC-08 | integration | tests/skills/test-aai-platform-adapter.sh | The prompt line, the product doc section with its limit, one changelog heading. | sed:s/On GitHub or Azure, run/On GitHub, run/ in .aai/SKILL_PR.prompt.md takes Azure out of the ceremony | green |
| TEST-076 | Spec-AC-08 | integration | tests/skills/test-aai-platform-adapter.sh | The prompt size ledger sum and the pins agree. | sed:s/local want_growth=/local want_growth=1/ in tests/skills/test-aai-prompt-diet.sh breaks the pinned sum | green |

Residual risks, none testable here:

- No real Azure DevOps project was used. The shapes come from Microsoft's reference; the Status type id, `settings.statusName` and `settings.statusGenre` do not appear there. A wrong assumption ends in exit 3 or, for a status policy that is recognized by neither mark, in reading its status as one without a policy.
- `--required` would miss such an unrecognized status policy.
- GitHub Advanced Security may post its statuses without an iteration: `azure/devops/repos/git/available-pr-status-checks` says that requiring an iteration id keeps them from posting correctly. With a second push the watch then ends in exit 3.

## Verification

- `env -u AAI_ROLE bash tests/skills/test-aai-platform-adapter.sh`, `test-aai-current-head-ci.sh`, `test-aai-orchestration-dispatch.sh`, `test-aai-layer-profiles.sh`, `test-aai-prompt-diet.sh`, `test-aai-pr-preflight.sh`; one full sweep before close.
- PASS: every TEST green, every Spec-AC terminal, mutation gate clean.
