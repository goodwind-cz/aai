# Code review, round 3: pr-phase-timing

Reviewer model: claude-opus-5-6. Scope: `git diff origin/main...HEAD` at 1a885542; delta since round 2: `2b66fb33..HEAD`.
Spec: docs/specs/SPEC-0405-spec-pr-phase-timing.md. Earlier rounds: review-pr-phase-timing-20261225.md, review-pr-phase-timing-r2-20261225.md.

security_relevant: false

```yaml
review:
  scope: origin/main...1a885542
  spec: docs/specs/SPEC-0405-spec-pr-phase-timing.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-8101, re-run rc 0" }
      - { ac: Spec-AC-02, call: non-compliant, citation: ".aai/scripts/pr-preflight.mjs:277; repro R4 (finding B3)" }
      - { ac: Spec-AC-03, call: compliant, citation: "three TEST-8104 cases; round 1 repro 3 of 3 ok" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-8101, TEST-8107" }
      - { ac: Spec-AC-05, call: compliant, citation: "both TEST-8105 cases" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-8106" }
      - { ac: Spec-AC-07, call: compliant, citation: "EVENTS full_sweep rc 0 at b8d2d753, 156 passed, 1 skipped; it predates the last commit, see cannot_verify" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to 'measure and show' or its tests, close records and generated pages" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B3, file: .aai/scripts/pr-preflight.mjs, line: 277,
          issue: "a preflight refused because of its repo_root is no longer recorded, and nothing says so",
          failure_scenario: "a run is open and the input file names a repo_root that does not exist or is no git checkout" }
      - { rank: NON-BLOCKING, id: N4, file: .aai/scripts/lib/pr-timing.mjs, line: 156,
          issue: "without --ref, unreadable lines are still silent when the only readable runs belong to other branches",
          failure_scenario: "the lines of this branch's run are damaged and another ride has a run in the same clone" }
  cannot_verify:
    - { claim: "the full suite passes with the last commit, which changed four scripts after the sweep", closes_with: "a full run on the final head, locally or in CI" }
    - { claim: "the suite passes on Linux and inside the 34 minute CI limit", closes_with: "the CI run of pull request 785 on the final head" }
    - { claim: "the scripts record correctly on Windows", closes_with: "a run of test-aai-pr-timing.sh or a real ceremony on Windows" }
    - { claim: "projects whose own harness rules match 'git push' or 'git add' as a command prefix still prompt or deny, now that node runs the command", closes_with: "a run in a project with such a rule; this repository ships none" }
    - { claim: "the owner accepts the amended Spec-AC-03, D3 and D4", closes_with: "a disposition of fu-amend-spec-pr-phase-timing" }
  overall: fail
```

## BLOCKING

### B3. A preflight refused for its repo_root leaves no record

The last commit times the preflight for `input.repo_root`. When that path does not exist or is no git checkout, `timeStep` cannot find a record file and returns silently. The preflight refuses with exit 2, but the open run of the calling checkout gets no line and no NOTE. Spec-AC-02 says that when a step is refused the record SHALL show the refusal.

This is a regression: the same repro passes on 2b66fb33. The agent writes this input file by hand, and a wrong repo_root is one of the errors the preflight exists to refuse. The effect is limited to the report; the refusal itself still works.

Repro: `SRC=/Users/ales/Projects/aai-worktrees/pr-timing node --test /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/repro-refused-root.test.mjs` exits 1. With `SRC=/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/r2tree` (the scripts of 2b66fb33) it exits 0.

`platform.mjs pr-create` with a missing `--repo-root` behaves the same way (probe V, "missing dir": exit 3, no line added).

Suggested fix: when the given directory is no git checkout, time the step for the process's own directory. One place in `timeStep` covers both scripts.

## NON-BLOCKING

- N4 (P3): `ceremonyOf` raises the new error only when the record has no readable run at all. With a run of another branch plus one damaged line, the digest on this branch prints neither a NOTE nor a section (probe V, "other-branch garbage"). `--ref` does name the count. Recommended: remediate with B3 by naming the unreadable count whenever no run is shown.

## The two bot comments

- Step recorded for the wrong checkout: valid. The fix works for an existing checkout, from inside another checkout and from outside any. Removing it from either script turns the new TEST-8104 case red.
- Unreadable record silent without `--ref`: valid. The fix covers a directory in place of the file and a file with no readable run; N4 is the rest. Reverting it turns the new TEST-8105 case red. A missing record, a repository without commits and a directory outside git stay quiet.

## Earlier findings

B1, B2 and N1 stay fixed. N2 is tracked as fu-pr-timing-lost-opening. N3 is fixed: green.log and mutants.log were refreshed after the round 2 fix.

## INFO

- The allocator rewrote the spec path in the round 1 report. No other text of that report changed.
- An empty `--repo-root ""` is accepted by pr-create but the step is not recorded (probe V, "empty"). I did not trace the cause.

## Checks run

- rc 0: test-aai-pr-timing, test-aai-platform-adapter, test-aai-pr-preflight, test-aai-canon, test-aai-suite-select.
- `spec-amend.mjs list --strict` rc 0. The four append-only ledgers keep origin/main as a byte-exact prefix. No ignored file is tracked.
- Probes: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/probe-r3.test.mjs`. Mutants: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/mut3/`. No full sweep and no docs generator was run.

## Next steps

Fix B3 and N4, add the repro as a case, then re-review the delta. The final head needs a full run.
