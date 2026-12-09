```yaml
review:
  scope: "git diff 87042ff3dbdd3c26d25b072cbbd76e23da1ee875...249d3e70b68b368aa5224c96dd5e32873ab01682 (branch fix/live-claude-ship-denied-shell)"
  spec: docs/specs/SPEC-0357-spec-live-claude-ship-denied-shell.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/live-project-runs.mjs:18-21,239-245; TEST-6440 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "live-project-runs.mjs:226-235,276-282,496-502; TEST-6441 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "live-project-runs.mjs:396-459,550,583-585; TEST-6442, TEST-6450, updated TEST-004 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "live-project-runs.mjs:409-413,425-431; TEST-6443, TEST-6444 green" }
      - { ac: Spec-AC-05, call: non-compliant, citation: "live-project-runs.mjs:109-111 (owner guard keyed on process.pid) + 184-187 (assign resets cancelled) + 514; repro docs/ai/reviews/review-live-claude-ship-denied-shell-20261209T214801Z.repro.test.mjs" }
      - { ac: Spec-AC-06, call: compliant, citation: "live-project-routes.mjs:76,113; live-project-inventory.mjs:234-238; live-project-runs.mjs:184-187; TEST-6446 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "live-project-runs.mjs:47-71; intake-doc.mjs:10; TEST-6448, TEST-6451 green" }
      - { ac: Spec-AC-08, call: compliant, citation: "live-project-runs.mjs:113-138,256-287,489; live-project-routes.mjs:178-179; TEST-6449 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "live-project-panel.js:26,482-486,505-511; live-panel-preferences.js:29,66-68,75-76; TEST-6447 green" }
      - { ac: Spec-AC-10, call: compliant, citation: "TEST-004 updated; CHANGELOG heading count 1; no .aai/*.prompt.md in diff; USER_GUIDE 'Hand over' count 2" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 109,
          issue: "The job-write owner guard is keyed on process.pid only, so it does not distinguish an aborted job from a later run of the same ref in the same server process.",
          failure_scenario: "Ship run A is cancelled (owner NULL, SIGTERM sent). Its agent emits a result some time after SIGTERM. Before that, the operator clicks Assign then Start: assignDraft resets the cancelled row and claim() sets owner = process.pid again for run B. Run A's late own() write now matches owner = pid and overwrites run B's row with state pull-request, pr #77 and owner NULL. Run B's agent keeps running in the same worktree, but every write it makes is now dropped. Cancel returns 409 because the row says pull-request, so the operator cannot stop it from the panel. Observed: AFTER RESTART {state:starting, owner:5058} -> AFTER LATE WRITE {state:pull-request, owner:null, pr:{number:77}}. backed-by: repro docs/ai/reviews/review-live-claude-ship-denied-shell-20261209T214801Z.repro.test.mjs" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 197,
          issue: "Cancel sends SIGTERM once and never escalates. Only the direct child is signalled.",
          failure_scenario: "An agent that ignores or defers SIGTERM, or a wrapper whose grandchild keeps running, keeps editing the worktree for up to MAX_SHIP_MS (90 min) after the row says cancelled. Its writes are dropped, so nothing on the panel shows that it is still alive." }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 421,
          issue: "Worktree preparation runs about seven spawnSync calls, each with a 60 s timeout, inside the POST /project/start request handler.",
          failure_scenario: "On a large repository, `git worktree add` checkout plus worktree-seed blocks the Live event loop for seconds to minutes. During that time the panel, every other route and the stream consumption of other running agents stall. A `git worktree add` that hits the 60 s timeout leaves a half-created path, and every retry is then refused with 'path exists' until someone cleans up by hand." }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 412,
          issue: "Only the prefix of the worktree-preparation errors is registered, so the English panel still shows Czech detail text.",
          failure_scenario: "With the English panel, a path collision renders 'Could not prepare the worktree: <path>: cesta už existuje a zůstává beze změny.' The branch collision ('větev ... už existuje ...') renders the same way." }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-runs.mjs, line: 58,
          issue: "readDrafts no longer goes through intakeBinding/localPath, so it lost the symlink and containment refusal for the intake directory and the derived spec path.",
          failure_scenario: "A checkout where docs/issues is a symlinked directory, or where docs/specs/SPEC-DRAFT-spec-<ref>.md is a symlink, is now listed. /project/spec/<ref> then follows the symlink when serving the preview. Before this change, draftFor refused it. The impact is limited to the capability-holding local operator." }
  cannot_verify:
    - { claim: "Real Claude Code matches Bash(gh pr merge *) for every merge spelling (bare `gh pr merge`, `gh  pr merge`, `gh -R x pr merge`), and the gh api merge endpoint stays reachable under Bash(gh *)", closes_with: "one live haiku probe per spelling in a scratch repo; the spec already records gh api writes as a residual" }
    - { claim: "Real claude exits promptly on SIGTERM and takes its tool subprocesses with it", closes_with: "a live cancel of a real Claude ship turn that is running a long Bash tool, then a ps check" }
    - { claim: "USER_GUIDE says a Codex ship under workspace-write cannot reach the network", closes_with: "fu-live-codex-ship-reaches-pr live run (the spec calls the network part unverified)" }
    - { claim: "git worktree add -b feature/<ref> from the operator's real AAI checkout passes its reference-transaction ref-guard and post-checkout hooks", closes_with: "one panel ship from a scratch install that carries the real hooks" }
    - { claim: "Windows path, branch and process-kill behaviour of prepareShipWorktree and cancel", closes_with: "a Windows CI leg exercising TEST-6442/6445" }
  overall: fail
```

