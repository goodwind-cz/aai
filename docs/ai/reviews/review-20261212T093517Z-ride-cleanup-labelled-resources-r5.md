# Code Review — ride-cleanup-labelled-resources (round 5, external-review response re-review)

Intended path: docs/ai/reviews/review-20261212T093517Z-ride-cleanup-labelled-resources-r5.md

```yaml
review:
  scope: "git show c05c1bd2 (delta on top of the r4-PASSed 84b47009; PR #697 Codex P1 response). Base for the ride: ebf672303d54610372f77e12899772a8c5a76ccc...c05c1bd2"
  spec: docs/specs/SPEC-0375-spec-ride-cleanup-labelled-resources.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-4701 (both) PASS; the delta only records a null listing (ride-sweep.mjs:460-466), ownership/inspection path unchanged" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-4703, TEST-4704 PASS; labelValueOk refusal still precedes any call (listIds:132)" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-4705, TEST-4706 PASS" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-4707 PASS; new lines add no rm verb, no prune/system/--all/-a token, no fs removal call" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-4708, TEST-4709 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-4710, TEST-4711 PASS" }
      - { ac: Spec-AC-07, call: compliant, citation: "amended D8 (spec :80) implemented at lib/ride-sweep-step.mjs:47-49; TEST-4716 (failed listing) asserts 'retained|aa-ref: ... reclaimed 0 B, listing failed 4'; merge-cleanup TEST-4712/4713 pins unaffected (their stub answers all four listings, test-aai-merge-cleanup.sh:5169-5172, so list_failed=0 and the detail string and done status are byte-identical); merge-cleanup PASS at this head per caller, not re-run" }
      - { ac: Spec-AC-08, call: compliant, citation: "TEST-4714 PASS" }
      - { ac: Spec-AC-09, call: compliant, citation: "TEST-4715 (both) PASS" }
      - { ac: Spec-AC-10, call: compliant, citation: "TEST-4716 (all three) PASS" }
      - { ac: Spec-AC-11, call: compliant, citation: "TEST-4717 PASS" }
      - { ac: Spec-AC-12, call: compliant, citation: "TEST-4718 PASS; product doc + CHANGELOG updated after LOOP COMPLETE as D14 requires" }
      - { ac: Spec-AC-13, call: compliant, citation: "TEST-4719 PASS; spec-amend list --strict rc=0 (frozen anchor valid after the D8 amendment); spec-lint --path LINT PASS" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/ride-sweep.mjs, line: 99,
          issue: "the sibling false-clean path P1 closed remains open for an unresolved CLI: resolveCli returning null (native Windows docker.exe, or docker reachable only under another name) prints the NOTE 'no container CLI found' to stderr, which the merge step discards; the step journals noop/done with no trace that Docker objects were not considered",
          failure_scenario: "native-Windows /aai-merge of a ride that created containers: resolveCli finds no file literally named 'docker' on PATH -> Docker part skipped -> child JSON deleted 0, list_failed 0 -> step 'noop' journalled as 'foo: deleted 0, skipped 0, failed 0, reclaimed 0 B' while the ride's containers remain; same false-clean record class as Codex P1, just a different trigger. Fails safe (nothing deleted)." }
    info:
      - "ride-sweep.mjs:129-130 the listIds header comment still says '[] when the CLI does not answer' while :141 returns null, and null vs [] is now the load-bearing distinction of this commit; fix the comment in-tree (no failure mode, INFO)."
      - "Spec D12 (:91) enumerates the JSON keys and the human NOTE lines without list_failed / the listing NOTE; the D8 amendment names both, so the contract is stated, just not in D12's list (INFO)."
      - "TEST-4716 'never reported as a clean sweep' asserts the human NOTE, the JSON field and the single-ref step outcome; the mixed-ref path (one ref clean, one with list_failed) is not asserted. Proven in scratch (see Evidence E3): ['aa'(deleted 2),'bb'(list_failed 3)] -> retained with both details. The rule is one unconditional line (:48), so the name is substantively met; INFO, optional extra assert."
  cannot_verify:
    - { claim: "a real docker/podman/nerdctl with an unreachable daemon exits non-zero on every ps/network ls/volume ls/image ls (so runCli returns null rather than an empty stdout with exit 0)", closes_with: "recorded CLI transcripts against a stopped daemon fed to the stub (never the owner's daemon)" }
    - { claim: "a CLI that partially supports label filters (e.g. a nerdctl version without volume ls --filter) now makes every merge step 'retained' permanently; whether that is the desired noise level", closes_with: "per-CLI transcripts of the four filtered listings" }
    - { claim: "carried from r4: State.Running formats and plain rm refusing a running container across CLIs; inspect-then-start race; real .Created formats", closes_with: "as stated in r4" }
  overall: pass
```

