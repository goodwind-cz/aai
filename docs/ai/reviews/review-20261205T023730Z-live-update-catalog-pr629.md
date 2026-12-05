# PR #629 code re-review — live-update-catalog

security_relevant: true

```yaml
review:
  scope: 5efe019e4e34dbb03d51cbc3bd49f79ef80d0cea..a4ad45dccba217ae6151c2958d39e5c111d8c71d
  spec: docs/specs/SPEC-0345-spec-live-update-catalog.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:72-101; TEST-001, postreview-final-focused.log" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:104-118; .aai/scripts/lib/live-project-routes.mjs:153-154; TEST-002, postreview-final-focused.log" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:121-126; .aai/scripts/lib/live-project-skills.mjs:308-342; .aai/scripts/aai-update.mjs:584-599; TEST-003, postreview-final-focused.log" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:80-94; .aai/scripts/lib/live-project-skills.mjs:194-226; TEST-004, postreview-final-focused.log" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/lib/live-project-skills.mjs:81-108,111-125,161-191; TEST-005, postreview-final-focused.log and zombie-final-green.log" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/lib/live-project-skills.mjs:111-125,140-157,229-268; tests/skills/live-project-update.test.mjs:325-361; TEST-006, zombie-final-green.log" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/scripts/lib/live-project-panel.js:853-887; docs/USER_GUIDE.md:1539-1554; TEST-007, desktop-bridge-evidence.md" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - claim: "The gated runner-liveness regression passes on hosted native Windows after PR #629's fix"
      closes_with: "A hosted Windows CI result for the new exact head, including tests/skills/live-project-update.test.mjs, with zero failures and no skipped lifecycle case."
  overall: pass
```

## Scope and evidence

Reviewed the complete committed range from base `5efe019e4e34dbb03d51cbc3bd49f79ef80d0cea` to exact detached proof `a4ad45dccba217ae6151c2958d39e5c111d8c71d` (30 paths), with focused comparison from published feature head `1d969436951f7bd9ae35511401a70dfbf8133d3e` to proof (two paths). The proof worktree was clean. `git diff --check` exited 0. The review considered the frozen terminal spec, the earlier validation and review, the external Windows failure, the intentionally slow failure, the no-init zombie reproduction, and the final exact-head focused results. No source or STATE file was changed during this review.

The original published head failed the hosted Windows `live-project-update.test.mjs` TEST-004/006 case because the updater had already finished when the test expected a still-running receipt. An intentionally slow local reproduction failed the same assertion (`liveness-red.log`). The test now holds the fixture updater behind a file gate, waits for the runner to exit after SIGKILL, checks the receipt and duplicate start while the updater is alive, then releases the gate in `finally` and checks interruption. That closes the Windows timing failure's test premise without changing production behavior.

The independent no-init Linux reproduction exposed a separate real defect: `process.kill(pid, 0)` reports an unreaped zombie as alive, so the receipt remained `running` after the updater exited (`zombie-red.log`, exit 1). The incremental production change at `live-project-skills.mjs:111-125` reads `/proc/<pid>/stat` on Linux and treats `Z`/`X` as dead, while preserving the original signal-zero result if procfs is unavailable. The same no-init test passed on final exact proof `a4ad45d` (`zombie-final-green.log`, exit 0); the final focused suite passed 16/16 with zero skips (`postreview-final-focused.log`). The test name now describes its sampled assertion instead of claiming a universal negative.

## Acceptance criteria

| Criterion | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | compliant | `live-project-update.mjs:72-101`; equal, behind and unavailable fixtures in TEST-001 and final focused log. |
| Spec-AC-02 | compliant | `live-project-update.mjs:104-118` and `live-project-routes.mjs:153-154`; cached bounded discovery and board isolation in TEST-002. |
| Spec-AC-03 | compliant | `live-project-update.mjs:121-126`, `live-project-skills.mjs:308-342`, and `aai-update.mjs:584-599`; source/SHA and forged-input checks in TEST-003 plus original updater compatibility evidence. |
| Spec-AC-04 | compliant | `live-project-update.mjs:80-94` and `live-project-skills.mjs:194-226`; refusal, lease, auto-lock and duplicate-click checks in TEST-004. |
| Spec-AC-05 | compliant | `live-project-skills.mjs:81-125,161-191`; receipt migration, bounded output and terminal state in TEST-005 plus zombie red/green evidence. |
| Spec-AC-06 | compliant | `live-project-skills.mjs:111-125,140-157,229-268` and the gated test at `live-project-update.test.mjs:325-361`; panel/runner lifecycle in TEST-006 and final no-init pass. |
| Spec-AC-07 | compliant | `live-project-panel.js:853-887` and `docs/USER_GUIDE.md:1539-1554`; unchanged panel UI bytes from the earlier Desktop evidence and final focused control tests. |

All seven TEST entries exist and are marked green in the terminal spec. The final focused run covers the changed lifecycle cases. Prior validation records the full updater compatibility suite and Desktop exercise for unchanged runtime paths.

## Code quality and remaining evidence

No open blocking or non-blocking finding remains in this proof. The two observed failures have distinct causes and corresponding evidence: a time-based test assertion in Windows, and Linux zombie liveness in production. The deterministic gate and procfs check address those causes. The earlier review's security boundary marker remains sticky at `true`; no new source/argv or browser-input path was introduced by the response.

Cannot verify: the new head's hosted Windows result is pending. The prior hosted Windows log demonstrates a genuine failure on the old head; the final local focused suite and no-init Linux repro are green, but they do not prove the hosted Windows rerun. Keep that CI result visible before merge readiness is claimed.
