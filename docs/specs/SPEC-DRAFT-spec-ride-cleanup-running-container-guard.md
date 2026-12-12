---
id: spec-ride-cleanup-running-container-guard
type: spec
number: null
status: implementing
frozen_sha256: 6afbebaa9bd89e0d9b3e79b7d404aaf2c3f5f872c4be5dd1832993095cea25b3
mutation_gate: v1
ceremony_level: 2
links:
  requirement: ride-cleanup-running-container-guard
  intake: docs/issues/ISSUE-DRAFT-ride-cleanup-running-container-guard.md
  rfc: null
  pr: []
  commits: []
---

# The in-run test cleaner never kills a container the run did not provably start, and the ride sweep's running guard is mutation-tested

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-DRAFT-ride-cleanup-running-container-guard.md` (closes two P2 follow-ups of CHANGE-0297 / SPEC-0375, PR #697).
- Code: `.aai/scripts/lib/test-residue.sh` (`aai_residue_verify`, `aai_residue_rm`, `aai_residue_cleanup`), `.aai/scripts/ride-sweep.mjs` (`INSPECT_ARGS`, `RM_ARGS`, the per-object loop with the running guard).
- Tests: `tests/skills/test-aai-test-residue.sh` (stub CLI, TEST-3900, TEST-3903, TEST-3913), `tests/skills/test-aai-ride-sweep.sh` (stub CLI, TEST-4701, TEST-4707).
- Prior specs: `docs/specs/SPEC-0303-spec-test-residue-safe-cleanup.md` (Spec-AC-03 pins `rm -f <id>`; amended here, see D4), `docs/specs/SPEC-0375-spec-ride-cleanup-labelled-resources.md` (the ride sweep, D5 and the review round 2 B-2 decision that a container's inspected labels include its image's).
- Technology contract: `docs/TECHNOLOGY.md` (POSIX sh library, Bash 3.2 compatible suites, Node stdlib only).
- Incident: 2026-11-19, a mutation of an earlier cleanup ran without a label filter against the owner's real daemon and removed every container and volume. No test, mutation run or replay of this ride reaches a real daemon (C1).
- Registry items closed by this scope: `fu-ride-sweep-running-guard-mutation` and `fu-in-run-cleaner-rm-force-running` (both P2, ref `ride-cleanup-labelled-resources`).
- Related open items left open: `fu-ride-sweep-windows-docker-exe` and `fu-ride-sweep-no-cli-clean-noop` (P3, CLI resolution and journaling of the sweep, not removal safety).

## Implementation strategy

- Strategy: tdd
- Rationale: the change adds a safety check to code that deletes shared machine resources, the class of the 2026-11-19 data loss. Every new case is written first and observed failing on the unchanged tree (a running container with an inherited label is force-removed; a stopped container is removed with `rm -f`; the ride-sweep suite has no race fixture and no positional selector), then gets a mutation record from `mutation-run.mjs` with the daemon unreachable. The intake recorded `Implementation mode: TDD.`

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: deletion-safety code; the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/ride-cleanup-running-container-guard` on branch `fix/ride-cleanup-running-container-guard`.
- User decision: worktree (recorded before Planning, autopilot default)
- Base ref: origin/main
- Inline review scope: `.aai/scripts/lib/test-residue.sh`, `.aai/scripts/ride-sweep.mjs` (unchanged unless a test forces it), `tests/skills/test-aai-test-residue.sh`, `tests/skills/test-aai-ride-sweep.sh`, `docs/TECHNOLOGY.md`, `docs/product/test-residue-safe-cleanup.md`, `CHANGELOG.md`, the intake and this spec
- Code review required: true

## Scope

