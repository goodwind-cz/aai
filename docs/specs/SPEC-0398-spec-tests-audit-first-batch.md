---
id: spec-tests-audit-first-batch
type: spec
number: 398
status: done
mutation_gate: v1
frozen_sha256: efbaf6c5921a301c755a82c3120d5eee9aff685edb3746be564b7b5ba10496b3
ceremony_level: 2
user_visible: true
product_doc: docs/product/tests-audit.md
links:
  requirement: tests-audit-first-batch
  intake: docs/issues/ISSUE-0168-tests-audit-first-batch.md
  rfc: null
  pr:
    - 764
  commits: []
---

# First tests-audit batch: merge the proven duplicates and fix two false duplicate findings

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0168-tests-audit-first-batch.md` (id `tests-audit-first-batch`).
- Tool: `.aai/scripts/lib/tests-audit-core.mjs` (`normalizeBody` and the duplicate block of `scan`), from `docs/specs/SPEC-0397-spec-tests-audit-with-remediation.md`.
- Specs whose Test Plans name a removed function (frozen, not edited): `docs/specs/SPEC-0025-spec-verification-before-completion.md`, `docs/specs/SPEC-0027-spec-systematic-debugging.md`, `docs/specs/SPEC-0029-spec-hook-enforced-gates.md`, `docs/specs/SPEC-0031-spec-advisory-skills.md`, `docs/specs/SPEC-0179-spec-test-framework-sweep.md`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only; Bash 3.2 compatible suites).
- Registry items closed by this scope: `fu-stale-cbpg-refs-two-suites`, `fu-suite-map-nested-suite-fail`.
- Related follow-ups that stay open, not touched here: `fu-tests-audit-gate-replay` and `fu-tests-audit-non-shell-units` (batch verification and non-shell units, neither is the duplicate rule).

## Confirmed Scope
Confirmed by: owner, 2026-12-23 (chat answer "1": merge the duplicates and fix the two stale references); the corrected duplicate list and the audit-rule fix confirmed by the orchestrator under the owner's standing grant 2026-12-13, 2026-12-23; the CI selection of the shared library added by the owner (chat answer "2" to the PR #764 merge menu, relayed 2026-12-24)

### Will do
- Reduce the five identical strict-audit tests to one, with proof that criteria and caught mutations stay covered.
- Share `nested_suite_fail` and test it once.
- Remove the stale references to `close-before-push-guard.mjs`.
- Fix the duplicate rule so the two false pairs are not reported.
- Make a change of only `tests/skills/lib/nested-suite-fail.sh` select `aai-feedback-upsert`, which tests it, and `aai-friction-wiring`, which also uses it.

### Won't do
- Remove either test of the two false pairs.
- Touch the other suites that also run the strict audit, the always-skipped tests TEST-313 and TEST-3121, or CI job selection for anything but that one library.
- Add automatic merging of functions to the tool.

### Behaviour changes
- Four fewer strict-audit runs and one fewer helper test per full sweep; the tests-audit report lists fewer duplicates.
- A pull request that changes only the shared library also runs those two suites and their existing companion `aai-layer-profiles`.

## Frontmatter status values
- draft: spec being written, not yet ready for implementation
- implementing: spec frozen, work in flight
- done: all Spec-AC reached terminal status; validation PASS recorded
- deferred: entire spec postponed; explain reason in this section
- rejected: spec was abandoned; explain rationale
- superseded: replaced by a newer spec; set links to the replacement

## Implementation strategy

- Strategy: tdd
- Rationale: the audit rule is a deterministic function over fixture suites and its two defects reproduce on demand; every removal needs a recorded mutation that the remaining test still catches, which is the evidence this strategy demands.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/tests-batch1` on branch `fix/tests-audit-first-batch`.
- User decision: worktree
- Base ref: main
- Inline review scope: `.aai/scripts/lib/tests-audit-core.mjs`, `tests/skills/lib/nested-suite-fail.sh`, `tests/skills/test-aai-debug-gate.sh`, `tests/skills/test-aai-verify-gate.sh`, `tests/skills/test-aai-advisory-skills.sh`, `tests/skills/test-aai-hooks-overlay.sh`, `tests/skills/test-aai-friction-wiring.sh`, `tests/skills/test-aai-feedback-upsert.sh`, `tests/skills/test-aai-branch-guard.sh`, `tests/skills/test-aai-close-work-item.sh`, `tests/skills/test-aai-test-canon.sh`, `tests/skills/suite-map.yaml`, `tests/skills/test-aai-suite-select.sh`, `docs/product/tests-audit.md`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (surviving strict-audit test). `test_010_strict_audit` in `tests/skills/test-aai-constitution.sh` stays, unchanged. Reasons: it is the only one of the five suites whose own inputs include a document the audit reads (`docs/CONSTITUTION.md`); its globs hold the two widest inputs of the five (`.aai/AGENTS.md`, `.aai/PLANNING.prompt.md`); it takes about 6 seconds, against 25 for `aai-hooks-overlay`. Removed: `test_008_strict_audit` in `debug-gate` and in `verify-gate`, `test_014_strict_audit` in `advisory-skills`, `test_015_strict_audit` in `hooks-overlay`, each with its call in `main()`. A comment at the place of each removed function names the survivor, and each suite header says which id moved.

