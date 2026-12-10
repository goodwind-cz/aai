# Code review: pr-sweep-blob-maxbuffer (ceremony L1, single dual-verdict pass)

Copy to: `docs/ai/reviews/review-pr-sweep-blob-maxbuffer-20261210T102626Z.md`

```yaml
review:
  scope: "git diff origin/main...HEAD (HEAD 31445edd) in /Users/ales/Projects/aai-worktrees/pr-sweep-blob-maxbuffer"
  spec: docs/specs/SPEC-0363-spec-pr-sweep-blob-maxbuffer.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: non-compliant,
          citation: ".aai/scripts/lib/pr-sweep.mjs:188 + TEST-6580(c); the forced-overflow clause returns true in 23 of 500 runs" }
      - { ac: Spec-AC-02, call: non-compliant,
          citation: ".aai/scripts/merge-policy.mjs:861 + TEST-6581; a forced overflow returns null in 36 of 500 runs; a full suite run here FAILED TEST-6581 with forced=null" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "tests/skills/suite-map.yaml:1078, pr-sweep.mjs:186/224, merge-policy.mjs:860/1495, CHANGELOG.md:33, TEST-6582 green; see NB-1 for the rollup regex" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/lib/pr-sweep.mjs, line: 188,
          issue: "The ENOBUFS classification tests only err.status. Node sets status=0 (signal null) when git has exited before the overflow kill lands, so a read that overflowed still falls through to the 'path absent' branch and returns null. Same defect at merge-policy.mjs:861.",
          failure_scenario: "The record-side ledger is just over the buffer and the current side is a rewrite under it (TEST-6580(c) shape). readGitBlob(record) gets ENOBUFS with status 0, cat-file succeeds, before='' and after.startsWith('') is true, so isStaleHeadSafeDelta ALLOWS a rewrite. Reproduced: 23/500 true (pr-sweep) and 36/500 null (readAtBase) on node v22.23.1. A full run of test-aai-merge-policy.sh in a throwaway worktree at 31445edd failed TEST-6581 (forced=null). backed-by: that suite run and the 500-iteration probe; the fix `if (err?.code || typeof err?.status !== 'number') throw err;` brought both to 500/500 fail-closed." }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-merge-policy.sh, line: 5536,
          issue: "The heading regex accepts [unreleased] or [vYYYY.MM.DD] only. It does not accept the same-day suffix form [vYYYY.MM.DD.N] that this repo already uses (v2026.07.28.1, v2026.08.03.2, v2026.08.13.2).",
          failure_scenario: "v2026.12.10 is already tagged today. If this fix ships in a second release today, the rollup writes '## [v2026.12.10.1] — fix: ...' and TEST-6582 goes red on main. Fix: '\\[v?[0-9]{4}\\.[0-9]{2}\\.[0-9]{2}(\\.[0-9]+)?\\]'." }
  cannot_verify:
    - { claim: "Whole-suite and full-sweep green at 31445edd",
        closes_with: "The ride's own full sweep, currently running. My run of test-aai-merge-policy.sh was red on the BLOCKING flake (TEST-6581)" }
    - { claim: "Behaviour on Linux CI and Windows (the ENOBUFS status=0 race rate depends on the platform and its scheduler)",
        closes_with: "CI run on the PR head after remediation; repeat TEST-6580/6581 in a loop (e.g. 50x) locally" }
    - { claim: "Live intake reproduction (live-after.log: readAtBase 2574171 bytes, stale-safe true)",
        closes_with: "Re-run against the live repository; I did not touch /Users/ales/Projects/aai by constraint" }
    - { claim: "A blob over 256 MiB fails closed",
        closes_with: "Holds only after the BLOCKING fix; no test at real size (it is covered by the forced-buffer seam)" }
  overall: fail
```

security_relevant: true

## Scope and preflight

- Scope: `git diff origin/main...HEAD` at HEAD `31445edd` (2 commits: `e4a166cb` intake + spec, `31445edd` fix). Files: `.aai/scripts/lib/pr-sweep.mjs`, `.aai/scripts/merge-policy.mjs`, `tests/skills/test-aai-merge-policy.sh`, `tests/skills/suite-map.yaml`, `CHANGELOG.md`, the intake, the spec, plus ledger and INDEX telemetry (`docs/ai/EVENTS.jsonl`, `docs/ai/decisions.jsonl`, `docs/INDEX.md`).
- Spec: `docs/specs/SPEC-0363-spec-pr-sweep-blob-maxbuffer.md` (frozen, with a disclosed post-freeze amendment `fu-amend-spec-pr-sweep-blob-maxbuffer`, P2, owner sign-off owed).
- Read-only on the ride worktree. Tests and probes ran in a throwaway detached worktree and a scratch repo under the reviewer scratch dir, and the worktree has been removed. Note: `git status` in the ride worktree showed ` M docs/ai/EVENTS.jsonl` at the end of this review. The reviewer did not write it; it comes from the sweep running in that tree.
- Dispatch note: the dispatch asked six focus questions. They framed areas to look at but did not pre-rate severity or exclude scope. The full scope was reviewed anyway.