D1 (design decision: how the in-run cleaner removes a container). Three designs were weighed:
- (a) skip every running container. Safe, but a test that starts a detached container with `--label aai.test.run=$AAI_TEST_RUN_ID` and fails before stopping it would always leave it running; the in-run cleaner would no longer clean the run's own running containers.
- (b) record the container ids the run started and remove only those. The wrapper does not see the container CLI calls a test makes (tests call `docker` directly), so a recorded id would need every test to cooperate; an unrecorded container would never be cleaned. Rejected as not enforceable.
- (c) chosen: remove a stopped owned container with plain `rm <id>` (no `-f`, so the daemon refuses one that started running after the inspection), and remove a running owned container only when its `aai.test.run` label cannot have come from its image: the image the container runs is inspected by id, and the container is removed with `rm -f <id>` only when the image's `aai.test.run` label is NOT equal to the run id. Docker merges the image's labels into `.Config.Labels`, overridden by the labels given at create time; image labels are immutable for an image id. If the image does not carry the run id, the run id on the container was set when the container was created, so whoever created it claimed it for this run. If the image does carry the run id, the label may be inherited (a person ran the run's image by hand): the container is skipped and reported, never stopped or removed.
- A stopped container that inherited the run label from a run-built image and was created after the run start is removed (plain `rm`). Nothing is killed, and it cannot be told apart from the run's own build-then-run container, whose labels equal its image's under the label contract (the same reason SPEC-0375 review round 2 B-2 withdrew the image-inheritance check from the ride sweep).

D2 (the in-run container check). A new function `aai_residue_container_verb <id> <run id>` in `.aai/scripts/lib/test-residue.sh`, called by `aai_residue_cleanup` only for a container that `aai_residue_verify` already accepted. It runs one `container inspect --format '{{.State.Running}} {{.Image}}' <id>` and:
- inspection fails, or returns more than one line: skip, reason printed;
- running state exactly `false`: prints `stopped`, returns 0;
- running state anything other than `true` or `false`: skip with the reason `running state '<v>' is unreadable`;
- running state `true`: the image id must match `(sha256:)?[0-9a-f]{64}` (else skip, `image id unreadable`); then one `image inspect --format '{{index .Config.Labels "aai.test.run"}}' <image id>`; failure or more than one line: skip; equal to the run id: skip with the reason `running, and its image carries the same aai.test.run label, so the label may be inherited; not proven started by this run`; otherwise prints `proven-running`, returns 0.
The following exact lines are a contract with the mutation column of the Test Plan and must exist verbatim (indentation free):
- `true) : ;;`
- `if [ "$cv_img_label" = "$2" ]; then`
- `container) "$AAI_RESIDUE_DOCKER" rm "$2" </dev/null >/dev/null 2>&1 ;;`
- `container-running) "$AAI_RESIDUE_DOCKER" rm -f "$2" </dev/null >/dev/null 2>&1 ;;`

D3 (reporting). A skipped container prints `skipped container <id> - <reason>` and counts as skipped. A removed running container prints `deleted container <id> (label and creation time match this run; running, its run label was set when it was created)`; a stopped one keeps the existing text `deleted container <id> (label and creation time match this run)`. The dry run prints `would delete` with the same parenthesis. A removal the daemon refuses prints the existing `FAILED to delete container <id>`. The cleanup's return codes, the cap, the guard and the listing are unchanged.

D4 (pins that change, disclosed). SPEC-0303 Spec-AC-03 and its TEST-3903 pin the container removal as `rm -f <id>` and the library as holding exactly three mutating call lines and nine CLI call lines. After this scope the recorded removal of a stopped container is `rm <id>`, the library holds four mutating call lines (`rm`, `rm -f`, `volume rm`, `network rm`) and twelve CLI call lines (three listings, three ownership inspections, one running-state inspection, one image inspection, four removals). TEST-3903's expected values are updated to those numbers and its pass text names `rm <id>`; TEST-3900's count of inspections by id goes from 7 to 8 (the one owned container also gets its running-state inspection). Both are edits of expected values only; no case is removed. The `tests/skills/test-aai-test-residue.sh` stub learns plain `rm <id>` (refused for a running or racing container, like the daemon), `rm -f`, a `--format` holding `State.Running` (prints `<running> <image>` from the object's `state=` and `image=` lines), and `image inspect` of objects under `obj/image/`.

D5 (ride sweep, test and mutation only). `.aai/scripts/ride-sweep.mjs` is not changed. `tests/skills/test-aai-ride-sweep.sh` gains: a stub state `state=races` (inspected as not running; plain `rm` refused as running; `rm -f` removes it), two new cases, and a positional selector in `main` (an unknown name exits 2) so `mutation-run.mjs` isolates one case. The mutation rows target the guard line `if (kind === 'container' && info.running !== false) {` and the table entry `container: ['rm'],`.

D6 (docs). `docs/TECHNOLOGY.md` (the container daemon isolation paragraph) and `docs/product/test-residue-safe-cleanup.md` (Limits) state the rule of D1. `CHANGELOG.md` gets one `## [unreleased] — <title>` entry.

Out of scope: the ride sweep's own behaviour (already never removes a running container); volumes and networks (no running state); a recorded-id registry (D1 b); the two P3 ride-sweep follow-ups.

Companion obligations: none. No `.aai/*.prompt.md` or `.aai/AGENTS.md` bytes change and no new `.aai/**` file is added.

Constraints:
- C1. No test, mutation run, replay or role probe runs a real container CLI against a real daemon. Every case uses the suite's sentinel stub; both suites already export `DOCKER_HOST`/`CONTAINER_HOST` at `unix:///nonexistent/aai-test-no-docker.sock`, `CONTAINERD_ADDRESS` at a nonexistent path and `DOCKER_CONTEXT=default`, and put a non-daemon `docker` first on `PATH`. `mutation-run.mjs` isolates the daemon the same way. No role runs `docker`, `podman` or `nerdctl`.
- C2. An empty or malformed run id still refuses before any CLI call (TEST-3902 unchanged and green).
- C3. Mutations run only through `mutation-run.mjs`, never on a tracked file in place.
- C4. Every `rm -rf` in a touched suite acts on a literal path or a `${VAR:?}` variable.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Expected: never kill a container the run did not provably start | Spec-AC-01 | `env -u AAI_ROLE bash tests/skills/test-aai-test-residue.sh test_6780_running_inherited_label_is_skipped` | Exit 0. The running inherited-label container and the unreadable-state, unreadable-image-id and uninspectable-image containers remain, each with a skipped line, and no mutating call names them. RED pre-change. |
| Expected: stopped own containers removed without force | Spec-AC-02 | `env -u AAI_ROLE bash tests/skills/test-aai-test-residue.sh test_6781_stopped_container_plain_rm` | Exit 0. The stopped container is removed by `rm <id>`; the racing container remains with a FAILED line. RED pre-change. |
| Expected: the run's own running containers still cleaned | Spec-AC-03 | `env -u AAI_ROLE bash tests/skills/test-aai-test-residue.sh test_6782_running_create_time_label_is_removed` | Exit 0. Running containers whose image lacks the run id are removed by `rm -f <id>`. Green pre-change (non-regression), mutation-gated. |
| Seam: wrapper to library | Spec-AC-04 | `env -u AAI_ROLE bash tests/skills/test-aai-test-residue.sh test_6783_wrapper_keeps_a_hand_started_running_container` | Exit 0. The real wrapper keeps the command's exit code, removes the stopped container the command made, and keeps the running inherited one with a skipped line. RED pre-change. |
| Ride sweep running guard | Spec-AC-05 | `env -u AAI_ROLE bash tests/skills/test-aai-ride-sweep.sh test_6784_running_containers_never_touched` | Exit 0. Running and unreadable-state owned containers remain with skipped lines and no mutating call names them. RED pre-change (no selector). |
| Ride sweep plain rm | Spec-AC-06 | `env -u AAI_ROLE bash tests/skills/test-aai-ride-sweep.sh test_6785_container_started_after_inspection_survives` | Exit 0. The racing container remains, its removal call is `rm <id>` without `-f`, and a FAILED line names it. RED pre-change (no `state=races` in the stub, no selector). |
| Docs and pins | Spec-AC-07 | `env -u AAI_ROLE bash tests/skills/test-aai-test-residue.sh test_6786_docs_and_library_shape` | Exit 0. The library holds exactly one `rm -f` call line, inside the `container-running)` branch; TECHNOLOGY, the product doc and CHANGELOG state the rule. RED pre-change. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN aai_residue_cleanup runs against the stub for run X with start S and the stub holds an image labelled aai.test.run=X, a running container labelled aai.test.run=X created after S whose image is that image, a running container labelled X whose running state reads garbled, a running container labelled X whose image id reads not-an-id, and a running container labelled X whose image cannot be inspected, the cleanup SHALL exit 0, all four containers SHALL remain, the output SHALL hold one skipped container line per container naming its reason, the inherited one naming may be inherited, and the stub call log SHALL hold no rm, stop or kill call naming any of them | done | docs/ai/tdd/ride-cleanup-running-container-guard/red-TEST-6780.log, docs/ai/tdd/ride-cleanup-running-container-guard/green-TEST-6780.log, docs/ai/tdd/spec-ride-cleanup-running-container-guard/mutation-TEST-6780.txt | — | D1, D2 |
| Spec-AC-02 | WHEN the stub holds a stopped container labelled X created after S and a container labelled X created after S that inspects as not running but refuses a plain rm as running, the cleanup SHALL exit 0, the first SHALL be removed by exactly the call rm with its id and no -f, the second SHALL remain, the output SHALL hold FAILED to delete container with its id, and the log SHALL hold no rm -f call | done | docs/ai/tdd/ride-cleanup-running-container-guard/red-TEST-6781.log, docs/ai/tdd/ride-cleanup-running-container-guard/green-TEST-6781.log, docs/ai/tdd/spec-ride-cleanup-running-container-guard/mutation-TEST-6781.txt | — | D1, D3 |
| Spec-AC-03 | WHEN the stub holds a running container labelled X created after S whose image carries no aai.test.run label, and a running container labelled X whose image is labelled aai.test.run with another run id, the cleanup SHALL remove both with rm -f and their ids, and print a deleted container line naming that the run label was set when it was created for each; WHEN AAI_RESIDUE_DRY_RUN is 1 both SHALL remain with would delete lines and no removal call | done | docs/ai/tdd/ride-cleanup-running-container-guard/red-TEST-6782.log, docs/ai/tdd/ride-cleanup-running-container-guard/green-TEST-6782.log, docs/ai/tdd/spec-ride-cleanup-running-container-guard/mutation-TEST-6782.txt | — | D1, D3 |
| Spec-AC-04 | WHEN the real aai-run-tests.sh runs with AAI_TEST_DOCKER=1 and the stub a command that creates through the stub a stopped container labelled with its AAI_TEST_RUN_ID and writes a running container labelled with that id whose image is a stub image labelled with that id, and exits 3, the wrapper SHALL exit 3, the stopped container SHALL be gone after an rm call without -f, the running one SHALL remain with a skipped line, and no mutating call SHALL name it | done | docs/ai/tdd/ride-cleanup-running-container-guard/red-TEST-6783.log, docs/ai/tdd/ride-cleanup-running-container-guard/green-TEST-6783.log, docs/ai/tdd/spec-ride-cleanup-running-container-guard/mutation-TEST-6783.txt | — | D2, seam wrapper to library |
| Spec-AC-05 | WHEN ride-sweep.mjs --ref R --apply runs against the stub holding a running container labelled aai.ride=R, a running container labelled aai.test.run with a ledger run of R and a container labelled aai.ride=R whose state reads garbled, all created after the run start, and one stopped container labelled aai.ride=R, the sweep SHALL exit 0, remove the stopped one, keep the other three, print skipped container with its id and the reason running for the first two and a skipped line for the third, and the stub call log SHALL hold no rm, stop or kill call naming any of the three | done | docs/ai/tdd/ride-cleanup-running-container-guard/red-TEST-6784.log, docs/ai/tdd/ride-cleanup-running-container-guard/green-TEST-6784.log, docs/ai/tdd/spec-ride-cleanup-running-container-guard/mutation-TEST-6784.txt | — | D5 |
| Spec-AC-06 | WHEN ride-sweep.mjs --ref R --apply runs against the stub holding a container labelled aai.ride=R that inspects as not running and refuses a plain rm as running, the sweep SHALL exit 0, the container SHALL remain, the stub log SHALL hold exactly one removal call naming it and that call SHALL be rm with the id and no -f, and the output SHALL hold FAILED to delete container with its id; WHEN the test is given as the first argument of the suite only that case SHALL run, and an unknown name SHALL exit 2 | done | docs/ai/tdd/ride-cleanup-running-container-guard/red-TEST-6785.log, docs/ai/tdd/ride-cleanup-running-container-guard/green-TEST-6785.log, docs/ai/tdd/spec-ride-cleanup-running-container-guard/mutation-TEST-6785.txt | — | D5 |
| Spec-AC-07 | The non-comment lines of .aai/scripts/lib/test-residue.sh SHALL hold exactly one line calling the CLI with rm -f, and it SHALL be the container-running branch of aai_residue_rm; docs/TECHNOLOGY.md SHALL state that a running container is removed only when its image does not carry the run label; docs/product/test-residue-safe-cleanup.md SHALL name plain rm for a stopped container and the skipped inherited case; CHANGELOG.md SHALL hold an unreleased heading entry naming the running container rule; TEST-3903 SHALL pass with the D4 values | done | docs/ai/tdd/ride-cleanup-running-container-guard/red-TEST-6786.log, docs/ai/tdd/ride-cleanup-running-container-guard/green-TEST-6786.log, docs/ai/tdd/spec-ride-cleanup-running-container-guard/mutation-TEST-6786.txt, tests/skills/test-aai-test-residue.sh (TEST-3903 green in the selected run) | — | D4, D6 |

## Implementation plan

### Components

- `.aai/scripts/lib/test-residue.sh`: header item 3 names the verbs of D2; new `aai_residue_container_verb` (D2); `aai_residue_rm` gains the `container-running)` branch and its `container)` branch drops `-f` (D2 contract lines); `aai_residue_cleanup` calls the new function after `aai_residue_verify` for containers only, skips with the reason on failure, and passes `container-running` to `aai_residue_rm` and the D3 texts on `proven-running`.
- `tests/skills/test-aai-test-residue.sh`: stub extensions of D4; TEST-3900 and TEST-3903 expected values (D4); new `test_6780_running_inherited_label_is_skipped`, `test_6781_stopped_container_plain_rm`, `test_6782_running_create_time_label_is_removed`, `test_6783_wrapper_keeps_a_hand_started_running_container`, `test_6786_docs_and_library_shape`, registered in `main`.
- `tests/skills/test-aai-ride-sweep.sh`: `state=races` in the stub, positional selector in `main`, new `test_6784_running_containers_never_touched`, `test_6785_container_started_after_inspection_survives`.
- `docs/TECHNOLOGY.md`, `docs/product/test-residue-safe-cleanup.md`, `CHANGELOG.md` (D6).

### Data flows and seams

- S1: the wrapper's exported `AAI_TEST_RUN_ID` is the label value the command writes and the value the library compares with the container's and the image's label (TEST-6783 crosses it with the real wrapper).
- S2: the image id the container inspection returns is the id the image inspection reads; the stub serves both from its object files (TEST-6780, TEST-6782). Real docker's `.Image` form (`sha256:` plus 64 hex) and podman's (64 hex) both match the D2 shape; that the real daemons print those forms is a residual risk, not tested (no real daemon, C1). A form that does not match skips the container (fails safe).
- S3: real docker merges image labels into `.Config.Labels`; the stub models a container's labels directly. The inheritance itself is the documented Docker behaviour this design rests on (residual risk, not testable without a daemon).

### Edge cases

- A paused container reports `.State.Running` true: it is treated as running.
- A container whose image was removed after it started: the image inspection fails, the container is skipped.
- A running container whose label was explicitly set at create time on a run-labelled image (`docker build --label aai.test.run=X` then `docker run --label aai.test.run=X`): indistinguishable from inheritance, skipped and reported. It stays running; the ride sweep at merge also skips running containers.

## Test Plan

Every case runs against the suite's own sentinel stub; none invokes a real container CLI (C1). RED first: each new case is written and run on the unchanged tree and the run stored at `docs/ai/tdd/ride-cleanup-running-container-guard/red-TEST-<n>.log`; GREEN runs beside it; mutation records under `docs/ai/tdd/spec-ride-cleanup-running-container-guard/`, produced only by `mutation-run.mjs`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-6780 | Spec-AC-01 | integration | tests/skills/test-aai-test-residue.sh | `test_6780_running_inherited_label_is_skipped`: the four running containers of Spec-AC-01 all remain with one skipped line each, the inherited one naming may be inherited, and no rm, stop or kill call names them. RED pre-change: all four are removed with rm -f. | target `.aai/scripts/lib/test-residue.sh`; `sed:s/if \[ "\$cv_img_label" = "\$2" \]; then/if false; then/` treats an inherited label as proof and the case must fail | green |
| TEST-6781 | Spec-AC-02 | integration | tests/skills/test-aai-test-residue.sh | `test_6781_stopped_container_plain_rm`: the stopped container removed by exactly `rm <id>`; the racing container remains with a FAILED line; no rm -f in the log. RED pre-change: the call is rm -f and the racing container is removed. | target `.aai/scripts/lib/test-residue.sh`; `sed:s/(container\) "\$AAI_RESIDUE_DOCKER" rm) /$1 -f /` forces the stopped removal and the case must fail | green |
| TEST-6782 | Spec-AC-03 | integration | tests/skills/test-aai-test-residue.sh | `test_6782_running_create_time_label_is_removed`: both running containers whose image lacks the run id are removed with rm -f and a deleted line naming the create-time label; under dry run both remain with would delete lines. Pre-change the removal half is green and the deleted-line text is RED. | target `.aai/scripts/lib/test-residue.sh`; `sed:s/if \[ "\$cv_img_label" = "\$2" \]; then/if true; then/` skips every running container and the case must fail | green |
| TEST-6783 | Spec-AC-04 | integration | tests/skills/test-aai-test-residue.sh | `test_6783_wrapper_keeps_a_hand_started_running_container`: the real wrapper with AAI_TEST_DOCKER=1 and the stub; the command makes a stopped run-labelled container through the stub and writes a running one whose image carries the run id, and exits 3; wrapper exit 3, the stopped one removed by rm without -f, the running one kept with a skipped line and no mutating call naming it. RED pre-change: the running one is removed with rm -f. | target `.aai/scripts/lib/test-residue.sh`; `sed:s/true\) : ;;/true) echo stopped; return 0 ;;/` treats a running container as stopped and the case must fail | green |
| TEST-6784 | Spec-AC-05 | integration | tests/skills/test-aai-ride-sweep.sh | `test_6784_running_containers_never_touched`: the Spec-AC-05 fixture; the stopped one removed, the three others kept with skipped lines, no mutating call naming them. RED pre-change: the suite has no positional selector, so the selected run fails. | target `.aai/scripts/ride-sweep.mjs`; `sed:s/if \(kind === 'container' && info\.running !== false\) \{/if (false) {/` removes the running guard and the case must fail | green |
| TEST-6785 | Spec-AC-06 | integration | tests/skills/test-aai-ride-sweep.sh | `test_6785_container_started_after_inspection_survives`: a `state=races` container survives a plain rm refusal, the only removal call naming it is `rm <id>`, a FAILED line names it; the selector runs one case and an unknown name exits 2. RED pre-change: no selector and no race state in the stub. | target `.aai/scripts/ride-sweep.mjs`; `sed:s/container: \['rm'\],/container: ['rm', '-f'],/` forces the removal and the case must fail | green |
| TEST-6786 | Spec-AC-07 | static | tests/skills/test-aai-test-residue.sh | `test_6786_docs_and_library_shape`: exactly one non-comment `rm -f` CLI line in the library and it is the `container-running)` branch; TECHNOLOGY names `does not carry the run label`; the product doc names plain `rm` and the inherited skip; CHANGELOG has an `## [unreleased] — ` (or rolled `## [v`) heading naming the running container rule. RED pre-change. | target `docs/TECHNOLOGY.md`; `sed:s/does not carry the run label/does carry the run label/` and the case must fail | green |

RED observations: TEST-6780, TEST-6781, TEST-6783, TEST-6784, TEST-6785 and TEST-6786 are observed failing on the unchanged tree (new tests and stub extensions added, before any production or doc change) and stored under `docs/ai/tdd/ride-cleanup-running-container-guard/`. TEST-6782's removal half is green on the base by construction (the base force-removes every owned container); its deleted-line text half is RED; its mutation record proves it guards the new branch.

Residual risks (material, untested):
- S2/S3: the real daemons' `.Image` form and label inheritance are taken from Docker and podman documentation; no test reaches a real daemon (C1). A form outside the D2 shape skips (fails safe).
- A running container whose run label was set explicitly on a run-labelled image is left running and reported (D1 c); a person stops it.
- TEST-3900 and TEST-3903 change expected values (D4); their old mutation records (gitignored, local) are not replayed by this ride.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-test-residue --skill aai-ride-sweep --skill aai-run-tests --skill aai-merge-cleanup` exits 0.
- `sh -n` and `dash -n` (when present) on `.aai/scripts/lib/test-residue.sh`.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- Selected suites plus CORE between rounds; one full sweep before close with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, and no command of the ride reached a real daemon.

## Evidence contract

Per artifact: ref_id `ride-cleanup-running-container-guard`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/ride-cleanup-running-container-guard/` (RED and GREEN logs) and `docs/ai/tdd/spec-ride-cleanup-running-container-guard/` (mutation records), and the commit SHA once committed. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.

### Evidence by strategy

Strategy `tdd`: a stored RED artifact per AC-gating test under `docs/ai/tdd/`, the GREEN runs, a mutation record per Test Plan row, and the verification matrix above.
