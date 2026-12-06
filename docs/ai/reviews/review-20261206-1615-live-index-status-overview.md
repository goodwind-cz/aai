```yaml
review:
  scope: 490688a6547a9f1a6c8e4c5eafee0a94ae1ce323..669f9ed254601a1913dc004e183f978573639cb1
  spec: docs/specs/SPEC-0347-spec-live-index-status.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-6410/6411; tests/skills/test-aai-overview.sh:861-877" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-6412; prior validation report" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-6413; tests/skills/test-aai-overview.sh:861-877" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/generate-overview.mjs:397-400,505-509; TEST-6411" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-6413/6415; prior validation report" }
      - { ac: Spec-AC-06, call: compliant, citation: "tests/skills/test-aai-overview.sh:879-887; TEST-6416" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "The external review thread has received a response and been resolved", closes_with: "A posted inline reply to thread 4817589860 and its updated thread state" }
    - { claim: "The complete CI matrix passes on the pushed follow-up head", closes_with: "CI run conclusions bound to the pushed commit SHA" }
  overall: pass
```

security_relevant: false

# PR 631 Overview staged-draft re-review

## Scope and preflight

Reviewed the exact commit range `490688a6547a9f1a6c8e4c5eafee0a94ae1ce323..669f9ed254601a1913dc004e183f978573639cb1` in a clean detached proof checkout. Publication `STATE.yaml` records an archived `live-index-status` scope, inline review and prior PASS reports. Read the raw external comment 4817589860, frozen SPEC-0347, both prior reports, failing-first and green Overview logs, and the staged real-corpus result. The range changes the Overview producer, its test, generated Overview artifacts and related prose. The dispatch did not coach a finding or exclude paths.

## External finding disposition

The comment's staged-draft omission was real at the earlier head. The failing-first log observes `local_drafts` as undefined after a tracked draft was staged following index generation. The new `generate-overview.mjs:400,442,508-509,559` keeps indexed Drafts unchanged and adds a separately labeled `local_drafts` collection and HTML section. TEST-6411 now stages an eligible draft after index generation, checks that the index is stale, confirms the indexed Drafts set is unchanged, verifies the draft in Local drafts, regenerates the index and verifies one ordinary Drafts entry with no Local drafts copy. The whole Overview suite passes. The real AAI clone result reports 4 indexed drafts, 1 local draft, 2 Active and 422 Done with stale index health. This is a fixed finding, subject to the external inline reply handled by the orchestrator.

## Spec compliance

| Criterion | Call | Evidence |
|---|---|---|
| Spec-AC-01 | compliant | No index parser or Live placement change. TEST-6410 and the earlier real-data path-set proof remain applicable. Updated TEST-6411 preserves the indexed Drafts set while showing the staged draft separately. |
| Spec-AC-02 | compliant | No runtime or attention change; TEST-6412 and the prior validation report remain applicable. |
| Spec-AC-03 | compliant | TEST-6413 still covers Live's unindexed draft promotion. Updated TEST-6411 covers the same staged-to-indexed transition for the Overview, with one final Drafts entry. |
| Spec-AC-04 | compliant | The Overview now labels a tracked draft omitted by a stale index under Local drafts. TEST-6411 observes stale health and an explicit fallback group; the prior TEST-6414 covers missing and invalid cases. |
| Spec-AC-05 | compliant | No checkout action or read path changed; TEST-6413/6415 and prior validation remain applicable. Overview's changed producer writes only its JSON and HTML output files. |
| Spec-AC-06 | compliant | TEST-6416 now asserts literal `2026-11-01`, three minutes, 6416 tokens, the current focus and release membership. The earlier current-HEAD self-comparison warning is remediated. |

All named TEST-6410 through TEST-6416 remain present. The changed Overview suite passes after its failing-first staged-draft assertion. No deviation from the frozen spec was found.

## Code quality

No blocking or nonblocking defect found in this range. The new collection uses the existing placement reader and preserves the indexed Drafts count and path set. `git diff --check` passes. The prior P3 TEST-6416 assurance warning is closed by the new literal assertions at `tests/skills/test-aai-overview.sh:879-887`; no residual warning remains for this review.

## Cannot verify

The local diff cannot prove a posted inline response or resolution of external thread 4817589860, nor a complete CI pass bound to the pushed follow-up commit. The orchestrator should check those platform facts before merge readiness is claimed.

## Next step

Both review verdicts pass. Stage this report with the follow-up commit, reply inline to the external finding with the fixing commit and TEST-6411, then verify exact-head CI.
