# Code review, round 7: pr-phase-timing

Reviewer model: claude-opus-5-6. Scope: `git diff bd25a4e7..HEAD` at 0a266a5c, the fix of B5. Everything this diff does not touch carries over from round 6.
Spec: docs/specs/SPEC-0405-spec-pr-phase-timing.md. Previous round: review-pr-phase-timing-r6-20261225.md.

security_relevant: true

(An earlier round said true; this diff changes nothing a permission rule sees.)

```yaml
review:
  scope: bd25a4e7..c36e1ea5
  spec: docs/specs/SPEC-0405-spec-pr-phase-timing.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "carried from round 6; TEST-8101 green at 0a266a5c" }
      - { ac: Spec-AC-02, call: compliant, citation: "carried; TEST-8102, TEST-8103, TEST-8104 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "carried; three TEST-8104 cases green" }
      - { ac: Spec-AC-04, call: compliant, citation: "SKILL_PR unchanged; TEST-8101, TEST-8107, TEST-8109, TEST-8110 green; see N7 for the known limit" }
      - { ac: Spec-AC-05, call: compliant, citation: "carried; both TEST-8105 cases green" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-8106 and TEST-8110 green; the exit values were also checked by hand" }
      - { ac: Spec-AC-07, call: compliant, citation: "EVENTS full_sweep rc 0 at bb0a86cd; since then only comments, two test names, spec text, ledger lines and a review report changed" }
      - { ac: confirmed-scope, call: compliant, citation: "all eight changed paths are the recorder, its tests, its spec or its records: they map to 'measure and show'" }
  code_quality:
    verdict: pass   # at c36e1ea5; it was fail at 8b5a4ce3 because of B6, now fixed
    findings:
      - { rank: NON-BLOCKING, id: N7, status: "fixed in 8b5a4ce3", file: tests/skills/lib/pr-timing.test.mjs, line: 497,
          issue: "wording only: the name of TEST-8109 (and test_8109_tests_never_record, spec D3 'A test records nothing either', CHANGELOG 'Test runs add nothing to the record') is wider than the limit that D7 and the corrected comment state",
          failure_scenario: "a test file started with plain `node` in a checkout with an open run calls pr-step.mjs: the step is recorded" }
  cannot_verify:
    - { claim: "the timed form works in Windows PowerShell 5.1 and in pwsh 7 on Windows, and TEST-8111 passes there", closes_with: "the ps1-quality run on the final head" }
    - { claim: "the suites pass on Linux and Windows inside the CI limits with this head", closes_with: "the CI run of pull request 785 on the final head" }
    - { claim: "timing works in a real ceremony on Windows, where the shell id is not compared", closes_with: "one ceremony or test-aai-pr-timing.sh on Windows" }
    - { claim: "permission rules of other projects match the literal git command inside the one-line form", closes_with: "a run in a project with such a rule; this repository ships none" }
    - { claim: "the owner accepts the amended D2, D3, D4, D7 and Spec-AC-04", closes_with: "a disposition of fu-amend-spec-pr-phase-timing" }
    - { claim: "the description of pull request 785 does not repeat the withdrawn claim", closes_with: "reading it; this review did not open the pull request" }
  overall: pass   # at c36e1ea5
```

## BLOCKING

None at 0a266a5c; B5 is fixed. B6 was new in 8b5a4ce3 and is fixed in c36e1ea5, see the two re-read sections.

## NON-BLOCKING

N7 (P3): concerns wording alone and hides no wrong behaviour.

- Reproduction: `bash /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt/rev7/plain-node.sh` prints `before=2 after-node--test=2 after-plain-node=3`.
- The behaviour is the known limit from N6 of round 5, and D7 states it. Round 5 found no existing test that reaches it.
- It is not ranked BLOCKING like B5. TEST-8110 itself expected the opposite of its old name. TEST-8109 checks every script that records, both runner markers, and that every shell suite naming one of the scripts sets the marker. Only the plain `node` start is outside it.
- Recommended disposition: accepted residual: a known limit that D7 states and no existing test reaches. Rewording is optional, for example "a run marked as a test", when these lines are next edited.

