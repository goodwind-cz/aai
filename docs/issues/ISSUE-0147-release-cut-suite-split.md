---
id: release-cut-suite-split
type: issue
number: 147
status: done
links:
  pr: []
  commits: []
---

# The release-cut suite exceeds the release dry-run per-reader bound

## Summary

`tests/skills/test-aai-release-cut.sh` now runs longer than the 900-second per-reader bound of the release dry-run job, so that job fails and blocks the release.

## Type

- bug

## Impact

- Release PR #650 (`chore/release-v2026.12.10`, head `b3f973af`) cannot pass the required CI job "release dry-run (complete tracked changelog readers)". The release v2026.12.10 is blocked.
- Severity: high (release blocker). The failure is in test infrastructure only; no shipped code is wrong.

## Current Behavior

- The job log shows `rolled tests/skills/test-aai-release-cut.sh timeout 900.4s`. It failed on 2 of 2 attempts in run 48446013979 and on 2 of 3 attempts on PR #648.
- The suite ran 584 s locally. It grew through PR #644 (release promotion, TEST-6450..6458) and PR #647 (promotion target-side pin, TEST-6459..6462). It holds three specs' worth of cases in one file: the release-cut module (SPEC-0281), the release publish and launchers (SPEC-0282 and its follow-ups), and the Azure and promotion cases (SPEC-0351, SPEC-0353, SPEC-0355).

## Expected Behavior

- Every tracked CHANGELOG reader the dry-run discovers finishes well under the 900-second bound on CI, with margin.
- The 900-second bound stays as it is. Raising it would only hide the growth.

## Steps to Reproduce

1. Run `node .aai/scripts/release-dry-run.mjs --jobs 4 --budget-seconds 1800` on hosted CI (job `release-dry-run` in `.github/workflows/skill-suite.yml`, timeout-minutes 35).
2. Observe `tests/skills/test-aai-release-cut.sh` reach the 900 s reader timeout (`DEFAULT_READER_TIMEOUT_SECONDS` in `.aai/scripts/release-dry-run.mjs`).

## Verification

- Measure each resulting suite locally with `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/<suite>.sh`; each must stay well under 900 s.
- The PR's CI job "release dry-run (complete tracked changelog readers)" passes.
- Every moved case keeps its TEST id and function name, and runs exactly once across the suites.

## Constraints / Risks

- Test infrastructure only. No production script and no `protected_paths_l3` path changes.
- Each new suite must be wired like the old one: `tests/skills/suite-map.yaml` with its shared libraries, `tests/skills/suite-weights.tsv`, `tests/skills/lib/cd-subshell-leak-baseline.tsv`, the hygiene-pack suite-row pin, the nested-suite lint, and `check-test-registration.mjs`.
- The dry-run discovers readers on its own (`discover()` in `.aai/scripts/release-dry-run.mjs`: any tracked `tests/**/test-*.sh` whose text names CHANGELOG), so a new suite needs no separate reader registration.
- Frozen done specs keep their Test Plan rows. Their File path cells still name `tests/skills/test-aai-release-cut.sh`; the fix spec records where each moved TEST id now lives.

## Notes

- Project rule: `.aai/scripts/release-dry-run.mjs` lines 10-18 set the bound from measured CI times. CHANGELOG entry for SPEC-0321 records the earlier raise from 540 s to 900 s.
- Human intake time: null (autopilot default).
