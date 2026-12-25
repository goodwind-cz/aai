# Code review: pr-phase-timing

Reviewer model: claude-opus-5-6. Scope: `git diff origin/main...HEAD` at 79613c9d, checkout /Users/ales/Projects/aai-worktrees/pr-timing.
Spec: docs/specs/SPEC-DRAFT-spec-pr-phase-timing.md (frozen, level 3). Requirement: docs/issues/CHANGE-0315-pr-phase-timing.md.

security_relevant: false

```yaml
review:
  scope: origin/main...79613c9d
  spec: docs/specs/SPEC-DRAFT-spec-pr-phase-timing.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-8101, re-run rc 0" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-8102, TEST-8103, re-run rc 0" }
      - { ac: Spec-AC-03, call: non-compliant, citation: ".aai/scripts/branch-guard.mjs:707; repro R1, R2 (finding B1)" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-8101, TEST-8107, probe P3 for the callers TEST-8107 omits; test gap is finding B2" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-8105; .aai/scripts/loop-digest.mjs:196-217" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-8106; probe P5: preflight, allocator, close, push, pr-create, stamp keep exit 0 with one NOTE each" }
      - { ac: Spec-AC-07, call: cannot-verify, citation: "final full sweep not run yet, by plan" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to 'measure and show' or its tests and companions" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B1, file: .aai/scripts/branch-guard.mjs, line: 707,
          issue: "a run takes current_focus.ref_id unchecked, so its ride can be null or another ride",
          failure_scenario: "resume after SKILL_PR step 4c cleared the focus; or a chore/, docs/ or release/ branch" }
      - { rank: BLOCKING, id: B2, file: tests/skills/lib/pr-timing.test.mjs, line: 339,
          issue: "TEST-8107 says nothing is recorded outside a ceremony but omits push, pr-create and stamp-pr",
          failure_scenario: "a change that records those three without a run leaves the suite green" }
      - { rank: NON-BLOCKING, id: N1, file: .aai/SKILL_PR.prompt.md, line: 290,
          issue: "three staging commands (lines 290, 322, 433) stay bare git add and are not in the spec's not-recorded list",
          failure_scenario: "a ceremony that amends or resolves a merge has staging with no record" }
      - { rank: NON-BLOCKING, id: N2, file: .aai/scripts/lib/pr-timing.mjs, line: 82,
          issue: "when the opening cannot be written, later steps attach to the previous run",
          failure_scenario: "an older passed run exists, the opening write fails, the next write succeeds" }
  cannot_verify:
    - { claim: "one full sweep passes (Spec-AC-07)", closes_with: "the planned final sweep" }
    - { claim: "the suite passes on Linux and inside the 34 minute CI limit", closes_with: "the CI run of the pull request" }
    - { claim: "the scripts record correctly on Windows", closes_with: "a run of test-aai-pr-timing.sh or a real ceremony on Windows" }
    - { claim: "projects whose own harness rules match 'git push' or 'git add' as a command prefix still prompt or deny, now that node runs the command", closes_with: "a run in a project with such a rule; this repository ships none" }
  overall: fail
```

## BLOCKING

### B1. A run can name no ride, or the wrong one

`branch-guard.mjs:707` passes `readFocus(statePath).refId` to the run as is. Spec-AC-03 says every line SHALL name the ride. Three cases break that, all reproduced with the real scripts:

- R1, resumed ceremony: step 4c of SKILL_PR runs `clear-focus` before the commit and the push. A ceremony that stops there and starts again at the preconditions gets a guard refusal (exit 4). That run has `"ref":null` in both lines, and `loop-digest --ref <ride>` does not show it.
- R2, branch without a work item: on `chore/bump-deps` with the focus on `demo-ride`, the guard passes and prints "no work item claimed". The run is still recorded as `demo-ride`, and the digest of that ride shows it as its own run.
- R3, the same branch with no focus: the guard passes and every line of the run has `"ref":null`. The digest shows the run neither with `--ref` nor without it (`ceremonyOf` returns null at `pr-timing.mjs:152`).

Impact is limited to the report. No gate or pull request is affected.

Repro: `SRC=/Users/ales/Projects/aai-worktrees/pr-timing node --test /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/repro-ride-identity.test.mjs` exits 1, 3 of 3 failing.

Suggested fix: name the focused ride only when the branch contains its slug. With no focus, take the ride of the newest run on the same branch. Let the digest without `--ref` show a run that has no ride as "ride unknown". If a run without a work item is to stay without a ride, the spec text needs a disclosed amendment.

### B2. TEST-8107 claims more than it checks

The name is "outside a ceremony nothing is recorded". The case runs the guard, waiver, preflight, allocator, staging and close, but not `pr-step.mjs git push`, `platform.mjs pr-create` or `close-work-item.mjs --stamp-pr`. The review canon ranks a universal negative over a subset as BLOCKING.

The shipped behaviour is correct: probe P3 ran the three missing commands and no record appeared. The gap is in the test. A mutant that records exactly those three steps without a run passes the whole suite (rc 0).

Repro: `bash /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/mut/tests/skills/test-aai-pr-timing.sh` exits 0 on the mutated copy, while probe P3 on that copy reports that the record exists.

Suggested fix: add the three commands to the case.

## NON-BLOCKING, with recommended disposition

- N1 (P3): SKILL_PR lines 290, 322 and 433 stage with a bare `git add`. Their time falls into "outside recorded steps". Remediate with B1: use the wrapper there, or name them in the spec's not-recorded list.
- N2 (P3): `timeStep` cannot tell that a newer opening was lost. Probe P4 made the record read-only for the opening and writable afterwards; the next step joined the old run, giving it 2 attempts. The NOTE is printed, but the old run then holds a step of another attempt. Promote to a follow-up; suggested id: `fu-pr-timing-lost-opening` (not filed).

## INFO

- An uncaught crash of `validation-waiver.mjs` also exits 1, so it is recorded as `refused`, not `failed`.
- `pr-create` exits 1 when the PR exists but its overflow note could not be updated, so that step reads `failed`.
- The record is never trimmed. With 11.5 MB in it, one staging call took 121 ms instead of 57 ms.
- The record is an append-only log, which `runtime-file.mjs` excludes explicitly, so the sidecar rule does not apply.

## Checks run

- test-aai-pr-timing, test-aai-branch-guard, test-aai-pr-preflight, test-aai-prompt-diet, test-aai-suite-select: rc 0 each.
- spec-lint PASS, product-doc-check PASS, check-vendored-script-deps CLEAN. The close-work-item hash equals its new pin.
- Probes P1 to P7: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/probe.test.mjs`. No full sweep was run.
- The dispatch did not coach the review.

## Next steps

Fix B1 and B2, settle N1 and N2, then re-review the delta before the final sweep.
