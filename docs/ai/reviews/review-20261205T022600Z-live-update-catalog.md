# Code review — live-update-catalog

security_relevant: true

```yaml
review:
  scope: 5efe019e4e34dbb03d51cbc3bd49f79ef80d0cea..59923c6ddb23653fa07089562328a92fe9749338
  spec: docs/specs/SPEC-0345-spec-live-update-catalog.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:72-101; TEST-001, scoped-native.log" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:104-118; .aai/scripts/lib/live-project-routes.mjs:153-154; TEST-002, scoped-native.log" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:121-126; .aai/scripts/lib/live-project-skills.mjs:297-331; .aai/scripts/aai-update.mjs:584-599; TEST-003, scoped-native.log and linux-updater.log" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/lib/live-project-update.mjs:80-94; .aai/scripts/lib/live-project-skills.mjs:183-215; TEST-004, scoped-native.log" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/lib/live-project-skills.mjs:81-108,150-180,310-331; TEST-005, scoped-native.log" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/lib/live-project-skills.mjs:218-257,310-331; TEST-006, scoped-native.log and desktop-bridge-evidence.md" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/scripts/lib/live-project-panel.js:853-887; docs/USER_GUIDE.md:1539-1554; TEST-007, desktop-bridge-evidence.md" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - claim: "Catalog update behavior on native Windows, including detached process ownership and receipt persistence"
      closes_with: "Run the new catalog HTTP and process-lifecycle integration cases on native Windows; CI registration is present but no native Windows result was supplied."
  overall: pass
```

## Scope and evidence

Reviewed the complete committed range above in the detached proof, covering all 21 changed paths, the frozen spec, intake, production code, tests, CI wiring and documentation. `git diff --check` exited 0. The only working-tree change in proof is an unstaged append to `docs/ai/EVENTS.jsonl`; it is outside this immutable review range. No dispatch coaching attempted to pre-rate or exclude findings.

The focused canonical-wrapper run against this exact proof exited 0: 11 tests passed, zero failed or skipped. The first sandboxed attempt could not bind `127.0.0.1` (`EPERM`); the rerun with loopback permission passed. The independent validation report `docs/ai/reports/VALIDATION-20261205T020948Z-live-update-catalog.md` records exact-head updater compatibility, an independent Linux full sweep (146 passed, two named environment skips), security negatives and retained Desktop operation. Its browser operation was on an earlier proof whose 346 runtime files were independently compared byte-for-byte to this candidate; the help text line was the only non-runtime difference.

## Acceptance criteria

| Criterion | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | compliant | `live-project-update.mjs:72-101` maps installed drift to current, update available or unavailable with commits and check time; TEST-001 exercises equal, behind and offline fixtures without sync. |
| Spec-AC-02 | compliant | `live-project-update.mjs:104-118` caches the bounded probe separately from the `/project` route at `live-project-routes.mjs:153-154`; TEST-002 exercises a slow probe during board polling and verifies no update-check call. |
| Spec-AC-03 | compliant | `live-project-update.mjs:121-126` rechecks the server binding; `live-project-skills.mjs:297-331` passes fixed updater arguments; `aai-update.mjs:584-599` checks the materialized SHA before sync. TEST-003 and updater guard evidence exercise stale, forged and moving inputs. |
| Spec-AC-04 | compliant | `live-project-update.mjs:80-94` applies canonical and linked refusals; `live-project-skills.mjs:183-215` serializes starts and shares the auto-update lock. TEST-004 exercises canonical, linked, duplicate, audit lease and auto lock cases. |
| Spec-AC-05 | compliant | `live-project-skills.mjs:81-108,150-180,310-331` migrates and persists typed receipts, terminal details and bounded output; TEST-005 reopens SQLite and reads an old audit row. |
| Spec-AC-06 | compliant | `live-project-skills.mjs:218-257,310-331` detaches the owner and reconciles a surviving updater; TEST-006 stops and restarts the panel, then observes one terminal receipt, renewed pin and lost-owner interruption. |
| Spec-AC-07 | compliant | `live-project-panel.js:853-887` renders localized state, revision, reason and action; `docs/USER_GUIDE.md:1539-1554` documents source, explicit checkpoint and restart. TEST-007 has retained Desktop evidence with runtime-byte comparison to this candidate. |

All seven TEST rows have named executable evidence. The spec's status cells remain `planned` while the scope is implementing; the validation report explicitly defers their close-gate reconciliation. That documentation lifecycle step belongs before closeout and does not change this code review verdict.

## Code quality and limitations

No blocking or non-blocking defect with a concrete failure scenario was found in the committed range. The existing receipt database is extended additively; no new gitignored sidecar lifecycle was introduced. The updater's optional SHA flag leaves ordinary CLI calls unchanged, with the historical help corpus and full updater suite green. The catalog keeps browser input to checkout, skill and token, while the server owns executable paths and flags.

Cannot verify: native Windows catalog process and SQLite behavior. The workflow now registers the new integration file in Windows CI, and PowerShell updater parity passed in the supplied Linux and macOS updater runs, but a native Windows catalog run was not part of the evidence. This gap is visible and does not by itself block the reviewed scope.

Recommended next step: record this PASS in publication STATE, then reconcile the seven spec AC status rows and run the close gate before PR closeout.
