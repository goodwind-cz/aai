---
id: spec-detached-sweep-test-runs
type: spec
number: null
status: implementing
frozen_sha256: 9cc3189e89ee41a2a4d9c84c0df953868ef12fcd964141fb5b877481f4ddce37
mutation_gate: v1
ceremony_level: 2
links:
  requirement: detached-sweep-test-runs
  intake: docs/issues/ISSUE-DRAFT-detached-sweep-test-runs.md
  rfc: null
  pr: []
  commits: []
---

# A detached sweep records its run outside the tracked tree; TEST-443 reads the registry once and names a failed read

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-DRAFT-detached-sweep-test-runs.md` (follow-ups `fu-detached-sweep-test-runs-dirty`, `fu-follow-ups-test443-empty-json`).
- Prior art: `docs/specs/SPEC-0349-spec-detached-proof-uninitialized-gitlink.md` (same proof handoff, TEST-5109/5440 fixtures), `docs/specs/SPEC-0137-spec-suites-must-not-touch-the-shipping-repo.md` (D2/AC-02: the tracked append-only run ledger), `docs/specs/SPEC-0179-spec-test-framework-sweep.md` (TEST-443).
- Code: `tests/skills/test-framework.sh` (run ledger append), `.aai/scripts/check-role-output.mjs` `verifyValidationProof` (proof side unchanged; publication-side ledger rule added by amendment, D5), `.aai/SUBAGENT_PROTOCOL.md` merge protocol step 1, `tests/skills/test-aai-follow-ups.sh` `test_032_spec_test_framework_sweep_closure_is_real`.
- Technology contract: `docs/TECHNOLOGY.md` (Bash 3.2 and GNU Bash for suites, Node stdlib only).
- Registry scan: `node .aai/scripts/follow-ups.mjs list` was scanned for the subjects (run ledger, detached proof, TEST-443). The open TEST-021 FIFO item concerns a different test and mechanism and is not touched here.

## Registry items closed by this scope

- fu-detached-sweep-test-runs-dirty
- fu-follow-ups-test443-empty-json


## Implementation strategy

- Strategy: tdd
- Rationale: both defects are observable through real processes: the framework run in a real detached Git checkout, and TEST-443 driven through a counting wrapper and a failing stub. Each new behavior is observed RED on the pre-change tree first. Guard rows (the attached path, and the checker's refusal of tracked dirt) are green before the change by design and prove their bite through recorded mutations.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `fix/detached-sweep-test-runs`; fixtures live under mktemp directories.
- User decision: undecided
- Base ref: main
- Worktree branch/path: `fix/detached-sweep-test-runs` at `/Users/ales/Projects/aai-worktrees/detached-sweep-test-runs`.
- Inline review scope: `.aai/scripts/check-role-output.mjs`, `tests/skills/test-framework.sh`, `.aai/scripts/aai-run-tests.sh`, `.aai/SUBAGENT_PROTOCOL.md`, `tests/skills/test-aai-suite-isolation.sh`, `tests/skills/test-aai-role-output.sh`, `tests/skills/test-aai-follow-ups.sh`, `CHANGELOG.md`, `docs/issues/ISSUE-DRAFT-detached-sweep-test-runs.md`, `docs/specs/SPEC-DRAFT-spec-detached-sweep-test-runs.md`, against main.
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3` (docs/ai/docs-audit.yaml). The change alters where the canonical sweep writes and what the merge protocol carries, so the full pipeline applies.

## Scope

D1 (run ledger destination). At the end of a run, `tests/skills/test-framework.sh` chooses the ledger file once. When `$PROJECT_ROOT` is a Git checkout with a commit and its `HEAD` is detached (`git rev-parse --verify -q HEAD` succeeds and `git symbolic-ref -q HEAD` fails), the record goes to `$RESULTS_DIR/detached-runs.jsonl` (that is `tests/skills/results/detached-runs.jsonl`, already gitignored), through the same `aai_locked_append`, with the same bytes, and the framework logs one line naming that file and why. Otherwise the record goes to `docs/ai/tests/test-runs.jsonl` exactly as today. The decision lives in one function, `run_ledger_is_detached`. The file name must not start with `test-` (run directories are picked by sorting `tests/skills/results/test-*`).

