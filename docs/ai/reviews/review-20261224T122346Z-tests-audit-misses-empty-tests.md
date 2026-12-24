# Code review: tests-audit-misses-empty-tests

```yaml
review:
  scope: 311e3dcf166ab0311d5209df9c4662f2cff4419c..3ab18065b5acc7155d2579a150791297bb31e67a
  spec: docs/specs/SPEC-DRAFT-spec-tests-audit-misses-empty-tests.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/tests-audit-core.mjs:322 and :347-361; TEST-9451 rerun rc 0; deviation in the Test Plan claim, see NB-1" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/tests-audit-core.mjs:327-341; TEST-9452 rerun rc 0" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/tests-audit-core.mjs:696-697, :723, :786; TEST-9453 rerun rc 0" }
      - { ac: Spec-AC-04, call: compliant, citation: "tests/skills/test-aai-close-work-item.sh and test-aai-release.sh: seven definitions and seven calls removed; TEST-9454 rerun rc 0" }
      - { ac: Spec-AC-05, call: compliant, citation: "run test-20261224-110138 at 3ab18065, rc 0, 155 PASS, 1 SKIP, 0 FAIL (validation round 2); TEST-487 rerun rc 0" }
      - { ac: confirmed-scope, call: compliant, citation: "all 15 changed paths mapped, none unannounced" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-test-canon.sh, line: 1907,
          issue: "NB-1 (P2): the live fixture of TEST-9451 names a heredoc opener in test_515, so the engine skips the rest of that fixture file; cases 516 to 522 can never fail",
          failure_scenario: "delete the whole redefinition and caller guard from uncheckedLines: TEST-9451 still passes, and the audit reports captured, piped and redefined tests as never-failing" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/tests-audit-core.mjs, line: 330,
          issue: "NB-2 (P3): a shift such as 1 << 28, or << in a message or a regular expression, turns the rule off for the rest of the file, and neither the report nor the product doc says so",
          failure_scenario: "append an empty test and its call to test-aai-hook-installer-node.sh or test-aai-git-hook-templates.sh: the report says Never-failing: 0" }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-test-canon.sh, line: 2042,
          issue: "NB-3 (P3): no fixture proves that heredoc text is left out of the quote count",
          failure_scenario: "remove the early return at tests-audit-core.mjs:337: TEST-9452 still passes, while an apostrophe in heredoc text would then shift the quote count for the rest of the file" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/tests-audit-core.mjs, line: 330,
          issue: "NB-4 (P3): a fixture function can be reported in two spellings the spec does not name",
          failure_scenario: "cat > a.sh << backslash, delimiter on the next line; or v=\"${v#'\"'}\" before a single-quoted fixture text" }
  cannot_verify:
    - { claim: "the changed suites pass on the Linux CI runner", closes_with: "a green CI run at the final head" }
    - { claim: "the mutation evidence travels with the change", closes_with: "a replay by whoever holds docs/ai/tdd; the records are gitignored" }
  overall: pass
```

security_relevant: false

- Reviewer model: claude-opus-5-6. The validation reports name the same model as implementer, so this review is independent in context but not in model. Validation ran on claude-sonnet-5-5.
- Preflight: `worktree.user_decision` is `worktree` and its `ref_id` is this ride; HEAD of the publication checkout equals the end of the range. Its only uncommitted changes are appended lines in `docs/ai/EVENTS.jsonl` and `docs/ai/tests/test-runs.jsonl`. They are outside the range.
- Probes ran in a scratch clone. I ran the six test functions named below, no whole suite and no sweep. The dispatch held no coaching.

## Verdict 1: spec_compliance pass

| Row | Call | Evidence |
|---|---|---|
| Spec-AC-01 | compliant | The allow list and the exclusions match D1 to D3. TEST-9451 passes. A probe with seven call shapes reported plain, bare-helper and subshell-called stubs, and stayed silent on a call counted with `$((` and on a name in a line with a pipe. It also reported a test whose output a suite helper checks (`expect_output test_x "x"`), which D5 names as a limit. |
| Spec-AC-02 | compliant | TEST-9452 passes. The criterion is bound to the spellings of its fixtures; NB-4 names two others. |
| Spec-AC-03 | compliant | The figure is in the digest and in the JSON. INCONCLUSIVE does not count as judged. TEST-9453 passes. |
| Spec-AC-04 | compliant | Over the base suites the rule finds exactly the seven named tests; over the head it finds none. Each id has one comment line that names its retiring spec. I read SPEC-0227 Spec-AC-05 and Spec-AC-06 and SPEC-0228 Spec-AC-03: they cover the retired behaviour. |
| Spec-AC-05 | compliant | I did not repeat the sweep. Its evidence names this head, rc 0 and no failed suite. The row is still `planned`; the close step sets it. |
| confirmed-scope | compliant | See the map below. |

