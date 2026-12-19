# Code Review: intake-numbering-slow-many-branches (L3, dual verdict, round 2)

```yaml
review:
  scope: "git diff origin/main...HEAD (merge base 6d073fff, HEAD 08a6f664), branch fix/intake-numbering-slow-many-branches"
  spec: docs/specs/SPEC-0391-spec-intake-numbering-slow-many-branches.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/allocate-doc-number.mjs:406-505; TEST-401 re-run PASS (4 cat-file batches, 0 per-branch ls-tree); reviewer parity probe: batch == ls-tree -z on gitlink, symlink, zero-padded 040000, non-ASCII and tab names" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "allocate-doc-number.mjs:424-434 (null -> per-ref ls-tree), 452, 466-467, 476-505; TEST-402 re-run PASS" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "allocate-doc-number.mjs:817, 826, 1360-1362 (the only two fetch sites); TEST-403 and TEST-404 re-run PASS" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "allocate-doc-number.mjs:1162, 1458-1461; intake-doc-submit.mjs:295; TEST-405 re-run PASS; intake-doc-pr suite per validation" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "validation VALIDATION-20261219T1226Z: scoped suites 7 of 7 rc 0, full sweep 154 pass 0 fail (run test-20261219-115701); allocator, submit and both doc test files byte-unchanged since then; not re-run by the reviewer (no full sweep in this dispatch)" }
      - { ac: Spec-AC-06, call: compliant,
          citation: "tests/skills/test-aai-pre-commit-checks.sh:1000, 1113-1133; reviewer re-ran TEST-3880, TEST-3885, TEST-3919 under the agent PATH (PASS, one NOT APPLICABLE line) and TEST-3885 with /bin/rm first on PATH (PASS, full 4/5/6 arms)" }
      - { ac: Spec-AC-07, call: compliant,
          citation: ".aai/scripts/aai-run-tests.sh:1020-1029, 1117-1129, 1149-1160; TEST-4170 re-run PASS under sh and dash; red evidence red-test_4170-on-jobs-p-wrapper.log (dash arm 'never signalled'); reviewer re-ran TEST-003, 004, 007, 014 (timeout 124 and dash fidelity) PASS; reviewer signal probe: TERM/HUP leave no ready or timeout file under /bin/sh and dash" }
      - { ac: confirmed-scope, call: compliant,
          citation: "16 changed paths: allocator + submit -> Will do 1-3; reservation suite, CHANGELOG, USER_GUIDE -> item 4; pre-commit-checks suite -> scope extension 1; aai-run-tests.sh + its suite -> scope extension 2; spec, intake, docs/INDEX.md, docs/ai/{EVENTS,decisions,tests/test-runs}.jsonl, round-1 review report, docs/product page -> ride-records row. No unmapped path; none gitignored." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-run-tests.sh, line: 1548,
          issue: "N1: TEST-4170's second block relies on a 0.5 s margin (sleep 1.5 under a 2 s ceiling) between the command's end and the watchdog's second tick.",
          failure_scenario: "A heavily loaded host (parallel sweeps, load far above core count) delays the start of sh -c 'sleep 1.5; exit 3' by more than the watchdog's own fork delay plus 0.5 s: the watchdog completes its second sleep first, writes the timeout marker and the wrapper returns 124; the case fails with 'exited 124, want its own 3' although the wrapper is correct." }
  cannot_verify:
    - { claim: "TEST-4170 and the changed suites on Linux CI (Ubuntu, dash as /bin/sh, GNU tools)",
        closes_with: "skill-suite CI run green on the pushed head (the branch is not pushed yet)" }
    - { claim: "Windows Git Bash (MSYS) watchdog path: background sleep + wait by pid, kill by pid, ready-file handshake, fractional sleep 0.01",
        closes_with: "ci-portable-docs windows-latest leg (bash .aai/scripts/aai-run-tests.sh node --test ...) and the ps1 real-wrapper smoke green on the pushed head" }
    - { claim: "Measured speedup on fh-workspace (2491 -> 20 Git calls, 36.7 s -> 0.6 s on a 493-branch fixture) and the Windows minutes it removes",
        closes_with: "a timed allocator run on a Windows clone with about 500 origin branches" }
    - { claim: "Scan parity for odd tree entries is pinned only by a reviewer probe, not by an in-tree test",
        closes_with: "fixture test comparing batch and ls-tree -z name sets (suggested fu-docnum-scan-parity-fixture)" }
  overall: pass
```

security_relevant: false

## Scope and spec

