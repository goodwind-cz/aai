# Code Review — ride-cleanup-labelled-resources (round 1, single dual-verdict pass)

```yaml
review:
  scope: "git diff ebf672303d54610372f77e12899772a8c5a76ccc...b88520cc71464b2378640091f1133b7ff5ed24da (feat/ride-cleanup-labelled-resources; two main merges excluded, ride changes only)"
  spec: docs/specs/SPEC-DRAFT-spec-ride-cleanup-labelled-resources.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/ride-sweep.mjs:160-172 (ownedBy), :182-199 (inspect by id), :471-487; TEST-4701, TEST-4702 PASS (re-run)" }
      - { ac: Spec-AC-02, call: compliant, citation: "ride-sweep.mjs:83-92, :384-417, :131-134; TEST-4703, TEST-4704 PASS" }
      - { ac: Spec-AC-03, call: compliant, citation: "ride-sweep.mjs:112-121, :424-429; aai-merge-cleanup.Tests.ps1:15-22; TEST-4705, TEST-4706 PASS" }
      - { ac: Spec-AC-04, call: compliant, citation: "ride-sweep.mjs:44-61 (only ps -a), :497; TEST-4707 PASS" }
      - { ac: Spec-AC-05, call: compliant, citation: "aai-run-tests.sh:863-877, :929-936; lib/test-residue.sh:278-375; TEST-4708, TEST-4709 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "ride-sweep.mjs:303-352, :355-377; TEST-4710, TEST-4711 PASS (see B-1: the success report is wrong on the failure path the AC fixture does not cover)" }
      - { ac: Spec-AC-07, call: compliant, citation: "merge-cleanup.mjs:45, :1278, :1334; lib/ride-sweep-step.mjs:19-38; TEST-4712, TEST-4713 PASS (re-run); deviation NB-2" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/SKILL_WORKTREE.prompt.md:312-317; TEST-4714 PASS; see NB-3" }
      - { ac: Spec-AC-09, call: compliant, citation: "ride-sweep.mjs:39, :438-440, :468-470; TEST-4715 PASS" }
      - { ac: Spec-AC-10, call: compliant, citation: "ride-sweep.mjs:413, :490-496, :357; TEST-4716 PASS" }
      - { ac: Spec-AC-11, call: compliant, citation: "aai-run-tests.sh exit paths untouched; new code ends in return 0; TEST-4717 PASS; validation r2 diff of both existing suites = 0 bytes" }
      - { ac: Spec-AC-12, call: compliant, citation: "PROFILES.yaml:222-223; TECHNOLOGY.md:220-241; suite-map.yaml aai-ride-sweep; suite-weights.tsv; prompt-diet-ledger.sh entry 267 B; TEST-4718 PASS" }
      - { ac: Spec-AC-13, call: compliant, citation: "TEST-4719 PASS; mutation-gate PASS 19 rows (validation r2)" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/ride-sweep.mjs, line: 365,
          issue: "removeRoot (apply) counts a temp root as deleted whenever its path is gone, but aai_residue_tmp_cleanup renames the root to <root>.removing.<pid> before the pinned removal and leaves it there on every late failure (lib/test-residue.sh:600-621)",
          failure_scenario: "root of R whose tree holds a read-only directory (e.g. a Go module cache, 0555 dirs) -> find -delete fails -> library prints 'kept <root>.removing.N - its pinned removal did not complete' -> sweep prints 'deleted temp root <root> (N B)', adds N to reclaimed, /aai-merge journals ride-sweep done; the renamed directory never matches ROOT_NAME again, so it is a permanent, unreported orphan. backed-by repro scratchpad/cr-ride/repro-removing-counted-deleted.sh (exit 1)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/ride-sweep.mjs, line: 480,
          issue: "a container's inspected .Config.Labels include labels inherited from its image; ownership cannot tell a label the ride set from one the image passed on. docs/TECHNOLOGY.md:241 states containers started outside the wrapper are never attributed or removed",
          failure_scenario: "a test builds an image with --label aai.ride=R; the owner later runs `docker run <that image>` by hand (or another project builds FROM it); /aai-merge of R runs `rm -f` on that container (running included)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-sweep-step.mjs, line: 30,
          issue: "returns on the first non-zero child: later refs are never swept and earlier refs' deletion details are dropped from the step detail and journal (D8 says one child per ref)",
          failure_scenario: "a merge flips docs A and B; A's sweep deletes 3 objects, B's refuses (cap) -> detail is only 'ride_sweep_refused B exit 4 (...)', and A's deletions are absent from the journal" }
      - { rank: NON-BLOCKING, file: .aai/SKILL_WORKTREE.prompt.md, line: 314,
          issue: "the 3b awk never leaves the current_focus block and its /ref_id:/ also matches scope_ref_id:; it also reads $a, which step 2 set in a different shell",
          failure_scenario: "an archived STATE whose current_focus has no ref_id line -> awk prints the ref_id of a later block (probe: 'some-other-ride'), and 3b sweeps another ride's resources with --apply" }
      - { rank: NON-BLOCKING, file: .aai/scripts/ride-sweep.mjs, line: 497,
          issue: "a volume is removed by name, and names are not unique over time; there is a window between the by-name inspect and `volume rm`",
          failure_scenario: "another actor removes and recreates a same-named volume between the inspect and the rm (milliseconds) -> the new volume is removed" }
  cannot_verify:
    - { claim: "image-label inheritance into containers makes NB-1 bite on a real daemon", closes_with: "a disposable daemon (never the owner's) under the isolation rules: build an image with --label aai.ride=X, run a container, inspect .Config.Labels" }
    - { claim: "real-daemon output formats (.Created / .CreatedAt with offsets, podman variants) parse via parseCreated", closes_with: "a recorded inspect transcript from docker and podman fed to the stub" }
    - { claim: "the Windows Pester leg (aai-merge-cleanup.Tests.ps1) passes with the new BeforeAll/AfterAll", closes_with: "a green Windows CI run on this head" }
    - { claim: "the S4 equality (merged intake id == focus ref_id) holds for REF-shaped foci", closes_with: "an end-to-end ride whose focus ref is CHANGE-NNNN (spec residual)" }
    - { claim: "the 3b abandon path is followed correctly by an agent (S6, prose)", closes_with: "an observed /aai-worktree cleanup run" }
  overall: fail
```

