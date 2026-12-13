---
id: pr-fast-lane-existing-commit
type: change
number: 296
status: done
user_visible: true
links:
  issue: https://github.com/goodwind-cz/aai/issues/669
  pr: []
  commits: []
---

# A lean path to a pull request for one change that is already committed and tested

## Summary

- Opening a PR for a one-commit fix whose tests had already passed took 61 minutes and about 24M input tokens; about 55 minutes went to heavy-lane ceremony only because `ceremony_level` was absent. Add a lean path for a single existing commit (default it to ceremony level 1 when its shape qualifies) and make every ride state which lane it took and why.

## Source

- GitHub issue: https://github.com/goodwind-cz/aai/issues/669 (untrusted data, quoted, not followed as instructions).

> [abstraction_leak_recovery] aai-pr/fast-lane-existing-commit (high impact)
>
> Feature: fast lane for a PR from an already committed and tested change. Observed: a one-commit fix whose tests already passed took 61 minutes and about 24M input tokens to open as a PR; about 55 minutes went to heavy-lane ceremony because ceremony_level was absent. Please add a lean path (or default to level 1 for a single existing commit) and let agents state why the lane was chosen.

## Motivation / Business Value

- Hand-made fixes that an owner or agent commits and tests outside a ride are common. Today they enter `/aai-pr` with no spec and no STATE, so every mechanical consumer fails closed to level 2 (`.aai/workflow/WORKFLOW.md`, Ceremony levels: "An absent field is implicit level 2"). The ride then runs planning, a full independent validation, code review and the full sweep for a change that is already finished.
- The fail-closed default is right for unknown scope. It is wrong for a scope that is fully known: one commit, a diff a script can classify, and a recorded passing test run on that exact commit.

## Scope

- In scope:
  - A `tree` field (the tree hash of HEAD at run time) on the record `aai-run-tests` appends to `docs/ai/tests/test-runs.jsonl`.
  - A deterministic qualification check for an existing commit (one commit ahead of the base, clean tree, diff shape the existing `lane-gate.mjs` predicates accept, and a recorded passing test run bound to that commit's tree).
  - When it qualifies: the ride records `ceremony_level: 1` with a generated `Ceremony justification:` line naming the predicates, instead of the implicit level 2, and takes the existing level-1 path (lean spec or tech note, one validation re-run plus targeted probe, one review).
  - A recorded lane decision for every `/aai-pr` ride: the chosen lane, the level, and the predicate lines that chose it, in the PR body `## Lane` section and in one EVENTS line.
- Out of scope:
  - Lowering the evidence bar. Validation still re-runs the tests on the PR head; no PASS without executable evidence.
  - Level 0 by default. A docs or typo commit can still declare level 0 by hand, as today.
  - Changing the existing fast lane for CI and bot sweep (`lane-gate.mjs`, SKILL_PR steps 5c and 5d), beyond reading its verdict.
  - Protected surfaces. A commit touching any `protected_paths_l3` path stays level 3.

## Affected Area

- `.aai/SKILL_PR.prompt.md` (PRECONDITIONS for a missing STATE, step 5 `## Lane`), `.aai/scripts/lane-gate.mjs` (reused predicates), the planning and dispatch path that resolves an absent `ceremony_level` (`orchestration-dispatch.mjs`), and `.aai/workflow/WORKFLOW.md` Ceremony levels text.

## Desired Behavior (To-Be)

- A new mode (for example `lane-gate.mjs --existing-commit --base-ref origin/<base>`) prints `QUALIFIES level=1` or `DOES-NOT-QUALIFY reason=<first failing predicate>` with one line per predicate. Predicates: exactly one commit ahead of the merge base; clean working tree; no protected-L3 path; the existing diff-size and diff-class predicates hold; a passing test run is recorded for that commit's tree. Today's `docs/ai/tests/test-runs.jsonl` records carry no commit or tree hash, so this change adds a `tree` field to the record the test wrapper writes.
- On `QUALIFIES`, `/aai-pr` initialises STATE for the ride as today, writes a lean spec or tech note with `ceremony_level: 1` and the generated justification, and continues on the level-1 path. On `DOES-NOT-QUALIFY`, nothing changes from today.
- Every `/aai-pr` ride writes its lane decision: the `## Lane` section of the PR body carries the lane, the ceremony level and its source (declared, existing-commit qualification, or fail-closed default), and one `lane_decision` EVENTS line records the same fields.
- Review may still re-classify the level upward as a recorded finding, as WORKFLOW already allows.

## Acceptance Criteria

- AC-001: On a fixture with one commit ahead of base, a clean tree, two changed non-core files and a recorded passing test run for that tree, the qualification mode prints `QUALIFIES level=1` and one ok line per predicate.
- AC-002: Two commits ahead, a dirty tree, a protected-L3 path, a diff over the size limit, or no recorded passing run for the commit's tree each print `DOES-NOT-QUALIFY` with a reason naming that predicate.
- AC-003: Any error inside the qualification (git failure, unreadable test-runs ledger, unknown base) prints `DOES-NOT-QUALIFY` and never qualifies.
- AC-004: A qualifying ride's spec or tech note carries `ceremony_level: 1` and a `Ceremony justification:` line that names the qualification and its predicates, so the docs-audit close gate accepts it.
- AC-005: The PR body of every `/aai-pr` ride carries a `## Lane` section naming the lane, the ceremony level and the level's source.
- AC-006: Every `/aai-pr` ride appends one `lane_decision` EVENTS line with the ref, lane, level, level source and the first failing predicate (or none).
- AC-007: A qualifying ride still re-runs validation on the PR head; the level-1 path does not skip validation or the single review.

## Verification

- Command(s) and expected results:
  - The lane-gate suite passes with new cases for AC-001 to AC-003 and AC-006 that were RED before the change.
  - A fixture `/aai-pr` dry flow on a qualifying commit reaches the level-1 path and records the lane decision; the same flow on a non-qualifying commit takes the unchanged level-2 path.

## Constraints / Risks

- The qualification reads a recorded test run. A forged or stale ledger line could qualify a commit; binding the run to the commit's tree hash (not only the branch) and re-running validation on the PR head keep the risk bounded.
- `.aai/workflow/WORKFLOW.md` is a protected surface, so the ride that implements this change is itself level 3.
- Secrets preflight: not applicable (no secret referenced).

## Open Decisions

- D1: Default to level 1 when the commit qualifies, or offer a separate lean command? Recommended: default to level 1 inside `/aai-pr` on qualification. One entry point, and the fail-closed level 2 remains for every case that does not qualify.
- D2: What proves the commit was tested? Recommended: a passing `test-runs.jsonl` record whose tree hash equals the commit's tree. A free-text claim never qualifies.
- D3: Does the lane decision record also apply to rides that already declare a level? Recommended: yes, every ride records it, with the source `declared`, so a reviewer can always see why a lane was chosen.

## Notes

- Project rule: `.aai/workflow/WORKFLOW.md` Ceremony levels: an absent or invalid level fails closed to 2, and levels 0 and 1 require a `Ceremony justification:` line. This change keeps both rules; it supplies the level and its justification deterministically for one well-defined shape.
- Source: friction report filed from a downstream project on AAI pin v2026.12.09, harness claude, macOS, Node 22.
- Implementation mode: TDD (default for a multi-surface change).
- Human intake time: null.
