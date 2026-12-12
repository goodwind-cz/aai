# Code Review — ride-cleanup-labelled-resources (round 2, single dual-verdict pass)

```yaml
review:
  scope: "round-1 scope (git diff ebf672303d54610372f77e12899772a8c5a76ccc...HEAD, ride changes only) re-reviewed at HEAD 3bcf9aa82f79d748a4b616595d65288cce2ebe0c; delta = remediation commit d2e73c2b + merge 3bcf9aa8 resolution of tests/skills/lib/prompt-diet-ledger.sh and tests/skills/test-aai-prompt-diet.sh"
  spec: docs/specs/SPEC-DRAFT-spec-ride-cleanup-labelled-resources.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "ride-sweep.mjs:160-172 ownedBy, :488-513; TEST-4701 (both cases) PASS; fixture containers use an unlabelled image. Deviation: amended D5 conflicts with the D14 label contract (B-2)" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-4703, TEST-4704 PASS (unchanged code)" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-4705, TEST-4706 PASS" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-4707 PASS; the added image inspect call is non-mutating" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-4708, TEST-4709 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "ride-sweep.mjs:355-386 removeRoot; TEST-4710 incl. the new read-only case, TEST-4711 PASS; probes: pre-rename kept -> kept, success -> deleted, read-only -> failed" }
      - { ac: Spec-AC-07, call: compliant, citation: "lib/ride-sweep-step.mjs:19-50; single-ref refusal detail byte-identical to round 1; TEST-4713 (step) PASS; merge-cleanup TEST-4712/4713 not re-run this round (validator sweep)" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/SKILL_WORKTREE.prompt.md:312-318; TEST-4714 PASS; awk probed on 11 STATE layouts" }
      - { ac: Spec-AC-09, call: compliant, citation: "TEST-4715 (both) PASS" }
      - { ac: Spec-AC-10, call: compliant, citation: "TEST-4716 (both) PASS" }
      - { ac: Spec-AC-11, call: compliant, citation: "TEST-4717 PASS" }
      - { ac: Spec-AC-12, call: compliant, citation: "TEST-4718 PASS; prompt-diet suite PASS (86240); SKILL_WORKTREE 14699 -> 15104 B measured" }
      - { ac: Spec-AC-13, call: compliant, citation: "TEST-4719 PASS" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/ride-sweep.mjs, line: 488,
          issue: "NB-1 remediation drops a container's aai.ride / aai.test.run label whenever its image carries the same value; equal-valued explicit labels cannot be told from inherited ones, and the documented label contract (TECHNOLOGY.md:222-224) makes them equal",
          failure_scenario: "a test in run X of ride R does `docker build --label aai.ride=R --label aai.test.run=X` and then `docker run --label aai.ride=R --label aai.test.run=X <img>`; the run dies before in-run cleanup -> ride-sweep --ref R --apply prints 'skipped container <id> - aai.ride label inherited from its image', the ride's own container stays forever, and on a real daemon `image rm` of the owned image fails (in use by that container). backed-by repro scratchpad/cr2/repro-own-container-skipped-as-inherited.sh (exit 1)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/ride-sweep.mjs, line: 512,
          issue: "skip reason says 'aai.ride label inherited' even when only aai.test.run was shared with the image",
          failure_scenario: "container labelled only aai.test.run=X on an image labelled aai.test.run=X -> reason names the wrong label" }
  cannot_verify:
    - { claim: "real docker refuses `image rm <id>` while a stopped container uses the image, so B-2 also turns the image into a permanent FAILED line", closes_with: "a disposable daemon under the isolation rules (never the owner's)" }
    - { claim: "podman's and nerdctl's `{{.Image}}` are of the form sha256:<64 hex> (if podman prints a bare hex id or nerdctl prints a name, every owned container is skipped as 'its image could not be inspected')", closes_with: "recorded podman/nerdctl inspect transcripts; moot if the B-2 fix reverts the check" }
    - { claim: "real-daemon .Created/.CreatedAt formats parse (carried from round 1)", closes_with: "recorded docker/podman inspect transcripts" }
    - { claim: "the Windows Pester leg passes (carried from round 1)", closes_with: "green Windows CI on this head" }
    - { claim: "S4 equality for REF-shaped foci (carried)", closes_with: "an end-to-end ride with a CHANGE-NNNN focus" }
    - { claim: "merge-cleanup TEST-4712/4713/058/075/2923 still pass after the step-lib refactor and stub change", closes_with: "the validator's sweep on this head" }
  overall: fail
```