security_relevant: true

## Scope

- Diff: `git diff ebf67230...b88520cc` on `feat/ride-cleanup-labelled-resources`. I reviewed only this ride's changes, not the two merges of main.
- Spec: `docs/specs/SPEC-DRAFT-spec-ride-cleanup-labelled-resources.md` (frozen, L3). Intake: `docs/issues/CHANGE-0297-ride-cleanup-labelled-resources.md`.
- No coaching was found in the dispatch. The focus list is a request for depth. It does not pre-rate severity or exclude any area.

## Evidence I ran

| Command | Exit | Result |
|---|---|---|
| `env -u AAI_ROLE DOCKER_HOST=unix:///nonexistent/aai-test-no-docker.sock bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-ride-sweep.sh` | 0 | 19 PASS, 22 s |
| same wrapper, `tests/skills/test-aai-merge-cleanup.sh` | 0 | TEST-4712, 4713, 058 (1493 <= 1493), 075, 2923 PASS; 15 min. The `FAIL 1 merged contract…` lines are fixture output. |
| B-1 repro: scratch sandbox, sentinel stub, `AAI_RESIDUE_IN_TEST=1`, `DOCKER_HOST` unreachable | 1 | `deleted temp root …/aai-tr-0123abcd (76 B)` printed; `aai-tr-0123abcd.removing.7767/ro/file` survives |
| awk probe of the 3b line on two scratch STATE files | 0 | prints `some-other-ride` and `other-ride` (NB-3) |
| byte-prefix check of `decisions.jsonl`, `EVENTS.jsonl`, `test-runs.jsonl`, `METRICS.jsonl` (merge base vs HEAD) | 0 | all `prefix-ok` (HAZ-LEDGER) |

## Answers to the safety focus

- **Can a foreign object or directory be removed?** One way only: NB-1, inherited image labels on containers. Each listing carries a label filter. Each object is then inspected by full id, must match the label exactly, and is removed with a single-object verb. Images are attributed by `aai.ride` only. A temp root needs all of the following:
  - a name of the form `aai-tr-<8 hex>`;
  - not a symlink;
  - marker line 2 equal to `ride=<ref>`;
  - a valid owner line and a dead owner pid.
  
  After that, the library's own checks still apply: the base must be the sandbox (in a test), not `/` and not HOME; the root's uid, its pinned identity and the marker mtime are checked; the removal runs through a pinned `find -xdev`. The sweep itself has no `rmSync`, `rmdirSync` or `unlinkSync`.
