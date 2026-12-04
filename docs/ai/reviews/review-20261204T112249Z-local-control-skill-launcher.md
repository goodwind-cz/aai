```yaml
review:
  scope: "3413f8d881f40fcc81379e68306202fdd1820428..98e4502f4531bbe16f3b9908147bead6454e9c3c"
  spec: docs/specs/SPEC-0343-spec-local-control-skill-launcher.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/live-project-inventory.mjs:70-102,215-229; .aai/scripts/lib/live-project-panel.js:453-535; TEST-001 and focused run" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/live-project-skills.mjs:20-72,168-179; .aai/scripts/lib/live-project-routes.mjs:148-164,177-182; TEST-002/003 integration and preserved Desktop TEST-004" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/live-project-skills.mjs:168-252; tests/skills/live-project-control.test.mjs:491-629; TEST-003 and preserved Desktop TEST-004" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/lib/live-project-skills.mjs:105-165,211-252; tests/skills/live-project-control.test.mjs:554-629; TEST-003 and fresh SQLite busy probe" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Native Windows junction and multi-volume containment, and actual installed client discovery on Windows/macOS", closes_with: "Run the checkout and client probes on those native hosts; current boundary and Settings checks simulate those conditions." }
    - { claim: "The first-slice baseline failure required by the frozen spec's Verification section", closes_with: "Supply a source-bound pre-implementation baseline RED log; the available RED evidence is specifically for the later SQLite busy reader regression." }
    - { claim: "Hermes and state suites on the exact Linux full run, and clean outer test-run ledger behavior", closes_with: "Run the two named skipped suites in supported conditions and run the outer framework where its canonical ledger append is permitted." }
    - { claim: "Hosted CI outcome for a future catalog PR", closes_with: "Run hosted checks on that PR's exact commit once created." }
  overall: pass
```

# Independent full code review — local control skill launcher

security_relevant: true

## Scope and preflight

Reviewed all 19 changed paths in the exact detached proof range `3413f8d881f40fcc81379e68306202fdd1820428..98e4502f4531bbe16f3b9908147bead6454e9c3c`, including source, tests, profiles, routing, requirements and delivery documents. The proof HEAD is `98e4502f4531bbe16f3b9908147bead6454e9c3c`; `git diff --check` passes. The proof's pre-existing modified `docs/ai/EVENTS.jsonl` is outside the immutable range and this verdict. Publication STATE selects inline mode without a path scope; the caller's exact commit range supplies the clean scope. The dispatch's previous finding and validation context was treated as evidence to check, not as a narrowed review instruction. I made no code, STATE, staging or history change.

The publication checkout is at `3413f8d` with the 19 scoped files present as worktree changes. The independent validation binding records byte equality for all 19 against this proof. Current `origin/main` is `0a90b664ddd5052409b4902bfd707afcbd68be69`, including merged PR #624; its difference from the proof base is solely the independent Doctor test fixture. This review is of the immutable proof range, not a claim that a future combined PR or hosted CI ran.

## Spec compliance

The frozen spec has four planned AC rows. The accepted Validation PASS uses the canonical open-spec AC-flip deferral; this review judges their implemented behavior and test evidence without changing those rows.

