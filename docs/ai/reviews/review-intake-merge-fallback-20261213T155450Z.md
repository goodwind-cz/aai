# Code Review round 2 — intake-merge-fallback

```yaml
review:
  scope: "git diff ce2f1bb7..4b293122 (round-1 remediation delta), re-walked against the full scope f5242b5d..4b293122"
  spec: docs/specs/SPEC-0379-spec-intake-merge-fallback.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "intake-doc-submit.mjs:227 (unchanged by delta); TEST-7360 PASS" }
      - { ac: Spec-AC-02, call: compliant, citation: "intake-doc-submit.mjs:208-215, adapter prMerge without --auto/--admin; TEST-7361 PASS (incl. new marker-during-wait, settle-window, merged-on-host arms). Merge now also requires mergeStateStatus CLEAN/HAS_HOOKS/UNSTABLE, disclosed in ## Amendments" }
      - { ac: Spec-AC-03, call: compliant, citation: "intake-doc-submit.mjs:205; TEST-7362 PASS (incl. new closed-PR and moved-head arms)" }
      - { ac: Spec-AC-04, call: compliant, citation: "intake-doc-submit.mjs:203, 216; TEST-7363 PASS (incl. new BLOCKED and DIRTY arms) + TEST-7332" }
      - { ac: Spec-AC-05, call: compliant, citation: "intake-doc-submit.mjs:212 (the TEST-7364 mutation regex still anchors only this line); TEST-7364 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "intake-doc-submit.mjs:168-169, 229 (fallback only after the file-list guard; beforeWait is called after that guard); TEST-7365 PASS" }
      - { ac: Spec-AC-07, call: compliant, citation: "intake-doc-submit.mjs:221-225 (unchanged); TEST-7366 PASS" }
      - { ac: Spec-AC-08, call: compliant, citation: "intake-doc-submit.mjs:271 (unchanged); TEST-7367 PASS" }
      - { ac: Spec-AC-09, call: compliant, citation: "project-config.mjs (unchanged by delta); TEST-7368 PASS" }
      - { ac: Spec-AC-10, call: compliant, citation: "SKILL_INTAKE.prompt.md:76-77, docs/product/intake-documentation-pr.md:30; TEST-7369 PASS; prompt-diet ledger re-credited +229 B and TEST-012 want_growth 88459" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/SKILL_INTAKE.prompt.md, line: 76,
          issue: "The NB-1 wording asks the agent to run the helper with a timeout above intake.merge_wait_minutes (default 30), but the Claude Code Bash tool caps a foreground command at 10 min and aai-live's own execFile timeout is 10 min (live-project-submit.mjs:10). With the default the advice cannot be followed as written in the primary harness.",
          failure_scenario: "Auto-merge refused, checks take 12 min. The agent runs the helper in the foreground with the maximum 600000 ms; the harness kills it at 10 min. The new pre-wait marker now keeps the intake visibly pending (NB-1 fixed the visibility), but the run neither merges nor relays exit 4 and the reason; the PR waits for a human. Fail-safe, no bypass." }
  cannot_verify:
    - { claim: "GitHub's mergeStateStatus is not viewer-relative, i.e. it reads BLOCKED for an admin token when a required check has not reported (gh's own --admin prompt logic implies this)", closes_with: "a live probe on a protected test repo with an admin token" }
    - { claim: "Whether GitHub reports BEHIND only under 'require branches to be up to date' (else a mergeable PR would stop at once with exit 4; fail-safe)", closes_with: "a live probe on a repo without strict status checks after main moves during the wait" }
    - { claim: "Real gh output shapes for statusCheckRollup/reviewDecision/mergeStateStatus on the installed gh (carried from round 1)", closes_with: "the first real submission in a repo with auto-merge off" }
    - { claim: "Merge-queue repositories (carried from round 1)", closes_with: "a live probe on a merge-queue repo" }
    - { claim: "Mutation gate and full sweep for the amended spec", closes_with: "VALIDATION-20261213T154800Z (not rerun here, per dispatch)" }
  overall: pass
```

security_relevant: true

## Scope and spec

- Worktree `/Users/ales/Projects/aai-worktrees/intake-merge-fallback`, branch `change/intake-merge-fallback`, HEAD `4b293122`, base `f5242b5d`. Delta reviewed: `git diff ce2f1bb7 4b293122` (9 files).
- `canon.mjs build --recheck delta` refused (exit 11: security_relevant sticky, production paths), so this round followed the full Code Review prompt: the AC table was re-walked over the full scope, with the delta read in detail.
- Dispatch note (anti-gaming): the dispatch described what each fix does. That is a description of the change, not a pre-rating; recorded here. The full scope was reviewed regardless.

