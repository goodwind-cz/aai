```yaml
review:
  scope: "follow-up diff 3d26d864905ea970b3c542fcb994f98f5357e264..5a268e176ededccb8117b2ab287c6124df4c8f1b; prior full-scope review retained"
  spec: docs/specs/SPEC-0341-spec-local-project-control-center.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "tests/skills/live-project-control.test.mjs:129-210; .aai/scripts/lib/live-project-inventory.mjs:214-247" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/live-project-panel.js:543-567 and :618-625; .aai/scripts/lib/live-project-routes.mjs:130-131; tests/skills/live-project-control.test.mjs:199-203" }
      - { ac: Spec-AC-03, call: cannot-verify, citation: "tests/skills/live-project-control.test.mjs:212-238 covers fixture discovery; Windows native job and its result were not available during this review" }
      - { ac: Spec-AC-04, call: compliant, citation: "tests/skills/live-project-control.test.mjs:270-331; docs/ai/validation/2026-12-04-local-project-control-dashboard.md" }
      - { ac: Spec-AC-05, call: compliant, citation: "tests/skills/csv-intake-decision.test.mjs:681-783; docs/ai/validation/2026-12-04-local-project-control-dashboard.md" }
      - { ac: Spec-AC-06, call: compliant, citation: "tests/skills/live-project-platform.test.mjs:75-124; reviewer ran node --test on 2026-12-04, 5/5 passed" }
      - { ac: Spec-AC-07, call: compliant, citation: "Real Codex browser-started ship in /private/tmp/aai-control-board.Jul3YA/ship; persisted project-runs record for control-ready has mode ship, original session and canonical roadmap refusal; real Codex and Claude intake observations in docs/ai/validation/2026-12-04-local-project-control-dashboard.md" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/scripts/lib/live-panel-preferences.js:100-145; .aai/scripts/aai-live-serve.mjs:539-557; tests/skills/live-project-control.test.mjs:337-408; tests/skills/test-aai-live-serve.sh:785-807; observed Codex Desktop theme/language and narrow-width task details" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - claim: "Windows native launcher execution"
      closes_with: "Successful native Windows test job for this exact working tree, with checkout identity and command output"
    - claim: "Durable independent read-back of the real Codex browser-started ship observation"
      closes_with: "Retain the observed ship outcome and persisted receipt in the validation note; the current note still says ship was outside validation"
    - claim: "The platform's live merge preflight and queued GitHub merge response match the controlled test doubles"
      closes_with: "Read-only live preflight evidence for a disposable PR and, separately, an operator-directed merge observation"
    - claim: "The expanded PRD follow-up deliveries AC-007 through AC-011 have been implemented"
      closes_with: "Separate frozen scopes and acceptance evidence for issue triage, usage, deployment, updates, history and remote access"
    - claim: "The new preference flow passes the pending targeted and Docker suites on the exact candidate"
      closes_with: "Completed targeted and Docker run output tied to 5a268e176ededccb8117b2ab287c6124df4c8f1b"
  overall: pass
```

security_relevant: false

## Isolation-test supplement

The final reviewed proof `5a268e176ededccb8117b2ab287c6124df4c8f1b` differs from `c7827f8c382787c53c0aa4690d48a78ebe562171` only in `tests/skills/test-aai-suite-isolation.sh:2019`: TEST-211 sets `AAI_TEST_PARALLEL=1` for its nested, intentionally degraded fixture run. The framework defines `1` as the serial execution model (`tests/skills/test-framework.sh:740-794,2232`); its default width and all other tests remain unchanged. The prior Linux full log records a concurrent tripwire failure from the fixture's temporary path, while `/private/tmp/aai-control-linux-isolation-recheck.log` records TEST-211 passing three repeated targeted runs at this proof. `bash -n` and `git diff --check` passed. The full Linux re-run was still in progress, so this supplement does not count it as green. No new code-quality or spec finding; the dual PASS verdict remains.

## Remediation re-review: localized progress