| Criterion | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | Compliant | Completion events and run dates feed `completedAt`; the board shows five dated completions sorted by evidence date, with 25-row history increments. Settings renders CLI and desktop detection independently of runnable adapters. TEST-001 is present and the focused run passed. |
| Spec-AC-02 | Compliant | The catalog reads installed checkout wrappers, applies containment and a fixed runnable operation mapping, and exposes searchable descriptions and lazy escaped help. The route checks local capability, site and origin before requests. The named TEST-002/003 integration checks separate checkouts, forged actions, additions/removals and no child launch; preserved Desktop TEST-004 checks search, favorite and help on matched UI bytes. |
| Spec-AC-03 | Compliant | The HTTP start routes to the exact selected checkout. A durable runner starts a Worker with typed `--check --no-event`, SQLite binds one receipt, and unique active operation plus lease prevents racing duplicates. TEST-003 verifies one invocation, no draft or audit event, controller SIGKILL recovery, stable ID and explicit rerun. Preserved Desktop TEST-004 observes the actual audit and same receipt after reload. |
| Spec-AC-04 | Compliant | Nonzero Worker exit records `failed` and code; lost runner records `interrupted` and reason. A lease, rather than PID existence alone, verifies worker ownership. TEST-003 reproduces a live unrelated PID, runner SIGKILL and 50 newer receipts; failed and interrupted receipts remain on the next page. A separate-process SQLite exclusive-lock probe on this exact head waits about 201 ms and reads successfully. |

TEST-001, TEST-002 and TEST-003 exist in `tests/skills/live-project-control.test.mjs`; TEST-004 is the saved real Codex Desktop observation. The frozen Verification section asks for a first-slice baseline failure; no source-bound artifact for that first slice was found. The later SQLite busy regression has its own RED and GREEN evidence, so it does not prove that earlier baseline. This is disclosed under cannot_verify rather than silently claimed.

## Code quality

No blocking or non-blocking defect was found in the complete changed scope. In particular:

- The earlier PID reuse failure is closed by the held SQLite runner lease. The focused real HTTP test kills the controller, observes the same running receipt, then kills the runner and checks interruption. It also seeds a stale row whose owner PID is a live unrelated process and checks that the row is interrupted. The claim update is guarded by ID, skill, state, launcher PID and `runner_owned = 0`.
- The earlier 50-receipt cutoff is closed by route and UI paging. The focused test inserts 50 later completions, requests page 1, and finds both the old failed and interrupted receipts there.
- The earlier busy-reader failure is closed by `PRAGMA busy_timeout = 1500` on read connections as well as writers. I reran the separate-process exclusive-write probe against this exact proof; it exited 0 with `{"result":"PASS","elapsed_ms":201,"rows":[]}`. The accepted validation records the older revision's expected RED (`SQLITE_BUSY`, exit 1), and the HTTP integration holds a 600 ms exclusive write before reading an older receipt.
- Earlier worker orphan, absolute Windows relative-path containment, and dual CLI/Desktop Settings findings are addressed by the Worker lifetime, `isAbsolute` containment check, and independent detection flags. The saved boundary/Settings checks pass 2/2; native platform coverage remains a named gap.

The independent canonical-wrapper focused rerun on this exact head passes 30/30, with no failures or skips. The first sandbox attempt failed because loopback listen returned `EPERM`; the same command passed with local loopback access. The accepted validator's separate exact-head focused run reports 38/38; Linux full framework reports 145 passed and two named environment skips (Hermes and state), with the outer test-run ledger append tripwire warning treated as report-only. The preserved real Desktop audit and reload occurred before the bounded reader timeout change; validation's binding shows the UI, CSS and worker bytes unchanged and exercises the changed read path on the final head.

There are no WARNINGs requiring disposition. The previous review's RECEIPT-01, RECEIPT-02 and test-name findings are closed by the source and fresh integration checks above.

## Cannot verify

- Native Windows junction and multi-volume containment, plus actual installed client detection on Windows and macOS: run those probes on native installations. The current checks simulate the path and app conditions.
- The first-slice baseline RED asked for by frozen Verification: supply a bound pre-implementation failure log. The available busy-reader RED covers a later remediation.
- The two skipped Linux suites and clean outer ledger append: run those suites in supported conditions and allow the framework's canonical runtime-ledger write in its own environment. The 145 passing suites and 0 failed outcomes remain valid as named.
- Hosted CI for a future catalog PR: run it on that PR's exact commit. No such hosted result is claimed here.

## Next step

The two independent verdicts are PASS for this exact scope. The orchestrator can record `set-code-review` and continue the publication workflow while keeping the named coverage limits visible.
