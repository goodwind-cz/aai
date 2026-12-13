# Code Review — intake-merge-fallback

```yaml
review:
  scope: "git diff origin/main...HEAD (base f5242b5d, head ce2f1bb7) over .aai/scripts/intake-doc-submit.mjs .aai/scripts/lib/project-config.mjs .aai/SKILL_INTAKE.prompt.md tests/skills/lib/intake-doc-pr.test.mjs tests/skills/test-aai-intake-doc-pr.sh tests/skills/lib/prompt-diet-ledger.sh tests/skills/test-aai-prompt-diet.sh docs/product/intake-documentation-pr.md docs/product/consumer-config.md CHANGELOG.md docs/specs/SPEC-0379-spec-intake-merge-fallback.md"
  spec: docs/specs/SPEC-0379-spec-intake-merge-fallback.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "intake-doc-submit.mjs:220 (merge.enabled returns before any wait); TEST-7360 PASS" }
      - { ac: Spec-AC-02, call: compliant, citation: "intake-doc-submit.mjs:188-211, adapter platform-adapter.mjs:319 (no --auto/--admin); TEST-7361 PASS" }
      - { ac: Spec-AC-03, call: compliant, citation: "intake-doc-submit.mjs:174-185, 201; TEST-7362 PASS" }
      - { ac: Spec-AC-04, call: compliant, citation: "intake-doc-submit.mjs:199, 209; TEST-7363 + amended TEST-7332 PASS" }
      - { ac: Spec-AC-05, call: compliant, citation: "intake-doc-submit.mjs:205; TEST-7364 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "intake-doc-submit.mjs:166-169, 222 (fallback only on host refusal); TEST-7365 PASS" }
      - { ac: Spec-AC-07, call: compliant, citation: "intake-doc-submit.mjs:214-218; TEST-7366 PASS" }
      - { ac: Spec-AC-08, call: compliant, citation: "intake-doc-submit.mjs:249, 261-264; TEST-7367 PASS" }
      - { ac: Spec-AC-09, call: compliant, citation: "project-config.mjs:178-188, 275-284, 341-351, 436-445; intake-doc-submit.mjs:247-248; TEST-7368 PASS" }
      - { ac: Spec-AC-10, call: compliant, citation: "docs/product/intake-documentation-pr.md, docs/product/consumer-config.md, SKILL_INTAKE.prompt.md:74-80, CHANGELOG.md heading; TEST-7369 PASS" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/intake-doc-submit.mjs, line: 428,
          issue: "The pending marker is written only after deliver() returns, so a helper killed during the wait (up to merge_wait_minutes, default 30) leaves no marker for this run; SKILL_INTAKE STEP 2.65 does not tell the agent the call can block that long.",
          failure_scenario: "aai-live runs the helper with a 10-minute execFile timeout (live-project-submit.mjs:10) or an agent runs it under a 2-minute Bash default; checks take 12 minutes; SIGTERM ends the helper inside Atomics.wait; no INTAKE MERGE line, no exit 4 and no pending marker. The PR stays open and unmerged, and only the remote-branch or --prs scan of intake-stranded still shows it." }
      - { rank: NON-BLOCKING, file: .aai/scripts/intake-doc-submit.mjs, line: 208,
          issue: "'Branch protection still decides' rests on gh's client-side mergeStateStatus == BLOCKED check. gh --admin only skips that check; the GraphQL merge called with an admin token is not refused by GitHub when protection does not apply to admins. The helper does not read mergeStateStatus.",
          failure_scenario: "An owner-admin token in a repo without 'include administrators'. A fast status context passes, the required CI check has not registered yet (or mergeStateStatus is still UNKNOWN), so the helper's own wait ends (no pending, passed >= 1). gh does not see BLOCKED and runs the mutation, and GitHub merges for the admin before the required check runs. (Read from the gh merge implementation, not reproduced here.)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/intake-doc-submit.mjs, line: 195,
          issue: "A single failed or timed-out checks poll (network blip, rate limit, 60 s gh timeout) ends the whole wait with exit 4, with no retry.",
          failure_scenario: "A 30-minute wait makes about 120 polls. One transient `gh pr view` failure gives exit 4 'PR checks unavailable: command failed', and the intake waits for a human although its checks would pass. This fails safe: no merge and the marker is kept." }
      - { rank: NON-BLOCKING, file: .aai/scripts/intake-doc-submit.mjs, line: 197,
          issue: "Untested branches of waitAndMerge: the settle window for a PR with no checks, a non-list rollup, a PR MERGED by a human during the wait, a CLOSED PR and a moved head. No case sets an empty CHECKS_SEQ on the fallback path.",
          failure_scenario: "A regression that sets `settle` to 0 (a PR with no registered checks merges on the first poll), or one that drops the headRefOid check, passes all 20 cases of test-aai-intake-doc-pr.sh." }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-submit.mjs, line: 45,
          issue: "This line is unchanged and out of scope (D6), but now misleads: on a fallback exit 4, aai-live shows the first `INTAKE AUTO-MERGE unavailable` line (the auto-merge refusal), not the `INTAKE MERGE unavailable` reason that actually stopped the merge.",
          failure_scenario: "Auto-merge is refused, then the lint check fails. aai-live shows 'Auto-merge not enabled: host refused auto-merge: ...' and never shows 'checks failed: lint'." }
  cannot_verify:
    - { claim: "Real GitHub shapes of statusCheckRollup (__typename, status, conclusion, state) and reviewDecision as returned by the installed gh version", closes_with: "the first real submission in a repo with auto-merge off (spec residual risk 1)" }
    - { claim: "A plain `gh pr merge --squash --match-head-commit` on a protected main never bypasses protection for an admin token", closes_with: "a live probe against a protected test repo with an admin token, or adding a mergeStateStatus gate (finding NB-2)" }
    - { claim: "Merge-queue repositories: a plain gh pr merge that exits 0 may only enqueue the PR, yet the helper prints INTAKE MERGED and clears the marker", closes_with: "a live probe on a repository that uses a merge queue" }
    - { claim: "The mutation records for TEST-7360..7369 and the mutation gate PASS (local-only evidence)", closes_with: "node .aai/scripts/mutation-gate.mjs --spec docs/specs/SPEC-0379-spec-intake-merge-fallback.md (rerun by Validation; not rerun here)" }
    - { claim: "The full sweep and no regressions outside test-aai-intake-doc-pr.sh (for example consumers of project-config.mjs that enumerate sections)", closes_with: "the full sweep cited by VALIDATION-20261213T152058Z (not rerun here, per the dispatch)" }
  overall: pass
```