## Evidence run

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh`: exit 0, `# pass 20 # fail 0`.
- `node .aai/scripts/spec-amend.mjs list --strict`: the amendment shows as `unsigned-tracked` with `tracked_by=fu-amend-spec-intake-merge-fallback` (open), class contract; no unsigned-untracked or unclassified rows.

## Round-1 findings re-checked

- NB-2 (admin bypass): fixed. The poll asks for `mergeStateStatus` (line 198). The loop breaks to the merge only on CLEAN/HAS_HOOKS/UNSTABLE (line 210). BLOCKED, UNKNOWN, null or any unknown value keeps waiting and ends at the cap with exit 4 (line 211). BEHIND/DIRTY/DRAFT stop at once (line 209). All non-mergeable paths return before `prMerge`, so the fix adds no new merge path. The merge still needs the file-list guard (`fallback` set only at line 168) and is still pinned `--match-head-commit`. A gh too old for the field makes `gh pr view` fail, which ends the wait with exit 4 (fail-safe). Test bite: if BLOCKED were made mergeable, or the default were inverted to "anything not UNMERGEABLE merges", the BLOCKED arm of TEST-7363 would fail.
- NB-1 (marker before the wait): fixed. `beforeWait` (line 431) writes the marker quietly before `waitAndMerge` (line 230). It runs only on the fallback path, after the file-list guard. A merge clears it (line 434). A stop overwrites it with the final reason and prints the single `INTAKE PENDING` line (line 438). So the SPEC-0377 contract is unchanged: one `clearPending`, one printed `markPending`, exit 4 after `INTAKE PR`. A run killed during the wait leaves the marker. If the PR merges later anyway, `stranded()` in lib/stranded-intakes.mjs filters out intakes already on main, so the "did not merge" reason text cannot leave a lasting false row. TEST-7361 checks that the marker exists on each poll. See the new NB-A for a limit on the SKILL_INTAKE wording.
- NB-4 (tests): fixed. The settle arm asserts at least 3 polls (a cap of 3 s and a 1.5 s settle give about 10 polls; a settle of 0 gives 1). New arms also cover merged on the host, a closed PR and a moved head. UNKNOWN, BEHIND and DRAFT have no arm of their own. They share a code path with the BLOCKED and DIRTY arms, so this is INFO only.
- NB-3: the accepted residual is recorded in the spec Amendments. The review report quotes it as: `accepted residual: a transient checks-poll failure ends the wait with exit 4 and the marker; fail-safe, no merge, no false record`.
- NB-5: deferred to the aai-live ride per the spec Amendments (Won't do: aai-live).

## Will do conformance

All delta changes fall under Will do #1 ("never a branch-protection bypass", "keeps the pending marker"), #5 (product doc, SKILL_INTAKE wording) and the governance-pin allowance (prompt-diet ledger, TEST-012). Nothing touches repository settings, aai-live, Azure, or refactors. The amendment is disclosed in `## Amendments`, re-stamped (`frozen_sha256`) and tracked by `fu-amend-spec-intake-merge-fallback` for owner sign-off.

## Findings

NB-A (NON-BLOCKING, P3), `.aai/SKILL_INTAKE.prompt.md:76`. The advice "run it with a timeout above intake.merge_wait_minutes, default 30" cannot be followed in a foreground Claude Code Bash call, which is capped at 10 min. aai-live is also fixed at 10 min. Failure scenario: see the YAML. It fails safe: the marker now stays, there is no merge and no bypass. Recommended disposition: remediate in tree with a wording fix, for example "run it in the background, or with a timeout above intake.merge_wait_minutes". Otherwise promote it as `suggested: fu-intake-wait-exceeds-harness-timeout`, together with the aai-live ride that already owns the 10-minute timeout residual.

INFO (no gate):
- The `CHANGELOG.md:40` entry still says "When they all pass, it merges". It does not mention the new mergeable-state gate or the two new exit-4 reasons. The product doc does cover them.
- The Spec-AC-02/04 rows were not reworded for the mergeStateStatus condition. The Amendments section carries that change, which matches the additive-with-disclosure convention.

## Next steps

Code review round 2 passes; both verdicts pass. Before closeout, the orchestrator records a disposition for NB-A (H6), and the owner signs `fu-amend-spec-intake-merge-fallback`.