# Code review: live-claude-ship-denied-shell

security_relevant: true

- Scope: `git diff 87042ff3...HEAD` in `/Users/ales/Projects/aai-worktrees/live-claude-ship-denied-shell`, HEAD `249d3e70`. The merge commit only brings in main. 15 files, +1080/-79.
- Spec: `docs/specs/SPEC-0357-spec-live-claude-ship-denied-shell.md` (frozen, 2 recorded amendments). Intake: `docs/issues/ISSUE-0143-live-claude-ship-denied-shell.md`.
- Dispatch note: the dispatch listed focus areas. This review covered the full diff anyway, so the list did not limit scope. Severity was not pre-rated in the dispatch.

## Commands run

- `env -u AAI_ROLE node --test tests/skills/live-project-control.test.mjs`: exit 0, 25 tests passed (TEST-6440..6451 and the updated TEST-004 included). I ran it directly so that nothing was appended to the tracked test ledger.
- Repro (scratch copy of `.aai` under the session scratchpad): `node --test tests/skills/repro-reassign-race.test.mjs` exits 1. It is copied verbatim to `docs/ai/reviews/review-live-claude-ship-denied-shell-20261209T214801Z.repro.test.mjs`. To run it, put it in `tests/skills/` of a checkout, because it resolves `../../.aai`.
- TEST-6460 static checks: CHANGELOG heading count 1; `git diff --name-only 87042ff3...HEAD -- '.aai/*.prompt.md'` prints nothing; `grep -c 'Hand over' docs/USER_GUIDE.md` = 2.

## AC walk

- AC-01, compliant. The argv order is exactly as specified, and the rules are one frozen exported constant. The non-edit branch is unchanged. No forbidden token and no settings write.
- AC-02, compliant. Denials are de-duplicated by `tool_use_id` across the system events and `result.permission_denials`, capped at 20 entries, with commands capped at 200 characters. The fixed prefix is used only when the state is blocked. A run with zero denials writes `denials = NULL, error = NULL`.
- AC-03, compliant. `prepareShipWorktree` matches the spec sequence using argv-only `spawnSync`, with `AAI_ROLE` stripped. The origin row ends `moved` with the worktree path. The agent cwd is the worktree, and the session is fresh.
- AC-04, compliant. A path or branch collision throws before `git worktree add`. There is no cleanup path. The handoff goes through `ride-handoff.mjs out`.
- AC-05, **non-compliant**. The key set and reason validation, the cancellable-state list, the 202/400/409 codes, SIGTERM, and the TEST-6445 late-result case are all correct. But the SHALL "any later write by the aborted job ... SHALL leave the row unchanged" does not hold once the same ref is re-assigned and restarted in the same server process (BLOCKING-1). The mechanism the AC names, "owner equal to the serving pid", is the cause.
- AC-06, compliant. The decision is suppressed in the list and in the answer route, `taskStatus` treats ended states as non-active, and assign resets cancelled and handed-over rows.
- AC-07, compliant. The prefixes come from `intakeTypes()`, and identity is checked against the frontmatter id and type.
- AC-08, compliant. The insert is conditional on the row owner and trims to the newest 200 rows per ref. Text is capped at 500 characters, and tool_result events are ignored. The route sits behind the global `permitted()` loopback/Host/capability gate. Deviation, info only: denials past the 20-entry cap get no progress row.
- AC-09, compliant. Both labels are present in both languages. Buttons show only for ship runs in cancellable states. At most five denials are shown. Every new full message is registered; see NB-3 for the detail tails.
- AC-10, compliant (see the static checks above).

