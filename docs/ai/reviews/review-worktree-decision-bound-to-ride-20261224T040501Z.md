# Code review: worktree-decision-bound-to-ride (round 1, full, L3)

Reviewer: claude-opus-5-6, independent context; wrote none of the change. The implementer is recorded as the same model (claude-opus-5-6).

security_relevant: false

```yaml
review:
  scope: 3576660f3662180b353588f473f9ecede053eca2...b5c76947b41289e861e0fe849e2b64492bb4b6de
  spec: docs/specs/SPEC-DRAFT-spec-worktree-decision-bound-to-ride.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/state.mjs:1089, :1137-1147; autonomy.mjs:128; ride-handoff.mjs:472; TEST-001, 002, 003, 012 red on base, green on HEAD (rerun)" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/orchestration-dispatch.mjs:592-602, :1093-1101; TEST-004 red on base, green on HEAD (rerun)" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/state-engine.mjs:361-372; TEST-005 red on base, green on HEAD (rerun)" }
      - { ac: Spec-AC-04, call: compliant, citation: "ride-status.mjs:166, metrics-flush.mjs:1181, generate-overview.mjs:151, live-project-runs.mjs:489-496; TEST-006..010 red on base, green on HEAD (rerun)" }
      - { ac: Spec-AC-05, call: compliant, citation: "STATE_TEMPLATE.yaml:44; TEST-011 rerun; recorded sweep test-20261224-030019 rc 0 (not repeated)" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path is a writer, a reader, its test or fixture, the prompt ledger, a doc or a generated page of Will do 1-2" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/state.mjs, line: 1144,
          issue: "NB-1 (P2): a new decision is stamped with the new ride but keeps the previous ride's inline_review_scope, path, branch and base_ref",
          failure_scenario: "ride A inline with scope src/ride-a.js; focus B; the HITL-7 answer runs the bare set-worktree --user-decision inline; STATE now binds src/ride-a.js to ride B and Code Review and SKILL_PR read it as B's scope" }
      - { rank: NON-BLOCKING, file: .aai/IMPLEMENTATION.prompt.md, line: 65,
          issue: "NB-2 (P2): IMPLEMENTATION step 5, SKILL_TDD Phase 0 step 6 and SKILL_CODE_REVIEW lines 49 and 58-59 still read user_decision, path and inline_review_scope without checking ref_id",
          failure_scenario: "ride B, L2, recommendation optional, STATE still holds ride A's worktree decision; rule 8 does not fire, so Implementation reads user_decision worktree and stops to switch into ride A's worktree, or Code Review uses ride A's inline scope" }
      - { rank: NON-BLOCKING, file: .aai/SKILL_WORKTREE.prompt.md, line: 69,
          issue: "NB-3 (P2): no path re-confirms a ride that already sits in its own worktree when its decision names no ride",
          failure_scenario: "a ride in progress in its worktree at the update is asked again; the answer w runs Setup Worktree, which adds a second worktree or fails on the existing branch. With autonomy high, L3 and recommendation optional the recorded worktree decision is replaced by inline while path and branch stay, and nobody is asked" }
      - { rank: NON-BLOCKING, file: .aai/ROLE_COMMON.md, line: 88,
          issue: "NB-4 (P3): the condition reads 'A AND B, or C', so the ref_id arm can be read as independent of the recommendation",
          failure_scenario: "a role in an optional L2 ride with ref_id null reads the last arm alone and stops for a worktree question the dispatcher never asks" }
      - { rank: NON-BLOCKING, file: docs/product/ride-status-and-resume.md, line: 107,
          issue: "NB-5 (P3): the doc says the loop asks again for other or no ride without the limit to recommended, required or L3, and its last line still says no decision rule of the dispatcher changed",
          failure_scenario: "an operator sees ref_binding=other on an optional L2 ride and waits for a question that never comes" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 487,
          issue: "NB-6 (P3): the comment and spec D8 state the reason too broadly: the question returns only where rule 8 applies, and a second worktree is refused only if the path or branch feature/<ref> exists",
          failure_scenario: "a maintainer relies on the re-ask for an optional L2 run in place; it is never asked. Staying in place is still the safer choice" }
  cannot_verify:
    - { claim: "how a live agent acts when a ride in progress is asked again inside its worktree", closes_with: "a scripted ride with an old-shape STATE through SKILL_SHIP and SKILL_WORKTREE" }
    - { claim: "a downstream project with a newer primary layer and an older worktree snapshot", closes_with: "a scratch install test that mixes both layer versions" }
  overall: pass
```

## What was checked

- Base check: HEAD's tests ran against the base `.aai` in a scratch copy. TEST-001 to TEST-012 all fail there and all pass on HEAD (selected tests only, no full sweep).
- Writers: `state.mjs`, `autonomy.mjs`, `ride-handoff.mjs`, `metrics-flush.mjs`, AAI Live (sets focus or hands off first) and the unattended-gate command (runs on the focused ride). All bind or clear the ride.
- `set-worktree` probes: foreign, repeated and valueless `--ref`, `--ref` with only `--clear`, and `--clear ref_id` exit 2. A decision together with `--clear` works. A double-quoted ref in STATE matches the focus.
- `set-strategy`: same messages and binding after the shared resolver. Only the order of two refusals changed when a valueless `--ref` meets `untested` without a rationale; both exit 2.
- Loops: none found. In the autonomy-high probe rule 8 fired once, the pick was recorded with its ride, and the next dispatch was rule 11.
- Fixtures: the added `ref_id` lines give the older fixtures the shape the CLI now writes. No assertion was removed or loosened.

## Repro

NB-1: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/reviewer/repro-inherited-details.sh` exits 1. The base keeps the old fields too, so this is not a regression and does not block. The new stamp does make the old scope look like ride B's own.

## Recommended dispositions (the orchestrator records them)

- NB-1, NB-2, NB-3: promote to follow-ups, or fix in this ride. NB-1: clear the four detail fields when the decision moves to another ride. NB-2: one sentence in each prompt. NB-3: re-confirm when the current directory is already `worktree.path`.
- NB-4, NB-5: remediate in tree, text only.
- NB-6: remediate the comment in tree. The frozen spec text can stay.

## Next steps

No blocking finding. Record a disposition for each finding before closeout. A change to `.aai` files after this review needs a recheck of that delta.
