---
id: spec-flow-metrics-chat-stalls-live-merge
type: spec
number: 393
status: done
mutation_gate: v1
frozen_sha256: acd1dfd41e4ce65d3ef6495bac6b9da3f0f93f2746301854be3d1d1261c8217a
ceremony_level: 3
user_visible: true
product_doc: docs/product/flow-metrics-chat-stalls-live-merge.md
links:
  requirement: flow-metrics-chat-stalls-live-merge
  intake: docs/issues/CHANGE-0311-flow-metrics-chat-stalls-live-merge.md
  rfc: null
  pr: []
  commits: []
---

# Flow metrics: stalls of rides outside AAI Live, and CI records after an AAI Live merge

SPEC-FROZEN: true

## Links

- Intake: `docs/issues/CHANGE-0311-flow-metrics-chat-stalls-live-merge.md` (ref `flow-metrics-chat-stalls-live-merge`). Its `## Confirmed Scope` was confirmed by the owner on 2026-12-20 and is copied below unchanged.
- Builds on: `docs/specs/SPEC-0392-spec-flow-metrics-waits-stalls-ci.md` (CHANGE-0292, PR #750): the flow events, their one writer `appendFlowEvent`, the fold `flowOf`, the AAI Live stall writer and `ci-metrics.mjs record`.
- Code read: `.aai/scripts/lib/flow-metrics.mjs`, `.aai/scripts/ci-metrics.mjs`, `.aai/scripts/state.mjs` (`main`, `cmdSetHumanInput`, `cmdClearFocus`, `cmdSetFocus`), `.aai/scripts/ride-status.mjs` (`gather`, `blocker`, `nextDecision`), `.aai/scripts/orchestration-dispatch.mjs` (`decide` verdicts), `.aai/scripts/lib/live-project-platform.mjs` (`mergeProjectPr`, `execute`), `.aai/scripts/lib/live-project-runs.mjs` (the `ride_stalled` writer), `.aai/scripts/metrics-flush.mjs` (the `flow` key), `.aai/SUBAGENT_PROTOCOL.md` ("Nested dispatch"), `tests/skills/live-project-platform.test.mjs`, `tests/skills/test-aai-metrics.sh`, `tests/skills/test-aai-state.sh`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites, `gh` CLI for the platform).
- Registry items closed by this scope: `fu-stall-outside-aai-live`, `fu-ci-metrics-after-live-merge` (both open in `follow-ups.mjs list`, raised by `flow-metrics-waits-stalls-ci`). `fu-ci-metrics-runs-by-pr-not-branch` and `fu-metrics-report-skips-typed-records` touch the same subject and are NOT CLOSED: the Won't do list excludes them.

## Confirmed Scope

Copied unchanged from the intake.

Confirmed by: owner, 2026-12-20 (chat answer "Ano" to "fix 1 and 2 as one ride")

### Will do
- Stall detection and its end for rides outside AAI Live, from existing ride state.
- `pr_ci` recording after a merge from the AAI Live panel, non-blocking.
- Close `fu-stall-outside-aai-live` and `fu-ci-metrics-after-live-merge` on delivery.

### Won't do
- PR-bound CI run matching, metrics-report typed rows, chat-only HITL wait, CI job selection.

### Behaviour changes
- New `ride_stalled` events for non-Live rides; AAI Live merge now also writes a `pr_ci` METRICS record (failure is reported, never blocks the merge).

## Surface list (every path this scope may change, mapped to the Will do items)

Anything outside this list is an unannounced extra under the confirmed-scope rule.