- Scope: `git diff origin/main...HEAD` in `/Users/ales/Projects/aai-worktrees/intake-numbering-slow`, HEAD `08a6f664`, merge base `6d073fff`. Content the merge `7c398a7d` brought in from main is ignored. STATE `worktree.user_decision: worktree`, so the base...HEAD form applies. `git status --porcelain` showed only ledger appends (`docs/ai/EVENTS.jsonl`, `docs/ai/tests/test-runs.jsonl`), outside the review scope.
- Spec: the frozen `docs/specs/SPEC-0391-spec-intake-numbering-slow-many-branches.md` with `## Confirmed Scope` and both disclosed scope extensions; intake `docs/issues/ISSUE-0164-intake-numbering-slow-many-branches.md`. `spec-lint --path` on the spec: LINT PASS. `spec-amend list --strict`: rc 0. The 11:19:51Z amendment record ("trap kills its sleep by pid, ready file via true, time-bounded wait, ready file removed in signal traps; TEST-409 adds the dash run and the recording shim") matches the spec text and the code.
- Coaching check: the dispatch names the prior FAIL report, the remediation commit and the validation PASS. That is the re-review handoff the canon requires; it does not pre-rate findings or exclude areas. I reviewed the whole diff, the allocator included, not only the remediation.

## AC table walk

| AC | Call | Evidence |
|----|------|----------|
| Spec-AC-01 | compliant | One `--batch-check` resolves every `<ref>:docs/<dir>`, then one `--batch` per tree depth in chunks of 400, cached per root (`allocate-doc-number.mjs:406-505`). TEST-401 re-run: PASS with 4 cat-file calls, 0 per-branch ls-tree. New this round: I extracted `catFile`, `batchTreeBasenames` and `parseTreeBatch` verbatim into a scratch probe and compared them with `ls-tree -r -z --name-only` on a fixture holding a gitlink (160000), a symlink, a hand-built zero-padded `040000` subtree, a non-ASCII name and a name with a tab: identical name sets (7 of 7). Plain `ls-tree` (the fallback) quotes the non-ASCII and tab names, but the number prefix still parses, so the fallback picks the same numbers. |
| Spec-AC-02 | compliant | Any failing or unparseable cat-file output returns null and the per-ref ls-tree runs (`:424-434`). TEST-402 re-run: PASS. |
| Spec-AC-03 | compliant | Only two fetch sites exist, and both carry `FETCH_FLAGS` (`:826`, `:1360`). The WARNING is printed only when origin exists, and the exit code is unchanged. TEST-403 and TEST-404 re-run: PASS. |
| Spec-AC-04 | compliant | Flag parsed at `:1162`, early return after the rename loop (`:1458-1461`); `intake-doc-submit.mjs:295` passes it. TEST-405 re-run: PASS. TEST-405 pins the submit call by a source grep. The behavioural seam is the intake-doc-pr suite, which is green per validation. |
| Spec-AC-05 | compliant | Validation evidence (scoped suites rc 0, full sweep 154/0). I did not re-run it: no full sweep in this dispatch. The allocator and the doc test files are byte-unchanged since that evidence. |
| Spec-AC-06 | compliant | I re-ran TEST-3880, TEST-3885 and TEST-3919 under the agent PATH (rm is a `#!` wrapper): all PASS, with exactly one `INFO: TEST-3885: NOT APPLICABLE` line. I re-ran TEST-3885 with the wrapper dir removed from PATH (`/bin/rm`): PASS, and it ran the 4, 5 and 6 arms. `pre-commit-checks.sh` sources nothing, so every message from its own builtins carries its own path and `own_fd_errors` counts them all. |
| Spec-AC-07 | compliant | The round-1 B1 is fixed. The watchdog trap kills the recorded sleep pid (`aai-run-tests.sh:1121`), and the sleep runs as `sleep 1 & wd_sleep=$!; wait` (`:1126-1129`). TEST-4170 re-run: PASS under sh and dash. Recorded red: on the `jobs -p` wrapper the dash arm fails with "never signalled". Timeout fidelity is unchanged: TEST-003, TEST-004, TEST-007 and TEST-014 (dash) re-run PASS. My signal probe (TERM and HUP to the wrapper mid-run, under /bin/sh and /bin/dash) left no `.ready` or timeout file. With an unwritable TMPDIR the wrapper refuses (exit 125, AAI-XDG) before the watchdog starts, so the "ready file cannot be written" path is practically unreachable. |
| confirmed-scope | compliant | Every one of the 16 changed paths maps to a Will do item, a scope extension or the ride-records row. `git check-ignore --no-index` reports none of them as ignored. |

