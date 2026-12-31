---
id: tests-audit
type: product
capability: tests-audit
status: current
delivered_by:
  - tests-audit-with-remediation
  - five-old-follow-ups
spec: docs/specs/SPEC-0397-spec-tests-audit-with-remediation.md
updated: 2026-12-30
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
  whose bodies are the same once comments, spacing and the TEST-ids in their
  messages are ignored, and which read the same values from the variables
  their suites set;
- stale: a test that runs a `.aai` script or prompt which no longer exists,
  or names a document id no file under `docs/` carries;
- never-failing: every line of a shell `test_*` function only logs, echoes or
  does nothing, or the mutation records for a test exist and none is RED;
- always-skipping: the same SKIP line in every recorded run of a suite.

Next to the never-failing count, the digest says how many shell test functions
have no conclusive mutation record. Those tests were not judged by a record,
so a count of zero does not prove that every test can fail.

Every finding carries a disposition. `untraced` means no acceptance
criterion is known for the test, and the test is left alone. `suspect`
means removing it would lose something: a criterion nobody else covers, a
mutation only it catches, or no mutation evidence at all. `remove-candidate`
means every criterion it covers (from the spec Test Plans and the
test-canon Phase 1 matrix) and every mutation it catches is covered by a
remaining test, and the finding records which ones. A test file that is no
shell file is always kept as `suspect`: its single tests are not traced, so
full proof for the file does not cover each of them.

## How to use it

Run `/aai-tests-audit` for the report. To shrink the suite, approve a batch
of remove-candidates:

1. `--propose <id>,<id>` writes the batch and refuses each item without
   proof (and each function-level finding, which you merge by hand).
2. `--approve --by "<you>"` records your approval of exactly that batch.
3. `--apply` moves each file with `git mv` into `tests/_archive/`, adds a
   header with the reason, the original path and the tests that cover it,
   and removes only the suite-map, suite-weight and pin rows the move needs.
4. `--verify` runs the full sweep and the mutation gate for the batch and
   records both. A red result stops every later batch until it is fixed or
   reverted.

## Data model

- Report: `docs/ai/reports/tests-audit-<stamp>.md` and `.json` (findings
  with id, class, file, unit, line, TEST-ids, evidence, disposition, proof).
- Batch: `docs/ai/tests-audit/batch.json` (items with reason and proof,
  refused ids with reason, approval, status proposed, applied, verified or red).
- Ledger: `docs/ai/tests-audit/ledger.jsonl`, one line per apply and per
  verify, with the moves, the wiring changes, the sweep exit code and each
  mutation gate exit code.
- Inputs read: `tests/`, the Test Plans under `docs/specs`, `docs/issues` and
  `docs/rfc`, the mutation records in `docs/ai/tdd/` and the run logs in
  `tests/skills/results/` (`--tdd-dir` and `--results-dir` point elsewhere).

## Interfaces and contracts

- The report writes only its report pair. A missing evidence source is a
  NOTE line naming the class that was not evaluated.
- Finding ids are stable across runs; two runs give the same findings.
- Exit codes: 0 done, 2 usage error, 3 refused (no approved batch, proof no
  longer holds, a red or unverified earlier batch, a modified or untracked
  file), 5 verification red.
- Nothing is ever deleted; `tests/_archive/` is never reported.
- An approval covers exactly the approved items: a batch edited after `--approve` is refused.
- A file is archived only when every test function in it is traced and has mutation evidence; a deferred, dropped or rejected Test Plan row is not coverage.

## Limits and non-goals

- The classes are heuristics tuned on this repository; the operator decides.
- The duplicate rule reads shell as text and prefers to miss a duplicate over
  naming two different tests. It sees a difference when a TEST-id is passed to
  a command, piped, captured, written to a file or part of a heredoc in the
  test, and when a suite variable the test reads has another value.
- Two different tests can still be reported when they:
  - call a suite helper of the same name that has another body, or the same body
    over another suite value;
  - read a variable that is reassigned between two calls in one file, or set
    inside another test;
  - read a value that comes from a heredoc, from a file through a `while read`
    loop, or from a sourced library;
  - use a spelling that has no fixture. A form is promised only as spelled in the
    fixtures of TEST-9407 and TEST-9408 in
    `tests/skills/test-aai-test-canon.sh`; every other spelling is a known limit,
    for example `exec` to a file after `&&`, or `(( ))` over two lines.
  Compare the two tests before you merge them.
- A test counts as one without any check only when each line, apart from
  comments, is `log_info`, `log_pass` or `echo` with quoted texts or plain
  words and nothing to expand, or `:` or `true` alone. The rule prefers to miss
  such a test over naming one that can fail, so it says nothing about a test that:
  - has any other line, for example `printf`, `return 0`, `local`, a message
    with a variable, or two commands on one line;
  - may be the text of a fixture, in a heredoc or an open quote. A shift such as
    `1 << 28` ends the judging for the rest of its file. A NOTE names each such
    file and how many of its tests were not judged;
  - stands after a `<<` and a word in a message or a comment, for example
    `cat <<USAGE`. The report does not read the rest of that file; those tests
    are in no finding and not in the total. A NOTE names the file, the line and
    the word;
  - is defined twice, or is named on a line that captures, pipes or writes output.
    A NOTE names each test that was left out only for this reason;
  - is not a shell `test_*` function.
  A form is promised only as spelled in the fixtures of TEST-9451 and TEST-9452
  in `tests/skills/test-aai-test-canon.sh`.
- A test that can fail can still be reported when:
  - the suite's own `log_info`, `log_pass` or `echo` does a check;
  - what the test prints is checked by another file, by a call spread over
    several lines, or by a runner that calls it through a variable.
- A fixture function inside a quoted text can be reported when an earlier line
  misleads the quote count, for example `$'...'` with an escaped quote.
- The total of shell test functions can include fixture functions, and it counts
  a function that is defined twice as two.
- Real duplicates can be missed, so an empty list does not prove that there are
  none. Two tests that differ only in the TEST-ids of their messages are not
  reported when:
  - the test holds a quote, `$( )` or `( )` over several lines, an inner
    function, or a block that is piped or written to a file;
  - the message itself holds a `|` or `>`, or a `;`, `&` or backtick before the id.
  In one check that copied tests and changed only the ids in their messages,
  the rule reported 2218 copies, where the older, looser rule reported 3608.
- Only whole files are archived. A function inside a suite is reported for a
  manual merge, never edited.
- It never restructures tests into a canon layout, writes tests for
  uncovered criteria, or changes how CI selects jobs.
- Tests no criterion describes are never touched.

## Links

- Spec: `docs/specs/SPEC-0397-spec-tests-audit-with-remediation.md`
- Intake: `docs/issues/CHANGE-0312-tests-audit-with-remediation.md`
- Prompt: `.aai/SKILL_TESTS_AUDIT.prompt.md`