Candidate `c7827f8c382787c53c0aa4690d48a78ebe562171` adds known-value translations for progress activity, stages, recorded validation/review statuses and degraded reasons at `.aai/scripts/aai-live-serve.mjs:539-557`. The existing live-server TEST-015 now renders English and Czech progress and checks the stale heartbeat text (`tests/skills/test-aai-live-serve.sh:785-807`). This closes the Spec-AC-08 compliance issue recorded in the previous round. The one-line live-skill addition restores its measured 1419-byte budget; no separate issue was found. The parent observed a 390 px Codex Desktop frame with 356 px detail dialog, readable Markdown, two tables, eight criteria and eight tests. The targeted and Docker suite results were still pending when this re-review was written. Current verdict: **spec compliance pass; code quality pass; overall pass**.

## Earlier follow-up finding (resolved)

The immutable candidate is `e0b39ccf8478868ec735b6486de78f7f1a05ea8a`, compared with the prior reviewed `3d26d864905ea970b3c542fcb994f98f5357e264`. This pass covers the new preference script, project and legacy live renderers, theme CSS, frozen Spec-AC-08 and its test, plus the small live-skill budget and docs-index adjustments. The earlier full-scope findings below remain historical; the current verdict is the structured block above.

**Resolved Spec-AC-08 gap in `e0b39ccf`.** The new selector reads browser language, falls back to English, follows system dark mode until overridden, stores explicit preferences in origin-local storage, and applies changes without remounting the draft form (`.aai/scripts/lib/live-panel-preferences.js:100-145`, `.aai/scripts/aai-live-serve.mjs:445-508`). The parent observed CS/dark persistence, EN/light, eight criteria and intact unsaved draft fields in Codex Desktop. The previous candidate inserted backend progress values verbatim; `c7827f8c` localizes those known values and adds Czech renderer assertions.

The prompt-budget adjustment removes the prior measured growth entry after moving the process ownership instructions into `.aai/PLAYBOOK.md`; `docs/INDEX.md` updates the active spec count and date. I found no separate defect in those changes. The targeted and Docker runs were still in progress when this review was written, so they are not counted as passed here.

# Code review: local project control dashboard

## Scope

Reviewed the tracked working-tree changes from `1f3975da8db00bdd1a8db45878461944dc05cf4b` and all untracked dashboard runtime, CSS, specs and tests listed by `git status --porcelain`. The frozen delivery contract is `docs/specs/SPEC-0341-spec-local-project-control-center.md`. The expanded PRD names later deliveries in AC-007 through AC-011; those are not treated as missing from this frozen slice. The adjacent frozen intake and first-slice specs were also read to check the inherited behavior.

## Spec compliance

