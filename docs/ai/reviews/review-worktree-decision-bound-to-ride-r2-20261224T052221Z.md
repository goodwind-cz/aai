# Code review: worktree-decision-bound-to-ride (round 2, delta plus whole-ride verdict, L3)

Reviewer: claude-opus-5-6, same reviewer as round 1; wrote none of the change. The implementer is recorded as the same model.
Round 1 report: docs/ai/reviews/review-worktree-decision-bound-to-ride-20261224T040501Z.md

security_relevant: false

```yaml
review:
  scope: 3576660f3662180b353588f473f9ecede053eca2...325d350f80919608799b25ef0b27b4efe5cab927 (delta read in full from b5c76947b41289e861e0fe849e2b64492bb4b6de)
  spec: docs/specs/SPEC-0399-spec-worktree-decision-bound-to-ride.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "state.mjs:1089, :1137-1147 unchanged since round 1; TEST-001, 002, 012 rerun on 325d350f; TEST-012 now also covers SKILL_CODE_REVIEW" }
      - { ac: Spec-AC-02, call: compliant, citation: "orchestration-dispatch.mjs unchanged since round 1; TEST-004 in sweep test-20261224-042034" }
      - { ac: Spec-AC-03, call: compliant, citation: "state-engine.mjs:361-372 unchanged since round 1; TEST-005 in the same sweep" }
      - { ac: Spec-AC-04, call: compliant, citation: "readers unchanged but for one comment in live-project-runs.mjs:488; TEST-009 rerun, TEST-006..010 in the same sweep" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-011 rerun; recorded sweep test-20261224-042034 rc 0 at 325d350f (not repeated)" }
      - { ac: confirmed-scope, call: compliant, citation: "the delta touches prompts that read or state the decision, one comment, the product doc, the byte ledger and its pins, TEST-012 and ledgers: all Will do 1-2" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/SKILL_PR.prompt.md, line: 85,
          issue: "NB-7 (P3, missed in round 1): SKILL_PR line 85 and SKILL_LOOP lines 189 and 307 read worktree.inline_review_scope without the ride check",
          failure_scenario: "an optional L2 ride with no code_review.scope runs the PR step while STATE holds another ride's inline scope; that scope is one input to the file list" }
  cannot_verify:
    - { claim: "how a live agent acts when a ride in progress is asked again inside its worktree", closes_with: "a scripted ride with an old-shape STATE; tracked by fu-reask-inside-own-worktree" }
    - { claim: "a downstream project with a newer primary layer and an older worktree snapshot", closes_with: "a scratch install test that mixes both layer versions" }
  overall: pass
```

## Round 1 findings

| Finding | Disposition | Check |
|---|---|---|
| NB-1 | follow-up `fu-worktree-decision-keeps-old-details` (P2) | open in the registry; the text matches the finding |
| NB-2 | remediated | ROLE_COMMON:88-90 makes a foreign or unbound decision `undecided` "here and in each caller". IMPLEMENTATION step 5 and SKILL_TDD step 6 point to that section. SKILL_CODE_REVIEW:49 carries its own check, so its policy lines apply only to a counted decision |
| NB-3 | follow-up `fu-reask-inside-own-worktree` (P2) | open in the registry; the text matches the finding |
| NB-4 | remediated | the condition is now one "A AND B" plus a separate sentence; SKILL_WORKTREE:23 says the same |
| NB-5 | remediated | the doc names the recommended, required and level 3 limit, and the untrue last clause is gone |
| NB-6 | remediated | the comment limits the repeated question to where rule 8 applies and drops the second-worktree claim. The frozen D8 text stays as it is |

## Other checks

- No script behaviour changed: the only `.aai/scripts` edit is that comment. Spec and intake are untouched.
- Byte ledger: measured +107, +101, +56, +54 and +34 = 352, equal to the ledger entry. `test-aai-prompt-diet.sh` exits 0.
- The base bytes of EVENTS, decisions and test-runs are an exact prefix of the HEAD files.
- No test assertion was removed; TEST-012 gained one file.

## Disposition of NB-7

accepted residual: NB-7 is P3 with no observed bite. SKILL_PR also reads the frozen spec's scope, prints the file list and checks it against `git status`. The work on `fu-worktree-decision-keeps-old-details` is the natural place to fix it.

## Next steps

No blocking finding. The review gate can be recorded as pass.
