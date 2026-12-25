# Code review, round 5: pr-phase-timing

Reviewer model: claude-opus-5-6. Scope: `git diff origin/main...HEAD` at 91f5d16a; new diff since the last reviewed code head: `021c4954..HEAD`.
Spec: docs/specs/SPEC-0405-spec-pr-phase-timing.md. Previous round: review-pr-phase-timing-r4-20261225.md.

security_relevant: true

(The first requirement of this round restores the view that permission rules and hooks have of `git push` and `git add`.)

```yaml
review:
  scope: origin/main...91f5d16a
  spec: docs/specs/SPEC-0405-spec-pr-phase-timing.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: non-compliant, citation: "holds in bash, zsh, dash and sh (TEST-8101); in pwsh 7 staging and push get a start and never an end, see B4" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-8102 (2 cases), TEST-8103, TEST-8104; two mutants red" }
      - { ac: Spec-AC-03, call: compliant, citation: "three TEST-8104 cases" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/SKILL_PR.prompt.md:140,360; TEST-8101, TEST-8107, TEST-8109; three mutants red" }
      - { ac: Spec-AC-05, call: compliant, citation: "both TEST-8105 cases" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-8106, also with a timing library that does not load; the exit code in pwsh 7 is B4" }
      - { ac: Spec-AC-07, call: compliant, citation: "EVENTS full_sweep rc 0 at b48a7a2c; HEAD adds only the ledger lines and the index" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to 'measure and show' or to its tests, close records and generated pages" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B4, file: .aai/SKILL_PR.prompt.md, line: 360,
          issue: "the timed form passes $? to `end`; in PowerShell $? is True or False, so `end` exits 2 (usage) and records nothing",
          failure_scenario: "an agent whose shell is pwsh 7 pushes successfully: the step ends with exit 2 instead of 0, and the record shows the push as interrupted. Same for every staging (line 140 and the three 'timed form' places)" }
      - { rank: NON-BLOCKING, id: N6, file: .aai/scripts/lib/pr-timing.mjs, line: 70,
          issue: "the comment and spec D7 say node sets NODE_TEST_CONTEXT in a test file; it does so only under `node --test`",
          failure_scenario: "a future test file that runs a recording script in its own checkout, started as `node x.test.mjs`, would write into an open run" }
  cannot_verify:
    - { claim: "the suite passes on Linux and Windows and inside the CI limit with this head", closes_with: "the CI run of pull request 785 on the final head; the pull request is still at 021c4954" }
    - { claim: "timing works in a real ceremony on Windows, where the shell id is not compared", closes_with: "one ceremony or test-aai-pr-timing.sh on Windows" }
    - { claim: "permission rules of other projects match the literal git command inside the one-line form", closes_with: "a run in a project with such a rule; this repository ships none" }
    - { claim: "seven long suites and aai-live-status leave the record unchanged when started directly", closes_with: "a direct run of aai-state, aai-ride-sweep, aai-follow-ups, aai-attribution, aai-release-cut, aai-merge-cleanup, aai-release, aai-live-status in a checkout with an open run; read only: each sets the marker at top level" }
    - { claim: "the owner accepts the amended D2, D3, D4, D7 and Spec-AC-04", closes_with: "a disposition of fu-amend-spec-pr-phase-timing" }
  overall: fail
```

## BLOCKING

BLOCKING B4: a successful `git add` or `git push` is reported as a failure in PowerShell 7 backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt/rev5/pwsh-exit.sh

Run it with a new directory as the second argument:
`bash /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt/rev5/pwsh-exit.sh /Users/ales/Projects/aai-worktrees/pr-timing /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt/rev5/pw2`

| Form, pwsh 7.6.3, real scripts | Exit | Record |
|---|---|---|
| origin/main: `<pin-guard> && git add app.txt` | 0 | - |
| this PR, `git add` succeeds (file is staged) | 2 | start, no end |
| this PR, `git add` fails | 2 (git: 128) | start, no end |
| `$LASTEXITCODE` instead of `$?`, succeeds | 0 | ok 0 |
| `$LASTEXITCODE` instead of `$?`, fails | 128 | failed 128 |

- It breaks "the exit code of the ceremony step stays git's own", and it is a regression: the plain command works there on origin/main.
- docs/TECHNOLOGY.md lists PowerShell 5.1 and 7.x as confirmed. In 5.1 `&&` does not parse, so there the guarded commands failed before this PR too.
- The git command itself runs correctly and nothing is lost.
- Smallest fix found: the TIMED FORM text in step 2 says that PowerShell uses `$LASTEXITCODE` in place of `$?`. A test should pin that sentence, and run the form in pwsh where pwsh exists.

## NON-BLOCKING

- N6 (P3): no existing test is affected. ride-status, pr-description-limit, live-project-platform, release-notes-docs and aai-bootstrap were started with plain `node` in a checkout with an open run and never called the recorder there.
  accepted residual: a wrong half-sentence and a case no test reaches. Correct the comment and D7 together with B4.

## What the merge reviewer required

| Requirement | Result |
|---|---|
| Literal `git add` and `git push` in the prompt | yes, all places; the two amend repairs are plain again and untimed, as D4 states |
| `pr-step.mjs` starts no changing git command | yes; the recorder runs only `rev-parse` and `remote get-url` |
| Exit code stays git's own, also when timing fails | yes in bash, zsh, dash, sh; no in pwsh 7 (B4) |
| Interrupted step shows no end, never zero | yes; if only git is killed and the shell lives, the end says interrupted with the real duration |
| `<pin-guard> && ` in front of git | yes; a refused guard returns 7, stages nothing and is recorded as refused |
| Times come from the script | yes |
| No other visible command moved behind a wrapper | yes, checked over the whole PR diff of SKILL_PR |
| CHANGELOG, product doc, spec | correct, apart from D4 "the whole command returns the code of git" (B4) and N6 |
| Suite runs never write to the record | yes, see below |
| A real refused preflight stays recorded | yes, TEST-8109 and TEST-8102 |

## Checks run

- test-aai-pr-timing.sh in the worktree: rc 0, all eight TEST ids.
- A scratch clone with an open run and a recorder that logs each call for that clone: 31 suites that set the marker, plus the metrics case test_3740, started directly without the marker in the environment. The record stayed byte-identical. All recorder calls in the clone (preflight, waiver, doctor, metrics) were protected.
- 30 of the 31 suites passed. aai-doctor TEST-439 failed only on the log line I had added to the clone; that suite passes in the recorded sweep.
- Mutants, each red: test check removed, NODE_TEST_CONTEXT ignored, shell id not compared, killed exit codes not mapped, marker removed from one suite.
- `spec-amend.mjs list --strict` rc 0, spec-lint pass. No full sweep and no docs generator was run.

## Next steps

Fix B4, correct N6 with it, then review the delta.
