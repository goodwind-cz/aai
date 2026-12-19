# Code Review: intake-numbering-slow-many-branches (L3, dual verdict)

```yaml
review:
  scope: "git diff origin/main...HEAD (merge base 6d073fff, HEAD 7c398a7d), branch fix/intake-numbering-slow-many-branches"
  spec: docs/specs/SPEC-DRAFT-spec-intake-numbering-slow-many-branches.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/allocate-doc-number.mjs:406-505; TEST-401 PASS (re-run by reviewer, 4 cat-file batches, 0 per-branch ls-tree); reviewer parity probe on this repo's 30 origin refs: batch 916 names == ls-tree 916 names" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "allocate-doc-number.mjs:424-434 (null -> per-ref ls-tree), 452/466-467 (any cat-file or parse failure returns null); TEST-402 PASS (re-run)" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "allocate-doc-number.mjs:817, 826, 1360-1362; TEST-403 and TEST-404 PASS (re-run)" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "allocate-doc-number.mjs:1162, 1458-1461; intake-doc-submit.mjs:295; submit's generator list equals regenerateIndex + SPEC_PAGE_GENERATORS; TEST-405 PASS (re-run)" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "validation r5-02 and r5-04 (suites rc 0, full sweep 154 pass 0 fail); not re-run by the reviewer" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "tests/skills/test-aai-pre-commit-checks.sh:1000, 1113-1133; validation r5-02 (82 PASS, one NOT APPLICABLE line); not re-run by the reviewer" }
      - { ac: Spec-AC-07, call: non-compliant,
          citation: ".aai/scripts/aai-run-tests.sh:1110; under dash as /bin/sh (the Linux CI shell) the watchdog's sleep is never signalled and outlives the wrapper; repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/repro-watchdog-dash-orphan.sh (B1)" }
      - { ac: confirmed-scope, call: compliant,
          citation: "15 changed paths: allocator + submit -> Will do 1-3; reservation suite, CHANGELOG, USER_GUIDE -> item 4; pre-commit-checks suite -> scope extension 1; aai-run-tests.sh + its suite -> scope extension 2; spec, intake, docs/INDEX.md, docs/ai ledgers, docs/product page -> ride records row. No unmapped path." }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/aai-run-tests.sh, line: 1110,
          issue: "B1: the watchdog TERM trap stops its sleep with kill $(jobs -p); in dash $(jobs -p) inside the subshell trap is empty, so kill gets no operand and the sleep is never signalled. The change's own claim (comment at 1102-1103, Spec-AC-07 'SHALL leave no watchdog sleep running after it returns', TEST-4170 pass line) holds only on bash.",
          failure_scenario: "Linux (sh = dash), or sh/dash invocation anywhere: a wrapped command ends while the watchdog is inside sleep 1. The wrapper TERMs the watchdog, the trap runs exit 0, the sleep is re-parented to init and finishes after the wrapper has returned, still holding the wrapper's stdout/stderr. Repro: 2 of 2 dash runs 'TERMed=0, finished AFTER the wrapper returned=1', 2 of 2 bash-sh runs 'TERMed=1, after=0'; a pgrep loop caught the sleep at return in 1 of 3 dash runs. TEST-4170's no-surviving-sleep assertion is therefore timing-dependent on Linux CI." }
      - { rank: NON-BLOCKING, file: .aai/scripts/aai-run-tests.sh, line: 1139,
          issue: "N1: the handshake bound is an iteration count (5000 spins), measured at 0.06 s (dash) and 0.08 s (bash sh) on this host, not a time bound.",
          failure_scenario: "A loaded host (sweeps in parallel, load far above core count) where the forked watchdog subshell needs more than ~60 ms to reach its trap line: the spin ends, TERM lands before the trap is replaced, and bash 3.2 prints the run_pending_traps / resending 15 warning again; TEST-007(e) and TEST-4170 flake under load." }
      - { rank: NON-BLOCKING, file: .aai/scripts/aai-run-tests.sh, line: 1020,
          issue: "N2 (= validation NB-1): the INT/TERM traps do not remove $WATCHDOG_READY.",
          failure_scenario: "Ctrl-C or TERM of a sweep leaves a 0-byte tmp.<id>.ready in the caller's TMPDIR on every interrupted run; origin/main leaves none." }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-run-tests.sh, line: 1504,
          issue: "N3 (extends validation NB-3): TEST-4170 cannot see B1 because it checks for a running sleep after the wrapper's tail, which usually outlasts the rest of the sleep. A sleep shim that records whether it received TERM (as in the repro) would make the case discriminating on every shell.",
          failure_scenario: "Both trap mutants and the dash no-op stay green; a regression of the stop mechanism ships unnoticed." }
  cannot_verify:
    - { claim: "Windows Git Bash path (DEGRADED_MSYS): jobs -p and the ready-file handshake under MSYS bash",
        closes_with: "Windows CI leg green on the remediated head" }
    - { claim: "Measured speedup on fh-workspace (2491 -> 20 Git calls, 36.7 s -> 0.6 s) and the Windows minutes it removes",
        closes_with: "a timed allocator run on a Windows clone with about 500 origin branches" }
    - { claim: "Batched-scan parity for gitlinks, symlinks, zero-padded 040000 modes and non-ASCII names (Decision 1)",
        closes_with: "a fixture comparing batch and ls-tree -z name sets on such trees (validation NB-4); the reviewer's probe covered only this repo's 30 refs (916 names, identical)" }
    - { claim: "TEST-4170 and the other changed suites on Linux CI (dash /bin/sh)",
        closes_with: "CI run on the pushed head; the branch is not pushed yet" }
  overall: fail
```