- **Can an empty or malformed filter or ref reach a CLI call?** No. Three layers stop it:
  - `parseArgs` refuses a value that looks like a flag;
  - `rideRefValid` checks the ref grammar;
  - `listIds` re-checks with `labelValueOk`.
  
  Ledger run ids are checked against `RUN_ID_SHAPE` before they become filter values. In a test context, a CLI without the sentinel exits 3 before any call.
- **Single-object, re-inspected, capped?** Yes. The cap is 50 Docker candidates after de-duplication and 50 attributed roots. Either one going over refuses the whole run with exit 4 before any inspect or remove.
- **Exit codes:** unchanged. The new wrapper code only sets variables, and `aai_residue_ride_record` always returns 0. The new return-2 path in `aai_residue_tmp_create` is reachable only with an invalid 4th argument, which the wrapper never passes.
- **`/aai-merge` fail-safe:** yes. A refusal or crash of the child gives `retained` and never changes the engine's exit code. A kept worktree gives `kept_with_worktree` and no child is spawned. Plan mode spawns nothing.
- **Portability:** the library additions are POSIX: `case`, `grep -Eqx` and here-docs. No new code in the wrapper or library needs bash. They are `set -u` safe (variables initialised before use, `${x:-}` guards).
- **TOCTOU:** containers, networks and images are addressed by full id. Volumes are addressed by name (NB-4). The temp-root removal uses the library's pinned rename and inode check. The new gap is how that failure path is reported (B-1).
- **Test isolation:** both shell suites export the four unreachable-daemon variables and put PATH-first recorders in place before their first case. The Pester file sets and restores `AAI_RESIDUE_IN_TEST` and `DOCKER_HOST`. Mutated copies live under the scratch root, and `rm -rf` is only used as `"${SCRATCH:?}"`.

## Findings

### BLOCKING

**B-1: a failed temp-root removal is reported as deleted.** At `.aai/scripts/ride-sweep.mjs:365-372`, after the `sh` child returns, `removeRoot` returns `deleted` as soon as `lstat(entry.root)` fails. `aai_residue_tmp_cleanup` first runs `mv "$tc_root" "$tc_root.removing.$$"` (`lib/test-residue.sh:600`). Three later failures leave that renamed directory in place, each with a `kept <root>.removing.N - …` line:
- a mount appears (:604-606);
- `find -delete` fails (:608-621);
- the identity changes (:626-628).

A final `rmdir` failure (:630) prints `FAILED to delete temp root …` instead. The sweep checks for disappearance before it reads those lines. Effects:
- It prints a false `deleted temp root <root> (N B)` and adds N to the reclaimed total.
- `/aai-merge` journals `ride-sweep done`.
- `ROOT_NAME` is anchored to the full name `^aai-tr-[0-9a-f]{8}$`, so no later sweep ever sees the renamed directory.

Read-only trees inside a temp root are common, for example `go mod download`, which writes 0444 files in 0555 directories.

- backed-by: repro `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/cr-ride/repro-removing-counted-deleted.sh` (exit 1).
- Concrete fix, in `removeRoot` apply mode:
  1. First collect the library's `kept …` and `FAILED to delete …` lines, and check whether any `entry.root + '.removing.'` sibling exists in `entry.base` (`fs.readdirSync(entry.base).some(n => n.startsWith(entry.name + '.removing.'))`).
  2. Return `deleted` only when the root is absent, there is no such sibling, and no `kept` or `FAILED` line was printed.
  3. Otherwise return `{ state: 'failed' }`. Print `FAILED to delete temp root <root> (left at <root>.removing.N: <library reason>)`, count it in `failed`, and add nothing to reclaimed.
  4. Add a case to TEST-4710: a root of R holding a `chmod 555` subdirectory with a file must report FAILED, with `failed 1` and `reclaimed 0`.
  5. Record a spec amendment, additive with disclosure: D6's sentence that absence decides becomes "absent and no moved-aside remainder and no kept or failed line".

### NON-BLOCKING (each with a recommended disposition)