security_relevant: true

## Scope and preflight

- Worktree /Users/ales/Projects/aai-worktrees/ride-cleanup-labelled-resources, branch feat/ride-cleanup-labelled-resources, HEAD c05c1bd2, `git status --porcelain` clean. Scope: `git show c05c1bd2` (8 files: ride-sweep.mjs, lib/ride-sweep-step.mjs, test-aai-ride-sweep.sh, SPEC-0375 D8, product doc, CHANGELOG, decisions.jsonl, test-runs.jsonl). Everything before it was PASSed in r4 (review-20261212T075105Z-...-r4.md).
- Dispatch prompt: listed check areas and asked for a judgment on the P2 deferral; it did not pre-rate severity or scope out areas. Full delta reviewed.

## What the fix does (verified)

- ride-sweep.mjs:460-466: `listIds` returning null pushes `<kind> <key>=<value>` to `listFailed`; `answered` stays as before (only set on a real answer).
- :534-536: one NOTE `listing failed for <n> filter(s) (<first 4>); those objects were not swept - check that the container daemon answers`.
- :582: `list_failed: listFailed.length` in the JSON; NOTEs go to stderr in --json mode (:584), so stdout stays one parseable JSON line.
- lib/ride-sweep-step.mjs:47-49: `Number.isInteger(j.list_failed) && j.list_failed > 0` -> `retained = true` and `, listing failed <n>` appended. Absent/zero field -> byte-identical detail to before (TEST-4712 pin safe).

## Safety: can anything new delete?

No. The delta adds an array push, a NOTE, a JSON field and a status flag. No new CLI call, verb, path or fs operation. A failed filter contributes no candidate; a candidate from another answered filter still goes through ID_SHAPE, by-id inspect, ownedBy and the running check unchanged (E2 shows exactly that sequence). TEST-4707 (verbs) and TEST-4719 (mutation) still PASS.

## Evidence

- E1 suite: `env -u AAI_ROLE DOCKER_HOST=unix:///nonexistent/aai-test-no-docker.sock bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-ride-sweep.sh` -> rc=0, 22/22 PASS incl. "TEST-4716 a failed listing is named in a NOTE and in the JSON, never reported as a clean sweep" (isolated + seeded). Log: scratchpad cr5/suite.log.
- RED: docs/ai/tdd/ride-cleanup-labelled-resources/red-pr697-listing.log shows the new case FAIL against pre-fix code with `step result: noop|aa-ref: ... reclaimed 0 B` (the exact P1 symptom), exit=1; green log present.
- E2 partial failure, scratch sentinel stub (AAI_RESIDUE_IN_TEST=1, stub only, DOCKER_HOST unreachable, sandbox in scratch): `network ls` fails, the other three answer, one owned stopped container listed. Result rc=0; stdout parses as JSON with deleted=1, list_failed=1; stderr carries `NOTE - listing failed for 1 filter(s) (network aai.ride=foo); ...` and the build-cache NOTE; call log: four filtered listings, one by-id inspect, one plain `rm <id>`. So NOTE-on-stderr in --json mode holds and partial failure still sweeps what was answered, through the full ownership path.
- E3 mixed refs, fake child per ref against lib/ride-sweep-step.mjs:
  - [aa deleted 2, bb list_failed 3] -> retained | `aa: deleted 2, ...; bb: deleted 0, ..., listing failed 3`
  - [aa, cc] (no list_failed / field absent) -> done, detail unchanged format
  - [bb] -> retained; [dd list_failed "2" (string)] -> noop (non-integer ignored; the real child always emits an integer)
  Retained wins over done for mixed refs, matching the existing "retained when any child refused" rule in D8; every ref keeps its detail.