D2 (when the strict audit runs on a pull request). Measured with `select-suites.mjs --files-from -` and read from the workflow and the branch protection of `main`:
- The survivor runs when the diff touches `docs/CONSTITUTION.md` (a protected path, so the full framework runs), `.aai/PLANNING.prompt.md`, `.aai/templates/SPEC_TEMPLATE.md`, `.aai/AGENTS.md` or the suite itself, and on every full run (push to main, nightly). It does not run on a diff of, for example, only `.aai/SKILL_DEBUG.prompt.md`.
- On every other pull request the same command still runs twice. `docs-numbering.yml`, job "doc-numbering guards", runs `docs-audit.mjs --check --strict --no-event` on every pull request. Its guard step only reports, but its "Enforce gate" step exits 1 when `audit_rc` is not 0 and `docs/ai/docs-audit.yaml` says `doc_number_guard: enforce`, which it does; the job is a required status check. So today that workflow blocks. It would only report if the dial went back to `report-only`.
- `test_011_seam_survival` in `tests/skills/test-aai-spec-lint.sh` runs the identical command over the repository, and `aai-spec-lint` is a `core:` suite, so it runs on every pull request that runs suites. It is one of the repeats the confirmed scope leaves alone.
- So no pull request that ran the strict audit before stops running it, whatever its diff.

D3 (shared helper). `nested_suite_fail` moves byte for byte to `tests/skills/lib/nested-suite-fail.sh`, sourced by `tests/skills/test-aai-friction-wiring.sh` and `tests/skills/test-aai-feedback-upsert.sh`; both local copies go. `test_404_nested_failure_names_file_with_linecount` in `feedback-upsert` stays unchanged and tests the library copy; `test_449` in `friction-wiring` goes. TEST-404 is the one kept because it carries the explanation of the case. CI selection: the library is a glob of the `aai-feedback-upsert` and `aai-friction-wiring` rows in `tests/skills/suite-map.yaml`, so a change of only the library selects the suite that tests it (TEST-404) and the suite that also uses it, next to `aai-win-fallback` (glob `tests/skills/lib/**`), the companions of all three and the core suites. No other path selects differently. Disclosed: neither suite calls the helper outside that test, because nested suite runs were replaced by companions (SPEC nested-suite-reruns-duplicate-sweep-time); the helper is kept because the intake asks for one shared copy, not for its removal.

D4 (stale references). Removed: `CBPG_SCRIPT` in `tests/skills/test-aai-branch-guard.sh`; in `tests/skills/test-aai-close-work-item.sh` `CLOSE_BEFORE_PUSH_GUARD`, `run_guard` (called by nothing), and `pre_f3_guard_script` with `PRE_F3_GUARD_BLOB` and `_PRE_F3_GUARD_SCRIPT` (a copy of the same deleted script, called by nothing). Comments and log lines in these two suites that name the deleted script as something the test still runs are corrected. `test_062_close_before_push_guard` (TEST-006, the absence test) stays and additionally asserts that neither variable is back. `test_065_guard_unreadable_file_fails_closed` is the retirement marker SPEC-0227 left (it asserts nothing); it stays, its text no longer names the script file.

D5 (duplicate rule). Two functions are duplicates only when both hold:
- Their text is equal after dropping comments and spacing, replacing the own function name, and masking a `TEST-<n>` id that is message text. Message text is a `log_*` helper (or `fail`, `pass`, `ok`, `skip`), or an `echo`/`printf` that starts with a verdict word, up to the next operator or `$(`, outside every quote and parenthesis, not piped or written, in a body that does not capture output over several lines.
- They read the same suite variables with the same values. A suite variable is one the file assigns outside its `test_*` functions. Values are compared as written, and variables named in a value are followed. An empty initialisation counts as no value, and every `$(mktemp ...)` counts as the same value.