## What was checked

| Check | Result |
|---|---|
| No behaviour change | `pr-step.mjs` and `lib/pr-timing.mjs` are byte-identical to bd25a4e7 once whole-line comments are removed; in the two test files only a test name changed |
| Comment in `pr-step.mjs` | true: `True` exits 0; `False`, empty, missing and `1.0` exit 1, each with the NOTE; `7` exits 7 |
| Spec D4 | true, and says the same as the comment |
| Comment in `lib/pr-timing.mjs` | true: it now speaks of a run marked as a test |
| New test names | true: each says what its test asserts |
| Success claim | limited to `True` and `False`; an empty or missing value is said to exit 1 even if git succeeded |
| Withdrawn claim elsewhere | not in CHANGELOG, docs/product/telemetry.md, SKILL_PR, spec or tests; it remains only as a quotation in the round 6 report and in the amendment record that withdraws it |
| Amendment record | matches the text: only D4 changed in the spec, and the behaviour is unchanged |
| Ledgers | EVENTS and decisions of bd25a4e7 are byte-exact prefixes of HEAD |

## Checks run

In a scratch clone of 0a266a5c:

- test-aai-pr-timing.sh: rc 0, nine TEST ids, nothing skipped.
- aai-pr-timing.Tests.ps1 under pwsh 7: 3 passed.
- `spec-amend.mjs list --strict`: rc 0. spec-lint on the spec: pass. docs-audit `--check --strict --no-event`: rc 0, CLEAN.
- No full sweep was run.

## Next steps

N7 and B6 are fixed and need no disposition. Commit this report and let CI run on the final head.

## Re-read of N7

Head read: 8b5a4ce3e5290ce92fa45966322bd547a4aaaff2, `git diff 0a266a5c..8b5a4ce3`.

Result: N7 is fixed, but the new name of TEST-8109 makes another claim that is false. It concerns wording alone; no wrong behaviour was found.

B6 (BLOCKING at 8b5a4ce3, fixed in c36e1ea5): the name of TEST-8109 says every suite sets the mark backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt/rev7/suites-mark.sh

- Run: `bash /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt/rev7/suites-mark.sh /Users/ales/Projects/aai-worktrees/pr-timing` prints `suites=159 with-mark=42` and exits 1.
- The test asserts it only for suites that name one of the recording scripts, as D7 says. That is right and should stay.
- It blocks for the same reason as B5: a test name with a universal claim that its own assertions do not make.
- Smallest fix: end the name with "and every suite that names such a script sets the mark".

| Changed text | Result |
|---|---|
| CHANGELOG and docs/product/telemetry.md: tests started through the AAI test runners or `node --test` | true; TEST-8109 checks both ways |
| Spec D3: a run marked as a test | true, agrees with D7 |
| Amendment record | matches the text; only that sentence of the spec changed |
| Shell function `test_8109_marked_runs_record_nothing` | true; definition and call both renamed, the old name is not left in the changed files |
| TEST-8109 name, first half | true |
| TEST-8109 name, second half | false, B6 |

Nothing else changed: six files, no script under `.aai/`. The request also named a regenerated index; docs/INDEX.md is not in this diff.

Checks in the scratch clone at 8b5a4ce3: TEST-8109 passes, `spec-amend.mjs list --strict` rc 0, spec-lint passes, strict docs-audit rc 0 and CLEAN, and the earlier decisions ledger is a byte-exact prefix.

RE-READ DONE

## Re-read of B6

Head read: c36e1ea5aa061bc8c87c0b10a221eb833b1c248b, `git diff 8b5a4ce3..c36e1ea5`.

Result: B6 is fixed. No finding is open; the verdict block above holds for this head.

- The diff is one line, the name of TEST-8109. Nothing else changed.
- The name now ends "and every suite that names such a script sets the mark". That is what the test asserts over the shell suites `tests/skills/test-*.sh`, and what D7 says.
- TEST-8109 passes in the scratch clone at this head.
- The cannot_verify list is unchanged.

RE-READ B6 DONE
