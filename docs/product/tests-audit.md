---
id: tests-audit
type: product
capability: tests-audit
status: current
delivered_by:
  - tests-audit-with-remediation
spec: docs/specs/SPEC-DRAFT-spec-tests-audit-with-remediation.md
updated: 2026-12-23
---

# Tests audit: find redundant tests and archive them only with proof

## What it does

`/aai-tests-audit` is the test counterpart of `/aai-docs-audit`. It runs
`node .aai/scripts/tests-audit.mjs` and reports five kinds of finding, each
with the test file, the test function where there is one, the TEST-ids that
point at it and the evidence:

- orphan: a framework suite with no row in `tests/skills/suite-map.yaml`, a
  test file no runner or workflow names, or a `test_*` function nothing calls;
- duplicate: a `test_*` function defined twice in one file, or two functions
  whose bodies are the same once comments, spacing and TEST-ids are ignored;
- stale: a test that runs a `.aai` script or prompt which no longer exists,
  or names a document id no file under `docs/` carries;
- never-failing: the mutation records for a test exist and none is RED;
- always-skipping: the same SKIP line in every recorded run of a suite.

The report is read-only. It writes one Markdown and one JSON file under
`docs/ai/reports/` and nothing else. When the mutation records
(`docs/ai/tdd/`) or the run logs (`tests/skills/results/`) are missing, a
NOTE line says which class was not evaluated; `--tdd-dir` and
`--results-dir` point it at another copy.

## When a test may go

Every finding carries a disposition. `untraced` means no acceptance
criterion is known for the test, and the test is left alone. `suspect`
means removing it would lose something: a criterion nobody else covers, a
mutation only it catches, or no mutation evidence at all. `remove-candidate`
means every criterion it covers (from the spec Test Plans and the
test-canon Phase 1 matrix) and every mutation it catches is covered by a
remaining test, and the finding records which ones.

## Approved remediation

Only whole files that are remove-candidates can be archived, and only in
batches you approve:

1. `--propose <id>,<id>` writes `docs/ai/tests-audit/batch.json` and
   refuses each item without proof (and each function-level finding, which
   you merge by hand).
2. `--approve --by "<you>"` records your approval of exactly that batch.
3. `--apply` moves each file with `git mv` into `tests/_archive/`, adds a
   header with the reason and the original path and the tests that cover
   it, and removes only the suite-map, suite-weight and pin rows the move
   needs. Nothing is deleted.
4. `--verify` runs the full sweep and the mutation gate for the batch and
   records both in `docs/ai/tests-audit/ledger.jsonl`. A red result stops
   every later batch until it is fixed or reverted.

Running the report again after a batch gives the same findings and never
reports what is in `tests/_archive/`.