| AC | Call | Evidence and gap |
| --- | --- | --- |
| Spec-AC-01 | Compliant | The inventory groups drafts, active or waiting work, PRs and completed work by checkout and ref (`.aai/scripts/lib/live-project-inventory.mjs:214-247`). TEST-001 covers linked checkout state and exact-target actions (`tests/skills/live-project-control.test.mjs:129-210`). |
| Spec-AC-02 | Compliant | The Results tab now offers an expandable report for each scoped local evidence path (`.aai/scripts/lib/live-project-panel.js:543-567,618-625`). The route re-derives the requested evidence from task detail and serves escaped Markdown for the exact checkout, task, check type and index (`.aai/scripts/lib/live-project-routes.mjs:130-131`, `.aai/scripts/lib/live-project-inventory.mjs:300-307`). TEST-001 reads the report through HTTP and rejects a different checkout (`tests/skills/live-project-control.test.mjs:199-203`). |
| Spec-AC-03 | Cannot verify | TEST-003 checks fixture POSIX binaries and Windows npm shim resolution (`tests/skills/live-project-control.test.mjs:212-238`). The parent reports a Linux Node 24 focused run with 8 passing cases; I did not receive its job log. The saved validation note says native Windows harness execution was not exercised. CI routing for Windows is present, but no successful native Windows result was available to this reviewer. |
| Spec-AC-04 | Compliant on available evidence | TEST-004 exercises draft creation, assignment, duplicate starts, separate worktrees, pause, resume and typed intake/ship dispatch (`tests/skills/live-project-control.test.mjs:270-331`). The saved browser note records real Codex and Claude intake paths through reload and result. |
| Spec-AC-05 | Compliant on available evidence | The dashboard broker reads the existing decision ledger and calls its transactional answer path (`.aai/scripts/lib/csv-broker.mjs:248-300`); the focused intake test covers one winner and one applied effect (`tests/skills/csv-intake-decision.test.mjs:681-783`). The validation note reports the existing-rule and crash-recovery suite passed. |
| Spec-AC-06 | Compliant for the controlled boundary | The route checks the displayed PR and exact head, then calls the existing preflight; status reads keep PR checks separate from post-merge CI (`.aai/scripts/lib/live-project-routes.mjs:103-128`, `.aai/scripts/lib/live-project-platform.mjs:178-238`). I ran `node --test tests/skills/live-project-platform.test.mjs`: 5 passed, 0 failed. No live merge was attempted. |
| Spec-AC-07 | Compliant on observed evidence | The real Codex and Claude Code browser intake runs are recorded in `docs/ai/validation/2026-12-04-local-project-control-dashboard.md`. After the first review, the parent observed a real browser-started Codex `aai-ship` run on disposable `control-ready`; I independently read its project-runs SQLite record in `/private/tmp/aai-control-board.Jul3YA/ship`: `mode=ship`, `agent=codex`, an original session ID, `state=blocked`, and a canonical roadmap refusal matching the pre-run gate. A refusal is an actual outcome and appears as blocked, as the spec requires. The saved validation note has not yet been amended to record this additional observation. |

The named tests exist, except TEST-002 and TEST-007 are evidence tasks under `docs/ai/validation/`. TEST-002's desktop/narrow-width inspection is not recorded in the saved note. The real ship observation for TEST-007 needs to be added to that note for durable read-back. The spec's additional first-slice RED baseline reproduction was not present in the evidence reviewed here.

## Code quality

**Pass; no ranked code-quality findings.** The explicit route and capability checks, typed subprocess arguments, transactional run claim, checkout/ref binding and exact-head merge gate address the principal correctness and security paths. The new evidence route reuses the established local path and ref guards. The new project-runs SQLite database uses SQLite transactions rather than a whole-file sidecar lifecycle, so the `runtime-file.mjs` whole-file convention does not apply to its claim path.

## Cannot verify

- Native Windows execution was not evidenced at review time. The Windows workflow step is defined, but a successful run tied to this tree is needed. The parent reported a Linux Node 24 focused run with 8 passing cases on the same source; I did not independently obtain that job's log.
- The saved real-browser note predates the Codex ship observation. Add its original work item, assigned harness, session binding and roadmap refusal to the note so another reviewer can reproduce the read-back without this dispatch context.
- The merge tests use a controlled platform response. A live read-only preflight can confirm the current external contract; a merge observation would require an explicit operator direction and is not part of this review.
- PRD AC-007 through AC-011 are identified as follow-up deliveries in the expanded PRD. They need separate frozen scopes and evidence before product-wide completion is claimed.

## Recommended disposition

The original AC02 and AC07 blockers are resolved by the scoped report route and real Codex ship outcome. Preserve the ship observation in the validation note. Capture the pending native Windows result before changing the Spec-AC-03 call. This review is a pass with the named verification gaps above; no merge or external write was attempted here.

## Re-review checks

- `node --test tests/skills/live-project-control.test.mjs tests/skills/live-project-platform.test.mjs` in this review sandbox: six cases passed and two HTTP cases could not bind `127.0.0.1` (`EPERM`). This is a sandbox socket restriction, so the two cases were not assessed as implementation failures here.
- Read-only SQLite query of the disposable ship fixture: one `control-ready` record with `agent=codex`, `mode=ship`, `state=blocked`, a persisted session, and the canonical roadmap refusal result.