| Path | Will do | Why |
|------|---------|-----|
| `.aai/scripts/ride-stall.mjs` (new) | 1 | The CLI that records a stall of a ride outside AAI Live from that ride's own STATE, read through `ride-status.mjs --json`. |
| `.aai/scripts/lib/flow-metrics.mjs` | 1 | `stallOpen(events, ref)`, and the one writer refuses a second open stall or an end without an open stall, for every caller. |
| `.aai/scripts/state.mjs` | 1 | After a STATE write, an open stall of the focused ref is ended (`resumed`; `closed` on clear-focus or a focus switch). |
| `.aai/SUBAGENT_PROTOCOL.md` | 1 | "Nested dispatch": the coordinator that sees a ride finish with no PR and no question records the stall with `ride-stall.mjs record`. |
| `.aai/scripts/lib/live-project-platform.mjs` | 2 | After a confirmed AAI Live merge, `ci-metrics.mjs record` starts without being awaited; a failure is one WARNING line. |
| `.aai/system/PROFILES.yaml` | 1 | Governance pin: classify the new `.aai` file. |
| `tests/skills/test-aai-metrics.sh`, `tests/skills/test-aai-state.sh`, `tests/skills/live-project-platform.test.mjs`, `tests/skills/suite-map.yaml` | 1, 2 | The tests of this scope and the `aai-metrics` suite-map glob for `ride-stall.mjs`. |
| `docs/product/flow-metrics-chat-stalls-live-merge.md`, `docs/product/flow-metrics-waits-stalls-ci.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md` | 1, 2 | Product doc, the two Limits lines of the CHANGE-0292 product doc this scope makes stale, user docs, one `## [unreleased] — <title>` heading. |
| Ride records (`docs/specs/` this spec, `docs/issues/` the intake, `docs/ai/` ledgers, roadmap, generated index and report pages) | 3 | The factory's own ride bookkeeping, written by its scripts; the two follow-ups are closed through `follow-ups.mjs close`. |

Not changed: how CI runs are matched to a PR (`fu-ci-metrics-runs-by-pr-not-branch`), `metrics-report.mjs`, the HITL events, `ci-metrics.mjs` itself, `metrics-flush.mjs`, `ride-status.mjs` (stays read-only), the AAI Live run and answer modules, the hook overlays, CI job selection.

## Frontmatter status values

- draft: spec being written, not yet ready for implementation
- implementing: spec frozen, work in flight
- done: all Spec-AC reached terminal status; validation PASS recorded

## Implementation strategy