security_relevant: true

## Scope

- Same review scope as round 1 (base `ebf67230`, the ride's own paths), re-reviewed at HEAD `3bcf9aa8`. The delta is the remediation commit `d2e73c2b` and the main-merge `3bcf9aa8` (resolution of `prompt-diet-ledger.sh` and `test-aai-prompt-diet.sh`).
- Spec: `docs/specs/SPEC-DRAFT-spec-ride-cleanup-labelled-resources.md`, with three new post-freeze amendments (D5, D6, D8), each unsigned and tracked by `fu-amend-ride-cleanup-labelled-resources`.
- Coaching check: the dispatch listed focus questions but did not pre-rate severity or exclude any area. I reviewed the full delta.

## Evidence run

| Command | Exit | Result |
|---|---|---|
| `env -u AAI_ROLE DOCKER_HOST=unix:///nonexistent/aai-test-no-docker.sock bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-ride-sweep.sh` | 0 | 21 PASS, including the new TEST-4701 inheritance case, the new TEST-4713 step case and the new TEST-4710 read-only case |
| same wrapper, `tests/skills/test-aai-prompt-diet.sh` | 0 | TEST-012: 86240 equals the independent re-sum |
| `node .aai/scripts/spec-amend.mjs list --strict` | 0 | 5 ride amendments, all unsigned-tracked; no untracked or unclassified ones |
| `node .aai/scripts/spec-lint.mjs <spec>` | 0 | clean |
| B-2 repro (suite stub, sentinel, unreachable DOCKER_HOST) | 1 | the ride's own container is skipped as "inherited" |
| B-1 path probe (`scratchpad/cr2/probe-b1-paths.sh`) | 0 | pre-rename kept gives kept/0 failed; a clean removal gives deleted; the read-only root gives failed with `left at …removing.N: not empty after the pinned removal` and reclaimed 0 |
| 3b awk probe over 11 STATE layouts | 0 | see NB-3 below |
| `/usr/bin/wc -c` of SKILL_WORKTREE at 93d428f4 and at HEAD | 0 | 14699 and 15104 bytes: +405 B, matching the ledger entry |

## Round-1 findings

- **B-1: closed.** `removeRoot` (`ride-sweep.mjs:355-386`) now returns `deleted` only when three things hold: the root is absent, there is no `<name>.removing.*` sibling in its base, and the library printed no `kept` or `FAILED` line.
  - A root the library keeps before the move-aside stays present. Examples are verify failures, a mount, an unreadable identity, or "could not be moved aside". With a `kept` line and the root still present, the result falls through to `kept`, not `failed`. The probe confirmed this with a marker older than the run start.
  - The identity-mismatch branches (`test-residue.sh:564-571`) are not reachable from the sweep, because it passes only four arguments.
  - Every failure after the rename leaves the root absent and a sibling present, so the result is `failed` with 0 bytes.
  - Residual edge cases (INFO): if two sweeps of the same ref run at the same time, or something else removes the root, the losing sweep reports a false `failed`, with a "left at <root>" path that no longer exists. This errs in the safe direction. The reason extraction `/\((.*)\)$/` also loses text when the path holds `(`; that is cosmetic.
- **NB-1: the remediation introduced B-2 (below).** The TECHNOLOGY.md sentence now describes the new rule, but the rule itself breaks the label contract written a few lines earlier in that same paragraph.
- **NB-2: closed.** `sweepOne` gives each ref its own child. A refusal sets `retained` and its detail is kept alongside the other refs' results, in sorted ref order (TEST-4713). For a single ref, the detail is the same string as in round 1, so Spec-AC-07's refusal wording (refusal text plus exit code) still holds. The `if (res.status === 'retained')` guard is always true; that is harmless.
- **NB-3: closed.** The awk stays inside the `current_focus` block and anchors on `^[ \t]+ref_id:`. It strips quotes, and `$a` is now named in the same block as the step 2 archive path. Probe results:
  - Return `my-ride` correctly: unquoted, double-quoted and single-quoted values; `current_focus` as the last block; blank or comment lines in between; and a preceding `scope_ref_id:` line.
  - Return a value that `rideRefValid` refuses (exit 2): no `ref_id` in the block, a flow mapping, `null`, an inline `# comment`, and CRLF line endings (`my-ride\r`).
  - These all fail safe. INFO: CRLF is not stripped. STATE is written by `state.mjs` with LF line endings and archived with `cp`, so CRLF is unlikely. No test exercises the awk; TEST-4714 is static only.
- **NB-4: the disposition holds.** Accepted residual: "volume names are re-used only by deliberate same-name recreation inside the inspect-to-rm window; no observed bite, no false record; docker offers no conditional delete".

## Findings

### BLOCKING

**B-2: the inheritance check skips the ride's own containers.** `.aai/scripts/ride-sweep.mjs:488-513`. The rule is "a ride or run label that the container shares with its image does not count". Docker merges image labels into `.Config.Labels`, and a label set explicitly on `docker run` with the same value is indistinguishable from an inherited one.

`docs/TECHNOLOGY.md:222-224` instructs tests to label the containers, volumes, networks and images they create with `aai.ride=$AAI_RIDE_REF`, next to `aai.test.run`. So a test that builds an image and runs a container from it in the same run always produces a container whose two labels equal its image's. That container is never attributed. On a real daemon, the owned image's `image rm` then fails because the image is still in use. Both stay, and every later sweep reports the image as FAILED.

This is a regression from round-1 behaviour, on the exact use pattern the contract prescribes. Its direction is safe: residue is left, and nothing foreign is removed.

The TECHNOLOGY sentence also says the run-label route is separate ("or by a recorded run label created at or after that run's start"). The code strips a shared `aai.test.run` too, so the sentence does not state what the code compares.

- backed-by: repro `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/cr2/repro-own-container-skipped-as-inherited.sh` (exit 1).
- Concrete fix, which is round 1's recommended NB-1 disposition:
  1. Revert the inheritance block (`ride-sweep.mjs:488-509`), the `{{.Image}}` field in `INSPECT_ARGS.container` (`:51`) and `image: parts[2]` (`:198`).
  2. Replace the TECHNOLOGY.md sentence with one that says what the code compares. Suggested wording: "a container's inspected labels include labels inherited from its image, so a container started from a ride-labelled image is attributed to that ride and removed".
  3. Withdraw the D5 amendment by appending a reversing `spec_amendment` record. Do not rewrite the earlier record.
  4. Turn the repro into a TEST-4701 case: image and container both labelled `aai.ride=R` and `aai.test.run=X`, and the container is removed.
  5. Drop the new test's `ca` and `cd` expectations.
  6. File `fu-ride-sweep-inherited-image-labels` (P2) for a design that can tell the two apart. One candidate: record each run's end in the ledger (D9), and count a shared label only for containers created inside a recorded run window.
  
  Do not keep a narrower variant of the current rule unless it has a test where image and container share both labels in one run.

### NON-BLOCKING

- **NB-5 (P3): the skip reason can name the wrong label.** `ride-sweep.mjs:512` prints "aai.ride label inherited from its image" even when only `aai.test.run` was shared. Disposition: (a) this goes away with the B-2 revert. If the check is kept in another form, the reason should name the key that was shared.

### INFO

- TEST-4719's name still overpromises (round-1 INFO), unchanged.
- The merge resolution is correct: `want_growth` 86240 = 85208 + 627 (feedback-upsert, main) + 405 (this ride). The `rh_now - 405` subtraction is present, and the ledger entry's measurement matches `/usr/bin/wc -c`.

## Warning dispositions (H6)

| WARNING | Disposition |
|---|---|
| NB-1 (round 1) | superseded by B-2. Its round-1 disposition (a) TECHNOLOGY correction plus (b) `fu-ride-sweep-inherited-image-labels` P2 is the B-2 fix |
| NB-2 (round 1) | (a) remediated in tree, `d2e73c2b` |
| NB-3 (round 1) | (a) remediated in tree, `d2e73c2b` |
| NB-4 (round 1) | (d) accepted residual: volume names are re-used only by deliberate same-name recreation inside the inspect-to-rm window; no observed bite, no false record; docker offers no conditional delete |
| NB-5 (this round) | (a) removed by the B-2 fix |

## Next steps

1. Fix B-2 RED-first: add the repro as a TEST-4701 case, watch it fail at HEAD, apply the revert, then correct the TECHNOLOGY sentence and the D5 amendment record.
2. Have the orchestrator file `fu-ride-sweep-inherited-image-labels` (P2).
3. Round 3: re-run the ride-sweep suite and the merge-cleanup suite (or confirm them in the validator's sweep), plus a mutation-gate replay for TEST-4701.
