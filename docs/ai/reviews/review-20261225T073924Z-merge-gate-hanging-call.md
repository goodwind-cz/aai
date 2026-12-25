# Code review merge-gate-hanging-call

security_relevant: true

```yaml
review:
  scope: "origin/main...HEAD (HEAD 72e67a99)"
  spec: docs/specs/SPEC-DRAFT-spec-merge-gate-hanging-call.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/hook-gate.mjs MERGE_BUDGET_MS, withBudget; TEST-8902; spec section The host limit and the normal times" }
      - { ac: Spec-AC-02, call: compliant, citation: "hook-gate.mjs mergeGate, outOfTimeDeny; TEST-8901, TEST-8903; own probes" }
      - { ac: Spec-AC-03, call: compliant, citation: "hook-gate.mjs realDeps().run; TEST-8903, TEST-8906 on macOS; Windows and Linux under cannot_verify" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-8904, compared with the module at f43c5984" }
      - { ac: Spec-AC-05, call: compliant, citation: "hook-gate.mjs commitGate unchanged, no timeoutMs; TEST-8905" }
      - { ac: Spec-AC-06, call: compliant, citation: "own limit-removed run at HEAD: all six tests fail; sweep test-20261225-055657 predates the test-only commit 72e67a99, see cannot_verify" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to the one Will do item" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/hook-gate.mjs, line: 327,
          issue: "The out-of-time message gives no way out when many healthy but slow checks use up the budget, and then names whichever check was running or next",
          failure_scenario: "16 branch names at a 2 s round trip need about 93 s: every retry is denied, and the named check run alone finishes normally" }
  cannot_verify:
    - { claim: "TEST-8906 passes on Windows and the named process is ended there", closes_with: "green Windows job of skill-suite.yml on the PR" }
    - { claim: "the same behaviour on Linux", closes_with: "green Linux skill-suite run on the PR" }
    - { claim: "a full sweep passes with the final test file", closes_with: "the full sweep planned after this review" }
    - { claim: "the slow-connection times in the spec table", closes_with: "a repeated measurement with the real gh" }
    - { claim: "Claude Code runs the command after a hook reaches 600 s", closes_with: "a run under Claude Code; the current hooks documentation states it" }
  overall: pass
```

## Scope

Base origin/main, head 72e67a99, whole diff read. The only uncommitted change is `docs/ai/EVENTS.jsonl` (orchestrator telemetry), outside the scope. The dispatch contained no coaching.

Confirmed Scope mapping: `hook-gate.mjs` is the item itself. The two test files, `suite-map.yaml` and the Windows step of `skill-suite.yml` test it. `CHANGELOG.md`, the product doc, the spec, `docs/INDEX.md` and the ledgers describe or record it. No path is left over.

## What was checked

- Hook gate suite in the worktree: rc 0, TEST-3500 to 3523 and TEST-8901 to 8906. Budget tests alone in a clone: 6 of 6.
- Limit removed in a clone at HEAD (`judgeMerge(input, deps)`): each of the six tests fails. The recorded limit-removed logs fail on the wrong decision or a missing limit, not on a setup error.
- Other mutations in the clone, all caught: no process group (TEST-8903), budget 450 s (TEST-8902), a check started after the end (TEST-8902), the error not caught (TEST-8901).
- Probes through the launcher with a 2 s budget: a child in its own session holding the pipe, a gh that stopped itself, a hanging sweep check for one number, three numbers and an Azure completion. Each was denied after 2 s and named. As the spec discloses, the child in its own session kept running (it ended by itself).
- Read: nothing between `deps.run` and `mergeGate` catches the error; `main()` sets no budget of its own; `merge-policy.mjs` and `lane-gate.mjs` start their children without a new group, so the group kill reaches them.
- The Claude Code hooks page confirms 600 s and that a timed-out PreToolUse command hook does not block.
- spec-lint passes. `spec-amend list --strict` exits 0.

## Findings

NB-1 (P3), `.aai/scripts/hook-gate.mjs:327`, `outOfTimeDeny`. See the scenario above. The decision (deny) is correct and the product doc gives the remedy (name the PR by number), but the message does not. Recommended disposition: `accepted residual: the deny is right and the remedy is in docs/product/configurable-merge-policy-lanes.md`. Adding "name pull requests by number, or merge fewer in one command" to the message would also close it.

INFO, no gate:
- The uncommitted `check_verdict` event for validation carries head 3309849e, while the validation report covers 72e67a99.
- In the product doc, "with no lane marker the gate behaves byte-for-byte as before" is now qualified by the bullet below it.

## Next steps

Record the disposition of NB-1, run the planned full sweep, and confirm the Windows step in CI before merge.
