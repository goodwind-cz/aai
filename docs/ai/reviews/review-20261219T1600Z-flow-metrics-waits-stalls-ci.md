# Code Review: flow-metrics-waits-stalls-ci (round 1)

```yaml
review:
  scope: "flow-metrics-proof2 8d02fa635edd20832a567b4ab978d7f15a9425c6..d1c736f423d89b002000b27c896cdc99bf41bbdb (27 paths; byte-equal to the uncommitted candidate in the ride checkout except docs/ai/EVENTS.jsonl, an append-only ledger)"
  spec: docs/specs/SPEC-0392-spec-flow-metrics-waits-stalls-ci.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/state.mjs:1271-1277 (transition read before edit), :1907-1917 (append after writeState, NOTE without focus, WARNING on failure); TEST-8500 tests/skills/test-aai-state.sh test_8500_hitl_events" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/live-project-routes.mjs:59-66 (wrote flag), :137-141 (event only when written); .aai/scripts/lib/flow-metrics.mjs:82-102 pairUp; .aai/scripts/metrics-flush.mjs:1032; TEST-8501 (live-serve via live-project-control.test.mjs), TEST-8502 test-aai-metrics.sh" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/live-project-runs.mjs:602-603 (ride_stalled), :683-689 (cancel -> closed), :702 (resume -> resumed); TEST-8503" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/lib/flow-metrics.mjs:119 (stall pairing); TEST-8504 test-aai-metrics.sh (9000 s, 2 stalls, other ref ignored)" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/ci-metrics.mjs:79-86 wallSeconds, :88-108 rerunJobs (contract line :99), :120 exit-3 refusal, :163-166 idempotency; TEST-8505 test-aai-metrics.sh (stub gh)" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/generate-factory-report.mjs flowModel (contract line inWindow), --ci-window-days parse, renderFlowSection; TEST-8506 test-aai-factory-report.sh" }
      - { ac: Spec-AC-07, call: compliant, citation: "ci-metrics.mjs:31 UNKNOWN, :111-143 degrade, :175 NOTE; flow-metrics.mjs:101,110-112; generate-factory-report.mjs median() filters non-numbers; TEST-8507 (flush arm test_8507_flow_unknown, CLI/report arm test_8507_unknown_never_guessed)" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to the spec's Surface list: code paths to Will do 1-4, PROFILES.yaml governance pin, the eight test files, product doc/USER_GUIDE/CHANGELOG, and docs/INDEX.md, docs/ai/{EVENTS,decisions}.jsonl, docs/ai/overview{.html,-data.json}, docs/ai/roadmap.yaml, the spec itself to the ride-records row (generated pages and ledgers)" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/generate-factory-report.mjs, line: 217,
          issue: "flow.stalls.rides_with_stall counts a ride whose stalls is the string unknown as a ride WITH a stall (`r.flow.stalls !== 0` on the non-number branch)",
          failure_scenario: "a ride flushed without an EVENTS source (every --recover-archives line, by the D4 amendment) carries stalls 'unknown'; the report then writes rides_with_stall 1 next to stalls 0 (reproduced on a two-ride scratch ledger: {rides_with_stall:1, stalls:0, rides_unknown:1}). The unknown is counted as a positive, which D6/Spec-AC-07 forbid for 0 and by the same logic for 1." }
      - { rank: NON-BLOCKING, file: .aai/scripts/ci-metrics.mjs, line: 125,
          issue: "ci_reruns and rerun_jobs take every workflow run whose head_branch equals the PR's headRefName, so runs that belong to another PR or to the base repository's own branch of the same name are counted",
          failure_scenario: "a fork PR whose head branch is `main` (common for outside contributors in downstream repos): runs?branch=main returns the base repository's push runs on main too; every one of them with run_attempt > 1 adds to ci_reruns and is walked for rerun_jobs. Likewise a branch name reused by a second PR. ci_wall_seconds is unaffected (filtered on head_sha). The behaviour follows spec D5's literal filter, so it is a design-level gap, not a deviation." }
      - { rank: NON-BLOCKING, file: .aai/scripts/ci-metrics.mjs, line: 9,
          issue: "the claim 'no ref_id, no date_utc, so no reader takes it for a ride summary' is not true for metrics-report.mjs, which lists every folded ledger line in its Per Work Item table",
          failure_scenario: "after one /aai-merge, `node .aai/scripts/metrics-report.mjs` prints an extra `| n/a | n/a | 0 | 0 | n/a ...` row per pr_ci record (reproduced on a scratch ledger). Pre-existing class: the real ledger already shows 8 such rows from worktree_create records; this scope adds one per merged PR." }
  cannot_verify:
    - { claim: "the rerun rule (a job not rerun in attempt k keeps attempt k-1's started_at; skipped jobs listed) matches the live GitHub Actions API for every rerun mode (rerun all, rerun failed, rerun single job)", closes_with: "one recorded live response pair per rerun mode, or the first real /aai-merge pr_ci record compared against the Actions UI" }
    - { claim: "`gh pr checks --required --json` exit codes (0/1/8) and the 'no required checks reported' stderr text hold across gh versions in use downstream; `gh api --paginate --slurp` exists in the installed gh (added in gh 2.48)", closes_with: "a run against the oldest supported gh; an older gh degrades to an all-unknown record with a NOTE, which is safe but silent about the cause beyond the NOTE" }
    - { claim: "the SKILL_MERGE step is actually executed by agents after merge-cleanup apply (prompt text, no test drives /aai-merge end to end)", closes_with: "the first real merge after this ships producing a pr_ci line in the origin checkout's METRICS.jsonl" }
    - { claim: "the stall and HITL events written in a ride worktree reach the ledger the flush reads (the worktree EVENTS file travels with the PR; flushes from the main checkout read main's EVENTS)", closes_with: "one real AAI Live ship ride through stall -> resume -> PR -> merge -> flush with a non-zero flow.stalled_seconds" }
  overall: pass
```