security_relevant: false

## Scope and spec

- Scope: `git diff origin/main...HEAD` in `/Users/ales/Projects/aai-worktrees/intake-numbering-slow`, HEAD `7c398a7d`, merge base `6d073fff`. Ignored: the content the merge brought in from main. STATE `worktree.user_decision: worktree`, so the base...HEAD form applies. `git status --porcelain` showed only ledger appends (`docs/ai/EVENTS.jsonl`, `docs/ai/tests/test-runs.jsonl`), which are outside the review scope.
- Spec: the frozen `docs/specs/SPEC-DRAFT-spec-intake-numbering-slow-many-branches.md`, including `## Confirmed Scope` and both disclosed scope extensions. Intake: `docs/issues/ISSUE-0164-intake-numbering-slow-many-branches.md`.
- Coaching note (anti-gaming rule): the dispatch listed the validator's non-blocking notes and said an earlier review of the allocator found no blocking issues. That counts as describing expected findings. I reviewed the full scope regardless, including the allocator.

## AC table walk

| AC | Call | Evidence |
|----|------|----------|
| Spec-AC-01 | compliant | `allocate-doc-number.mjs:406-505`. One `--batch-check` resolves every `<ref>:docs/<dir>`, then one `--batch` per tree depth runs in chunks of 400, with a per-root cache. Tree detection uses the octal type bits (`:498`), so gitlink 160000 and symlink 120000 are collected by name, which matches what `ls-tree` lists. I re-ran TEST-401 and it passed with 4 cat-file calls. My parity probe on this repository (30 origin refs, 5 dirs) found identical name sets: 916 batch vs 916 `ls-tree -z`. Batch took 37 ms, ls-tree 1249 ms. |
| Spec-AC-02 | compliant | A failing check (`:452`), a failing batch (`:466`) or an unparseable batch (`:467`, `:476-505`) returns null, and the code falls back to the per-ref ls-tree (`:424-434`). I re-ran TEST-402 and it passed. |
| Spec-AC-03 | compliant | `FETCH_FLAGS` is used in both fetches (`:826`, `:1360`). The WARNING is printed only when origin exists (`:1360-1362`), and the exit code does not change. I re-ran TEST-403 and TEST-404, and both passed. |
| Spec-AC-04 | compliant | The flag is parsed at `:1162`, and the early return comes after the rename loop (`:1458-1461`). Reservation, stamping, rename and reference rewrite still run first. `intake-doc-submit.mjs:295` passes the flag. Its own generator list (`generate-docs-index`, `generate-overview`, `generate-userguide-rollup`) is the same set the allocator would have run, and it runs after the creation event, so the allocator's earlier pass was redundant. I re-ran TEST-405 and it passed. |
| Spec-AC-05 | compliant | Based on the validation's evidence (r5-02, r5-04, full sweep rc 0). I did not re-run these suites. |
| Spec-AC-06 | compliant | Code read of `test-aai-pre-commit-checks.sh:1000` (own-script attribution, with the line part optional for bash 3.2) and `:1113-1133` (`rm_is_script`, arm skipped with an INFO line). Based on the validation's evidence; I did not re-run it. |
| Spec-AC-07 | **non-compliant** | Two of the three clauses hold on every shell I tried: no output and the command's own exit code. I re-ran TEST-4170 and it passed under the native sh and with dash as `sh`. The third clause, "no watchdog sleep running after it returns", fails under dash. See B1. |
| confirmed-scope | compliant | Every changed path maps to a Will do item, a scope extension, or the ride-records row. |