D2 (proof side unchanged). The checker's clean-status pathspec keeps excluding only `docs/ai/EVENTS.jsonl`. A tracked ledger edit in a proof still refuses. The redirect file is ignored by Git, so it never appears in the proof's status.

D3 (carry). In `.aai/SUBAGENT_PROTOCOL.md` merge protocol step 1, the sentence that puts the report and evidence into publication also carries the sweep's run line (the line with its `run_id`) from the proof's `tests/skills/results/detached-runs.jsonl` to publication's `docs/ai/tests/test-runs.jsonl`. The comment in `.aai/scripts/aai-run-tests.sh` that says the canonical invocation appends to the tracked ledger is corrected for the detached case.

D4 (TEST-443 read). `tests/skills/test-aai-follow-ups.sh` gains `fu_read_registry_json`. It runs `run_fu list --status all --json` once and sets `FU_JSON`. When the exit status is non-zero it returns 1 with `FU_READ_ERR` naming the exit status and the captured stderr. When the output does not parse as JSON it returns 1 with `FU_READ_ERR` naming the byte count and stderr. TEST-443 calls it once, before the id loop, fails with `FU_READ_ERR` on a non-zero return, and resolves every id's status and resolved_by from `FU_JSON` in one `node` process. The existing per-id rules (terminal status, attribution, the three named carve-outs) are unchanged. There is no retry.

D5 (publication side, added by amendment). Suites run in publication after the proof was cut sit on a branch, so they append to publication's tracked `docs/ai/tests/test-runs.jsonl`. The input comparison then refused with `publication input differs from proof` at that path. The proof-status refusal had masked this until D1 removed it. For that one path only, and only in the publication-versus-proof input comparison, the checker accepts publication bytes that equal the proof's bytes followed by whole appended lines: the proof bytes are a byte prefix ending on a newline or empty, and the suffix ends in a newline. The mode must match, and symlinks are excluded. A rewritten line, a partial line or a shorter ledger still refuses and names the path. The proof's own copy stays under the unchanged clean-status rule.

Out of scope: widening the proof's clean-status exclusions, changing `follow-ups.mjs`, and TEST-021.

Changelog: one entry `## [unreleased] — fix: a full sweep in a detached validation proof no longer dirties the proof`.

