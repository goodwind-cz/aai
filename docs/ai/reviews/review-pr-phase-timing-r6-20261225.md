# Code review, round 6: pr-phase-timing

Reviewer model: claude-opus-5-6. Scope: `git diff origin/main...HEAD` at bd25a4e7 (base db6b3e79); new since the last reviewed head: d33e54fb, the merge bb0a86cd and the ledger commit bd25a4e7.
Spec: docs/specs/SPEC-0405-spec-pr-phase-timing.md. Previous round: review-pr-phase-timing-r5-20261225.md.

security_relevant: true

(Round 5 said true; the view that permission rules have of `git push` and `git add` is unchanged in this round.)

```yaml
review:
  scope: origin/main...bd25a4e7
  spec: docs/specs/SPEC-0405-spec-pr-phase-timing.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-8101; in pwsh 7 staging now gets its end (TEST-8110, TEST-8111, rev5 repro rc 0)" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-8102 (2 cases), TEST-8103, TEST-8104" }
      - { ac: Spec-AC-03, call: compliant, citation: "three TEST-8104 cases" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/SKILL_PR.prompt.md:140-144,362; TEST-8101, TEST-8107, TEST-8109, TEST-8110" }
      - { ac: Spec-AC-05, call: compliant, citation: "both TEST-8105 cases; outcome unknown is shown by loop-digest (TEST-8110)" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-8106; exit code in pwsh 7 checked in four ways, see the table" }
      - { ac: Spec-AC-07, call: compliant, citation: "EVENTS full_sweep rc 0 at bb0a86cd; HEAD adds two ledger lines only" }
      - { ac: confirmed-scope, call: compliant, citation: "the changed paths of this round are the recorder, its prompt sentence, their tests and byte ledgers, spec, decision, review report and index: all map to 'measure and show'" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B5, file: tests/skills/lib/pr-timing.test.mjs, line: 542,
          issue: "the name of TEST-8110 claims 'an exit value that is no exit code never fails a git command that succeeded'; that is false, and the test itself expects exit 1 for an empty, a missing and a literal `$?` value",
          failure_scenario: "`end staging --exit $LASTEXITCODE` typed in bash, where the variable is empty: git add succeeds, the file is staged, the command exits 1" }
  cannot_verify:
    - { claim: "the timed form works in Windows PowerShell 5.1 and in pwsh 7 on Windows, and TEST-8111 passes there", closes_with: "the ps1-quality run on the final head" }
    - { claim: "the suites pass on Linux and Windows inside the CI limits with this head", closes_with: "the CI run of pull request 785 on the final head; the pull request is still at 021c4954" }
    - { claim: "timing works in a real ceremony on Windows, where the shell id is not compared", closes_with: "one ceremony or test-aai-pr-timing.sh on Windows" }
    - { claim: "permission rules of other projects match the literal git command inside the one-line form", closes_with: "a run in a project with such a rule; this repository ships none" }
    - { claim: "the owner accepts the amended D2, D3, D4, D7 and Spec-AC-04", closes_with: "a disposition of fu-amend-spec-pr-phase-timing" }
  overall: fail
```

## BLOCKING

BLOCKING B5: a test name claims a universal negative that is false backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt/rev6/unset-value.sh

Run: `bash /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt/rev6/unset-value.sh /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt/rev6/pw1/repo`
prints `staged=[app.txt] rc=1` and exits 1.

- The behaviour is right and should stay: with an unreadable value the script cannot know what git did, so it must not report success. Only the wording is wrong.
- It blocks because the review canon ranks a test name with an unproven "never" as BLOCKING ("rename it or prove the negative"). No runtime defect was found.
- The same claim stands in `.aai/scripts/pr-step.mjs` lines 11-13 and in spec D4 ("`end` then exits 0 for `True` and 1 for anything else, so a git command that succeeded is never reported as failed").
- Smallest fix: limit the claim to the `True` and `False` of PowerShell in all three places, for example "PowerShell's True exits 0, any other value that is no exit code exits 1, both unknown". The names in aai-pr-timing.Tests.ps1 are already limited that way. The spec sentence needs its amendment record.

## NON-BLOCKING

None. B4 and N6 of round 5 are fixed.

## What the merge reviewer required

| Requirement | Result |
|---|---|
| Exit code stays git's own in PowerShell 7 | yes with `$LASTEXITCODE`, see the table below |
| Exit code in PowerShell 5.1 | the guarded line is a parse error there, with or without the timer, and runs nothing; the prompt sends the agent to bash or PowerShell 7. Not run here, see cannot_verify |
| `True` or `False` never ends as a usage error over a successful git command | yes: `True` 0, `False` 1, never 2 |
| Unreadable value: unknown with a NOTE, never 0, never a refusal | yes: recorded as `unknown`, exit code null; also for empty, missing, `1.0`, `0x0`, `+0` and an 11-digit number |
| Prompt names `$LASTEXITCODE` and says what holds in 5.1 | yes, .aai/SKILL_PR.prompt.md:142-144 |
| Tested with real pwsh 7, and 5.1 in the existing job | yes: TEST-8110 runs pwsh 7; TEST-8111 is found by the directory-based Pester steps of ps1-quality.yml, with no workflow edit and no added skip |
| N6 corrected | yes, code comment and D7 |

What the caller sees in pwsh 7.6.3, real scripts:

| Line | Script ending in `exit $LASTEXITCODE` | Session after the line | `pwsh -Command` |
|---|---|---|---|
| plain guarded `git add`, ok / fails | 0 / not run | True, 0 / False, 128 | not run for the guarded line; the bare command matches the timed form in TEST-8110 |
| timed, `$LASTEXITCODE`, ok / fails | 0 / 128 | True, 0 / False, 128 | 0 / 1 |
| timed, `$?`, ok / fails | 0 / 1 | True, 0 / False, 1 | 0 / 1 |

## Merge resolution

- Conflicts in CHANGELOG, INDEX and the ledgers keep both sides. No conflict marker is left.
- origin/main is a byte-exact prefix of EVENTS, METRICS, decisions and test-runs at HEAD.
- hook-gate.mjs from main starts none of the recording scripts, so the two changes do not touch.

## Checks run

- In a scratch clone of HEAD: test-aai-pr-timing.sh rc 0, nine TEST ids, nothing skipped; aai-pr-timing.Tests.ps1 under pwsh 7: 3 passed; PSScriptAnalyzer reports nothing on that file.
- The round 5 reproduction now exits 0.
- Six mutants, each red in TEST-8110: `True` exits 2, `False` exits 0, unknown recorded as ok, unknown recorded as refused, the prompt sentence removed, 256 not mapped.
- `spec-amend.mjs list --strict` rc 0, spec-lint pass, docs-audit `--check --strict --no-event` rc 0 and CLEAN. No full sweep was run.

## Next steps

Correct the wording of B5 in the three places, then review the delta.