- Pins: merge-cleanup TEST-4712 asserts substring `foo: deleted 3, skipped 0, failed 0, reclaimed ` and status done; its stub answers all four listings (test-aai-merge-cleanup.sh:5169-5172, `list` always exits 0), so list_failed=0 and the pin is untouched. TEST-4713 asserts `ride_sweep_refused foo exit 3` (refusal path, unchanged). Not re-run (caller reports PASS at this head; reading the stub gives no reason to doubt).
- Spec: D8 amendment additive-with-disclosure (spec :80), decisions.jsonl spec_amendment 2026-12-12T08:55:59Z tracked_by fu-amend-ride-cleanup-labelled-resources (open, P2, owner sign-off owed — disclosed, consistent with the earlier amendments of this ride). `spec-amend list --strict` rc=0; `spec-lint --path` LINT PASS.
- Docs: product doc and CHANGELOG state the behaviour accurately (NOTE + list_failed + retained, exit code unchanged).

## Codex P2 (native Windows docker.exe) — deferral judgment

Acceptable to defer. It fails safe: no CLI resolved -> Docker part skipped, nothing deleted, temp roots still handled; in a test context (Pester leg) stubGuard(null) refuses with exit 3 before any call, so the Windows CI leg can never reach a real daemon. A workaround exists today (AAI_RESIDUE_DOCKER=docker.exe resolves via PATH). Fixing it in this PR would touch CLI resolution on the one platform whose CI leg must be kept off the real daemon, which is better done as its own scoped change. The P3 follow-up fu-ride-sweep-windows-docker-exe is recorded.

However, the deferral currently leaves the same false-clean journal record P1 was about (see NB-1): on a host where the CLI is not resolved, the step says noop with no trace that Docker was skipped. That is why NB-1 is raised rather than folded silently.

## Warning dispositions (H6)

- NB-1 (ride-sweep.mjs:99 / lib/ride-sweep-step.mjs:47; unresolved CLI journalled as a clean noop). Recommended disposition: (b) promote-to-follow-up — widen the existing fu-ride-sweep-windows-docker-exe (or file a sibling) so the fix also surfaces an unresolved CLI in the child JSON (e.g. `cli: null` / `docker_considered: false`) and in the step detail (`, docker not considered`) WITHOUT flipping the step to retained (a host with no Docker at all must stay noop). Severity: it leaves a false record, so not (d); P3 is fine given it fails safe. Remediate-in-tree is also reasonable if cheap (two lines plus one step assert), but not required for merge.
- INFO items (listIds comment, D12 key list, mixed-ref assert): no disposition owed; the listIds comment is a one-line in-tree fix if the branch is touched again.

## Next steps

- Orchestrator records the NB-1 disposition (follow-up id) in decisions.jsonl / STATE notes.
- Push c05c1bd2, reply inline to both Codex threads (P1: fixed in c05c1bd2, TEST-4716 failed-listing case, RED log; P2: deferred to fu-ride-sweep-windows-docker-exe, fails safe) and resolve both threads.
- Owner sign-off on fu-amend-ride-cleanup-labelled-resources remains owed (now covers the D8 amendment too).

state_update_commands (dispatched reviewer; orchestrator runs it):
node .aai/scripts/state.mjs set-code-review --required true --status pass --scope "git show c05c1bd2 (PR #697 Codex P1 response; ride base ebf672303d54...c05c1bd2)" --base-ref 84b47009 --report docs/ai/reviews/review-20261212T093517Z-ride-cleanup-labelled-resources-r5.md --notes "r5 PASS both verdicts; P1 fix correct, no new delete path, NOTE on stderr in --json, mixed refs retained; P2 deferral acceptable (fails safe); NB-1 unresolved CLI journals clean noop -> promote-to-follow-up (widen fu-ride-sweep-windows-docker-exe)"