Companion obligations: none. `.aai/SUBAGENT_PROTOCOL.md` is outside the `.aai/*.prompt.md` byte glob and `.aai/AGENTS.md`, and no new `.aai/**` file is added.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Expected behavior (1), detached record | Spec-AC-01 | `bash tests/skills/test-aai-suite-isolation.sh test_5480_detached_run_records_outside_the_tracked_tree` | Fixture repo with a tracked, committed `docs/ai/tests/test-runs.jsonl`, checked out detached, runs the framework: exit 0, empty `git status --porcelain`, tracked ledger byte-identical, one line with the run_id in `tests/skills/results/detached-runs.jsonl`, and an output line naming that file. RED pre-change: status shows ` M docs/ai/tests/test-runs.jsonl`. |
| Expected behavior (1), attached unchanged | Spec-AC-02 | `bash tests/skills/test-aai-suite-isolation.sh test_5481_attached_run_appends_the_tracked_ledger` | Same fixture on branch `main`: the tracked ledger gains exactly one line with the run_id, and `tests/skills/results/detached-runs.jsonl` does not exist. |
| Constraint: the handoff never accepts arbitrary dirt | Spec-AC-03 | `bash tests/skills/test-aai-role-output.sh test_5482_proof_refuses_tracked_ledger_dirt` | Handoff fixture with a tracked run ledger: a line appended to the proof's ignored `tests/skills/results/detached-runs.jsonl` is accepted (exit 0); a line appended to the proof's tracked `docs/ai/tests/test-runs.jsonl` refuses with exit 1, `E-VALIDATION-PROOF` and the path. |
| Expected behavior (1), carry | Spec-AC-04 | `bash tests/skills/test-aai-role-output.sh test_5485_protocol_carries_the_detached_run_line` | The merge-protocol paragraph that names `--proof-root` also names `tests/skills/results/detached-runs.jsonl` and `docs/ai/tests/test-runs.jsonl`. RED pre-change. |
| Expected behavior (2), one read | Spec-AC-05 | `bash tests/skills/test-aai-follow-ups.sh test_5483_test443_reads_the_registry_once` | TEST-443 run with `FU` pointing at a counting wrapper of the real `follow-ups.mjs` passes and records exactly one `list` invocation. RED pre-change: 78. |
| Expected behavior (2), failed read named | Spec-AC-06 | `bash tests/skills/test-aai-follow-ups.sh test_5484_failed_registry_read_is_named` | `fu_read_registry_json` against a stub that prints `boom` to stderr and exits 2 returns 1 with `FU_READ_ERR` containing `exited 2` and `boom`; against a stub that prints nothing and exits 0 it returns 1 with `FU_READ_ERR` containing `0 bytes`; no `SyntaxError` appears. RED pre-change: helper absent. |
| Expected behavior (2), TEST-443 still holds | Spec-AC-07 | `bash tests/skills/test-aai-follow-ups.sh test_032_spec_test_framework_sweep_closure_is_real` | Exit 0 on the real ledger; a bounded stress run of the same selector (4 parallel workers, 3 runs each, 600-second cap) records 12 of 12 passes. |
| Amendment: publication ledger may only grow by whole lines | Spec-AC-09 | `bash tests/skills/test-aai-role-output.sh test_5486_publication_ledger_line_append_only` | Whole lines appended to publication's tracked ledger: exit 0. A rewritten line, a partial appended line, or a truncated ledger: exit 1 naming `docs/ai/tests/test-runs.jsonl`. RED on the pre-change checker: exit 1 `publication input differs from proof`. |
| No regression in ledger consumers | Spec-AC-08 | `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-suite-isolation --skill aai-role-output --skill aai-follow-ups --skill aai-suite-reuse --skill aai-sweep-parallel` | Exit 0 for all five suites, including TEST-3272 (attached fixture ledger grows) and TEST-5109. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the framework finishes a run in a Git checkout whose HEAD is detached, it SHALL append the run record to `tests/skills/results/detached-runs.jsonl`, leave `docs/ai/tests/test-runs.jsonl` and `git status --porcelain` unchanged, and print a line naming the file. | done | docs/ai/tdd/detached-sweep-test-runs/red-20261209T184547Z.log, docs/ai/tdd/detached-sweep-test-runs/green-20261209T190256Z.log, docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-5480.txt | — | RED first. |
| Spec-AC-02 | WHEN the framework finishes a run in a checkout on a branch, it SHALL append the run record to `docs/ai/tests/test-runs.jsonl` exactly as before and SHALL NOT create `tests/skills/results/detached-runs.jsonl`. | done | docs/ai/tdd/detached-sweep-test-runs/green-20261209T190256Z.log, docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-5481.txt | — | Guard row. |
| Spec-AC-03 | WHEN the proof's tracked `docs/ai/tests/test-runs.jsonl` differs from its immutable commit, the detached handoff SHALL exit 1 with `E-VALIDATION-PROOF` naming that path; an append to the ignored redirect file SHALL NOT cause a refusal. | done | docs/ai/tdd/detached-sweep-test-runs/green-20261209T190256Z.log, docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-5482.txt | — | Guard row; checker unchanged. |
| Spec-AC-04 | The merge protocol paragraph for the detached handoff SHALL direct carrying the sweep's run line from `tests/skills/results/detached-runs.jsonl` in the proof to `docs/ai/tests/test-runs.jsonl` in publication. | done | docs/ai/tdd/detached-sweep-test-runs/red-20261209T184547Z.log, docs/ai/tdd/detached-sweep-test-runs/green-20261209T190256Z.log, docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-5485.txt | — | RED first. |
| Spec-AC-05 | TEST-443 SHALL invoke `follow-ups.mjs list` exactly once per run and still pass on the real ledger. | done | docs/ai/tdd/detached-sweep-test-runs/red-20261209T184547Z.log, docs/ai/tdd/detached-sweep-test-runs/green-20261209T190256Z.log, docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-5483.txt | — | RED first. |
| Spec-AC-06 | WHEN the registry read exits non-zero or prints unparseable output, TEST-443's reader SHALL fail with a message naming the exit status or byte count and the captured stderr, never a JSON `SyntaxError`, and SHALL NOT retry. | done | docs/ai/tdd/detached-sweep-test-runs/red-20261209T184547Z.log, docs/ai/tdd/detached-sweep-test-runs/green-20261209T190256Z.log, docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-5484.txt | — | RED first. |
| Spec-AC-07 | TEST-443 SHALL pass on the real ledger, alone and in 12 of 12 bounded parallel stress runs. | done | docs/ai/tdd/detached-sweep-test-runs/green-20261209T190256Z.log, docs/ai/tdd/detached-sweep-test-runs/stress-443-20261209T190759Z.log, docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-443.txt | — | Stress log under docs/ai/tdd. |
| Spec-AC-08 | The five ledger-consuming suites named in the mapping SHALL exit 0. | done | docs/ai/tdd/detached-sweep-test-runs/ac08-20261209T215505Z.log, docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-5109.txt | — | Regression row. |
| Spec-AC-09 | WHEN publication's tracked `docs/ai/tests/test-runs.jsonl` equals the proof's bytes followed only by whole appended lines, the detached handoff SHALL accept it; WHEN a line is rewritten, a partial line is appended, or the ledger is shorter, it SHALL exit 1 with `E-VALIDATION-PROOF` naming that path. | done | docs/ai/tdd/detached-sweep-test-runs/red-5486-20261209T194442Z.log, docs/ai/tdd/detached-sweep-test-runs/green-5486-20261209T194443Z.log, docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-5486.txt, docs/ai/tdd/detached-sweep-test-runs/nb1-mode-mutation-20261209T215454Z.log | — | Added by amendment. |

