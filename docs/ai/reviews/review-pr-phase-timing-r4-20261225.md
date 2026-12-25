# Code review, round 4: pr-phase-timing

Reviewer model: claude-opus-5-6. Scope: `git diff origin/main...HEAD` at 9278f64e (local, not pushed); delta since round 3: `1a885542..HEAD`.
Spec: docs/specs/SPEC-0405-spec-pr-phase-timing.md. Previous round: review-pr-phase-timing-r3-20261225.md.

security_relevant: false

```yaml
review:
  scope: origin/main...9278f64e
  spec: docs/specs/SPEC-0405-spec-pr-phase-timing.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-8101, re-run rc 0" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/pr-timing.mjs:82; TEST-8102, TEST-8103, TEST-8104; round 3 repro now ok" }
      - { ac: Spec-AC-03, call: compliant, citation: "three TEST-8104 cases; round 1 repro 3 of 3 ok" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-8101, TEST-8107" }
      - { ac: Spec-AC-05, call: compliant, citation: "both TEST-8105 cases" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-8106" }
      - { ac: Spec-AC-07, call: compliant, citation: "EVENTS full_sweep rc 0 at b8d2d753; it predates the last two code commits, see cannot_verify" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to 'measure and show' or its tests, close records and generated pages" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, id: N5, file: .aai/scripts/pr-preflight.mjs, line: 277,
          issue: "a preflight refused because repo_root names another existing checkout is not in the caller's run",
          failure_scenario: "a run is open here and the input file names a sibling worktree that has no open run" }
  cannot_verify:
    - { claim: "the full suite passes with the last two code commits", closes_with: "a full run on the final head, locally or in CI" }
    - { claim: "the suite passes on Linux and inside the 34 minute CI limit", closes_with: "the CI run of pull request 785 on the final head" }
    - { claim: "the scripts record correctly on Windows", closes_with: "a run of test-aai-pr-timing.sh or a real ceremony on Windows" }
    - { claim: "projects whose own harness rules match 'git push' or 'git add' as a command prefix still prompt or deny, now that node runs the command", closes_with: "a run in a project with such a rule; this repository ships none" }
    - { claim: "the owner accepts the amended Spec-AC-03, D3 and D4", closes_with: "a disposition of fu-amend-spec-pr-phase-timing" }
  overall: pass
```

## Round 3 findings

| Id | State | Evidence |
|---|---|---|
| B3 refused preflight without a record | fixed | The round 3 repro passes. A missing directory, a plain directory and a file as repo_root each add a start and an end to the caller's run, and so does pr-create with a missing --repo-root. Removing the fallback turns TEST-8104 red. |
| N4 damaged lines silent beside other branches | fixed | The digest prints a NOTE with the count. Removing it turns TEST-8105 red. |

B1, B2, N1 and N3 stay fixed. N2 is tracked as fu-pr-timing-lost-opening.

## NON-BLOCKING

- N5 (P3): when repo_root is a real but different checkout without an open run, the refusal is recorded nowhere. This follows from timing a step for the checkout it is pointed at, and no wrong record results. Repro: probe X, "sibling checkout", exit 2 and no line added: `SRC=/Users/ales/Projects/aai-worktrees/pr-timing node --test /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/probe-r4.test.mjs`.
  accepted residual: a rare input error, one missing refusal, no false record.

## INFO

- An empty `--repo-root ""` is now recorded, so the round 3 note is settled.
- green.log and mutants.log predate the last two code commits. Refresh them with the final run.
- The new TEST-8104 case checks that a pr-create refusal adds a line but not its outcome. The outcome is right: `refused`, exit 3 (probe V).

## Checks run

- rc 0: test-aai-pr-timing, test-aai-platform-adapter, test-aai-pr-preflight. `spec-amend.mjs list --strict` rc 0.
- Outside any git checkout the preflight adds no timing text and the guard prints one NOTE; both keep their exit codes.
- Probes: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/probe-r3.test.mjs`, `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/probe-r4.test.mjs`. Mutants: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/mut4/`. No full sweep and no docs generator was run.

## Next steps

A full run on the final head, then the final validation round.
