---
id: spec-tests-audit-misses-empty-tests
type: spec
number: 401
status: done
mutation_gate: v1
frozen_sha256: 5a0eef8135436d190b15add3f00577a41d067695c6af5bbe217c81531e80f71e
ceremony_level: 2
user_visible: true
product_doc: docs/product/tests-audit.md
links:
  requirement: tests-audit-misses-empty-tests
  intake: docs/issues/ISSUE-0169-tests-audit-misses-empty-tests.md
  rfc: null
  pr:
    - 778
  commits: []
---

# Tests audit: report tests that check nothing, and say how many tests are not judged

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0169-tests-audit-misses-empty-tests.md` (id `tests-audit-misses-empty-tests`).
- Tool: `.aai/scripts/lib/tests-audit-core.mjs` (the never-failing block of `scan` and `renderMarkdown`), from `docs/specs/SPEC-0397-spec-tests-audit-with-remediation.md` and `docs/specs/SPEC-0398-spec-tests-audit-first-batch.md`.
- Specs that own or retired the removed test ids (frozen, not edited): `docs/specs/SPEC-0184-spec-update-installs-ref-guard-undisclosed.md`, `docs/specs/SPEC-0227-spec-pr-ceremony-fewer-commits.md`, `docs/specs/SPEC-0228-spec-release-tagged-by-ci-after-merge.md`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only; Bash 3.2 compatible suites).
- Registry items closed by this scope: none.
- Related follow-ups that stay open: `fu-tests-audit-non-shell-units` (this rule also reads shell functions only) and `fu-tests-audit-missed-duplicates` (the duplicate rule, not touched here).

## Confirmed Scope
Confirmed by: owner, 2026-12-23 (chat answer "1": run this before the release)

### Will do
- Report test functions without any check as never-failing.
- State the number of tests without a conclusive mutation record in the report.
- Remove the seven empty tests and their calls.

### Won't do
- Create mutation records for unjudged tests.
- Remove or change any test that checks something.
- Touch the always-skipped tests TEST-313 and TEST-3121, or CI job selection.

### Behaviour changes
- The report can list more never-failing findings and has one more figure in its digest; seven fewer pass lines per full sweep.

## Frontmatter status values
- draft: spec being written, not yet ready for implementation
- implementing: spec frozen, work in flight
- done: all Spec-AC reached terminal status; validation PASS recorded
- deferred: entire spec postponed; explain reason in this section
- rejected: spec was abandoned; explain rationale
- superseded: replaced by a newer spec; set links to the replacement

## Implementation strategy

- Strategy: tdd
- Rationale: the rule is a deterministic function over fixture suites, and a false finding invites deletion of a live test, so each shape needs a fixture that was seen failing or passing for the right reason.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/empty-tests` on branch `fix/tests-audit-misses-empty-tests`.
- User decision: worktree
- Base ref: main
- Inline review scope: `.aai/scripts/lib/tests-audit-core.mjs`, `tests/skills/test-aai-close-work-item.sh`, `tests/skills/test-aai-release.sh`, `tests/skills/test-aai-test-canon.sh`, `docs/product/tests-audit.md`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (the rule). A shell test function has no check when every line of its body, comments and blank lines aside, is wholly one of the inert lines below, and none of the exclusions of D2 holds. Any other line makes the function one that checks something. This is an allow list: a line the rule does not know is never judged inert.

Inert lines, each with a fixture in TEST-9451:
- `log_info` or `log_pass` with arguments;
- `echo` with arguments;
- `:` or `true`, alone on the line.

An argument is a double-quoted text without a dollar sign, backtick or backslash, a single-quoted text, or an unquoted word of letters, digits and the characters `_ . , : / = -`. So a variable, a substitution, a redirection, a pipe, `;`, `&&` and a trailing comment all make the line unknown.

`log_skip` is not inert, because it ends the suite. `log_fail` is not inert, because it is a check that fails.

D2 (exclusions, each in doubt a miss). A function that passes D1 is still not reported when:
- its text may be fixture text: a line of it lies in a region that may be a heredoc, or its head lies inside an open quote or parenthesis. Every `<<` with a delimiter word counts as an opener wherever it stands, and its region runs to the exact terminator line, or to the end of the file when there is none;
- its name is defined more than once in the file;
- a line of the file that names it also holds a `$(`, a backtick, `<(`, a pipe or a write to a file, because then a caller may check what it prints.

D3 (one finding per function). The finding has class `never-failing`, the function and its line, and the evidence `no check: all <n> line(s) are log, echo or no-op`. When mutation records also stayed green for that function, both evidences stand on the one finding. A RED record does not suppress the finding, because the current text cannot fail. Dispositions do not change: a function finding is never edited by the tool.

D4 (the figure). `scanned.without_conclusive_record` counts the shell test functions, out of `scanned.shell_test_functions`, for which no record with verdict RED or STAYED GREEN names the file and the function. The digest prints it next to the never-failing count as `Never-failing: <n> (<m> of <total> shell test functions have no conclusive mutation record)`. The note for a missing evidence directory says that the class was then judged only by test bodies without a check.