TEST-xxx check: TEST-401..405 and TEST-4170 exist and pass. The Test Plan rows TEST-406, TEST-407 and TEST-409 still name ids that no test file defines: TEST-409 is TEST-4170, and TEST-406 and TEST-407 are suite-level. This deviation from the frozen Test Plan was already listed (validation NB-5). Reconcile the ids at close. It does not gate, because the evidence behind each row exists and passes.

## Findings

### N1 (NON-BLOCKING): TEST-4170's 2 s-ceiling case has a 0.5 s load margin

`tests/skills/test-aai-run-tests.sh:1548`: `AAI_TEST_TIMEOUT=2 ... sh -c 'sleep 1.5; exit 3'`. If command start-up on a loaded host lags the watchdog's own start by more than 0.5 s, the watchdog's second tick comes first. The wrapper then correctly reports a timeout (124), so the case fails although the code is right. I did not see this here (PASS). Recommended disposition: **(d) accepted residual**. This is a P3 assurance-strength cost: a possible CI-load flake, no observed bite and no false record. The alternative is to widen the margin (for example `sleep 2.5` under a 3 s ceiling) in a later touch of the suite.

### INFO (no failure scenario that bites in practice; not gating)

- `aai-run-tests.sh:1126-1127`: a TERM that lands between `sleep 1 &` and `wd_sleep=$!` finds `wd_sleep` empty, and that sleep (at most 1 s) is orphaned. The window is a few microseconds per second of runtime. origin/main orphaned this sleep on every dash run.
- `aai-run-tests.sh:1156`: `sleep 0.01` is the wrapper's only fractional sleep. GNU, BSD/macOS, MSYS and default BusyBox all accept it. It only runs when the ready file is missing after 50 checks.
- Carried from round 1 and still true: the per-root branch-name cache is never invalidated, which is safe today because the only `git fetch origin` runs before the first scan. `catFile` has no deadline, which matches the "local plumbing" policy.
- Validation NB-B: TEST-4170's first block (20 × `exit 0`) cannot observe an orphan, because the watchdog is rarely mid-sleep there. The orphan claim is carried and discriminated by the second block (mutants A and B fail). The test name `watchdog_stop_clean` is not a universal-negative name, so the SIDECAR/universal-negative rule does not apply.

### Round-1 findings: status at HEAD

| Round-1 finding | Status | Evidence |
|-----------------|--------|----------|
| B1 (BLOCKING) `kill $(jobs -p)` no-op under dash | fixed | `:1121`, `:1126-1129`; TEST-4170 dash arm PASS; red log on the `jobs -p` wrapper |
| N1 iteration-count handshake bound | fixed | `:1149-1157`: 50 quick checks, then up to 250 checks 10 ms apart, about 2.5 s |
| N2 ready file leaked on INT/TERM | fixed | `:1020-1029`, traps call `aai_watchdog_ready_finish`; reviewer TERM/HUP probe left no files |
| N3 TEST-4170 not discriminating | fixed | recording sleep shim, dash arm; mutants A, B and C fail (validation r6-02) |

## cannot_verify

1. Linux CI (dash as /bin/sh, GNU userland) for TEST-4170 and the changed suites. This closes when the skill-suite run is green on the pushed head. The branch is not pushed yet.
2. The Windows Git Bash (MSYS) watchdog path. This closes when the windows-latest legs that run `aai-run-tests.sh` are green on the pushed head.
3. The fh-workspace speedup on Windows. This closes with a timed allocator run on a Windows clone that has about 500 origin branches.
4. Parity for odd tree entries is shown only by my scratch probe, not by an in-tree test. This closes with a parity fixture test.

## Warning dispositions (H6)

| Finding | Recommended disposition |
|---------|-------------------------|
| N1 (this round) | accepted residual: TEST-4170's 2 s-ceiling case keeps a 0.5 s margin that a heavily loaded host could exceed (false 124); P3 assurance-strength, never observed, no false record |
| Validation NB-4 (scan-parity fixture) | promote to follow-up `fu-docnum-scan-parity-fixture` (P3). This round's reviewer probe found parity on the odd entries, so no defect is known |
| Validation NB-5 (Test Plan ids) | remediate at close (reconcile TEST-406/407/409 rows with the real ids) |
| Validation NB-A (dash lsof NOTE on macOS) | pre-existing on origin/main; out of scope. Follow-up `fu-run-tests-dash-lsof-residue-note` if the orchestrator wants it tracked |

The orchestrator records these. This reviewer filed nothing.

## Next steps

1. Record this PASS (`set-code-review --status pass`) and the dispositions above.
2. Push the branch and confirm the Linux and Windows CI legs before merge (cannot_verify 1 and 2).
3. At close, reconcile the Test Plan ids (NB-5) and file `fu-docnum-scan-parity-fixture`.
