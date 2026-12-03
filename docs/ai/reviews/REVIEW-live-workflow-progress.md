```yaml
review:
  scope: 0cccae21a5cc173b43bf14d0eb2359a3f45dd2df..fcdd1fd5bccdcd5de51a794ba02cfbee89f167c5
  spec: docs/specs/SPEC-0339-spec-live-workflow-progress.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/aai-live-serve.mjs:223-245; TEST-001 (live-server TEST-015/016)" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/aai-live-serve.mjs:201-248; TEST-002 (live-server TEST-015/016)" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/csv-panel.html:40-73; TEST-003 (CSV/form 17/17)" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-004; docs/ai/validation/live-workflow-progress-harnesses.md" }
  code_quality:
    verdict: pass
    findings:
      - rank: NON-BLOCKING
        file: .aai/scripts/lib/csv-panel.html
        line: 82
        issue: "A failed status poll after acceptance stops polling before the applied-effect acknowledgement."
        failure_scenario: "The answer is saved, the panel shows the specification write pending, one status request fails while the worker applies the write, and the interval is cleared; the open panel never observes the completed write."
  cannot_verify:
    - claim: "The narrative Codex Desktop and Claude Code observations correspond to the actual visible native panels."
      closes_with: "Retain local screenshots or captured served DOM for both disposable tasks beside the receipt summary."
  overall: pass
```

security_relevant: false

# Code review: live workflow progress

## Scope and evidence

Reviewed the complete committed range `0cccae21a5cc173b43bf14d0eb2359a3f45dd2df..fcdd1fd5bccdcd5de51a794ba02cfbee89f167c5` against the frozen spec and intake. The proof checkout's uncommitted `docs/ai/EVENTS.jsonl` full-sweep append is outside the range. The independent validation report names focused native integration, 17/17 CSV/form cases, docs checks and hosted full-suite run 47185089989 attempt 2 at the exact head; its partial native full sweep is not counted as green.

## Spec compliance

| AC | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | Compliant | The projection binds a unique focused item, reports phase and reached stages, and requires a fresh role/ref/checkout heartbeat for `running` (`.aai/scripts/aai-live-serve.mjs:223-245`). TEST-001 is implemented in live-server TEST-015/016 and passed in the independent native run. |
| Spec-AC-02 | Compliant | Foreign or unidentified check refs are omitted; missing or ambiguous state degrades only the progress card (`.aai/scripts/aai-live-serve.mjs:201-248`). TEST-002 is implemented in live-server TEST-015/016 and passed. |
| Spec-AC-03 | Compliant | The served panel distinguishes lookup, waiting, accepted/pending and applied, hides an inactive menu, and keeps the saved winner after delayed responses (`.aai/scripts/lib/csv-panel.html:40-73`). TEST-003 uses real status and answer routes for CSV and form; independent validation reports 17/17 passed. |
| Spec-AC-04 | Compliant on recorded evidence | `docs/ai/validation/live-workflow-progress-harnesses.md` records a Codex Desktop CSV task and Claude Code form task, their visible transitions, and persisted outcomes. TEST-004 is that harness observation. Its raw screen evidence remains a verification gap below. |

The named TEST-001 through TEST-004 evidence exists. No frozen-spec deviation was identified in the reviewed range.

## Code quality

**NON-BLOCKING W1 — pending write can remain on screen after a transient poll failure.** At `.aai/scripts/lib/csv-panel.html:82`, `refresh()` clears the interval whenever `accepted` is true, including when `applied` is still false. Sequence: a panel answer persists, the worker has not acknowledged the specification write, then one `/status` request fails. The timer stops, the worker completes the write, and this open panel continues to show “write pending.” The existing test covers delayed successful responses but no failure between accepted and applied. Recommended disposition: **remediate-in-tree** by continuing bounded status retries until applied, with a regression case for this sequence. The orchestrator owns the remediation and warning disposition record.

## Cannot verify

- The saved harness note is a narrative and receipt summary. It does not contain local screenshots or a captured served DOM for the two native sessions, so the exact visible client output cannot be independently read back from that artifact. Preserve the captures beside the summary to close this gap. The independent validator reports having observed both actual panels.

## Decision

Spec compliance: **pass**. Code quality: **pass with W1 open**. Overall: **pass**, conditional on disposition of W1 under the warning policy. The user-facing PR can proceed after W1 is remediated or promoted to a tracked follow-up.

## Disposition

W1 is tracked as `fu-intake-panel-status-retry`. The polling stop on an
accepted answer was present on `origin/main`. The follow-up is confined to
reconnecting the display after a transient status failure. The stored answer
and continuation are owned by the existing intake worker.

The local served accessibility text for both sessions is retained in
`docs/ai/validation/live-workflow-progress-rendered.txt` alongside the harness
observations. The rows record waiting, acceptance, the actual acknowledged
write, and the running and completed review stages.