security_relevant: true

## Scope and spec

- Scope: `git diff origin/main...HEAD`, worktree `/Users/ales/Projects/aai-worktrees/intake-merge-fallback`, branch `change/intake-merge-fallback`, HEAD `ce2f1bb7`, base `f5242b5d`. STATE `worktree.user_decision: worktree`.
- Spec: `docs/specs/SPEC-0379-spec-intake-merge-fallback.md` (frozen). Intake: `docs/issues/CHANGE-0303-intake-merge-fallback.md` with the owner-confirmed Will do / Won't do block.
- Files outside the review path list in the diff: `docs/INDEX.md`, `docs/ai/EVENTS.jsonl`, `docs/ai/roadmap.yaml` and the intake itself. These are generated index and ceremony companions, not behaviour. Nothing goes beyond the Will do list. `.aai/INTAKE_COMMON.md` has no exit-4 or auto-merge wording and stays untouched, as D4 allows. `.aai/AGENTS.md:50` still says "merges by host auto-merge"; the spec discloses this as a residual risk.
- Dispatch note (anti-gaming): the dispatch named focus areas and said refactors should not be ranked blocking. That pre-rates one class of finding; it is recorded here. The full scope was reviewed regardless.

## Evidence run

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh`: exit 0, `# pass 20 # fail 0`, PASS for TEST-7332 and TEST-7360..7369. The runner appended its usual lines to `docs/ai/EVENTS.jsonl` and `docs/ai/tests/test-runs.jsonl` (append-only, uncommitted).

