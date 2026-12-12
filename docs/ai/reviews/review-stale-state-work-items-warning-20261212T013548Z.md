# Code review: stale-state-work-items-warning

Reviewer model: claude-sonnet-5-5 (implementer: claude-opus-5-5). Dispatch coaching: none observed.

```yaml
review:
  scope: "git diff origin/main...HEAD (f63635d4) in worktree stale-state-work-items; merge ac2d4f45 reviewed only for conflict resolutions"
  spec: docs/specs/SPEC-0373-spec-stale-state-work-items-warning.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "lib/stale-work-items.mjs:formatStaleBlock; TEST-7000 PASS (suite run)" }
      - { ac: Spec-AC-02, call: compliant, citation: "stale-work-items.mjs readActivity (sub-ref, METRICS, unknown), OPEN_STATUSES excludes done; TEST-7001 PASS" }
      - { ac: Spec-AC-03, call: compliant, citation: "check-state.mjs runStaleRepair, append-event.mjs work_item_stale case; TEST-7002 PASS; scratch probe: close of a focus item gave done/closed, focus nulled, one event" }
      - { ac: Spec-AC-04, call: compliant, citation: "check-state.mjs runStaleRepair park branch; TEST-7003 PASS; scratch probe: park then --stale --json lists it under parked" }
      - { ac: Spec-AC-05, call: compliant, citation: "orchestration-dispatch.mjs rule 4p (decideRuleTable), buildOpenIntakes parkedRefs, check-committed-scope.mjs scopeFromState parked degrade; TEST-7004 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "lib/project-config.mjs STALE_DAYS_RE + resolveStaleDays; TEST-7005 PASS (config stays ok)" }
      - { ac: Spec-AC-07, call: compliant, citation: "orchestration-dispatch.mjs main() rideHasTick block; SKILL_PR.prompt.md PRECONDITIONS; SKILL_CHECK_STATE.prompt.md INV-15; TEST-7006 PASS" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-stale-work-items.sh, line: 0, issue: "test_7004_parked_not_picked_up names a universal negative but asserts three consumers (dispatch rule 4p, open-intake scan, PR scope check)", failure_scenario: "a future consumer that reads STATE focus (loop or ship routing) could pick a parked item and this test would still be green" }
      - { rank: NON-BLOCKING, file: .aai/scripts/check-state.mjs, line: 0, issue: "runStaleList/runStaleRepair take root = process.cwd() while the STATE path may be given elsewhere (docs state this); EVENTS and METRICS are read from cwd, not from the STATE file's project", failure_scenario: "check-state.mjs --stale /other/repo/docs/ai/STATE.yaml run from a different cwd reads cwd's EVENTS, so every item reads age=unknown and is listed" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/stale-work-items.mjs, line: 0, issue: "a close sets status done without a work_item_closed event or document close (spec scopes this out)", failure_scenario: "a closed-by-stale item whose intake doc stays open shows as false-open in docs-audit; product doc Limits names it" }
    # security_relevant: no guard, secret, auth or sandbox touched
  cannot_verify:
    - { claim: "Linux CI timing: new suite weight 512 s fallback and skill-suite.yml timeout 27->29 min", closes_with: "a green hosted CI run on the PR" }
    - { claim: "the prompt half of D7 (an agent relays the block as a menu) is text only", closes_with: "a live /aai-pr ride on a stale fixture" }
    - { claim: "full-sweep non-regression (prompt-diet pins, suite-select, hygiene row count)", closes_with: "the validator's full sweep running in the other checkout" }
  overall: pass
```

security_relevant: false

## Scope

Branch-own change (4a291a9c, f63635d4) plus the conflict resolutions of merge ac2d4f45. Spec read in full; AC table walked above. I ran only `env -u AAI_ROLE bash tests/skills/test-aai-stale-work-items.sh` (7/7 PASS), `spec-lint` (0 findings) and a scratch fixture under the session scratchpad (close of focus, park, `--json`).

## Merge-resolution check

- project-config.mjs: the `stale_work_item_days` header is matched before `SETTING_RE`, so it does not collide with the autonomy/round_budget scalar settings; `staleWorkItemDays` is returned on all three return shapes (ok, malformed, absent/unreadable). Compliant.
- orchestration-dispatch.mjs: rule 4p, snapshot `stale` (non-enumerable) and the stderr block sit beside the autonomy changes with no overlap. Compliant.
- CHANGELOG.md: per-entry `## [unreleased] — <title>` heading used, as the release tool wants. skill-suite.yml timeout 29 and pins (hygiene row count 152, prompt-diet want_growth 86221, 276 B SKILL_PR credit in pr-preflight, 3b and 3837 pins, suite-select fallback list) are consistent with the diff.

## Findings

Three NON-BLOCKING, no BLOCKING. Recommended dispositions:

1. test_7004 name: accepted residual: the test's own pass message enumerates the three consumers it covers, no observed bite (P3). Optionally rename to `parked_dispatch_intake_scope_refuse`.
2. cwd as root for `--stale <path>`: accepted residual: documented in the header comment, all real callers run at the project root (P3).
3. Close without document close: accepted residual: explicit out-of-scope item, named in the product doc Limits (P3).

## Next steps

Orchestrator records the dispositions in code_review notes, then proceeds to PR. The amendments in decisions.jsonl (fu-amend-stale-state-work-items-warning) are owner sign-off owed, already filed.
