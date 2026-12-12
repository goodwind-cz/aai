# Code Review — ride-cleanup-labelled-resources (round 3, single dual-verdict pass)

```yaml
review:
  scope: "git diff ebf672303d54610372f77e12899772a8c5a76ccc...c71f466968d21621c5cf607c4c82e5861351aec7 (ride paths only); delta this round = c71f4669 (B-2 fix); 5b50d5bc and 3aba669d have the same trees as the round-2 commits d2e73c2b and 3bcf9aa8"
  spec: docs/specs/SPEC-DRAFT-spec-ride-cleanup-labelled-resources.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "ride-sweep.mjs:160-172 ownedBy, :488-497 (inspected labels compared directly again); TEST-4701 (both cases) PASS; D5 withdrawal on record (decisions.jsonl 2026-12-12T04:56:29Z)" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-4703, TEST-4704 PASS" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-4705, TEST-4706 PASS" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-4707 PASS; container inspect format back to the b88520cc form (:51)" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-4708, TEST-4709 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "ride-sweep.mjs:355-386 removeRoot (B-1 fix kept); TEST-4710 incl. read-only case, TEST-4711 PASS" }
      - { ac: Spec-AC-07, call: compliant, citation: "lib/ride-sweep-step.mjs:19-50; TEST-4713 (step) PASS; merge-cleanup TEST-4712, TEST-4713 PASS this round (suite rc 0)" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/SKILL_WORKTREE.prompt.md 3b; TEST-4714 PASS" }
      - { ac: Spec-AC-09, call: compliant, citation: "TEST-4715 (both) PASS" }
      - { ac: Spec-AC-10, call: compliant, citation: "TEST-4716 (both) PASS" }
      - { ac: Spec-AC-11, call: compliant, citation: "TEST-4717 PASS" }
      - { ac: Spec-AC-12, call: compliant, citation: "TEST-4718 PASS; merge-cleanup TEST-2923, TEST-058 PASS" }
      - { ac: Spec-AC-13, call: compliant, citation: "TEST-4719 PASS; mutation-gate GATE PASS 19 rows" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-ride-sweep.sh, line: 277,
          issue: "the new TEST-4701 case does not link the container to its image in the stub (the stub prints an empty third field), so it guards only against an image-consulting check that refuses when the image cannot be read",
          failure_scenario: "someone adds back an inheritance check that treats an unreadable or missing image as 'not inherited' (fail-open) -> the case still passes, while the build-then-run container of the label contract is skipped again on a real daemon" }
  cannot_verify:
    - { claim: "real-daemon .Created/.CreatedAt formats (docker, podman) parse via parseCreated (carried)", closes_with: "recorded docker/podman inspect transcripts fed to the stub" }
    - { claim: "the Windows Pester leg (aai-merge-cleanup.Tests.ps1) passes (carried)", closes_with: "green Windows CI on the PR head" }
    - { claim: "S4 equality (merged intake id == focus ref_id) for REF-shaped foci (carried)", closes_with: "an end-to-end ride with a CHANGE-NNNN focus" }
    - { claim: "the 3b abandon path is followed correctly by an agent (carried, prose)", closes_with: "an observed /aai-worktree cleanup run" }
    - { claim: "inheritance makes a hand-started container from a ride-labelled image removable on a real daemon (now documented behaviour, fu-ride-sweep-inherited-image-labels)", closes_with: "a disposable daemon under the isolation rules, never the owner's" }
  overall: pass
```

security_relevant: true

## Scope

- Review scope: `git diff ebf67230...c71f4669`, limited to this ride's 19 paths. This round's change is c71f4669.
- Spec: `docs/specs/SPEC-DRAFT-spec-ride-cleanup-labelled-resources.md` (L3; `frozen_sha256` re-stamped for the D5 withdrawal).
- Coaching check: the dispatch gave verification targets but no severity ratings and no excluded areas. I reviewed the full delta and re-walked the whole scope.

## Evidence run

| Command | Exit | Result |
|---|---|---|
| `env -u AAI_ROLE DOCKER_HOST=unix:///nonexistent/aai-test-no-docker.sock bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-ride-sweep.sh` | 0 | 21 PASS, "All tests passed!" |
| same wrapper, `tests/skills/test-aai-merge-cleanup.sh` (`AAI_TEST_TIMEOUT=3000`) | 0 | 115 PASS, incl. TEST-4712, 4713, 058 (1493 <= 1493), 075, 2923. The `FAIL 1 merged contract…` lines are fixture output. |
| RED check: scratch copy of c71f4669 with 5b50d5bc's `ride-sweep.mjs`, suite run directly | 1 | new TEST-4701 case FAILs ("skipped container … - its image could not be inspected") |
| `git diff b88520cc c71f4669 -- .aai/scripts/ride-sweep.mjs` | 0 | only the B-1 `removeRoot` + FAILED-line emit hunks |
| `git diff b88520cc c71f4669 -- tests/skills/test-aai-merge-cleanup.sh` | 0 | empty (stub restored) |
| grep for `inherit` / `{{.Image}}` across the ride's code, spec, TECHNOLOGY, suites | 0 | only the withdrawal note, the TECHNOLOGY sentence, the new test comment, and unrelated env-inheritance text |
| `node .aai/scripts/spec-amend.mjs list --strict` | 0 | 6 ride amendments, all unsigned-tracked by `fu-amend-ride-cleanup-labelled-resources`; 0 untracked |
| `node .aai/scripts/spec-lint.mjs --path <spec>` | 0 | LINT PASS |
| `node .aai/scripts/mutation-gate.mjs --spec <spec>` | 0 | GATE PASS 19 rows, degraded 0 |
| `node .aai/scripts/follow-ups.mjs list --ref ride-cleanup-labelled-resources --status all` | 0 | open: `fu-amend-…`, `fu-ride-sweep-inherited-image-labels` (P2), `fu-ride-sweep-origin-inert` (P3), `fu-ride-sweep-build-cache-size` (P3) |
| node byte-prefix check of decisions, EVENTS, test-runs, METRICS (ebf67230 and 3aba669d vs c71f4669; worktree EVENTS vs HEAD) | 0 | all prefix-ok (HAZ-LEDGER) |
| `git rev-parse d2e73c2b^{tree} 5b50d5bc^{tree}`; same for 3bcf9aa8 / 3aba669d | 0 | identical trees |
| `git ls-files -ci --exclude-standard` | 0 | empty (no ignored artifacts tracked) |
| `git merge-tree --write-tree --name-only HEAD main` | 0 | conflicts in 8 files (see Merge readiness) |