## Spec-AC walk

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | non-compliant | Clauses (a) and (b) are compliant (pr-sweep.mjs:186,224 carry `maxBuffer`; TEST-6580(a)(b) green). The clause "with `{ maxBuffer: 1024 }` ... SHALL return false" is not met reliably: pr-sweep.mjs:188 lets an ENOBUFS with `status === 0` through to the absent-path branch. Probe on the TEST-6580(c) shape: `{ false: 477, true: 23 }`. |
| Spec-AC-02 | non-compliant | The full content, absent path and `base_unavailable` clauses are compliant (merge-policy.mjs:860,862-870; TEST-6581). The clause "with `{ maxBuffer: 1024 }` over a 4 KiB file it SHALL throw" is not met reliably: probe `{ threw: 464, null: 36 }`, and a suite run failed with `FAIL TEST-6581: readAtBase answered: big=1200000 forced=null absent=null bad=base_unavailable`. |
| Spec-AC-03 | compliant | suite-map.yaml:1078 lists `.aai/scripts/lib/pr-sweep.mjs`; all four `show`/`diff` reads carry `maxBuffer` (TEST-6582 counts `4 0`); CHANGELOG.md:33 has the heading once. Also see NB-1: the rolled form with a same-day suffix is not accepted. |

TEST evidence: the red logs `docs/ai/tdd/pr-sweep-blob-maxbuffer/red-6580..6582.log` do show each test failing on the pre-change tree: 6580 (a)(b)(d), 6581 `big=null forced=4096 ... bad=returned`, and 6582 (all three checks). The green logs and the three mutation records (RED, `selector_honoured: yes`) are present. The green logs are single runs, so they cannot show the roughly 5 to 7 percent flake per forced-overflow case.

Deviations from the frozen spec: D2 says the rule is "fails without a numeric exit status (`err.status` is not a number: `ENOBUFS`...)". That premise is factually incomplete, because ENOBUFS can carry `status: 0`. The implementation follows the spec text faithfully, so the defect sits in the spec's D2 as much as in the code. The remediation must amend D2 (to classify by `err.code`, or by `status` being non-numeric or 0), and that amendment needs disclosure under the additive-with-disclosure convention.

## Findings

### B-1 (BLOCKING): a buffer overflow can still read as an absent path, which fails open in the stale-head check
- Files: `.aai/scripts/lib/pr-sweep.mjs:188`, `.aai/scripts/merge-policy.mjs:861`
- Mechanism, probed on node v22.23.1:

  | failure | `code` | `status` | `signal` |
  |---|---|---|---|
  | path missing / bad ref (git exit) | undefined | 128 | null |
  | git not found | ENOENT | null | null |
  | timeout | ETIMEDOUT | null | SIGTERM |
  | ENOBUFS, git still writing | ENOBUFS | null | SIGTERM |
  | ENOBUFS, git already exited | ENOBUFS | **0** | null |

  The last row occurred in 20/300 and 30/300 runs on a 4 KiB blob. `typeof err?.status !== 'number'` is false for it, so the code falls through. On the pr-sweep side, `git cat-file -e` succeeds and the function returns null; on the merge-policy side the stderr is empty, the regex misses, cat-file succeeds, and the function returns null.
- Failure scenario (gate impact): a ledger whose record-side blob is over the buffer is rewritten to a size under it. The record side reads as `''` and `after.startsWith('')` is true, so the result is ALLOW. This is the exact latent fail-open the intake names, and it is still reachable. In production it needs a blob just over 256 MiB, where git's last write fits in the pipe before the kill. That is unlikely today but not impossible, and the spec's stated property ("never classified as path absent") is false. In the suite, the forced-overflow cases flake: TEST-6580(c) and TEST-6581 together fail roughly 10 percent of runs, and it showed up on my first run.
- Merge-policy impact: on `--check`, a null read gives `no_policy` (exit 4) for the policy, or `policy_invalid` for decisions. Both are denies and not an ALLOW, so the impact there is a wrong reason plus test flake.
- Fix, verified 500/500 fail-closed on both shapes in a scratch copy: `if (err?.code || typeof err?.status !== 'number') throw err;` at both sites. A non-zero git exit carries no `code`; every spawn-level failure does. Update both header comments and spec D2, and consider a loop of around 20 iterations around the forced-overflow assertions so the race is exercised deterministically.
- Disposition: (a) remediate in tree. It is not a follow-up, because it fails an AC.

### NB-1 (NON-BLOCKING, P2): TEST-6582 does not survive a same-day second release
- File: `tests/skills/test-aai-merge-policy.sh:5536`, the `grep -cE` heading regex.
- Failure scenario: `v2026.12.10` is already tagged today, and this repo uses `vYYYY.MM.DD.N` for same-day releases. A rollup to `## [v2026.12.10.1] — fix: ...` makes the count 0, so the test goes red on main after the release.
- Recommended disposition: (a) remediate in tree in the same round as B-1, by adding `(\.[0-9]+)?` inside the bracket.