## Checks that came back clean

- `--admin` and `--auto` never reach the fallback merge. `prMerge` builds argv as `pr merge <n> --repo <t> --squash --match-head-commit <head>` (platform-adapter.mjs:319). TEST-7361 and TEST-7363 assert that `--admin` is absent.
- D2 guard: `fallback: true` is set only on the line after a successful file-list check and a non-zero `prAutoMerge` (intake-doc-submit.mjs:166-169). These cases return without `fallback`: Azure or no adapter method, an unreadable file list, and a scope refusal. TEST-7365 kills the mutation.
- Wait termination: `capMs > 0` is guaranteed by the parser (0 < n <= 1440). The interval is at least 50 ms, and every loop pass returns, breaks or sleeps, so the loop ends by `capMs` at the latest. Each gh call has the adapter's 60 s timeout. The longest run is the configured 24 h cap.
- Odd gh output: a null view or a missing state returns 'the PR is undefined'. A missing headRefOid ends as 'head moved'. A non-list rollup counts as no checks and is covered by the settle window. A check run COMPLETED with a null, CANCELLED or TIMED_OUT conclusion counts as a failure. All of these fail safe (no merge).
- Config: invalid, unknown, repeated and non-section forms are errors. `intakeSettings` returns an error and never a default; the helper refuses with exit 3 and the marker, before any host or network call (TEST-7368). `--recover` skips the settings and returns before `deliver()` (line 324-328), so `settings === null` is never dereferenced.
- SPEC-0377/0344 contracts: still one `clearPending` and one `markPending` plus exit code 4 after `INTAKE PR` (lines 422-429). `--local` keeps the reason `local only (--local)`. The exit 3 refusal path is unchanged. aai-live still finds `INTAKE PR` and exit 4.

## Findings (all NON-BLOCKING) and recommended dispositions

1. NB-1, marker written only after the wait (intake-doc-submit.mjs:428, SKILL_INTAKE.prompt.md:74-80). P2. Recommended: remediate in tree. Write the pending marker with a reason such as `waiting for checks of PR #n` before `waitAndMerge`, so a merge clears it and a kill leaves it. Add one SKILL_INTAKE clause saying the call can block for up to `merge_wait_minutes`. This stays within Will do #1 ("keeps the pending marker"). If deferred: `suggested: fu-intake-marker-before-merge-wait`.
2. NB-2, admin-token bypass rests on gh's client check (intake-doc-submit.mjs:208). P2. Recommended: promote to a follow-up ref. A `mergeStateStatus` gate changes the D1 poll fields, which is a spec amendment, so it needs an owner decision. `suggested: fu-intake-merge-state-status-gate`.
3. NB-3, one transient poll failure ends the wait (intake-doc-submit.mjs:195). P3. Recommended: accepted residual. Proposed `accepted residual:` line: "a transient checks-poll failure ends the wait with exit 4 and the marker; fail-safe, no merge, no false record".
4. NB-4, untested settle, merged, closed and head-moved branches (intake-doc-submit.mjs:196-204). P3. Recommended: remediate in tree. Add one case with `CHECKS_SEQ=[[]]` and a small cap, asserting at least 2 polls before the plain merge, and one case with `PR_STATE=MERGED` on the checks poll. Else `suggested: fu-intake-wait-edge-cases-tests`.
5. NB-5, aai-live shows the auto-merge refusal instead of the stop reason (live-project-submit.mjs:45). P3. Out of scope per D6. Recommended: promote to the planned aai-live follow-up ride (`suggested: fu-live-intake-merge-reason`), together with the 10-minute timeout residual the spec already names.

INFO (no gate): a mistyped header such as `Intake:` or ` intake:` is a generic file error, and the intake settings then fall back to auto. This matches the spec ("unrelated" error) but is worth a doc line some day.

## Next steps

Code review passes (both verdicts pass). Before closeout, the orchestrator records a disposition for each of NB-1..NB-5 (H6). NB-1 and NB-4 are cheap in-tree fixes within the owner's Will do. Taking them reopens one TDD round and needs a validation recheck.
