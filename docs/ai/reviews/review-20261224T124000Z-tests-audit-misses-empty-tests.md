# Code review, round 2: tests-audit-misses-empty-tests

```yaml
review:
  scope: 311e3dcf166ab0311d5209df9c4662f2cff4419c..43b99d09159cbb40e85db625a46d1e441cf818a3
  spec: docs/specs/SPEC-0401-spec-tests-audit-misses-empty-tests.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/tests-audit-core.mjs:322 and :347-361; TEST-9451 rerun rc 0, and each caller guard except the backtick now reddens it" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/tests-audit-core.mjs:327-341; TEST-9452 rerun rc 0, reddens without each region guard" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/tests-audit-core.mjs:696-697, :723, :786; TEST-9453 rerun rc 0" }
      - { ac: Spec-AC-04, call: compliant, citation: "seven definitions and calls removed; TEST-9454 rerun rc 0; the audit lists exactly these seven with the base suites and none at the head" }
      - { ac: Spec-AC-05, call: compliant, citation: "sweep test-20261224-110138 at 3ab18065, rc 0, 155 PASS, 1 SKIP; 11 selected and CORE suites at 43b99d09 PASS (validation round 3); TEST-487 rerun rc 0" }
      - { ac: confirmed-scope, call: compliant, citation: "all 16 changed paths mapped, none unannounced" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/tests-audit-core.mjs, line: 330,
          issue: "NB-4 (P3, open from round 1): a fixture function can be reported in two spellings the spec does not name",
          failure_scenario: "cat > a.sh << backslash, delimiter on the next line; or a quoted quote inside a parameter expansion before a single-quoted fixture text" }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-test-canon.sh, line: 1949,
          issue: "NB-5 (P3, new): no fixture calls a test inside backticks, so the backtick part of the caller guard has no proof",
          failure_scenario: "drop the backtick from the caller guard in uncheckedLines: TEST-9451 to TEST-9453 stay green, and a test whose output a backtick call checks would be reported as never-failing" }
  cannot_verify:
    - { claim: "the changed suites pass on the Linux CI runner", closes_with: "a green CI run at the final head" }
    - { claim: "the mutation evidence travels with the change", closes_with: "a replay by whoever holds docs/ai/tdd; the records are gitignored" }
  overall: pass
```

security_relevant: false

- Reviewer model: claude-opus-5-6. The validation report names the same model as implementer, so this review is independent in context but not in model. Validation ran on claude-sonnet-5-5.
- Preflight: `worktree.user_decision` is `worktree` for this ride. HEAD of the publication checkout is 43b99d09. Its only uncommitted change is appended lines in `docs/ai/EVENTS.jsonl`, outside the range.
- All probes ran in scratch clones. No sweep was run. The dispatch held no coaching.

## Findings of round 1

| Finding | State | Evidence observed in this round |
|---|---|---|
| NB-1 (P2): seven cases of TEST-9451 could not fail | fixed | test_515 has its own fixture suite. Removing the guard for a redefined name, for `$(`, for `<(` or for a pipe makes TEST-9451 fail; it names test_517, 518, 520 and 519. I also put an empty probe test after each of the 21 function ends in the `live` fixture and at its end: the audit reported all 22, so no line hides a later case. |
| NB-2 (P3): one misread `<<` turns the rule off for the rest of a file, unsaid | fixed by disclosure | `docs/product/tests-audit.md:110-113` says it. A probe confirms both examples in the sentence: an empty test after `1 << 28` and one after `cat <<USAGE` in a message are not reported. A smaller region stays an idea for later (suggested: `fu-tests-audit-shift-read-as-heredoc`). |
| NB-3 (P3): the quote count over heredoc text had no test | fixed | The control heredoc of TEST-9452 holds an apostrophe. Without the early return at `tests-audit-core.mjs:337` TEST-9452 fails: "want only the real test, got:" nothing. |
| NB-4 (P3): two more spellings report a fixture function | open, accepted | The engine did not change. The report over this repository still has no never-failing finding. |