## Round-2 findings

- **B-2: closed.**
  - The `{{.Image}}` field, the `image:` return and the inheritance block are gone.
  - `ownedBy(info.labels, …)` and `skipReason(info.labels, …)` again read the inspected labels directly. This is the b88520cc logic.
  - The new TEST-4701 case labels the image and the container with both labels, as the label contract prescribes, and asserts the container is removed. An explicit-label container on an unlabelled image is also removed.
  - The case fails against the pre-revert sweep and passes at HEAD.
- **NB-5: closed** by the revert; the skip reason is gone with the check.
- **TECHNOLOGY.md:240-244 states what the code compares.** The rule it describes: attributed by the inspected `aai.ride=<ref>`, or by a recorded run label with the container created at or after that run's start; inherited labels count, so a container started from a ride-labelled image is attributed and removed; neither means never attributed. This matches `ownedBy` (ride-sweep.mjs:160-172).
  - INFO: "a recorded run label created at or after that run's start" puts the creation time on the label rather than the container. The paragraph's earlier sentence (line 232-233) states it correctly, so the meaning is recoverable.
- **D5 amendment withdrawn** by an appended `spec_amendment` record (2026-12-12T04:56:29Z). The earlier record is untouched. The spec text at :72 notes "withdrawn after round 2".
- **Round-1 NB-1 disposition (b):** `fu-ride-sweep-inherited-image-labels` (P2) is filed and listed open.

## Findings

### BLOCKING

None.

### NON-BLOCKING

- **NB-6 (P3): the new TEST-4701 case does not model the container-to-image link.** At `tests/skills/test-aai-ride-sweep.sh:277-296`, the stub prints an empty third inspect field. So the case fails only against an image-consulting check that refuses when the image is unreadable, as the reverted one did. A fail-open variant (an unreadable image counts as not inherited) would pass the case.
  - The current code does not read `.Image`, so a stub link could not change the current result.
  - The case is named for the behaviour it asserts (both labels shared, so the container is removed). It does not claim a universal negative.
  - Recommended disposition: (d) `accepted residual: the sweep reads no image field, so the stub cannot model the link without new code; the case fails the reverted fail-closed form; the redesign is already queued as fu-ride-sweep-inherited-image-labels, whose ride must add a linked-stub case; no bite, no false record`.

### INFO

- TEST-4719's name still overpromises (carried from round 1).
- The INFO edges from rounds 1 and 2 are unchanged: no PATHEXT on native Windows; only the owner pid is checked for live processes; a concurrent sweep gives a false FAILED; CRLF in the 3b awk.

## Merge readiness

- The ride's code, tests, docs and records are ready.
- The branch is 2 commits behind `main` (7bb38f78 #695, ef7247b6 #696). `git merge-tree` shows conflicts in:
  - `.github/workflows/skill-suite.yml`
  - `tests/skills/lib/prompt-diet-ledger.sh`
  - `tests/skills/test-aai-prompt-diet.sh`
  - `tests/skills/test-aai-hygiene-pack.sh`
  - `tests/skills/test-aai-suite-select.sh`
  - `docs/ai/EVENTS.jsonl`, `docs/ai/decisions.jsonl`, `docs/ai/tests/test-runs.jsonl`
- The resolution changes this ride's pin files: suite count, `want_growth`, the shard timeout, and suite weights and map entries from #695. It must be re-checked after the merge:
  - prompt-diet, hygiene-pack, suite-select and merge-cleanup TEST-058/2923;
  - ledgers resolved base-first (HAZ-LEDGER);
  - a delta re-check (`.aai/RECHECK_DELTA.prompt.md`; `security_relevant: true`).

## Warning dispositions (H6)

| WARNING | Disposition |
|---|---|
| NB-1 (r1) | (a) TECHNOLOGY corrected in c71f4669 + (b) `fu-ride-sweep-inherited-image-labels` P2 (filed) |
| NB-2 (r1) | (a) remediated, 5b50d5bc |
| NB-3 (r1) | (a) remediated, 5b50d5bc |
| NB-4 (r1) | (d) accepted residual: volume names are re-used only by deliberate same-name recreation inside the inspect-to-rm window; no observed bite, no false record; docker offers no conditional delete |
| NB-5 (r2) | (a) removed by the B-2 revert, c71f4669 |
| NB-6 (r3) | (d) accepted residual: the sweep reads no image field, so the stub cannot model the link without new code; the case fails the reverted fail-closed form; the redesign is already queued as fu-ride-sweep-inherited-image-labels, whose ride must add a linked-stub case; no bite, no false record |

## Next steps

1. The orchestrator records `code_review` pass (the command below).
2. Merge `origin/main`, resolve the 8 conflicts (pins re-measured, ledgers base-first), re-run the pin suites, then run the delta re-check.
3. The validator's full sweep on the merged head, plus green CI (including the Windows Pester leg), closes the carried items in cannot_verify.