## Findings

### BLOCKING-1: aborted job overwrites a restarted run of the same ref (`live-project-runs.mjs:109`, with `:184-187` and `:514`)

`own()` appends `AND owner = process.pid`. Cancel clears the owner. But `assignDraft` now resets a cancelled or handed-over row, and `claim()` writes the same `process.pid` again. A job aborted before the reset therefore passes the guard again.

Repro (exit 1): `docs/ai/reviews/review-live-claude-ship-denied-shell-20261209T214801Z.repro.test.mjs`. The stub writes a PR result 2.5 s after SIGTERM. Cancel, then assign, then start: the row goes `{starting, owner:5058}` → `{pull-request, owner:null, pr:#77}`. The restarted agent is orphaned: it is alive, its writes are dropped, and cancel returns 409.

Fix direction (not prescriptive) is either of these:
- Bind each job to a per-claim token, for example a `run_id` column set in `claim()`, and guard writes with `AND run_id = ?`.
- Refuse assign and start while `liveRuns` still holds a controller for the key, that is, until the aborted job has settled.

Add a test for that sequence.

### NB-1: no SIGKILL escalation after cancel (`:197`)

Disposition: promote to follow-up (P2), or remediate in tree together with BLOCKING-1. For example, SIGKILL after a grace period, as `temporary()` in the test file already does.

### NB-2: synchronous worktree preparation blocks the server (`:407-441`)

Disposition: promote to follow-up (P3). Async spawn, or 202 first and then prepare in the job.

### NB-3: Czech detail tail after the English prefix (`:410-413`)

Disposition: remediate in tree (move the path and branch detail into the prefixed sentence and give it an English entry), or record it as an accepted residual (P3, cosmetic).

### NB-4: readDrafts dropped the symlink/containment check (`:58`)

Disposition: accepted residual candidate, P3. The only reader is the capability-holding operator, and the intake run itself still calls `intakeBinding`, which refuses symlinks. Otherwise promote to follow-up.

### INFO

- `recordProgress` opens the database and re-runs the schema DDL for every stream event. That is fine at the current volumes.
- The new tests restrict PATH, but they do not isolate the global git config (`core.hooksPath`), so `git worktree add` in a fixture would run any global post-checkout hook. This machine has none. The older TEST-004 and saved-answer tests still use the full PATH, but they assign only the codex stub.

## Security walk (focus areas)

- Allowlist: there is no bypass flag and no `--settings`, and the deny rule is present. The breadth of `Bash(gh *)` (including `gh api` merges) and of `Bash(bash .aai/scripts/*)` is a residual the spec records. Real rule matching is in cannot_verify.
- Worktree prep:
  - It is argv-only.
  - `AAI_ROLE` is removed for the helper tools.
  - It refuses collisions before any write and never removes anything.
  - The ref comes from frontmatter. An invalid git ref makes `worktree add` fail before anything is created.
- Owner guard: correct for cancel followed by a late write. Broken for cancel, then re-assign, then a late write (BLOCKING-1).
- Routes: `/project/progress` is behind `permitted()` and validates the id and ref with a regex. `/project/cancel` uses an exact sorted-key comparison.
- Progress table: input summaries only, no tool output; the `SECRET-OUTPUT` marker is asserted absent from the route and the database bytes.

## Next steps

1. Remediate BLOCKING-1 with a regression test for cancel → assign → start → late write. Pair it with NB-1 if convenient.
2. Record the dispositions for NB-1..NB-4.
3. Re-review the delta.