## Implementation plan

Components: `tests/skills/test-framework.sh` (D1), `.aai/SUBAGENT_PROTOCOL.md` and the `.aai/scripts/aai-run-tests.sh` comment (D3), `tests/skills/test-aai-follow-ups.sh` (D4), and the three suites' new tests.

Binding source fragments (the Test Plan mutations match them verbatim):
- `tests/skills/test-framework.sh` defines `run_ledger_is_detached()` and the record step is written `if run_ledger_is_detached; then`, assigning `ledger_file="$RESULTS_DIR/detached-runs.jsonl"`.
- `tests/skills/test-aai-follow-ups.sh` `fu_read_registry_json` tests the exit status with `if [[ "$EC" != 0 ]]; then`, and TEST-443 calls it as `fu_read_registry_json || log_fail "TEST-443: $FU_READ_ERR"`.
- `tests/skills/test-aai-role-output.sh`: `gitlink_handoff_fixture` takes an optional second argument `ledger`, which seeds a tracked `docs/ai/tests/test-runs.jsonl` and adds `tests/skills/results/` to the fixture's `.gitignore` before the base commit. Without it the fixture is byte-identical to today.

Edge cases decided here:
- `$PROJECT_ROOT` not a Git checkout, or without a commit: not detached; the tracked path is used as today (the framework's isolation probe already degrades there).
- CI pull-request checkouts are detached: their record goes to the ignored file; nothing in CI reads the tracked ledger.
- The redirect write keeps the lock: two concurrent detached runs never interleave a line.
- TEST-443 with `FU` pointing at a stub: the helper's failure is a returned status plus `FU_READ_ERR`, so the probe can assert it without ending the suite.

Seams:
- Framework (producer of the run record) to the proof handoff (consumer of the proof's Git status): TEST-5480 runs the real framework in a real detached checkout and asserts the empty status the checker requires; TEST-5482 runs the real checker against a proof carrying the redirect file and against one carrying tracked dirt.
- Framework record to the committed ledger: the carry is a protocol step done by the orchestrator; no automated test drives the orchestrator, recorded as residual risk. TEST-5485 pins the instruction.
- `follow-ups.mjs` stdout to TEST-443's parser: TEST-5483 drives the real CLI through a counting wrapper; TEST-5484 drives the helper against failing stubs.

## Test Plan

Every row names a directly executable command. Run suites with `env -u AAI_ROLE`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-5480 | Spec-AC-01 | integration | tests/skills/test-aai-suite-isolation.sh | `bash tests/skills/test-aai-suite-isolation.sh test_5480_detached_run_records_outside_the_tracked_tree`; detached fixture with a tracked ledger; status empty, tracked ledger unchanged, redirect file holds the run_id, output names it. RED pre-change. | sed:s/if run_ledger_is_detached; then/if false; then/ in tests/skills/test-framework.sh writes the tracked ledger again | green |
| TEST-5481 | Spec-AC-02 | integration | tests/skills/test-aai-suite-isolation.sh | `bash tests/skills/test-aai-suite-isolation.sh test_5481_attached_run_appends_the_tracked_ledger`; attached fixture; tracked ledger gains the run_id line, no redirect file. | sed:s/if run_ledger_is_detached; then/if true; then/ in tests/skills/test-framework.sh diverts an attached run | green |
| TEST-5482 | Spec-AC-03 | integration | tests/skills/test-aai-role-output.sh | `bash tests/skills/test-aai-role-output.sh test_5482_proof_refuses_tracked_ledger_dirt`; handoff fixture with tracked ledger: ignored redirect append accepted, tracked ledger append refused naming the path. | patch:docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-5482.patch exempts docs/ai/tests/test-runs.jsonl from both the proof status pathspec and the input set in .aai/scripts/check-role-output.mjs (the rejected widening) | green |
| TEST-5485 | Spec-AC-04 | contract | tests/skills/test-aai-role-output.sh | `bash tests/skills/test-aai-role-output.sh test_5485_protocol_carries_the_detached_run_line`; the `--proof-root` paragraph of `.aai/SUBAGENT_PROTOCOL.md` names both ledger paths. RED pre-change. | sed:s/tests\/skills\/results\/detached-runs\.jsonl/the proof run file/ in .aai/SUBAGENT_PROTOCOL.md drops the carry source | green |
| TEST-5483 | Spec-AC-05 | integration | tests/skills/test-aai-follow-ups.sh | `bash tests/skills/test-aai-follow-ups.sh test_5483_test443_reads_the_registry_once`; TEST-443 through a counting wrapper passes with exactly one `list` call. RED pre-change: 78. | sed:s/fu_read_registry_json \x7C\x7C log_fail "TEST-443/fu_read_registry_json; fu_read_registry_json; log_info "TEST-443/ in tests/skills/test-aai-follow-ups.sh reads twice | green |
| TEST-5484 | Spec-AC-06 | integration | tests/skills/test-aai-follow-ups.sh | `bash tests/skills/test-aai-follow-ups.sh test_5484_failed_registry_read_is_named`; exit-2 stub named with `exited 2` and `boom`; empty exit-0 stub named with `0 bytes`; no `SyntaxError`. RED pre-change. | sed:s/if \[\[ "\$EC" != 0 \]\]; then/if false; then/ in tests/skills/test-aai-follow-ups.sh loses the exit status | green |
| TEST-443 | Spec-AC-07 | integration | tests/skills/test-aai-follow-ups.sh | `bash tests/skills/test-aai-follow-ups.sh test_032_spec_test_framework_sweep_closure_is_real` exits 0; the bounded stress script runs it 12 times in parallel workers with a cap. | sed:s/done\x7Cdropped\) ;;/done) ;;/ in tests/skills/test-aai-follow-ups.sh rejects the dropped ids | green |
| TEST-5109 | Spec-AC-08 | integration | tests/skills/test-aai-role-output.sh | `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-suite-isolation --skill aai-role-output --skill aai-follow-ups --skill aai-suite-reuse --skill aai-sweep-parallel` exits 0. | sed:s/!tested\.bytes\.equals\(candidate\.bytes\)/false/ in .aai/scripts/check-role-output.mjs accepts the stale publication suite | green |
| TEST-5486 | Spec-AC-09 | integration | tests/skills/test-aai-role-output.sh | `bash tests/skills/test-aai-role-output.sh test_5486_publication_ledger_line_append_only`; whole-line append accepted; rewritten line, partial line, truncation, a mode change and a symlink swap refused naming the path. RED on the pre-change checker. | sed:s/tested\.mode === candidate\.mode && isLineAppend\(tested\.bytes, candidate\.bytes\)/true/ in .aai/scripts/check-role-output.mjs accepts any publication ledger | green |