- **NB-1 (P2): inherited image labels.** At `ride-sweep.mjs:480` and `docs/TECHNOLOGY.md:241`, Docker copies image labels into a container's `.Config.Labels`. So a container started outside the wrapper from a ride-labelled image (a manual `docker run`, or an image built FROM it) is attributed to the ride and removed with `rm -f`. The TECHNOLOGY sentence "never attributed and never removed" is then a false guarantee.
  - Disposition: (a) fix the TECHNOLOGY.md sentence in this change to say what the code compares. Something like: "objects whose inspected labels, including labels inherited from an image, carry `aai.ride=<ref>` are removed".
  - Plus (b) file `fu-ride-sweep-inherited-image-labels` (P2). For a container, compare its `aai.ride` with the labels of its image (`.Image`) and skip or report when the label is only inherited.
- **NB-2 (P3): first refusal stops the other refs.** At `lib/ride-sweep-step.mjs:30`, the early return skips later refs and drops the details of earlier refs. Disposition (a), fix in the tree: continue the loop, set `retained = true`, and push `refusalDetail(ref, r)` into `parts`, so every ref is swept and recorded. This matches D8's "one child per ref".
- **NB-3 (P3): the 3b ref lookup can read another block.** At `.aai/SKILL_WORKTREE.prompt.md:314`, use the same block-bounded awk as `aai_residue_ride_ref`. It stops at the next top-level key, anchors on `^[ \t]+ref_id:`, and strips quotes. Also name the archive path the way step 2 writes it (`docs/ai/archive/worktrees/STATE-[task-name]-[timestamp].yaml`) rather than `$a`, which step 2 set in another shell.
  - Today, an empty `$a` and a quoted value both refuse (exit 2, safe; validation NB-3 already covered the quoted case). The block overrun is the only path where the ref comes from another block and an `--apply` follows.
  - Disposition: (a) remediate in tree (prompt-diet credit re-measured), or (b) file `fu-worktree-3b-ref-read`.
- **NB-4 (P3): volume removal by name.** At `ride-sweep.mjs:497`, the window between inspect and `volume rm` is milliseconds, and the docker CLI has no conditional delete.
  - Recommended disposition: (d) `accepted residual: volume names are re-used only by deliberate same-name recreation inside the inspect-to-rm window; no observed bite, no false record; docker offers no conditional delete`.

### INFO (does not gate)

- **TEST-4719 name.** The test is named "no single dropped check removes a foreign object". Its "foreign" means another ride or unlabelled, and it covers three drops. Dropping the run-start comparison alone, with the filter honoured, removes an object of the ride's own run that the spec says is not owned (`scratchpad/cr-ride/repro-4719-name-overpromise.sh`). TEST-4702's mutation already guards that drop. Consider "foreign (other ride or unlabelled)" in the name.
- **Windows native.** `resolveCli` ignores PATHEXT, so the Docker part never runs natively on Windows (it fails safe: one NOTE). Under WSL it is unaffected.
- **Live child processes.** The sweep checks only the owner pid. An orphaned test process still holding the marker on fd 9 is not checked, unlike the in-run `proc_cleanup`. This only matters after the wrapper has died.
- **Branch behind main.** The branch is one commit behind `origin/main` (569ac67e). Merge before the PR. The ledgers are clean prefixes of the merge base.

## Warning dispositions (H6)

| WARNING | Recommended disposition |
|---|---|
| NB-1 | (a) correct TECHNOLOGY.md:241 in tree, plus (b) `fu-ride-sweep-inherited-image-labels` P2 (orchestrator records it) |
| NB-2 | (a) remediate in tree |
| NB-3 | (a) remediate in tree, or (b) `fu-worktree-3b-ref-read` P3 |
| NB-4 | (d) accepted residual: volume names are re-used only by deliberate same-name recreation inside the inspect-to-rm window; no observed bite, no false record; docker offers no conditional delete |

## Next steps

1. Fix B-1 RED-first: add the TEST-4710 read-only-subdirectory case, watch it fail, then apply the fix. Record the D6 amendment.
2. Apply NB-2 and the NB-1 TECHNOLOGY sentence in the tree; record dispositions for NB-1 (follow-up), NB-3 and NB-4.
3. Re-review the changed area: re-run the ride-sweep and merge-cleanup suites and mutation-gate replay for TEST-4710.