security_relevant: false

## Scope and spec

- Diff: `git -C /Users/ales/Projects/aai-worktrees/flow-metrics-proof2 diff 8d02fa63..d1c736f4` (27 paths, +1189/-26). Preflight: ride checkout on `change/flow-metrics-waits-stalls-ci`, HEAD = 8d02fa63, `worktree.user_decision: worktree`; every changed path of the proof range was compared byte-for-byte with the ride checkout: all equal except `docs/ai/EVENTS.jsonl` (append-only, grows during the ride).
- Spec: frozen `SPEC-0392-spec-flow-metrics-waits-stalls-ci.md` (ceremony 3) with four post-freeze amendments (`spec-amend.mjs list`): one contract amendment (D4 `flow` last key; no EVENTS source -> all `unknown`), unsigned and tracked by `fu-amend-flow-metrics-waits-stalls-ci` (owner sign-off owed), and three measurement amendments (test file locations, mutation targets). The code matches the amended text.
- Intake Confirmed Scope (CHANGE-0292): Will do 1-4, Won't do (no CHANGE-0291 fields, no CI selection change) respected: `ci-select.mjs`, `select-suites.mjs`, `.github/workflows/*`, `watch-ci.mjs`, `merge-cleanup.mjs`, `lib/github-checks.mjs` are untouched.
- Dispatch: no coaching (no expected findings, severity or exclusions named).

## Deviations from the frozen spec (listed even where reasonable)

1. Implementation-plan text says `readFlowEvents` gives `[]` for an absent or unreadable file; the code returns `null` (-> all four values `unknown`). This is the D4 amendment, recorded and tracked; consistent with the code and the TEST-006 golden.
2. D4's "a close that precedes its opening has an unknown duration": after the timestamp sort a close that precedes the opening is an orphan close (ignored) and the opening then stays open (unknown) unless a later close pairs it. Same outcome in the observable cases; the negative-seconds branch in `pairUp` is unreachable. No action.
3. The STATE `code_review.scope` lists `tests/skills/test-aai-ci-metrics.sh`, which no longer exists (moved into `test-aai-metrics.sh` by the 15:20:11Z measurement amendment). The returned set-code-review command carries the corrected path list.

## Test evidence

- TEST-8500..8507 exist, are registered in their suites' `main()` (state, metrics, live-serve, factory-report), and have RED and GREEN logs under `docs/ai/tdd/flow-metrics-waits-stalls-ci/`.
- Validation round 2 (`docs/ai/reports/VALIDATION-20261219T1553Z-flow-metrics-waits-stalls-ci.md`): mutation replay 8/8 still redden; full sweep of the proof at d1c736f4 154 pass / 2 skip / 0 fail; `aai-state` was one of the two skips in the proof (no STATE.yaml) but passed in the ride checkout between rounds (`between-round-suites2.txt`: `aai-state rc=0`).
- My own probes (scratch only): `flowOf` edge cases (two raises with one answer -> `unknown`, count 2; out-of-order lines sorted by ts; `[]` -> zeros; `null` -> all `unknown`); `Object.hasOwn` and `Number.isSafeInteger` exist on the installed Node (LEARNED runtime-API probe); the factory report and metrics-report repros cited in findings 1 and 3.

## Findings and recommended dispositions (H6)

- NB-1 (P3) `generate-factory-report.mjs:217` rides_with_stall counts `unknown` as a stall. Recommended: **remediate-in-tree** (one expression: `isNum(r.flow.stalls) && r.flow.stalls > 0`, plus one assertion in TEST-8506 with an all-unknown ride), or, if the orchestrator prefers not to reopen the round, promote to a follow-up `fu-report-unknown-stall-counted` (P3). It is not rendered on the page, only in `factory-report-data.json`, which is regenerated on every run.
- NB-2 (P3) `ci-metrics.mjs:125` branch-name-only run filter over-counts reruns for fork PRs from `main` and reused branch names. Recommended: **promote to follow-up** `fu-ci-metrics-runs-by-pr-not-branch` (P3): filter runs on `pull_requests[].number` or `head_repository.full_name` plus head_branch; needs a spec line, since D5 states the branch filter.
- NB-3 (P3) `ci-metrics.mjs:9` comment and spec D5 claim no reader takes a `pr_ci` line for a ride; `metrics-report.mjs` shows it as an `n/a` work-item row (pre-existing class, `worktree_create` already does it). Recommended: **promote to follow-up** `fu-metrics-report-skips-typed-records` (P3): `metrics-report.mjs` Per Work Item table should use `isMetricsFlushRecord`, which fixes both record types.

INFO (no gate): `executeWorkflow` writes `ride_stalled` without checking that its final `own(...)` update changed a row. I found no reachable interleaving (the abort path throws out of `agentTurn` before the write, and everything between the await and the write is synchronous), so this is not a finding.

## Next steps

1. Orchestrator records the three dispositions (decide in-tree vs follow-up for NB-1; file NB-2 and NB-3 through `follow-ups.mjs add`).
2. Owner sign-off on the D4 contract amendment is still owed (`fu-amend-flow-metrics-waits-stalls-ci`).
3. Stage this report with the scope's commit.