Mutation patterns use `\x7C` for a literal vertical bar, because a bar would split the table cell; no replacement contains one. Implementation runs each declared `--sed` through `mutation-run.mjs` with the row's `test_*` function as selector, and stores the records under `docs/ai/tdd/spec-detached-sweep-test-runs/`. If a fragment must change, amend the spec before recording.

Coverage reasoning: one detached and one attached run cover both branches of the single decision; the checker row covers both sides of the only boundary that matters (ignored versus tracked). The TEST-443 rows cover the read count and both failure classes (non-zero exit, unparseable exit-0 output). The harmful outcomes are a proof accepted with tracked dirt (TEST-5482) and a lost run record (TEST-5480 asserts the line exists in the redirect file).

Residual risks:
- The carry into publication is an orchestrator step; if it is skipped, the committed ledger lacks the proof's run line. That loses telemetry only: no gate reads this ledger's content.
- The root cause of the one empty stdout in sweep test-20261208-224504 was not recoverable, because the old test discarded stderr and the exit status. This scope removes 77 of 78 exposures and makes any future failure name its cause. It does not claim the underlying process failure cannot recur.
- A detached checkout that someone intends to commit from (rare; `git commit` on a detached HEAD) records to the ignored file instead.

## Amendments

- 2026-12-09, Implementation (signoff none, autopilot default): the TEST-5482 Mutation cell changed from `sed:s/if \(status\) throw/if (false) throw/` to the patch `docs/ai/tdd/spec-detached-sweep-test-runs/mutation-TEST-5482.patch`. The declared sed STAYED GREEN (record `mutation-TEST-5482.txt`). The checker refuses tracked dirt at two layers, the proof status check and the publication input comparison, so disabling the first alone is still refused by the second. The patch exempts the ledger at both layers. That is the widening this scope rejects, and the row must catch it. No Spec-AC, scope or test changed.
- 2026-12-09, Implementation (signoff none): the registry-scan note naming the open TEST-021 FIFO follow-up moved from `## Registry items closed by this scope` to `## Links`, and that note no longer names the item's id. `verify-closures` reads every id in the closure section as a claim, so the note counted as a false MISS. The closure claims themselves (the two bulleted ids) are unchanged.