TEST-xxx check: TEST-401..405 exist and pass. TEST-406, TEST-407 and TEST-409 in the Test Plan name ids that no test file defines (TEST-409 is implemented as TEST-4170, and TEST-406/407 are suite-level checks). This is a deviation from the frozen spec's Test Plan (validation NB-5), to be reconciled at close.

## Findings

### B1 (BLOCKING): the watchdog sleep is not stopped under dash

`.aai/scripts/aai-run-tests.sh:1110`: `trap 'kill $(jobs -p) 2>/dev/null; exit 0' TERM`.

In dash, `$(jobs -p)` inside this trap expands to nothing, so `kill` gets no operand (its usage error goes to `/dev/null`). The `sleep 1` started at `:1115` is never signalled. The trap's `exit 0` re-parents it to init, and it finishes after the wrapper has returned. On bash, `jobs -p` does work.

On origin/main this behaviour was the same on both shells: dash orphaned the sleep, and bash waited for it. So the diff changes nothing about orphans on any shell. But the diff claims it does: the comment at `:1102-1103` says "(no orphan)", Spec-AC-07 says "SHALL leave no watchdog sleep running after it returns" and is marked done, and TEST-4170's pass line repeats the claim. Linux CI and Debian/Ubuntu hosts run the `#!/bin/sh` wrapper under dash whenever it is invoked as `sh` or directly.

Evidence:
- Minimal probe (subshell with this trap, `sleep 7 & wait $!`, TERM): dash leaves `ORPHAN pid … PPID 1 sleep 7`, bash-sh and bash leave nothing.
- Repro file `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/repro-watchdog-dash-orphan.sh <worktree> [shell...]`. It uses a sleep shim that logs whether it received TERM, and when it finished. HEAD under `/bin/dash` gave `TERMed=0; finished AFTER the wrapper returned=1` (2 of 2 runs). HEAD under `/bin/sh` (bash 3.2) gave `TERMed=1; after=0` (2 of 2). The origin/main wrapper gave dash `TERMed=0, after=1` and bash-sh `TERMed=0, after=0`.
- In a pgrep loop that matches TEST-4170's second case, the sleep was still running at wrapper return in 1 of 3 dash runs, so TEST-4170 is timing-dependent on Linux.

Fix (checked under dash, bash-sh and bash, all clean with rc 0): keep the sleep PID explicitly instead of relying on `jobs`:

```sh
(
  wd_sleep=
  trap '[ -n "$wd_sleep" ] && kill "$wd_sleep" 2>/dev/null; exit 0' TERM
  ...
    sleep 1 & wd_sleep=$!
    wait "$wd_sleep"
```

