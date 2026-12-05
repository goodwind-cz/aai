# PR #629 Windows runner re-review — live-update-catalog

security_relevant: true

```yaml
review:
  scope: 5efe019e4e34dbb03d51cbc3bd49f79ef80d0cea..b1b33a8808d0950e003c13390117f661b6d2bc74
  spec: docs/specs/SPEC-0345-spec-live-update-catalog.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:72-101; TEST-001, windowsfix-focused.log" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:104-118; .aai/scripts/lib/live-project-routes.mjs:153-154; TEST-002, windowsfix-focused.log" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:121-126; .aai/scripts/lib/live-project-skills.mjs:308-342; .aai/scripts/aai-update.mjs:584-599; TEST-003, windowsfix-focused.log" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:194-226,308-318; TEST-004, windowsfix-focused.log" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/lib/live-project-skills.mjs:81-125,161-191,321-344; TEST-005, windowsfix-focused.log and windowsfix-zombie.log" }
      - { ac: Spec-AC-06, call: cannot-verify, citation: "tests/skills/live-project-update.test.mjs:325-364; .aai/scripts/lib/live-project-skills.mjs:324-339; Linux TEST-006 green, hosted native Windows rerun for b1b33a88 pending" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/scripts/lib/live-project-panel.js:853-887; docs/USER_GUIDE.md:1539-1554; original Desktop evidence, unchanged UI bytes" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - claim: "On hosted native Windows, the detached updater survives its runner's forced exit, completes the gated write, and leaves one correctly reconciled receipt"
      closes_with: "A hosted Windows CI result for the new exact head b1b33a8808d0950e003c13390117f661b6d2bc74 with the strengthened TEST-004/006 lifecycle case green and zero skips."
  overall: pass
```

## Scope and evidence

Reviewed the full committed feature range from `5efe019e4e34dbb03d51cbc3bd49f79ef80d0cea` to exact detached proof `b1b33a8808d0950e003c13390117f661b6d2bc74`, plus the two-path incremental diff from hosted failing head `b86817c177c4e0792e9dfb1b24cd7d847f0501f3`. The proof worktree was clean and `git diff --check` exited 0. Prior frozen spec, validation and review evidence cover unchanged paths. This round rechecked all seven criteria and the Windows process boundary.

The second hosted Windows run on `b86817c1` failed TEST-004/006: the receipt became `interrupted` while the fixture updater was still held behind its deterministic gate (`/private/tmp/aai-live-update-pr629-windows-r2.log`). The previous fix resolved the slow-test race but did not make the Windows updater survive its runner. [Node 24.22.3 libuv's Windows spawn code](https://raw.githubusercontent.com/nodejs/node/v24.22.3/deps/uv/src/win/process.c) states that non-detached spawned processes join a job configured to kill them when the parent exits, while detached children skip that job assignment (lines 65–91 and 1016–1035). This explains the hosted failure and supports the targeted change.

The new production change at `live-project-skills.mjs:324-330` sets `detached` only on Windows for the updater subprocess. It retains stdout/stderr pipes so the live owner still records bounded output and the terminal result. The revised test at `live-project-update.test.mjs:347-356` checks the updater PID before and after the runner is killed, then checks the same receipt and duplicate start while the gated updater remains alive. It releases the gate in `finally` and observes the terminal interruption. The name describes this sampled behavior without a universal negative.

Exact-head local evidence: `/private/tmp/aai-live-update-pr629-windowsfix-focused.log` reports 16 passed, zero failed/skipped; `/private/tmp/aai-live-update-pr629-windowsfix-zombie.log` reports the no-init Linux lifecycle case passed on `b1b33a88`. The hosted native Windows rerun for this head has not yet been observed. The old hosted failure is evidence for the defect, not evidence that the new head passes Windows.

## Acceptance criteria

| Criterion | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | compliant | `live-project-update.mjs:72-101`; equal, behind and unavailable fixtures in TEST-001. |
| Spec-AC-02 | compliant | `live-project-update.mjs:104-118` and `live-project-routes.mjs:153-154`; cached discovery and board isolation in TEST-002. |
| Spec-AC-03 | compliant | `live-project-update.mjs:121-126`, `live-project-skills.mjs:308-342` and `aai-update.mjs:584-599`; server-bound source/SHA in TEST-003. |
| Spec-AC-04 | compliant | `live-project-skills.mjs:194-226,308-318`; refusal, lease and duplicate-start behavior in TEST-004. |
| Spec-AC-05 | compliant | `live-project-skills.mjs:81-125,161-191,321-344`; receipt migration, bounded result and Linux zombie reconciliation in TEST-005/006. |
| Spec-AC-06 | cannot-verify | `live-project-skills.mjs:324-339` and gated `live-project-update.test.mjs:325-364` cover the intended Windows fix; Linux exact-head results pass, native hosted Windows rerun is pending. |
| Spec-AC-07 | compliant | `live-project-panel.js:853-887` and `docs/USER_GUIDE.md:1539-1554`; unchanged UI paths and earlier real Desktop evidence. |

## Code quality and next evidence

No open blocking or non-blocking code finding was identified in the incremental change. Detaching the updater is limited to Windows and is directly tied to the observed hosted failure. The original source and browser-input security paths did not change; the prior `security_relevant: true` marker remains sticky.

The `cannot_verify` row is material to merge readiness even though it does not by itself fail the dual verdict. Wait for hosted native Windows CI on this exact head before claiming the Windows lifecycle failure is closed.
