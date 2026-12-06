```yaml
review:
  scope: 6eab77f2f9b1b62fea90ca9e30e6f3b55e0ffd39..1beb00024e72a4f6b5e94829be8b926fb7fe306f
  spec: docs/specs/SPEC-0347-spec-live-index-status.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-6410/6411; docs/ai/validation/live-index-status-round4/real-board.json" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-6412; .aai/scripts/lib/live-project-inventory.mjs:243-251" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-6413; .aai/scripts/lib/index-placement.mjs:92-95" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-6414; .aai/scripts/lib/index-placement.mjs:80-101" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-6413/6415; .aai/scripts/lib/live-project-inventory.mjs:303-311" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-6411/6416; docs/ai/validation/live-index-status-round4/overview-direct-result.json" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-overview.sh, line: 863, issue: "TEST-6416 takes its close-date baseline from current HEAD, weakening its historical-date regression assertion", failure_scenario: "If a future overview edit removes closed_on from both executions, null equals null and TEST-6416 passes; the independent current-code validation checked the literal 2026-11-01 date." }
  cannot_verify: []
  overall: pass
```

security_relevant: false

# Code review: live index status

## Scope and preflight

Reviewed the immutable commit range `6eab77f2f9b1b62fea90ca9e30e6f3b55e0ffd39..1beb00024e72a4f6b5e94829be8b926fb7fe306f` in the detached proof checkout. The publication checkout's `docs/ai/STATE.yaml` records focus `live-index-status`, inline review, Validation PASS and review not run. Its working tree has scoped implementation changes; the proof checkout has only an unrelated local EVENTS append. The explicit commit range fixes the review scope independently of either working tree. Read the intake, frozen spec and PRD AC-021/022. No coaching attempt or excluded scope was present.

## Spec compliance

| Criterion | Call | Evidence |
|---|---|---|
| Spec-AC-01 | compliant | `index-placement.mjs:43-60` parses unique section paths; `generate-overview.mjs:369-400` and `live-project-inventory.mjs:273-295` use those placements. TEST-6410/6411 passed. Hash-bound real-board evidence records exact Drafts 4/4, Active 2/2 and Done 422/422 path sets with no missing or extra paths. |
| Spec-AC-02 | compliant | `live-project-inventory.mjs:240-252` holds document status apart from phase, activity, attention and PR. `live-project-routes.mjs:85-93` protects indexed placement on PR refresh. TEST-6412 passed; real-board evidence includes Active RFC-0012 and stale-phase Done CHANGE-0169. |
| Spec-AC-03 | compliant | `index-placement.mjs:88-95` gives an unindexed draft Local drafts, then uses its index path on promotion. TEST-6413 passed through the real draft route and kept checkout binding. |
| Spec-AC-04 | compliant | `index-placement.mjs:43-101` validates structure, compares observed tracked paths and labels fallback; `live-project-panel.js:541-549` displays health. TEST-6414 passed for missing, invalid, duplicate and stale cases, and checked input and staging bytes. |
| Spec-AC-05 | compliant | `live-project-inventory.mjs:303-311` suppresses passive copies while retaining independently active checkouts; `live-project-panel.js:448-477` keeps continuation; routes retain checkout identity. TEST-6413/6415 passed, including remote OPEN/MERGED PR refresh. |
| Spec-AC-06 | compliant | `generate-overview.mjs:369-449` separates Drafts while retaining delivered groups, releases, close dates, effort, tokens and current focus. TEST-6411/6416 passed; independent overview evidence asserted `2026-11-01`, three minutes, 6416 tokens, one release and current focus. |

All named TEST-6410 through TEST-6416 cases exist and passed in the cited dashboard and overview logs. The exact-head Linux framework reported 146 passed, zero failed and two explicit skips; the separately run State suite passed. Validation's AC close gate reports six planned rows under an implementing spec, not a failed implementation criterion. The producer's seven-document normalized snapshot matched the immutable base generator digest.

## Code quality

No blocking defect found. One NON-BLOCKING P3 assurance finding: `tests/skills/test-aai-overview.sh:863-866` obtains the baseline overview script from `HEAD`, so a later change that removes the delivered close date from both fixture executions can leave the equality assertion green. The current delivery's literal date was independently checked in `docs/ai/validation/live-index-status-round4/overview-direct-result.json`; no current incorrect close date was observed.

accepted residual: The current close-date value is independently verified; strengthen TEST-6416 with a literal expected date during a later test-maintenance pass. This P3 assurance gap has no observed bite and leaves no false current record.

## Cannot verify

Empty. The reviewed behavior is supported by the diff and the cited hash-bound validation evidence; no external-service or performance guarantee is claimed.

## Disposition and next step

Both verdicts pass. The P3 warning is recorded as the accepted residual above under H6. The orchestrator may record the PASS verdict and carry this report with the scoped change.
