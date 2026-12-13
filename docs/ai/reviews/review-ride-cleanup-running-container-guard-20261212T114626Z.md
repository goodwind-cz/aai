# Code review — ride-cleanup-running-container-guard

```yaml
review:
  scope: origin/main...HEAD (head dff9e112, branch fix/ride-cleanup-running-container-guard)
  spec: docs/specs/SPEC-0376-spec-ride-cleanup-running-container-guard.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/test-residue.sh:173-201 (aai_residue_container_verb), :294-298 (skip on failure); TEST-6780 green, mutation-TEST-6780 RED" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/test-residue.sh:208 (container) plain rm); TEST-6781 green, mutation-TEST-6781 RED" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/test-residue.sh:209 (container-running) rm -f), :299-302 (note text); TEST-6782 green incl. dry run, mutation-TEST-6782 RED" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-6783 (real aai-run-tests.sh, AAI_TEST_DOCKER=1, stub) green, mutation-TEST-6783 RED" }
      - { ac: Spec-AC-05, call: compliant, citation: "tests/skills/test-aai-ride-sweep.sh test_6784; ride-sweep.mjs:505 guard unchanged; mutation-TEST-6784 RED" }
      - { ac: Spec-AC-06, call: compliant, citation: "tests/skills/test-aai-ride-sweep.sh test_6785 + main() selector (unknown name exits 2); ride-sweep.mjs:57 RM_ARGS ['rm']; mutation-TEST-6785 RED" }
      - { ac: Spec-AC-07, call: compliant, citation: "TEST-6786 + TEST-3903 (4 mutating / 12 CLI lines) green; docs/TECHNOLOGY.md:186-192 (rule at :189), docs/product/test-residue-safe-cleanup.md:83-93 (rule at :86), CHANGELOG.md:33" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-test-residue.sh, line: 1360,
          issue: "TEST-6780 asserts only a generic 'skipped container <id> - ' line for the unreadable-image-id (hexid 63) and uninspectable-image (hexid 64) containers, and no mutation row targets the image-id shape check (test-residue.sh:186); deleting that check leaves every test green because the image inspection then fails and skips anyway",
          failure_scenario: "a later edit removes or weakens the grep -Eqx image-id shape check; the container is still skipped today via the failing image inspect, so nothing bites, but the defense-in-depth layer can disappear unnoticed" }
  cannot_verify:
    - { claim: "Real docker/podman/nerdctl merge image labels into .Config.Labels with create-time labels overriding (the D1 c inheritance argument)",
        closes_with: "documented engine behaviour or a disposable-daemon probe (forbidden by C1 here; spec residual risk S3)" }
    - { claim: "Real daemons print .Image as (sha256:)?<64 hex> and image inspect of that id returns the same label map, including the containerd image store where .Image may be an index digest",
        closes_with: "a probe against a disposable daemon (C1 forbids it; spec residual risk S2). Unreadable id skips (fail-safe); a label read that exits 0 with a wrong value would fail open toward rm -f" }
    - { claim: "Plain rm (no -f) is refused for running/paused/restarting containers by docker, podman and nerdctl",
        closes_with: "engine documentation / disposable-daemon probe; the stub models only the refusal" }
  overall: pass
```

security_relevant: true

## Scope and inputs

- Scope: `git diff origin/main...HEAD`, head `dff9e112`, worktree `/Users/ales/Projects/aai-worktrees/ride-cleanup-running-container-guard`, `worktree.user_decision: worktree`. `git status --porcelain` showed only the run-ledger appends (`docs/ai/EVENTS.jsonl`, `docs/ai/tests/test-runs.jsonl`), outside the review scope.
- Spec: frozen `SPEC-0376-spec-ride-cleanup-running-container-guard.md` (D1-D6, C1-C4); intake `ISSUE-0155-ride-cleanup-running-container-guard.md`; validation `VALIDATION-20261212T1150Z` (PASS).
- Dispatch note: the dispatch prompt named focus questions (deletion safety, fail-safe defaults, the label-inheritance reasoning, test/mutation meaning). They are questions, not pre-rated findings and no exclusion; the full scope was reviewed regardless.

## Evidence run by the reviewer (stubs only, no daemon)

- `DOCKER_HOST=unix:///nonexistent/aai-test-no-docker.sock env -u AAI_ROLE bash tests/skills/test-aai-test-residue.sh` exit 0 (all pass, incl. TEST-3900, TEST-3903, TEST-6780..6783, TEST-6786).
- Same isolation, `bash tests/skills/test-aai-ride-sweep.sh` exit 0 (incl. TEST-6784, TEST-6785).
- `sh -n` and `dash -n` on `.aai/scripts/lib/test-residue.sh`: ok.
- `node .aai/scripts/mutation-gate.mjs --spec <spec>`: `GATE PASS: 7 row(s) satisfied degraded=0`. All seven records `verdict: RED` with the Test Plan's declared mutation.
- No docker, podman or nerdctl was run.