The promise of Spec-AC-04 is exactly the fixtures of TEST-9407 and TEST-9408 in `tests/skills/test-aai-test-canon.sh`. A form is promised only as spelled in its fixture; every other spelling is a known limit. The lists name each fixture and what its two functions differ in.

The id is data (TEST-9407):
- `test_102_case` and `test_103_case`: the argument `--test-name-pattern=TEST-<n>`.
- `test_106_parsed_line` and `test_107_parsed_line`: an `echo` piped on the same line.
- `continued_pipe`: an `echo` piped on a continued line.
- `piped_group`, `late_closer`, `piped_loop`, `subshell`: an `echo` in a `{ }` group, a group closed on its last command line, a `for` loop or a `( )` subshell that is piped.
- `written_group`: an `echo` in a `{ }` group written to a file.
- `exec_file`: an `echo` after a line that starts with `exec >`.
- `inner_function`: an `echo` in a function defined in the test and piped.
- `substitution`, `line_substitution`: an `echo` in a `$( )` over several lines, or on one line.
- `process_substitution`: an `echo` in a `<( )`.
- `quoted_argument`, `quoted_program`: an id in a single-quoted argument, or in a `node -e` program over several lines.
- `hash_line_argument`, `hash_line_program`, `hash_line_text`: an id, or other text, on a line that starts with `#` inside an open quote.
- `heredoc`: an id in a heredoc of the test body.

The suite variable has another value, as it is read (TEST-9408):
- `test_101_budget`: `"$GATE_FILE"`.
- `test_104_case_file`: `"$CASE_FILE"`, whose value names another suite variable.
- `arithmetic`, `nested_arithmetic`: a name in `(( ))` on one line, also after an inner `))`.
- `double_bracket`: a name in `[[ ]]`.
- `child_env`: `process.env.NAME` in a `node -e` program.
- `word_in_local`, `read_before_local`, `local_from_itself`, `local_in_branch`: a read next to a `local` line that does not hide the variable.

The suite variable has another value, as it is set (TEST-9408):
- `default_value`: `: "${NAME:=value}"`.
- `read_builtin`: `read -r NAME` from a here-string.
- `printf_v`: `printf -v NAME`.
- `array_element`, `append_index`: `NAME[0]=value` and `NAME[${#NAME[@]}]=value`, read as `"${NAME[0]}"`.
- `multi_line_value`: a `$( )` over several lines.
- `mktemp_path`: a path under a `$(mktemp -d)` directory.
- `after_local`: an assignment after `local d;` on one line of a helper.
- `quoted_export`, `quoted_export_hash`, `quoted_export_lines`: `export "NAME=value"`, also with a `#` in the value or over two lines.
- `nested_quote_hash`: a `#` in a quote inside a quoted `$( )`.

Known limits, where two different tests can still be reported:
- a suite helper of the same name with another body, or with the same body over another suite value;
- a suite variable reassigned between two calls in one file, or set inside a `test_*` function;
- a value that comes from a heredoc, from a file through a `while read` loop, or from a sourced library;
- every spelling without a fixture. Seen in review: `exec` to a file after `&&`; a heredoc opened with `<<\EOF`, or on a line with `(( ))`; `(( ))` over two lines; `printf -v` with a quoted name; an escaped space before `#`.
The operator checks each finding, because the tool never edits a function. In doubt the rule stays silent: a missed duplicate costs a manual look, a false one invites removing a live test.

D6 (retiring a test id). The frozen specs keep their Test Plan rows. The precedent is SPEC-0227: rows stay as history and the later spec records the retirement. No tool resolves a frozen row to a function: `mutation-gate.mjs` reads records by spec and TEST id and the five specs carry no `mutation_gate`; `check-test-registration.mjs` checks defined functions, not planned ones; no baseline or pin in `tests/skills/lib/` or `tests/skills/test-aai-hygiene-pack.sh` names the five removed functions. SPEC-0227 left stub functions that only call `log_pass`; this scope does not, because a stub that cannot fail is what the audit exists to remove.

## Removal proof

A removed function had one assertion: the command below exits 0. Criterion: the row of the frozen spec that names it. "Same" means byte-equal command, working directory (`$PROJECT_ROOT`) and expected result.

