```yaml
review:
  scope: origin/main...HEAD (fix/live-reliability)
  spec: docs/specs/SPEC-0418-spec-live-reliability.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "aai-live-serve.mjs stop()/SIGHUP, live-project-runs.mjs shutDownRuns; test_9820 re-run rc=0" }
      - { ac: Spec-AC-02, call: compliant, citation: "live-agent-process.mjs terminate() returns early without pid; test_9821 rc=0" }
      - { ac: Spec-AC-03, call: compliant, citation: "terminate() capMs release with one warning; test_9822 rc=0" }
      - { ac: Spec-AC-04, call: compliant, citation: "processIdentity/differs/ownerAlive, owner_started column; test_9823 rc=0" }
      - { ac: Spec-AC-05, call: compliant, citation: "prepareShipWorktree async + removeShipWorktree, handedOver gate; test_9824 rc=0; git probe of rm + worktree remove -f -f + update-ref -d + retry succeeded" }
      - { ac: Spec-AC-06, call: compliant, citation: "live-intake-queue.mjs scanInWorker/refreshScan; validator ran test-aai-live-intake-queue.sh rc=0 (not re-run by reviewer)" }
      - { ac: Spec-AC-07, call: compliant, citation: "signalAgent non-group branch, killer error/exit fallback; test_9826 rc=0 (stand-in only)" }
      - { ac: Spec-AC-08, call: compliant, citation: "claim() kept_clone CASE, runState, live-project-panel.js cloneNote; test_9827 rc=0" }
      - { ac: Spec-AC-09, call: compliant, citation: "live-project-platform.mjs queuedFor landed + delete-gated record at line 253; test_9828 rc=0" }
      - { ac: Spec-AC-10, call: compliant, citation: "csv-panel.html missed counter, 40 failures; test_9829 rc=0" }
      - { ac: Spec-AC-11, call: compliant, citation: "busy_timeout helper in live-project-control.test.mjs; test_9830 rc=0" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to a Will do item or a Links note (SPEC-0357/0393 edits, product doc, CHANGELOG, USER_GUIDE, PROFILES/suite-map for the new module); no Won't-do surface touched" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/aai-live-serve.mjs, line: 735, issue: "A second SIGINT/SIGTERM while stopping is ignored", failure_scenario: "operator presses Ctrl-C twice hoping to force-quit while an agent resists; waits the full 8 s bound" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 681, issue: "A fresh clone ship started while a clone already exists neither keeps the old path in kept_clone (CASE keeps older kept_clone, clone is overwritten)", failure_scenario: "task has clone A, later a fresh clone B ship starts: path A leaves the card although the directory exists" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-agent-process.mjs, line: 143, issue: "differs() compares token counts of the ps lstart string; day-of-month digit-count change (8 vs 28) yields unequal length and is treated as not differing", failure_scenario: "reused pid whose start differs only in day digit count keeps refusing: safe direction (refuses), only a missed recovery" }
    note: "NON-BLOCKING dispositions recommended: all three accepted residual (P3, no observed bite, no false record)."
  cannot_verify:
    - { claim: "Native Windows taskkill behaviour and console close", closes_with: "Windows CI leg / manual run" }
    - { claim: "Behaviour with a really reused pid", closes_with: "pid-wraparound fixture on Linux and macOS" }
    - { claim: "Server shutdown while a worktree preparation runs (code-reasoned, no test crosses it)", closes_with: "test sending SIGTERM mid git worktree add" }
    - { claim: "SIGKILL or crash of the server leaves agents and half-prepared worktrees (declared residual)", closes_with: "not closable here" }
    - { claim: "Spec-AC-06 and Spec-AC-11 suites re-run by the reviewer", closes_with: "reviewer re-ran 10 live-serve selectors only; intake-queue suite and node --test relied on the validation report" }
  overall: pass
```

# Code review: live-reliability

Scope: git diff origin/main...HEAD, 25 files. Spec: SPEC-0418-spec-live-reliability (frozen). Intake and validation report read; validation PASS was not treated as evidence of correctness.

## What was checked
- Process-group signalling: signalAgent never signals a group once seen empty (emptied WeakSet, watch from leader exit); terminate is idempotent per child, SIGKILL once after grace, cap releases with a single warning.
- Shutdown path: signals SIGINT/SIGTERM/SIGHUP share one guarded stop; no new claim once shuttingDown; stdout/stderr EPIPE swallowed; exit bounded at 8 s.
- Worktree preparation: exclusive mkdir marks the path as this attempt's; cleanup removes only that path, its record and a branch still at the starting commit; hand-off keeps everything. Probed in scratch with git 2.54: rm, `worktree remove -f -f` on the missing dir, `update-ref -d` and a retry all succeed.
- Owner identity: refuses on any doubt (missing identity, other namespace, unreadable, Windows). Linux starttime index (19 after the comm paren) is correct.
- Late merge: one record guaranteed by the delete-gated call; the preflight-0 path still records unconditionally and sets no pending entry.
- Worker: module is its own worker, worker unref'd, errors surface as a scan note.
- SQL placeholder order for the new kept_clone/owner_started columns matches the 11 bound values.

Reviewer re-ran test_9820-9824 and 9826-9830 of test-aai-live-serve.sh: all rc=0.

## Warning dispositions
All three NON-BLOCKING findings: accepted residual: P3 edge or ergonomics, no observed bite, no false record left (N1 matches validation N1).

security_relevant: true

## Addendum: changes after the PR was opened (b518f036..83baf1f3)

Reviewer: claude-sonnet-5-5. Scope: `terminate` and `stoppingIn` in `.aai/scripts/lib/live-agent-process.mjs`, and `tests/skills/live-project-control.test.mjs`.

- First pass, at 12349164: spec_compliance PASS, code_quality PASS, no blocking finding. Non-blocking: a run could still read as paused for up to one poll interval before its checkout was free; the new exit listener could settle a later stop of the same process wrongly; the new assertion depended slightly on timing.
- Second pass, at 83baf1f3, after the rework: spec_compliance PASS, code_quality PASS, no blocking finding, the three points resolved. Non-blocking: `stoppingIn` is no longer a pure read; its only caller is `claim`.
- Cannot verify: Windows behaviour; a real grandchild that holds the group at the moment a run reads as paused.

An independent delta validation (claude-sonnet-5-5) also returned PASS at 12349164 and at 83baf1f3.