## AC walk

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | `aai_residue_container_verb` skips on inspect failure, multi-line, state not `true`/`false`, image id not matching the D2 shape, image inspect failure/multi-line, and image label equal to the run id. TEST-6780 covers inherited, garbled, not-an-id, uninspectable; no mutating call names them. |
| Spec-AC-02 | compliant | `container)` branch is plain `rm "$2"`; TEST-6781 asserts `rm <id>` exactly, the `state=races` container survives with FAILED, no `rm -f` in the log. |
| Spec-AC-03 | compliant | `proven-running` maps to `container-running` (`rm -f`) and the D3 note; TEST-6782 covers no-label image and other-run image, plus dry run with no removal call. |
| Spec-AC-04 | compliant | TEST-6783 through the real wrapper: exit 3 kept, stopped container removed by exactly one plain `rm`, running inherited one kept with skipped line, no `rm -f`. |
| Spec-AC-05 | compliant | `ride-sweep.mjs` unchanged; TEST-6784 fixture matches the AC (two running, one garbled, one stopped); mutation of the guard line is killed. |
| Spec-AC-06 | compliant | TEST-6785: one removal call, plain `rm <id>`, FAILED line; positional selector added to `main` with exit 2 for an unknown name; RM_ARGS mutation killed. |
| Spec-AC-07 | compliant | exactly one non-comment `rm -f` CLI line, in `container-running)`; D2 contract lines present verbatim (`true) : ;;`, `if [ "$cv_img_label" = "$2" ]; then`, both `rm` branch lines); TEST-3903 values 4/12 per D4; docs and CHANGELOG state the rule. |

Deviations from the frozen spec: none in behaviour. One post-freeze Links-section wording amendment (unsigned, tracked by P2 `fu-amend-ride-cleanup-running-con-aa111c`; verified present in the spec text) — no AC or behaviour change; owner sign-off remains owed before close (validation NB-1).

## Deletion-safety analysis

- Only two removal verbs touch containers. A stopped container (state exactly `false`) gets plain `rm`, which the engine refuses for a container that runs, so any misreading toward "stopped" (paused on podman reports Running=false, CRLF-terminated output, a race after inspection) degrades to a refusal, not a kill. This is the strongest property of the design: the stopped path is safe independent of the state read.
- `rm -f` is reachable only via `proven-running`, which requires: ownership verify (label equal + created after start), state exactly `true`, an id-shaped image, a successful single-line image inspection, and an image label not equal to the run id. Every read failure skips. Callers: `aai_residue_rm` is only called from `aai_residue_cleanup` with `rc_verb` (grep over `.aai` and `tests`).
- Inheritance reasoning is sound under the documented merge semantics: container labels = image labels overlaid by create-time labels, both immutable after creation, and the image is addressed by id. If the image's value is not the run id, the container's value equal to the run id can only come from create time. `docker commit` of a run container produces an image carrying the run id, so containers from it are skipped. The one fail-open direction is an image inspection that exits 0 but prints a value other than the true label (listed in cannot_verify; no concrete engine known to do this).
- Accepted by design (D1): a running container created with an explicit run label on a run-labelled image is left running; a stopped hand-run container from a run image created after the run start is removed with plain `rm` (nothing killed).
- The ride sweep has a single mutating call site (`ride-sweep.mjs:521`) behind the `info.running !== false` guard; the test name "never touched" is backed by that single site plus the killed mutation, so it is not an unproven universal negative.

## Findings

### NON-BLOCKING

- NB-1 (P3). `tests/skills/test-aai-test-residue.sh:1360` — TEST-6780 checks only a generic skipped line for the not-an-id and uninspectable-image containers, and no mutation row targets the image-id shape check at `.aai/scripts/lib/test-residue.sh:186`. Removing that check keeps every test green (the image inspection then fails and skips). No bite today: both paths still skip.
  Disposition (recommended): (d) `accepted residual: P3 assurance-strength — the image-id shape check is defense in depth behind a fail-closed image inspection; no observed bite and no false record.` Alternative if the orchestrator prefers: remediate in tree by asserting the two reason texts (`image id 'not-an-id' is unreadable`, `could not be inspected`).

### INFO

- The multi-line-output skip branches (container state and image label) are not exercised by a stub case; they only make the check stricter.

## cannot_verify

See the YAML block: engine label-merge semantics (S3), the real `.Image` form and label read including the containerd image store (S2), and engine refusal of plain `rm` on a running container. All three require a real daemon, which C1 forbids; the spec already discloses S2/S3 as residual risks.

## Next steps

- Orchestrator records NB-1's disposition (accepted residual (d) as quoted above, or remediate in tree).
- Owner sign-off (or standing-decision handling) for `fu-amend-ride-cleanup-running-con-aa111c` before close.
- Stage this report with the scope's next commit.