| Removed function | Criteria it covered | Remaining test | Why the criterion and the mutations stay covered |
|------------------|---------------------|----------------|--------------------------------------------------|
| `debug-gate` test_008_strict_audit | spec-systematic-debugging/Spec-AC-03, strict audit half (TEST-008) | `constitution` test_010_strict_audit | same command `node .aai/scripts/docs-audit.mjs --check --strict --no-event`, same expected exit; setting SPEC-0027 to an invalid status reddens both |
| `verify-gate` test_008_strict_audit | spec-verification-before-completion/Spec-AC-03, strict audit half (TEST-008) | `constitution` test_010_strict_audit | same command and exit; the same mutation of SPEC-0025 reddens both |
| `advisory-skills` test_014_strict_audit | spec-advisory-skills/Spec-AC-05, strict audit half (TEST-014) | `constitution` test_010_strict_audit | same command and exit; the same mutation of SPEC-0031 reddens both |
| `hooks-overlay` test_015_strict_audit | spec-hook-enforced-gates/Spec-AC-04, strict audit half (TEST-015) | `constitution` test_010_strict_audit | same command and exit; the same mutation of SPEC-0029 reddens both |
| `friction-wiring` test_449_nested_failure_names_file_with_linecount | spec-test-framework-sweep/Spec-AC-28 (TEST-449) | `feedback-upsert` test_404_nested_failure_names_file_with_linecount, same criterion | the two helper copies and the eight assertions were identical; each of four mutations of the helper reddens both |