Scope map:
- Will do 1 and 2: `.aai/scripts/lib/tests-audit-core.mjs`, `tests/skills/test-aai-test-canon.sh`.
- Will do 3: `tests/skills/test-aai-close-work-item.sh`, `tests/skills/test-aai-release.sh`.
- Behaviour changes, disclosed: `docs/product/tests-audit.md`, `CHANGELOG.md`.
- Support for all items: the spec, and the generated or ledger files `docs/INDEX.md`, `docs/ai/EVENTS.jsonl`, `docs/ai/decisions.jsonl`, `docs/ai/tests/test-runs.jsonl`, `docs/ai/factory-report*` and `docs/ai/overview*`.
- Won't do: no mutation record is committed, no workflow or suite-map file is touched, and no removed test checked anything.

Deviations from the frozen spec:
1. The Test Plan row of TEST-9451 says that a redefined and a captured function are shown not to be reported. The code behaves that way, but the test does not show it (NB-1).
2. D1 says the log helpers and `echo` come "with arguments"; the code also accepts them bare. Such a test cannot fail either. Validation round 2 recorded this as its NB-2.

## Verdict 2: code_quality pass

No BLOCKING finding.

### NB-1 (P2): seven cases of TEST-9451 cannot fail

`tests/skills/test-aai-test-canon.sh:1907`. The fixture suite `live` holds `log_info "usage: cat <<USAGE"` in test_515. The engine reads that as a heredoc without a terminator and skips everything after it. So test_516 to test_522 are silent whatever the rest of the rule does. These are the only cases for a redefined, a captured, a piped and a process-substituted test.

| Suite | Engine | TEST-9451 |
|---|---|---|
| as shipped | whole redefinition and caller guard deleted | passes |
| test_515 moved to the end of the fixture | as shipped | passes |
| test_515 moved to the end | redefinition guard deleted | fails, names test_517 |
| test_515 moved to the end | capture guard deleted | fails, names test_518 and test_520 |
| test_515 moved to the end | pipe guard deleted | fails, names test_519 |

The shipped engine is correct here; only the proof is missing. The recorded mutation for TEST-9451 could not show it, because its output ends at test_513.

Proposed disposition: (a) remediate in this branch before the PR. Move test_515 to the end of the fixture or into a fixture suite of its own. This changes only the test; the table shows that it passes on the shipped engine.

### NB-2 (P3): one misread line turns the rule off for the rest of a file

`.aai/scripts/lib/tests-audit-core.mjs:330`. In this repository 241 of 4106 shell test functions in eight suites start inside such a region, so the rule never judges them. In `test-aai-docs-audit.sh` it is 79 of 220, because of `maxBuffer: 1 << 28`; in `test-aai-git-hook-templates.sh` it is all 18. I appended an empty test to two of these suites and the report still said `Never-failing: 0`.

No empty test is hidden today: without the exclusions the rule finds none at the head either. D2 of the spec allows the behaviour. The product doc says only that a test which "may be the text of a fixture" is not reported, which does not tell a reader that whole suites are left out.

Proposed disposition: (a) add one sentence to the limits in `docs/product/tests-audit.md`, together with NB-1. A smaller region, for example no opener when the word after `<<` is a number, changes D2 and belongs in a follow-up (suggested: `fu-tests-audit-shift-read-as-heredoc`).

### NB-3 (P3): the quote count over heredoc text has no test

Removing the early return at `.aai/scripts/lib/tests-audit-core.mjs:337` leaves TEST-9451 to TEST-9453 green. The heredoc in the control fixture of TEST-9452 holds no apostrophe.

Proposed disposition: (a) add an apostrophe to that heredoc while NB-1 is fixed. Otherwise (d), accepted residual: an unexercised edge with no observed bite.

### NB-4 (P3): two more spellings report a fixture function

Both were reproduced in a scratch fixture: a heredoc opener split from its delimiter by a line continuation, and a quoted quote inside a parameter expansion before a quoted fixture text. D5 names only `$'...'` as a cause; the product doc gives that as an example, which covers the second spelling. The split opener does not occur in `tests/`, and the report over this repository has no false finding.

Proposed disposition: (d) accepted residual: no observed bite, and the tool never edits a function.

## Verdict 3: cannot_verify

- The changed suites on the Linux CI runner. All evidence is from macOS. A green CI run at the final head closes it.
- The mutation evidence outside this machine. The records are gitignored, so a reader of the PR cannot check them. Validation round 2 replayed 5 of 5.

## Commands

| Command | Exit |
|---|---|
| `test-aai-test-canon.sh` with test_9401, test_9451, test_9452, test_9453 and test_9454, one at a time | 0 each |
| `test-aai-hygiene-pack.sh test_129_mutation_gate_suite_registration` | 0 |
| `node .aai/scripts/spec-lint.mjs --path <spec>` | 0 |
| 11 single edits of the engine, each with TEST-9451 to TEST-9453 | 4 caught, 7 not: the three guards of NB-1, the edit of NB-3, and three that only make the rule quieter or have no known effect |

## Next steps

1. Fix NB-1, and with it NB-2 (the sentence) and NB-3. Rerun `test-aai-test-canon.sh` and renew the affected mutation records.
2. Record the disposition of each finding in the `code_review` notes.
3. Read the CI result at the final head.