- Strategy: tdd
- Rationale: every new record is a derived boundary whose failure is silent (a stall that is never opened, opened twice, or never ended, and a merge that waits on its telemetry). Each case is written first and observed failing on the unchanged tree, and every Test Plan row gets a mutation record. Fixtures are scratch directories, a stub `gh` on PATH and an injected `run` for the AAI Live merge; no test calls GitHub.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: the scope changes `.aai/scripts/state.mjs`, a protected L3 surface (`protected_paths_l3`), and is PR-bound across five code surfaces.
- User decision: worktree (made by the dispatching orchestrator before the ride, which created the ride's worktree; recorded from its brief)
- Base ref: origin/main
- Worktree branch/path: `feat/flow-metrics-chat-stalls-live-merge` at `/Users/ales/Projects/aai-worktrees/flow-metrics-gaps`
- Inline review scope: `.aai/scripts/ride-stall.mjs`, `.aai/scripts/lib/flow-metrics.mjs`, `.aai/scripts/state.mjs`, `.aai/SUBAGENT_PROTOCOL.md`, `.aai/scripts/lib/live-project-platform.mjs`, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-metrics.sh`, `tests/skills/test-aai-state.sh`, `tests/skills/live-project-platform.test.mjs`, `tests/skills/suite-map.yaml`, `docs/product/flow-metrics-chat-stalls-live-merge.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`
- Code review required: true

## Scope

D1 (the writer refuses duplicates, Will do 1). `lib/flow-metrics.mjs` gains `stallOpen(events, ref)`: true when the ref's latest `ride_stalled` or `ride_stall_ended` event, in timestamp order (ties keep ledger order), is a `ride_stalled`. `appendFlowEvent` reads the ledger before a stall event and writes nothing (returns false) for a `ride_stalled` while a stall of the ref is open, and for a `ride_stall_ended` while none is open. This holds for every writer, the AAI Live modules included, so one ending is never recorded twice. The HITL events are unchanged. The following exact line is a contract (indentation free):
- `if (event === STALL_OPEN && stallOpen(readFlowEvents(eventsPath) ?? [], ref)) return false;`

D2 (stall start outside AAI Live, Will do 1). A new CLI `node .aai/scripts/ride-stall.mjs record [--root <checkout>] [--source <slug>]` (root default the current directory, source default `coordinator`) reads the ride's state through `node .aai/scripts/ride-status.mjs --json --root <root>` (the existing read-only view of the ride's own STATE and spec) and appends one `ride_stalled` event `{ source, next: <the next role or command> }` to `<root>/docs/ai/EVENTS.jsonl` through `appendFlowEvent` when the ride is stalled:
- a focus ref is set, the STATE is valid, no question is parked (`blocker.kind` is neither `state_invalid` nor `human_input`), the next actor is the factory itself (`next_decision.actor` is `loop`), and no PR is recorded for the ride (`evidence.pr` is empty).
- Otherwise it prints `ride-stall: not stalled (<reason>)` with reason `no_focus`, `state_invalid`, `parked_question`, `owner_next` or `pr_recorded`, and writes nothing.
- A stall that is already open prints `ride-stall: already open for <ref>` and writes nothing (D1).
- Exit 0 for recorded, not stalled and already open; 2 for a usage error; 1 when the ride state cannot be read (one `NOTE` line, nothing written).
`.aai/SUBAGENT_PROTOCOL.md` "Nested dispatch" names it: a coordinator that receives "finished" from a ride with no PR URL, no HITL block and no refusal runs `ride-stall.mjs record --root <the ride's worktree>` before it reports and resumes the ride. The following exact line is a contract (indentation free):
- `if (view.next_decision?.actor !== 'loop') return notStalled('owner_next');`

D3 (stall end, Will do 1). `state.mjs`, after every successful STATE write by a mutating subcommand (the `MUTATORS` and `reset-block`), ends an open stall of the ride whose focus it wrote: the focus ref after the write gets `ride_stall_ended` `{ source: 'state', how: 'resumed' }`; `clear-focus`, and a `set-focus` that replaces the focused ref with another, end an open stall of the ref that was focused before with `how: 'closed'`. With no open stall nothing is appended (D1). The append is best effort, after the STATE write, like the existing `round_reset` and HITL appends: a failure prints one `WARNING` line and never changes the command's exit code. `log-tick` and `bind-check` are not STATE writes and end nothing. The following exact line is a contract (indentation free):
- `if (stallOpen(events, ref)) appendFlowEvent(eventsPath, 'ride_stall_ended', ref, { source: 'state', how });`

D4 (CI after an AAI Live merge, Will do 2). `mergeProjectPr` in `lib/live-project-platform.mjs`, once the platform confirms the PR `MERGED` with a merge commit (the submitted merge and the preflight that reports the merge already done), starts `node <root>/.aai/scripts/ci-metrics.mjs record --pr <n> --ref <ref> --repo <owner/name>` through its injected `run` from the project root, and returns its result without awaiting it. `ref` is the PR head branch after its type prefix (the SKILL_MERGE rule). A recorder that exits non-zero, rejects, or cannot be started prints one line `aai-live: WARNING ci-metrics record for PR #<n> did not complete (<reason>)` on stderr; it never changes the merge result, its error, or its timing. The idempotent re-read of an already merged PR (no merge this call) starts nothing. The recorder's own degrade (gh unavailable, an unreadable field) stays `ci-metrics.mjs`'s: the record is still written with `unknown` values. A recorder that exits 0 with a `ci-metrics: NOTE` line on stderr has that NOTE relayed as one line `aai-live: NOTE ci-metrics record for PR #<n> degraded (<note>)` (Amendment 2026-12-20, PR #753 review). The following exact line is a contract (indentation free):
- `recordMergedPrCi(root, target, pr, run);`

Amendment (2026-12-28, live-reliability; contract class, signoff none). D4: a re-read of an already merged PR starts the recorder in one case, when it is the first read to see a merge that AAI Live submitted and GitHub had queued, with the confirmed head. Every other re-read still starts nothing, and a merge is recorded once.

Amendment (2026-12-20, implementation; contract class, signoff none, ACs unchanged). The TEST-8513 File path cell names `tests/skills/test-aai-metrics.sh` instead of `tests/skills/live-project-platform.test.mjs`: `mutation-run.mjs` drives only a bash suite with a `test_*` selector, and the mutation gate requires the record's suite to equal the row's File path. The case itself stays in `live-project-platform.test.mjs`; the bash wrapper runs it by name and requires it to pass.

Amendment (2026-12-20, follow-up registry; measurement class, signoff none). The Links line now labels the two same-subject follow-ups this scope leaves open NOT CLOSED, so `follow-ups.mjs verify-closures` does not read them as claims.

Amendment (2026-12-20, product docs; contract class, signoff none, ACs unchanged). The surface list gains `docs/product/flow-metrics-waits-stalls-ci.md`: two of its Limits lines (no stall outside AAI Live, no CI record after an AAI Live merge) are no longer true after this scope and are rewritten to point here.

Amendment (2026-12-20, PR #753 Codex review; contract class, signoff none, ACs unchanged). D4 relays the recorder's degrade NOTE as one `aai-live: NOTE` line, so a Live merge whose CI record was written with `unknown` values says why (Degrade-with-NOTE). TEST-8515 gains the arm.

Non-goals: matching CI runs to the PR instead of its branch name; typed-record rows in `metrics-report.mjs`; questions asked only in chat; CI job selection; a stall detector inside a harness Stop hook; a stall of a top-level chat session that ends its own turn with no coordinator.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01 (Will do 1) and Spec-AC-02 (Will do 1). Verification: TEST-8510, TEST-8511.
- Intake AC-002 maps to Spec-AC-03 (Will do 1). Verification: TEST-8512.
- Intake AC-003 maps to Spec-AC-04 (Will do 2). Verification: TEST-8513, TEST-8514.
- Intake AC-004 maps to Spec-AC-05 (Will do 1, 2). Verification: TEST-8515.
- Will do 3 (close the two follow-ups) is ride bookkeeping, verified at close by `follow-ups.mjs list --status all` showing both ids done.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `ride-stall.mjs record` runs for a ride checkout whose STATE has a focused ref, no parked question, a factory-owned next step and no recorded PR the system SHALL append exactly one `ride_stalled` event for that ref to the checkout's EVENTS file and exit 0. | done | docs/ai/tdd/flow-metrics-chat-stalls-live-merge/green/test_8510.log, docs/ai/tdd/flow-metrics-chat-stalls-live-merge/red/test_8510.log, docs/ai/reports/VALIDATION-flow-metrics-chat-stalls-live-merge-20261220T082948Z.md | — | D2 |
| Spec-AC-02 | WHEN `state.mjs` next writes STATE for a ref with an open stall the system SHALL append exactly one `ride_stall_ended` event with how `resumed`, or how `closed` for clear-focus, and WHEN that ref is flushed the system SHALL write `flow.stalls` 1 and `flow.stalled_seconds` equal to the seconds between the two events. | done | docs/ai/tdd/flow-metrics-chat-stalls-live-merge/green/test_8511.log, docs/ai/tdd/flow-metrics-chat-stalls-live-merge/red/test_8511.log, docs/ai/tdd/flow-metrics-chat-stalls-live-merge/green/test_8511_nb1.log, docs/ai/tdd/flow-metrics-chat-stalls-live-merge/red/test_8511_nb1.log, docs/ai/reports/VALIDATION-flow-metrics-chat-stalls-live-merge-20261220T082948Z.md | — | D1, D3 |
| Spec-AC-03 | WHEN the ride has a parked question or a recorded PR, or a stall of the ref is already open from any writer, the system SHALL append no `ride_stalled` event, and WHEN no stall is open a STATE write SHALL append no `ride_stall_ended` event. | done | docs/ai/tdd/flow-metrics-chat-stalls-live-merge/green/test_8512.log, docs/ai/tdd/flow-metrics-chat-stalls-live-merge/red/test_8512.log, docs/ai/reports/VALIDATION-flow-metrics-chat-stalls-live-merge-20261220T082948Z.md | — | D1, D2, D3 |
| Spec-AC-04 | WHEN an AAI Live merge is confirmed the system SHALL start one `ci-metrics.mjs record` for that PR and its ref and SHALL return the merge result before the recorder completes, and WHEN the recorder fails the system SHALL return the same merge result and print exactly one WARNING line. | done | docs/ai/tdd/flow-metrics-chat-stalls-live-merge/green/test_8513.log, docs/ai/tdd/flow-metrics-chat-stalls-live-merge/red/test_8513.log, docs/ai/tdd/flow-metrics-chat-stalls-live-merge/green/test_8514.log, docs/ai/tdd/flow-metrics-chat-stalls-live-merge/red/test_8514.log, docs/ai/reports/VALIDATION-flow-metrics-chat-stalls-live-merge-20261220T082948Z.md | — | D4 |
| Spec-AC-05 | WHEN a boundary is missing (a stall never ended, a ride state that cannot be read, `gh` unavailable to the recorder) the system SHALL record the affected value as the string `unknown` or write nothing with one NOTE line, never a guessed number. | done | docs/ai/tdd/flow-metrics-chat-stalls-live-merge/green/test_8515.log, docs/ai/tdd/flow-metrics-chat-stalls-live-merge/red/test_8515.log, docs/ai/reports/VALIDATION-flow-metrics-chat-stalls-live-merge-20261220T082948Z.md | — | D2, D4 |

## Implementation plan

- `lib/flow-metrics.mjs`: `stallOpen(events, ref)` over `readFlowEvents`; the D1 checks at the top of `appendFlowEvent` for the two stall events only.
- `ride-stall.mjs`: argument parsing like `ci-metrics.mjs`; `spawnSync(process.execPath, [<dir>/ride-status.mjs, '--json', '--root', root])`; the D2 predicate as a pure function of the parsed view; `appendFlowEvent(<root>/docs/ai/EVENTS.jsonl, 'ride_stalled', ref, { source, next })`. `lib/cli-pipe-guard.mjs` `runMain`/`exit` like the other CLIs.
- `state.mjs`: in `main`, read the focus ref before the subcommand runs and after it; after `writeState` (both the `MUTATORS` path and `reset-block`) call one helper `endOpenStall(statePath, before, after, cmd)` in try/catch with a `WARNING` line. It reads the ledger only when its text contains `ride_stalled`.
- `live-project-platform.mjs`: `recordMergedPrCi(root, target, pr, run)` builds the argument array, calls `run(root, process.execPath, args, { timeout: 300_000, repo: target.repo })` inside `Promise.resolve().then(...)` and attaches the WARNING handler; the two confirmed-merge returns call it. Exported for the suite's seam test.
- `SUBAGENT_PROTOCOL.md`: one clause in the existing "Nested dispatch" sentence.
- Edge cases: a stall recorded by AAI Live and then by a coordinator (one open stall); a ride resumed by AAI Live (Live ends it, the next STATE write appends nothing); `set-focus` with the same ref (resumed, not closed); a PR branch without a type prefix (the whole name is the ref); a recorder that never settles (the merge still returns).

## Test Plan

| Test ID  | Spec-AC    | Type        | File path (expected) | Description | Mutation | Status  |
|----------|------------|-------------|----------------------|-------------|----------|---------|
| TEST-8510 | Spec-AC-01 | integration | tests/skills/test-aai-metrics.sh | `test_8510_ride_stall_record`: a scratch ride checkout (the repository's `.aai` layer, a STATE focused on `CHANGE-0001` with an open intake doc and no spec) runs `ride-stall.mjs record --root <it>`: exit 0, one `ride_stalled` line in its `docs/ai/EVENTS.jsonl` with ref `CHANGE-0001`, source `coordinator` and a non-empty `next`. RED pre-change: no script. | target `.aai/scripts/ride-stall.mjs`; `sed:s/if \(view\.next_decision\?\.actor !== 'loop'\) return notStalled\('owner_next'\);/return notStalled('owner_next');/` refuses every ride and the case must fail | pending |
| TEST-8511 | Spec-AC-02 | integration | tests/skills/test-aai-metrics.sh | `test_8511_stall_end_and_flush`: the seam. After TEST-8510's record, a real `state.mjs set-phase` on the fixture appends one `ride_stall_ended` how `resumed`, a second `set-phase` appends nothing; the two ts values are pinned 3600 s apart and the flush writes `flow.stalls` 1, `flow.stalled_seconds` 3600. A second fixture records a stall and runs `clear-focus`: one `ride_stall_ended` how `closed`. RED pre-change: no end event. | target `.aai/scripts/state.mjs`; `sed:s/if \(stallOpen\(events, ref\)\) appendFlowEvent/if (false) appendFlowEvent/` drops the end and the case must fail | pending |
| TEST-8512 | Spec-AC-03 | integration | tests/skills/test-aai-metrics.sh | `test_8512_no_false_stall`: four arms. The fixture with a parked question (`set-human-input --required true`) prints `not stalled (parked_question)` and writes no `ride_stalled`; a fixture whose intake doc lists a PR in `links.pr` prints `not stalled (pr_recorded)`; a fixture with an open Live-shaped `ride_stalled` prints `already open` and the ledger keeps one `ride_stalled`; a fixture with no open stall runs `set-phase` and the ledger holds no `ride_stall_ended`. RED pre-change: no script. | target `.aai/scripts/lib/flow-metrics.mjs`; `sed:s/if \(event === STALL_OPEN && stallOpen\(readFlowEvents\(eventsPath\) \?\? \[\], ref\)\) return false;//` lets the second open through and the case must fail | pending |
| TEST-8513 | Spec-AC-04 | unit | tests/skills/test-aai-metrics.sh | `a confirmed merge starts the CI recorder without waiting for it` in tests/skills/live-project-platform.test.mjs, run by `test_8513_confirmed_merge_recorder_unit` in tests/skills/test-aai-metrics.sh through `node --test --test-name-pattern`: the existing fake `run` gains a `ci-metrics.mjs` branch that never settles; `mergeProjectPr` resolves MERGED, and the calls hold exactly one recorder call with args `record --pr 42 --ref <ref> --repo acme/project`, cwd the root. A head branch `feat/x` gives ref `x`. The already-merged re-read starts no recorder. RED pre-change: no recorder call. | target `.aai/scripts/lib/live-project-platform.mjs`; `sed:s/recordMergedPrCi\(root, target, pr, run\);/void 0;/` drops both calls and the case must fail | pending |
| TEST-8514 | Spec-AC-04 | integration | tests/skills/test-aai-metrics.sh | `test_8514_live_merge_recorder_seam`: the seam. `recordMergedPrCi` from the real module, with the real `run` and the TEST-8505 stub `gh` on PATH, appends one `pr_ci` record for the merged PR to the fixture's METRICS; with a recorder that exits 1 (a fixture `ci-metrics.mjs` that fails) the call returns at once and stderr holds exactly one `aai-live: WARNING ci-metrics record for PR` line. RED pre-change: no export. | target `.aai/scripts/lib/live-project-platform.mjs`; `sed:s/did not complete/completed/` changes the WARNING text and the case must fail | pending |
| TEST-8515 | Spec-AC-05 | integration | tests/skills/test-aai-metrics.sh | `test_8515_unknown_stall_and_unreadable_state`: a stall recorded by `ride-stall.mjs` and never ended flushes as `flow.stalls` 1, `flow.stalled_seconds` `unknown`; `ride-stall.mjs record --root <dir without docs/ai/STATE.yaml>` exits 1 with one `NOTE` line and creates no EVENTS file; the Live recorder with no `gh` on PATH still writes a `pr_ci` record whose four values are `unknown`. RED pre-change: no script. | target `.aai/scripts/ride-stall.mjs`; `sed:s/exit\(1\);/exit(0);/` hides the unreadable state and the case must fail | pending |

Residual risks:
- A top-level chat session that ends its own turn with a ride mid-flight, and no coordinator above it, records no stall: no AAI script runs at that moment. A harness Stop hook could see it, but the Claude Code Stop event also fires while a top-level session waits on a background dispatch, so it would record false stalls; follow-up `fu-stall-top-level-chat-turn`.
- The coordinator rule is a canon line in `SUBAGENT_PROTOCOL.md`; a coordinator that does not follow it records nothing.
- The stall start is the moment the coordinator runs `ride-stall.mjs`, which can be later than the moment the ride stopped; the stall time is a lower bound.
- The stall end is the next STATE write of the ride, which can be later than the moment work resumed when a resumed ride first reads before it writes.
- An AAI Live merge records CI only while the Live server process lives until the recorder finishes; a server stopped right after the merge leaves no `pr_ci` record, and `/aai-merge` or a manual `ci-metrics.mjs record` fills it.
- A PR merged by hand outside both `/aai-merge` and AAI Live still gets no `pr_ci` record.
- `state.mjs` reads `EVENTS.jsonl` after each STATE write once the ledger holds any `ride_stalled` line (about 1.2 MB in this repository today).

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-metrics.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-state.sh` exits 0.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-live-serve.sh` exits 0 (it runs `live-project-platform.test.mjs`).
- Selected suites plus CORE between rounds; one full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, and the delivery matches the surface list.

## Evidence contract

Per artifact: ref_id `flow-metrics-chat-stalls-live-merge`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/flow-metrics-chat-stalls-live-merge/` (RED and GREEN logs) and the mutation records, and the commit SHA once committed. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.

### Evidence by strategy

Strategy `tdd`: a stored RED artifact per AC-gating test under `docs/ai/tdd/`, the GREEN runs, a mutation record per Test Plan row, and the verification matrix above.