The other halves of those criteria (wrappers, byte floor, marker, index) have their own tests in the same suites and are not touched. No removed function has a mutation record in `docs/ai/tdd/`, so the mutations it catches are measured here: `docs/ai/tdd/tests-audit-first-batch/removal-proof.log` runs, in a scratch clone of the base commit, each removed function and its remaining test clean and under each mutation, and records both exit codes.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Intake AC-001, Will do 1 | Spec-AC-01 | `grep -lE '^test_[0-9]+_strict_audit\(\)'` over the five suites, and `env -u AAI_ROLE bash tests/skills/test-aai-constitution.sh test_010_strict_audit` | One file, `constitution` (five before the change). The survivor exits 0, and 1 under each of the five document mutations. removal-proof.log records both. |
| Intake AC-002, Will do 2 | Spec-AC-02 | `grep -rn 'nested_suite_fail()' tests/skills --include=*.sh` and `env -u AAI_ROLE bash tests/skills/test-aai-feedback-upsert.sh test_404_nested_failure_names_file_with_linecount` | One definition, in `tests/skills/lib/nested-suite-fail.sh` (two before); both suites source it; TEST-404 passes on it with unchanged assertions; test_449 is gone. |
| Intake AC-003, Will do 3 | Spec-AC-03 | `env -u AAI_ROLE bash tests/skills/test-aai-close-work-item.sh test_062_close_before_push_guard` and the stale class of `tests-audit.mjs` | Exit 0; RED before the change, naming both files. The audit reports no stale finding for the two suites (two before). |
| Intake AC-004, Will do 4 | Spec-AC-04 | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9407_argument_ids_are_not_duplicates` and the same with `test_9408_other_suite_values_are_not_duplicates` and `test_9409_real_duplicates_still_reported` | Exit 0 each. 9407 and 9408 are RED on the old rule. Over this repository at the base commit the new rule drops exactly the two false pairs and keeps the four real findings. |
| Intake AC-005 | Spec-AC-05 | `env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 bash tests/skills/test-framework.sh` and `env -u AAI_ROLE bash tests/skills/test-aai-hygiene-pack.sh test_129_mutation_gate_suite_registration` | The sweep exits 0 with no failed suite; every remaining function of the edited suites is called. |
| Intake AC-006, Will do 5 | Spec-AC-06 | `env -u AAI_ROLE bash tests/skills/test-aai-suite-select.sh test_9410_nested_fail_library_selects_its_suites` | Exit 0; RED on the old map, naming both suites. The selector's output for the library before and after is in select-before.log and select-after.log. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | Exactly one of the five strict-audit functions SHALL remain, and WHEN a document one of the other four guarded breaks the strict audit THEN the remaining function SHALL fail. | done | docs/ai/tdd/tests-audit-first-batch/removal-proof.log, docs/ai/tdd/tests-audit-first-batch/green-010.log, docs/ai/tdd/spec-tests-audit-first-batch/mutation-TEST-010.txt | — | |
| Spec-AC-02 | `nested_suite_fail` SHALL be defined once, in `tests/skills/lib/nested-suite-fail.sh`, sourced by both suites and tested once with the assertions it had. | done | docs/ai/tdd/tests-audit-first-batch/removal-proof.log, docs/ai/tdd/tests-audit-first-batch/green-404.log, docs/ai/tdd/spec-tests-audit-first-batch/mutation-TEST-404.txt | — | |
| Spec-AC-03 | `CBPG_SCRIPT`, `CLOSE_BEFORE_PUSH_GUARD` and the helpers that only served the deleted script SHALL be gone from the two suites, AND the absence test SHALL stay and fail when either variable returns. | done | docs/ai/tdd/tests-audit-first-batch/red-006.log, docs/ai/tdd/tests-audit-first-batch/green-006.log, docs/ai/tdd/spec-tests-audit-first-batch/mutation-TEST-006.txt | — | |
| Spec-AC-04 | WHEN two functions differ as the two functions of a TEST-9407 or TEST-9408 fixture do, in the spelling of that fixture, THEN the audit SHALL NOT report them as duplicates, AND it SHALL still report two functions that differ only in message ids. Every other spelling is a known limit, stated in D5 and in the product doc. | done | docs/ai/tdd/tests-audit-first-batch/red-9407.log, docs/ai/tdd/tests-audit-first-batch/red-9408.log, docs/ai/tdd/tests-audit-first-batch/red-r4-9407.log, docs/ai/tdd/tests-audit-first-batch/red-r4-9408.log, docs/ai/tdd/tests-audit-first-batch/green-9407.log, docs/ai/tdd/tests-audit-first-batch/green-9408.log, docs/ai/tdd/tests-audit-first-batch/green-9409.log, docs/ai/tdd/tests-audit-first-batch/audit-before-after.log, docs/ai/tdd/spec-tests-audit-first-batch/mutation-TEST-9407.txt, docs/ai/tdd/spec-tests-audit-first-batch/mutation-TEST-9408.txt, docs/ai/tdd/spec-tests-audit-first-batch/mutation-TEST-9409.txt | — | |
| Spec-AC-05 | WHEN the batch is applied THEN a full sweep SHALL pass AND every test function left in a suite SHALL still be called. | done | docs/ai/reports/VALIDATION-tests-audit-first-batch-round6.md, docs/ai/reports/tests-audit-first-batch-round6/sweep.out, docs/ai/tdd/tests-audit-first-batch/green-487.log, docs/ai/tdd/spec-tests-audit-first-batch/mutation-TEST-487.txt | — | |
| Spec-AC-06 | WHEN a change touches only `tests/skills/lib/nested-suite-fail.sh` THEN the suite selector SHALL select `aai-feedback-upsert` and `aai-friction-wiring`, AND another file of that directory SHALL NOT select them through this rule. | done | docs/ai/tdd/tests-audit-first-batch/red-9410.log, docs/ai/tdd/tests-audit-first-batch/green-9410.log, docs/ai/tdd/tests-audit-first-batch/select-before.log, docs/ai/tdd/tests-audit-first-batch/select-after.log, docs/ai/tdd/spec-tests-audit-first-batch/mutation-TEST-9410.txt | — | |

## Implementation plan

Order: fixture tests for D5 (RED), the rule, then D3, D4 and D1, each removal after its proof run. Edited files are the inline review scope above.

Seams:
- S1 the shared library and the `log_fail`, `qhead` and `TEST_DIR` each suite provides: TEST-404 runs the library inside the real suite.
- S2 the edited suites and `check-test-registration.mjs`: TEST-487 runs it over the live tree.
- S3 `stripHeredocs` and `parseShellFunctions` to the new variable reader: the fixtures go through the real CLI.

Edge cases: a variable reached through another variable; an id piped into a command by an `echo` that starts with a verdict word; a `mktemp` directory with another template; a `local` of the same name as a suite variable.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-010 | Spec-AC-01 | integration | tests/skills/test-aai-constitution.sh | `env -u AAI_ROLE bash tests/skills/test-aai-constitution.sh test_010_strict_audit`: existing function, unchanged; the repository-wide strict audit exits 0. RED: the invalid status below; the four removed functions' own documents are covered the same way in removal-proof.log. | sed:s/status: done/status: finished/ in docs/specs/SPEC-0027-spec-systematic-debugging.md breaks the audited condition | green |
| TEST-404 | Spec-AC-02 | integration | tests/skills/test-aai-feedback-upsert.sh | `env -u AAI_ROLE bash tests/skills/test-aai-feedback-upsert.sh test_404_nested_failure_names_file_with_linecount`: existing function, unchanged, now on the shared library: non-zero exit, named file exists, stated line count matches, early and last lines kept, more than one matched line. RED: library absent. | sed:s/ \(\$n lines\)// in tests/skills/lib/nested-suite-fail.sh drops the line count | green |
| TEST-006 | Spec-AC-03 | unit | tests/skills/test-aai-close-work-item.sh | `env -u AAI_ROLE bash tests/skills/test-aai-close-work-item.sh test_062_close_before_push_guard`: the script is absent, and neither suite names either variable. RED pre-change: both variables present. | sed:s/^GUARD=/CBPG_SCRIPT=x GUARD=/m in tests/skills/test-aai-branch-guard.sh brings the variable back | green |
| TEST-9407 | Spec-AC-04 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9407_argument_ids_are_not_duplicates`: a pair that differs in the id passed to `--test-name-pattern`, and a pair that differs in an id echoed into a pipe, are not reported. RED on the old rule. | sed:s/const MESSAGE_RE = /const MESSAGE_RE = \/.+\/g; const UNUSED_RE = / in .aai/scripts/lib/tests-audit-core.mjs masks every id again | green |
| TEST-9408 | Spec-AC-04 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9408_other_suite_values_are_not_duplicates`: equal text over another value, read directly or through a second variable, is not reported. RED on the old rule. | sed:s/, \.\.\.suiteValuesRead\(norm, vars\)// in .aai/scripts/lib/tests-audit-core.mjs ignores the values | green |
| TEST-9409 | Spec-AC-04 | integration | tests/skills/test-aai-test-canon.sh | `env -u AAI_ROLE bash tests/skills/test-aai-test-canon.sh test_9409_real_duplicates_still_reported`: a pair in two suites that differs only in message ids, with the same variable value, another `mktemp` template and a `local` that shadows a suite variable, is reported once. Passes on the old rule (control); RED by the mutation. | sed:s/ : msg\.replace\(/ : msg.trim(/ in .aai/scripts/lib/tests-audit-core.mjs masks no id | green |
| TEST-487 | Spec-AC-05 | integration | tests/skills/test-aai-hygiene-pack.sh | `env -u AAI_ROLE bash tests/skills/test-aai-hygiene-pack.sh test_129_mutation_gate_suite_registration`: existing function; every defined test function in `tests/skills` is called. The sweep itself is the run named in Verification. | sed:s/  test_007_prompt_diet_suite\n// in tests/skills/test-aai-debug-gate.sh leaves a function uncalled | green |
| TEST-9410 | Spec-AC-06 | integration | tests/skills/test-aai-suite-select.sh | `env -u AAI_ROLE bash tests/skills/test-aai-suite-select.sh test_9410_nested_fail_library_selects_its_suites`: the real selector over the real map; the library selects both suites by its own path, and another library file selects neither. RED on the old map. | sed:s/      - tests\/skills\/lib\/nested-suite-fail\.sh\n//g in tests/skills/suite-map.yaml drops both globs | green |

Material untested risk: the rule reads shell with text rules, not a parser. The known limits in D5 can still give a false pair, which the operator checks because function findings are never edited by the tool. A message helper with another name makes the rule miss a duplicate, not report a false one.

## Verification

- RED: TEST-9407, TEST-9408, TEST-9410 and TEST-006 exit non-zero on the pre-change code; logs in `docs/ai/tdd/tests-audit-first-batch/`.
- GREEN: every Test Plan command exits 0; the ten edited or proving suites pass whole.
- Removals: `docs/ai/tdd/tests-audit-first-batch/removal-proof.log`.
- Audit report before and after over this repository, with the same evidence directories.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs under `docs/ai/tdd/tests-audit-first-batch/`, one mutation record per TEST under `docs/ai/tdd/spec-tests-audit-first-batch/`, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.

### Evidence by strategy

| Strategy     | Evidence this spec may demand                                   |
|--------------|-----------------------------------------------------------------|
| tdd / hybrid | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the full verification matrix — unchanged |
| loop         | per-TEST-xxx green runs; RED-proof observed, storage optional    |
| direct       | targeted regression tests green (exit codes) plus the scoped diff — NO stored RED artifact, NO matrix beyond the declared versions |
| untested     | the recorded strategy rationale plus the scoped diff — no test suites demanded for the scope itself |