- 2026-12-09, Implementation (signoff none): added D5, Spec-AC-09 and TEST-5486, and `.aai/scripts/check-role-output.mjs` joined the review scope. The orchestrator found the defect before the first validation sweep. The validator's selected run in publication, which is on a branch, appended to the tracked run ledger. The checker's publication input comparison would then refuse the handoff at that path, a refusal the old proof-status refusal had masked. Without D5, D1 alone cannot make the detached handoff usable. The proof side stays strict; only whole-line appends in publication are tolerated, with a prefix check.

- 2026-12-09, Code Review remediation (signoff none): review NB-1 added a mode-change case and a symlink-swap case to TEST-5486 (a mutation dropping the mode and symlink clauses now reddens, docs/ai/tdd/detached-sweep-test-runs/nb1-mode-mutation-20261209T215454Z.log). NB-3 put the single exit-0 run of the Spec-AC-08 command (docs/ai/tdd/detached-sweep-test-runs/ac08-20261209T215505Z.log) in that row's evidence cell. No AC text changed.

## Verification

- RED: TEST-5480, TEST-5483, TEST-5484 and TEST-5485 by selector on the pre-change tree, logs under `docs/ai/tdd/detached-sweep-test-runs/`.
- GREEN: every Test Plan selector exits 0, then the Spec-AC-08 command exits 0.
- Stress: `bash docs/ai/tdd/detached-sweep-test-runs/stress-443.sh` (bounded: 4 workers x 3 runs, `timeout 600` per worker, no loop without a count) prints `passes=12 fails=0`; log stored beside it.
- Mutation: one `mutation-run.mjs` record per Test Plan row with verdict RED; `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- Changelog: `grep -c '^## \[unreleased\] — fix: a full sweep in a detached validation proof no longer dirties the proof$' CHANGELOG.md` prints 1.
- Spec: `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

- Implementation: RED and GREEN logs under `docs/ai/tdd/detached-sweep-test-runs/`, mutation records under `docs/ai/tdd/spec-detached-sweep-test-runs/`, the stress log, and reconciled status tables.
- Validation: independent re-run of every selector and the Spec-AC-08 command; an independent probe that a framework run in a detached clone of this repository leaves `git status --porcelain` empty; one `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.
- Review: AC walk over the inline review scope; confirm the checker's proof-side rules are unchanged, that the D5 tolerance applies to the one ledger path in publication only, and that no path but a detached HEAD diverts the record.

### Evidence by strategy

| Strategy | Evidence this spec may demand |
|----------|-------------------------------|
| tdd | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the verification above; guard rows prove bite through mutation records |