D5 (known limits, stated in the product doc). A test that checks nothing is missed when it uses any line outside D1, for example `printf`, `return 0`, `local`, a message with a variable, or two commands on one line; when D2 excludes it; and when it is not a shell `test_*` function. A function can be reported although it can fail when the suite's own `log_info` or `log_pass` does a check, or when what it prints is checked by another file, by a call spread over several lines, or by a runner that calls it through a variable. A fixture function inside a quoted text can be reported when an earlier `$'...'` with an escaped quote misleads the quote count.

D7 (left-out tests are named, added after the freeze). AGENTS.md asks a generator to name what it skips. The report holds one NOTE with every file in which a shell test function that the report reads starts in a D2 region, with their number and the total of the file, and one NOTE with every function whose lines are all inert and that only the name exclusions of D2 leave out. TEST-9453 checks both.

D6 (the seven tests). Confirmed on `a3fd3f8a`: each body is one `log_info` and one `log_pass` with fixed text. They and their calls are removed. The frozen specs keep their rows; the precedent is SPEC-0398 D6. A comment at the place of each removed group names the function ids and the spec that retired them:

| Removed function | Suite | Retired by |
|------------------|-------|------------|
| test_061_stale_tbd_warning_fires_and_clears | close-work-item | SPEC-0227 Spec-AC-05 |
| test_064_stale_scan_read_error_named_warning | close-work-item | SPEC-0227 Spec-AC-05 |
| test_065_guard_unreadable_file_fails_closed | close-work-item | SPEC-0227 Spec-AC-06 |
| test_625_fallback_branch_failure_reports | release | SPEC-0228 Spec-AC-03 (planned by SPEC-0184 Spec-AC-10) |
| test_626_fallback_reset_failure_reports | release | SPEC-0228 Spec-AC-03 (planned by SPEC-0184 Spec-AC-10) |
| test_627_ps1_fallback_guarded | release | SPEC-0228 Spec-AC-03 (planned by SPEC-0184 Spec-AC-10) |
| test_648_fallback_branch_conflict_names_ref | release | SPEC-0228 Spec-AC-03 (planned by SPEC-0184 Spec-AC-10) |

No count pin, suite list, baseline or test plan reader expects them: outside their own suites only the intake, SPEC-0184 and SPEC-0398 name them.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Intake AC-001, Will do 1 | Spec-AC-01 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9451_tests_without_a_check_are_never_failing` | Exit 0; RED on the old engine, which reports none. The inert fixtures are reported with their evidence, the live ones are not. |
| Intake AC-002, Will do 1 | Spec-AC-02 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9452_fixture_functions_are_not_reported` | Exit 0; RED when the region guards are removed. |
| Intake AC-003, Will do 2 | Spec-AC-03 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9453_digest_names_unjudged_tests` | Exit 0; RED on the old digest. |
| Intake AC-004, Will do 3 | Spec-AC-04 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9454_retired_stub_tests_are_gone` | Exit 0; RED before the removal, naming all seven. The report over this repository before and after is in audit-before.log and audit-after.log. |
| Intake AC-005 | Spec-AC-05 | `env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 bash tests/skills/test-framework.sh` and `env -u AAI_ROLE bash tests/skills/test-aai-hygiene-pack.sh test_129_mutation_gate_suite_registration` | The sweep exits 0 with no failed suite; every remaining test function is called. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN every line of a shell test function has a form of D1 as spelled in a TEST-9451 fixture THEN the audit SHALL report it as never-failing with that evidence and without a mutation record, AND WHEN its body holds any other line THEN the no-check rule SHALL NOT report it. | done | docs/ai/tdd/tests-audit-misses-empty-tests/red-9451.log, docs/ai/tdd/tests-audit-misses-empty-tests/green-9451.log, docs/ai/tdd/spec-tests-audit-misses-empty-tests/mutation-TEST-9451.txt | — | — |
| Spec-AC-02 | WHEN a function without a check stands in a heredoc or a quoted text as spelled in a TEST-9452 fixture THEN the audit SHALL NOT report it as never-failing. | done | docs/ai/tdd/tests-audit-misses-empty-tests/red-9452.log, docs/ai/tdd/tests-audit-misses-empty-tests/green-9452.log, docs/ai/tdd/spec-tests-audit-misses-empty-tests/mutation-TEST-9452.txt | — | — |
| Spec-AC-03 | The report digest SHALL name the number of shell test functions without a conclusive mutation record, and their total, next to the never-failing count. | done | docs/ai/tdd/tests-audit-misses-empty-tests/red-9453.log, docs/ai/tdd/tests-audit-misses-empty-tests/green-9453.log, docs/ai/tdd/spec-tests-audit-misses-empty-tests/mutation-TEST-9453.txt | — | — |
| Spec-AC-04 | The seven functions of D6 and their calls SHALL be gone, a comment in each suite SHALL name each id with the spec that retired it, AND the report over this repository SHALL list none of them. | done | docs/ai/tdd/tests-audit-misses-empty-tests/red-9454.log, docs/ai/tdd/tests-audit-misses-empty-tests/green-9454.log, docs/ai/tdd/tests-audit-misses-empty-tests/audit-before.log, docs/ai/tdd/tests-audit-misses-empty-tests/audit-new-rule.log, docs/ai/tdd/tests-audit-misses-empty-tests/audit-after.log, docs/ai/tdd/spec-tests-audit-misses-empty-tests/mutation-TEST-9454.txt | — | — |
| Spec-AC-05 | WHEN the change is applied THEN a full sweep SHALL pass AND every test function left in a suite SHALL still be called. | done | docs/ai/reports/VALIDATION-20261224-122000-tests-audit-misses-empty-tests.md, docs/ai/reports/evidence-tests-audit-misses-empty-tests-r2/ac05-sweep-evidence.txt, docs/ai/reports/VALIDATION-20261224-123500-tests-audit-misses-empty-tests.md, docs/ai/tdd/tests-audit-misses-empty-tests/green-487.log | — | — |