## Verdict 1: spec_compliance pass

The citations are in the block above. The delta touches no engine code. It changes the fixtures of TEST-9451 and TEST-9452, one sentence of the product doc, the first review report and two ledgers.

- The Test Plan claim of TEST-9451, that a redefined and a captured function are not reported, is now shown by the test. This closes deviation 1 of round 1.
- One deviation stays: D1 says the log helpers and `echo` come "with arguments", and the code also accepts them bare. Such a test cannot fail either.
- Spec-AC-05: the full sweep ran at 3ab18065, not at this head. The sweep planner allows the reuse, and the changed suite passed at 43b99d09. The row is still `planned`; the close step sets it.
- Each of the three retiring criteria exists in SPEC-0227 and SPEC-0228 and covers the behaviour named in the comments.

Scope map:
- Will do 1 and 2: `.aai/scripts/lib/tests-audit-core.mjs`, `tests/skills/test-aai-test-canon.sh`.
- Will do 3: `tests/skills/test-aai-close-work-item.sh`, `tests/skills/test-aai-release.sh`.
- Behaviour changes, disclosed: `docs/product/tests-audit.md`, `CHANGELOG.md`.
- Support for all items: the spec, the first review report, and the generated or ledger files `docs/INDEX.md`, `docs/ai/EVENTS.jsonl`, `docs/ai/decisions.jsonl`, `docs/ai/tests/test-runs.jsonl`, `docs/ai/factory-report*` and `docs/ai/overview*`. The three ledgers keep the base as an exact prefix.
- Won't do: nothing in the range touches it.

## Verdict 2: code_quality pass

No BLOCKING finding.

### NB-4 (P3): two more spellings report a fixture function

`.aai/scripts/lib/tests-audit-core.mjs:330`. Unchanged from round 1.

Proposed disposition: (d).
accepted residual: no observed bite, and the tool never edits a function.

### NB-5 (P3): the backtick part of the caller guard has no test

`tests/skills/test-aai-test-canon.sh:1949`. D2 excludes a test that is named on a line with a backtick. The engine does this: a probe with a backtick call was not reported. But the fixture calls its captured test only with `$( )`, so removing the backtick from the guard leaves TEST-9451 to TEST-9453 green. No suite in `tests/skills` calls a test inside backticks.

Proposed disposition: (d).
accepted residual: an unexercised edge with no observed bite; one fixture line can close it when the file is next edited.

### Note, no action

test_515 fails only when three protections are removed together: the region guard, the closing-brace check and the reading of the raw text. I confirmed that it does fail then. It is a weak proof of seam S1, but the protections cover each other.

## Verdict 3: cannot_verify

- The changed suites on the Linux CI runner. All evidence is from macOS. A green CI run at the final head closes it.
- The mutation evidence outside this machine. The records are gitignored, so a reader of the PR cannot check them. I replayed them here: 5 of 5 still redden.

## Commands

| Command | Exit |
|---|---|
| `test-aai-test-canon.sh` with test_9401, test_9406, test_9451, test_9452, test_9453 and test_9454, one at a time | 0 each |
| 15 edits of the engine, each with TEST-9451 to TEST-9453 | 11 caught, 4 not: the backtick (NB-5), and three that only make the rule quieter or are covered by another guard |
| `mutation-run.mjs --replay --spec <spec>` with the local evidence copied in | 0 |
| `tests-audit.mjs` over the head, and over the head with the two base suites | 0 and 0; never-failing 0 and 7 |
| `test-aai-hygiene-pack.sh test_129_mutation_gate_suite_registration`, `check-test-registration.mjs` | pass |
| `spec-lint.mjs --path <spec>`, `spec-amend.mjs list --strict` | 0, 0 |

## Next steps

1. Record the dispositions of NB-4 and NB-5 in the `code_review` notes.
2. Read the CI result at the final head.