### INFO (not gating)
- `.aai/scripts/lane-gate.mjs:235`: `git diff --name-only --no-renames` runs with the default buffer. It returns a name list, not a ledger. It would only overflow at around 20k changed paths, and its catch returns null, which skips the selection and surface evaluation. That direction needs no change in this scope. `lane-gate.mjs` reads EVENTS through `readFileSync`, which has no buffer limit. `hook-gate.mjs` spawns only gates with tiny stdout. No other growing-ledger git read exists in the merge gates or their imports (`lane-gate.mjs`, `lib/pr-sweep.mjs`, `merge-policy.mjs` with `lib/cli-pipe-guard.mjs` and `lib/roadmap-model.mjs`). The out-of-scope readers in `metrics-flush.mjs` and `reconcile-telemetry.mjs` are correctly filed as `fu-ledger-show-default-maxbuffer` (P3).
- `getChangedFiles` (merge-policy.mjs:1493) has no special error classification and needs none: any throw already denies with `base_unavailable` (merge-policy.mjs:1573-1575).

## Answers to the dispatch focus questions
1. Can a failed read become an ALLOW? Before this change, yes. In `isStaleHeadSafeDelta`, an ENOBUFS read on the record side was classified as absent, which turned a shrinking rewrite into an append. After this change, still yes, through the ENOBUFS `status: 0` race (B-1). In `merge-policy --check`, no, either before or after: a null read leads to `no_policy` or `policy_invalid`, never to `allowed`, and `validatePolicy` resolves a decision for every lane.
2. Is `typeof err?.status !== 'number'` right? It is right for ENOENT, timeout and signal (status null) and for a non-zero exit (numeric, no `code`). It is wrong for ENOBUFS when git exited first (status 0). Classify by `err.code`.
3. Does the cat-file check change an existing verdict? No. In a throwaway worktree at 31445edd, `test-aai-merge-policy.sh` passed every case except the B-1 flake. `test-aai-hook-gate.sh`, `test-aai-lightweight-lane.sh`, `test-aai-hooks-overlay.sh` and `test-aai-merge-cleanup.sh` all exited 0. The only behaviour change is that an unknown full 40-hex base oid now denies as `base_unavailable` instead of reporting `no_policy`, which is stricter and correct. Neither the fix nor the B-1 remediation needs `hook-gate.mjs` or `claude-hook-gate.sh`.
4. Other git reads of growing ledgers on the default buffer: none in the merge gates (see INFO).
5. Do the tests fail before the change? Yes, per the red logs. Does the changelog assertion survive a rollup? It survives a plain dated rollup but not a same-day `.N` suffix (NB-1).
6. Ceremony: L1 holds on the surface rules. No `protected_paths_l3` path is touched, the change spans two modules, and the delta is small. But the scope is `security_relevant: true`: it is a fail-closed merge-gate predicate, and B-1 is a fail-open that the implementation, the mutation records and the green logs all missed. My recommendation is to keep L1 and not reclassify upward, provided the remediation round gets a fresh review (RECHECK_DELTA applies because security_relevant is true) and CI is green on the remediated head.

## Warning dispositions (H6)
- B-1: (a) remediate in tree, including the spec D2 amendment with disclosure.
- NB-1: (a) remediate in tree in the same round.

## Next steps
1. Apply the `err?.code ||` classification at pr-sweep.mjs:188 and merge-policy.mjs:861, and update both comments.
2. Amend spec D2 (premise about ENOBUFS status) under additive-with-disclosure.
3. Harden TEST-6580(c)/(d) and the TEST-6581 forced case by looping them (around 20 iterations) so they fail deterministically on the current code. Record a new RED log against 31445edd and a GREEN log after the fix.
4. Widen the TEST-6582 heading regex to accept `.N`.
5. Re-review the remediation delta.

state_update_commands:
```bash
node .aai/scripts/state.mjs set-code-review \
  --required true --status fail \
  --scope "origin/main...31445edd: .aai/scripts/lib/pr-sweep.mjs .aai/scripts/merge-policy.mjs tests/skills/test-aai-merge-policy.sh tests/skills/suite-map.yaml CHANGELOG.md docs/issues/ISSUE-0150-pr-sweep-blob-maxbuffer.md docs/specs/SPEC-0363-spec-pr-sweep-blob-maxbuffer.md" \
  --base-ref origin/main \
  --report docs/ai/reviews/review-pr-sweep-blob-maxbuffer-20261210T102626Z.md \
  --notes "FAIL. B-1 BLOCKING: ENOBUFS can carry status 0 (git exited before the kill), so typeof err.status check at pr-sweep.mjs:188 / merge-policy.mjs:861 still reads an overflow as path absent; stale-head ALLOWs a shrink rewrite 23/500, readAtBase forced overflow null 36/500, suite run failed TEST-6581. Fix: if (err?.code || typeof err?.status !== 'number') throw err + spec D2 amendment; disposition (a) remediate. NB-1 P2: TEST-6582 heading regex rejects same-day [vYYYY.MM.DD.N]; disposition (a) remediate. security_relevant true; L1 kept, re-review the delta."
```