## Implementation plan

Order: TEST-9451 to TEST-9454 (RED), the rule and the figure, then the removals, then the product doc. Edited files are the inline review scope above.

Seams:
- S1 `stripHeredocs` and `parseShellFunctions` give the function; the rule reads the raw file text for the same lines, so a line the stripper blanked can never look like an empty line. TEST-9451 holds a live test whose message names a heredoc opener.
- S2 the never-failing findings from mutation records and from bodies share one finding id per function. TEST-9451 holds a function with both.
- S3 the edited suites and `check-test-registration.mjs`: TEST-487 runs it over the live tree.

TEST-9401 looks up the first never-failing finding of its fixture. That fixture also holds a test that only echoes, so the lookup now names the function it means.

Edge cases: a body of comments and blank lines only is a Bash syntax error and is not reported; a function defined twice; a function whose output a caller captures.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9451 | Spec-AC-01 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9451_tests_without_a_check_are_never_failing`: every inert form is reported once with its evidence; every live form, a redefined function and a captured one are not. RED on the old engine. | sed:s/if \(!INERT_LINE_RE\.test\(line\)\) return 0;// in .aai/scripts/lib/tests-audit-core.mjs judges every line inert | green |
| TEST-9452 | Spec-AC-02 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9452_fixture_functions_are_not_reported`: functions in heredocs, in spellings the stripper knows and does not know, and in quoted texts are not reported; a real one next to them is. RED on the old engine through that control. | sed:s/inside\.has\(at\)/false/ in .aai/scripts/lib/tests-audit-core.mjs ignores the fixture regions | green |
| TEST-9453 | Spec-AC-03 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9453_digest_names_unjudged_tests`: the digest and the JSON figure over the fixture, again after one record turns INCONCLUSIVE, and with no evidence directory. RED on the old digest. | sed:s/r\.verdict !== 'INCONCLUSIVE'\)\.map/r.verdict).map/ in .aai/scripts/lib/tests-audit-core.mjs counts an inconclusive record | green |
| TEST-9454 | Spec-AC-04 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9454_retired_stub_tests_are_gone`: neither suite names the seven functions as code, each id stands in a comment with its retiring spec, and the report over this repository lists none. RED before the removal. | sed:s/SPEC-0228 Spec-AC-03/SPEC-0228/g in tests/skills/test-aai-release.sh drops the trace of the release ids | green |
| TEST-487 | Spec-AC-05 | integration | tests/skills/test-aai-hygiene-pack.sh | `env -u AAI_ROLE bash tests/skills/test-aai-hygiene-pack.sh test_129_mutation_gate_suite_registration`: existing function; every defined test function in `tests/skills` is called. The sweep itself is the run named in Verification. | sed:s/  test_063_pr_none_terminal_completion\n// in tests/skills/test-aai-close-work-item.sh leaves a function uncalled | green |

Material untested risk: the rule reads shell with text rules, not a parser. The limits in D5 can still give a false finding; the operator checks it, because the tool never edits a function. The Windows and node test files are not read by this rule.

## Verification

- RED: TEST-9451 to TEST-9454 exit non-zero on the pre-change code; logs in `docs/ai/tdd/tests-audit-misses-empty-tests/`.
- GREEN: every Test Plan command exits 0; the three edited suites pass whole.
- Audit report before and after over this repository, with the same evidence directories: `audit-before.log`, `audit-new-rule.log`, `audit-after.log`.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs under `docs/ai/tdd/tests-audit-misses-empty-tests/`, one mutation record per TEST under `docs/ai/tdd/spec-tests-audit-misses-empty-tests/`, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.

### Evidence by strategy

| Strategy     | Evidence this spec may demand                                   |
|--------------|-----------------------------------------------------------------|
| tdd / hybrid | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the full verification matrix — unchanged |
| loop         | per-TEST-xxx green runs; RED-proof observed, storage optional    |
| direct       | targeted regression tests green (exit codes) plus the scoped diff — NO stored RED artifact, NO matrix beyond the declared versions |
| untested     | the recorded strategy rationale plus the scoped diff — no test suites demanded for the scope itself |