The other remediation is to amend Spec-AC-07 and the comment so they limit the no-sleep claim to bash. That is a scope decision for the orchestrator or owner. The code fix is two lines and costs less.

### N1 (NON-BLOCKING): the handshake bound is an iteration count

`aai-run-tests.sh:1139`: 5000 spins, measured at 0.06-0.08 s. Under heavy load, the watchdog may not install its trap within that window, and the original bash 3.2 warning returns. Disposition: **remediate-in-tree** in the same round as B1 (for example, bound by a few `kill -0` rounds with a short sleep after N spins), or promote to follow-up `fu-run-tests-watchdog-handshake-time-bound` (P3).

### N2 (NON-BLOCKING, = validation NB-1): ready-file leak on INT/TERM

`aai-run-tests.sh:1020-1021`: the signal traps do not remove `$WATCHDOG_READY`. Disposition: **remediate-in-tree** in the B1 round (add `rm -f "$WATCHDOG_READY"` to the traps, guarded so it works while the variable is still unset).

### N3 (NON-BLOCKING, extends validation NB-3): TEST-4170 does not discriminate the stop mechanism

`tests/skills/test-aai-run-tests.sh:1504`. Disposition: **remediate-in-tree** together with B1. Use a TERM-logging sleep shim like the repro's, and assert that the watchdog sleep received TERM when the command ended mid-sleep. That makes the case fail on the current HEAD under dash and pass on the fix.

### Validation notes I agree with (dispositions for the orchestrator)

- NB-2 (POSIX-sh fail-open when the ready file cannot be written): agree. The same class exists on main for the timeout marker. Promote to follow-up (P3) or fold `{ : > "$WATCHDOG_READY"; } 2>/dev/null || :` into the B1 round.
- NB-4 (scan-parity fixture): my probe on real refs closes part of it, but not gitlinks, symlinks, zero-padded modes or non-ASCII names. Promote to follow-up `fu-docnum-scan-parity-fixture` (P3).
- NB-5: reconcile the Test Plan ids at close.
- NB-6: accepted residual, P3, as the validator described it.

### INFO (no failure scenario, not gating)

- The per-root branch-name cache is never invalidated. The only `git fetch origin` in a run happens before the first scan (`runAllocate:1360` before `:1390`), and the reserve retry path does not rescan branches, so stale reads cannot happen today. A future second fetch in the same process would need to clear the cache.
- `catFile` has no timeout. That matches the stated policy ("deadline never applied to local Git plumbing").
- Old ls-tree output quoted non-ASCII names. The batch path decodes them as UTF-8, which is equal or better for `numberFromBasename`, because the number prefix is ASCII.

## Warning dispositions (H6)

| Finding | Recommended disposition |
|---------|-------------------------|
| N1 | remediate-in-tree (B1 round), else follow-up `fu-run-tests-watchdog-handshake-time-bound` P3 |
| N2 | remediate-in-tree (B1 round) |
| N3 | remediate-in-tree (B1 round) |
| NB-2 | follow-up P3 or fold into the B1 round |
| NB-4 | follow-up `fu-docnum-scan-parity-fixture` P3 |
| NB-6 | accepted residual: TEST-4170's empty-output assertion can trip on an AAI-RESIDUE NOTE from unrelated temp-dir activity outside an owned run; P3 assurance-strength, never observed in a suite run, no false record |

The orchestrator records these. This reviewer filed nothing.

## Next steps

1. Remediation: apply the explicit-PID fix (B1). Make TEST-4170 discriminating with a TERM-logging shim and keep RED on HEAD under dash (N3). Fold in N2 and optionally N1 and NB-2.
2. Re-validate the wrapper change on both `/bin/dash` and `/bin/sh`, then re-review (same single pass).
3. Push, and confirm the Linux and Windows CI legs before merge (cannot_verify items).
