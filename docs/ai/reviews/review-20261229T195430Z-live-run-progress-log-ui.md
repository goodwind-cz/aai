# Code review round 2: live-run-progress-log-ui

Reviewer model: claude-sonnet-5-5 (fresh context; the implementer was claude-opus-5-6; round 1 was on the implementer's model, its conclusions were not relied on).

```yaml
review:
  scope: 83593dbb...43a3527a (round-1 delta: 576ac5ee..43a3527a)
  spec: docs/specs/SPEC-DRAFT-spec-live-run-progress-log-ui.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "live-project-panel.js stepRow/updateSteps; TEST-001 and test_9890 rerun green" }
      - { ac: Spec-AC-02, call: compliant, citation: "live-project-panel.js:1207-1230 (one flag carried across views, last read per end); TEST-002 and TEST-007 rerun green" }
      - { ac: Spec-AC-03, call: compliant, citation: "live-project-panel.js updateSteps; TEST-003 rerun green; browser-chromium.log" }
      - { ac: Spec-AC-04, call: compliant, citation: "live-project-panel.js:1213-1215 stepsStatus; TEST-004 rerun green" }
      - { ac: Spec-AC-05, call: compliant, citation: "live-project-panel.js stepsView, live-control.css; TEST-005 rerun green; browser-chromium.log" }
      - { ac: Spec-AC-06, call: compliant, citation: "stepsView note in both languages; TEST-006 rerun green" }
      - { ac: confirmed-scope, call: compliant, citation: "panel, css, tests map to Will do 1 and 2; changelog, product doc, spec, index, ledgers support them; the round-1 delta touches only the panel and its test" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-panel.js, line: 1214,
          issue: "settled is cleared only when a tick sees a working run; the board is polled every 5 s",
          failure_scenario: "a run is paused, resumed and paused again within one poll interval with identical run data: the page never saw the working state, so the second stop gets no new last read and steps written in between are missed until the detail is reopened" }
  cannot_verify:
    - { claim: "a screen reader announces state changes once and no steps", closes_with: "a check with a real screen reader (disclosed in the spec)" }
    - { claim: "scroll anchoring, selection and focus in Safari and Firefox", closes_with: "the browser check in those engines; only Chromium was run" }
    - { claim: "contrast of the kind badge including Denied", closes_with: "a measurement of .control-state" }
    - { claim: "pause, resume, pause against a real server after the fix", closes_with: "round-1 REPRO-A rerun against a real server with a stub agent; here only the unit test with the same data shape was run" }
    - { claim: "no regression in other suites and on Windows", closes_with: "the full sweep (running elsewhere) and CI on the final commit" }
  overall: pass
```

security_relevant: false

## Scope

`git diff 83593dbb...HEAD` (10 files) and the round-1 delta `git diff 576ac5ee HEAD` (panel, 10 lines; test, 21 lines). The only uncommitted tracked path is the append-only ledger.

## What I checked on the two round-1 blockers

- B1 (settled never cleared): line 1214 now sets `view.settled = null` while the run works, so the next end is read again. The new TEST-002 steps run a second end with identical run data and assert the extra read and the final text. Mutation in a scratch copy (the reset replaced by `if (false)`): TEST-002 fails. Bites.
- B2 (two reads at once): the new view inherits the in-flight flag (`reading: !!steps?.reading`), the finished read clears the flag on the current view (`view.reading = steps.reading = false`), and a stale read hands over with `if (steps !== view) return readSteps()`. I traced chains of three views: each handover clears the flag of the current view, and the next read starts at once, no gap and no overlap. A detached view only gets a late write to its own nodes. Three scratch mutations (no inheritance, no handover, no clearing of the current view's flag): TEST-002 fails in each. Bite proven.
- Tests rerun: node `live-steps TEST-001..007` 7/7 pass; shell `test_9890..test_9896` all SELECTED PASSED. Mutation records name sha256 b4974b9b..., equal to the current panel file. Browser log is dated after the fix.
- Scratch copy of HEAD only (git archive); the tracked files were not touched.

## Finding

NON-BLOCKING, line 1214: see the yaml. It needs a stop, resume and stop inside 5 seconds with identical stop data, which is hard to produce. Recommended disposition: (d) `accepted residual: an unobserved resume between two board polls looks like one stop; the reader repairs it by reopening the detail; no false record is left.` Alternative if the owner wants it closed: a follow-up that reads once more when the board's run data carries a changing counter.

## Next steps

Pass. Wait for the full sweep and CI on 43a3527a.
