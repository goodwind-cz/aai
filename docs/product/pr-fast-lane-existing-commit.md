---
id: pr-fast-lane-existing-commit
type: product
capability: pr-fast-lane-existing-commit
status: current
delivered_by:
  - pr-fast-lane-existing-commit
spec: docs/specs/SPEC-0369-spec-pr-fast-lane-existing-commit.md
updated: 2026-12-11
---

# A lean path to a pull request for one commit that is already tested, and a stated reason for every lane

## What it does

A fix that someone already committed and tested outside a ride used to enter `/aai-pr` with no spec, so it got the full level-2 ceremony: planning, full validation, review and the full sweep. Now `/aai-pr` first checks whether that change is one well-defined shape: exactly one commit ahead of the base, a clean working tree, a small diff that touches no protected file, and a passing test-framework run recorded for exactly that commit's tree. If it is, the ride records ceremony level 1 with a generated justification and takes the existing level-1 path. Validation still re-runs the tests on the pull request head, and one review still runs. If it is not, nothing changes.

Every `/aai-pr` ride also states which lane it took and why: the pull request body's `## Lane` section names the lane, the ceremony level and where that level came from, and one `lane_decision` line in `docs/ai/EVENTS.jsonl` records the same.

## How to use it

Check a commit by hand (writes nothing, always exits 0):

```
node .aai/scripts/lane-gate.mjs --existing-commit --base-ref origin/main
```

It prints `QUALIFIES level=1` or `DOES-NOT-QUALIFY reason=<first failing check>`, then one line per check, and on a qualification the `Ceremony justification:` line the lean spec carries verbatim. `/aai-pr` runs it for you when the checkout has no `docs/ai/STATE.yaml`.

To make a commit qualify, commit it, then run the test framework on that clean checkout (`bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh`, a selected run is enough); its run record now carries the tree it tested.

## Data model

- `docs/ai/tests/test-runs.jsonl`: each record the test framework appends gains `"tree"`, the tree hash of HEAD when the run started on a checkout that was clean apart from the telemetry ledgers (`docs/ai/EVENTS.jsonl`, `docs/ai/decisions.jsonl`, `docs/ai/tests/test-runs.jsonl`), else `null`.
- `docs/ai/EVENTS.jsonl`: new event `lane_decision` with payload `lane` (fast or heavy), `level` (0 to 3), `level_source` (`declared`, `existing-commit` or `fail-closed-default`) and `first_failing` (the lane gate's first failing predicate, or `none`).

## Interfaces and contracts

- `lane-gate.mjs --existing-commit --base-ref <ref> [--repo-root <dir>] [--max-files <N>]`: the qualification. Checks in order: `base`, `commits_ahead`, `clean_tree`, `protected_l3`, `full_run`, `changed_files`, `diff_surface`, `tested_tree`. Any error answers `DOES-NOT-QUALIFY`. Exit 0 always.
- `lane-gate.mjs --tree-if-clean [--repo-root <dir>]`: prints the tree hash or `null`.
- `lane-gate.mjs` lane mode: new line `ceremony_source=<source> level=<n>` (and `predicates.ceremony_source` in `--json`); new `--record --ref <ref>` writes the `lane_decision` line and prints `lane_decision=recorded` or `lane_decision=NOT-RECORDED reason=...`, still exit 0.
- `append-event.mjs --event lane_decision --ref <ref> --lane <fast|heavy> --level <0-3> --level-source <source> --first-failing <predicate|none>`: refuses a malformed record and writes nothing.

## Limits and non-goals

- The evidence bar does not move: the level-1 path re-runs validation on the pull request head and runs one review.
- Level 0 is never chosen automatically, and a commit touching a protected path is never lowered.
- Only the AAI test framework writes the `tree` field, and the size and class checks need `tests/skills/suite-map.yaml`. A project without both always answers `DOES-NOT-QUALIFY` and keeps today's level 2; the `## Lane` section and the `lane_decision` line still say why.
- A hand-written ledger line could qualify a commit; it saves ceremony, never a test run, because validation re-runs the tests.

## Links

- Request: docs/issues/CHANGE-0296-pr-fast-lane-existing-commit.md (GitHub issue 669)
- Spec: docs/specs/SPEC-0369-spec-pr-fast-lane-existing-commit.md
- Validation evidence: docs/ai/reports/ (the ride's VALIDATION report)
