---
id: ci-dry-run-shards
type: change
number: 323
status: done
user_visible: false
capability: ci-test-impact-selection
links:
  pr:
    - 842
  commits: []
---

# Pull requests wait less for CI: the release dry-run and the Node 22 tests run in parallel

## Summary
- Run the release dry-run on three runners and the Node 22 tests on two, prove that no test file is lost by the split, and refresh the suite weights from current runs.

## Motivation / Business Value
- A pull request that changes behaviour waited a median 1,246 s for its required checks between 2026-12-10 and 2026-12-31 (141 runs), and 1,587 s over the newest 20.
- The release dry-run job finished last in 139 of those 141 runs. Seven passing runs needed more than 1,700 s of its 1,800 s budget, and two runs failed only because the budget ran out.
- 14 suites carry the placeholder weight of 512 s and take 1 to 119 s, so the four full-suite runners are unevenly loaded.

## Scope
- In scope: the lists in Confirmed Scope.
- Out of scope: the Won't do list.

## Affected Area
- `.github/workflows/skill-suite.yml`, `.aai/scripts/release-dry-run.mjs`, `.aai/scripts/ci-select.mjs`, `tests/skills/suite-weights.tsv` and the tests that pin them.

## Desired Behavior (To-Be)
- Every discovered release-note reader runs exactly once over three runners. An independent check reads the three reports and turns the required check red when a file is missing, runs twice, or a runner's report is missing.
- The Node 22 tests run in their own job on two runners. A failure there turns the required check red.

## Acceptance Criteria
- AC-001: the three dry-run parts together run every discovered reader exactly once.
- AC-002: the independent check fails for a file missing from every part, a file in two parts, and a missing or incomplete report.
- AC-003: the required check keeps its name and is red when any part is red, cancelled or missing.
- AC-004: every suite weight comes from one window of current successful main runs.
- AC-005: the Node 22 tests run in a two-runner job outside the self-hosting smoke, and a failure still blocks the merge.
- AC-006: at least five real runs before and after are compared, with the median and the sample size.

## Verification
- `bash tests/skills/test-framework.sh --skill aai-suite-select --skill aai-ci-carry-forward --skill aai-release-first --skill aai-hygiene-pack`
- The CI runs of this pull request.

## Constraints / Risks
- Current rules (context): `docs/specs/SPEC-0246-spec-ci-node-24-baseline.md` keeps the one Node 22 pin in the self-hosting smoke, `docs/specs/SPEC-0313-spec-node-first-cleanup.md` pins the source runs of the weights, and `docs/specs/SPEC-0365-spec-docs-only-pr-ci-skip.md` names two jobs that a documentation-only pull request skips. This change alters all three.
- Risk: a split can lose a file. The independent check exists for that.
- Risk: more parallel jobs can queue when several pull requests run at once. GitHub's limits page gives 20 parallel jobs on the Free plan, 40 on Pro and 60 on Team. The recorded runs since 2026-12-20 reached 20 and never more.
- No secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-31

### Will do
- Run the release dry-run on three runners, with an independent completeness check: every file runs exactly once, and a file missing from every list, listed twice, or a missing shard result fails the run. The aggregate keeps the existing required check name and is red when any shard is red, cancelled or missing.
- Re-measure all suite weights from real runs and update the tests that pin them.
- Move the Node 22 tests from the self-hosting smoke into their own two-runner job. A failure there still blocks through the main required check.
- Compare at least five real runs before and after, with the median and the sample size, and state it honestly if the gain is smaller than expected.

### Won't do
- Drop, skip or narrow any test.
- Change suite selection, branch protection or required check names.
- Reuse the dry-run on PR description edits.
- Split suites, or change the document-only path.

### Behaviour changes
- Behaviour-change pull requests wait about 13 minutes instead of about 25 (estimate).
- The pull request page shows about four more jobs, and Node 22 failures appear in their own job.
- Each run uses about 2 to 4 more runner minutes.

## Notes
- The savings are simulated from recorded durations. The comparison with real runs decides.
- Corrected estimate after the confirmation, from a replay of 23 recorded runs: about 26 to 15 minutes instead of 25 to 13, and about 9 more runner minutes per run instead of 2 to 4. The owner decides on the measured figures before the merge.
