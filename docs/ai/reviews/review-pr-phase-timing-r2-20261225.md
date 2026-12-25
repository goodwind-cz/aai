# Code review, round 2: pr-phase-timing

Reviewer model: claude-opus-5-6. Scope: `git diff origin/main...HEAD` at 2b66fb33; delta since round 1: `79613c9d..HEAD`.
Spec: docs/specs/SPEC-DRAFT-spec-pr-phase-timing.md as amended on 2026-12-25. Round 1: review-pr-phase-timing-20261225.md.

security_relevant: false

```yaml
review:
  scope: origin/main...2b66fb33
  spec: docs/specs/SPEC-DRAFT-spec-pr-phase-timing.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-8101, re-run rc 0" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-8102, TEST-8103, re-run rc 0" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/pr-timing.mjs:50-53; both TEST-8104 cases; round 1 repro now 3 of 3 ok" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-8101, TEST-8107 (now all seven steps)" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-8105; loop-digest.mjs:196-217" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-8106; round 1 probe P5" }
      - { ac: Spec-AC-07, call: cannot-verify, citation: "final full sweep not run yet, by plan" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to 'measure and show' or its tests, ledgers and companions" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, id: N3, file: docs/specs/SPEC-DRAFT-spec-pr-phase-timing.md, line: 165,
          issue: "the evidence logs cited for Spec-AC-03 predate the fix and the new TEST-8104 case",
          failure_scenario: "a reader who opens green.log for the amended AC finds a run with one TEST-8104 case, not two" }
  cannot_verify:
    - { claim: "one full sweep passes (Spec-AC-07)", closes_with: "the planned final sweep" }
    - { claim: "the suite passes on Linux and inside the 34 minute CI limit", closes_with: "the CI run of the pull request" }
    - { claim: "the scripts record correctly on Windows", closes_with: "a run of test-aai-pr-timing.sh or a real ceremony on Windows" }
    - { claim: "projects whose own harness rules match 'git push' or 'git add' as a command prefix still prompt or deny, now that node runs the command", closes_with: "a run in a project with such a rule; this repository ships none" }
    - { claim: "the owner accepts the amended Spec-AC-03, D3 and D4", closes_with: "a disposition of fu-amend-spec-pr-phase-timing" }
  overall: pass
```

## Round 1 findings

| Id | State | Evidence |
|---|---|---|
| B1 run with no ride or the wrong ride | fixed | The round 1 repro passes 3 of 3. Removing the branch check, or the fallback to the branch's last ride, each turns the new TEST-8104 case red. |
| B2 TEST-8107 omits three steps | fixed | The case now runs push, pr-create and stamp-pr. The mutant that survived round 1 turns it red. |
| N1 bare `git add` in SKILL_PR | fixed | Both amend commands use the wrapper; probe Q6 ran the full amend command, rc 0 and a clean tree. Staging of resolved conflicts is named in D4 as not recorded. |
| N2 lost opening joins the old run | promoted | fu-pr-timing-lost-opening is in decisions.jsonl, and the residual risks name it. |

The amendment record matches the spec text. It is unsigned; `spec-amend.mjs list --strict` exits 0 and tracks it as fu-amend-spec-pr-phase-timing.

## NON-BLOCKING

- N3 (P3): green.log (01:38:16Z) and mutants.log (01:37:24Z) are older than the fix commit (03:21:59Z). Remediate: the final validation round refreshes them. Repro: `TZ=UTC ls -lT docs/ai/tdd/spec-pr-phase-timing/` against `git log -1 --format=%cI`.

## INFO

- A guard refused on the base branch is recorded without a ride, so `--ref` does not show it (probe Q1). The digest on that branch does. This follows the amended D3.
- A reused branch name with no matching focus takes the ride that used the name before (probe Q3). This also follows D3.

## Checks run

- rc 0: test-aai-pr-timing, test-aai-branch-guard, test-aai-pr-preflight, test-aai-prompt-diet, test-aai-suite-select, test-aai-hygiene-pack.
- test-aai-branch-guard first exited 1 (TEST-013) because I had set TMPDIR to a folder under /private/tmp, where a stray `/private/tmp/.git` exists. With the default TMPDIR it exits 0. Not a defect of this scope.
- spec-lint PASS, product-doc-check PASS.
- Probes: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/probe-r2.test.mjs`. Mutants: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/prt-rev/mut2/`. No full sweep was run.
- Reviewer slip: I ran `generate-docs-index.mjs --help`, which rewrote docs/INDEX.md instead of printing help. The content is unchanged; git status shows no difference.

## Next steps

Run the final sweep and the final validation round, and refresh the logs of N3 there.
