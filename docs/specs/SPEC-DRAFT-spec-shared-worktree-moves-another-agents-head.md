---
id: spec-shared-worktree-moves-another-agents-head
type: spec
number: null
status: implementing
frozen_sha256: e603f5afff1361642651bb05e9b1cce9cb19d0d1bb1a33ecee1564c2d2a46697
ceremony_level: 2
links:
  requirement: shared-worktree-moves-another-agents-head
  rfc: null
  pr: []
  commits: []
---

# Guard PR ceremony writes against a shared-checkout branch switch

SPEC-FROZEN: true

## Links

- Requirement [CHANGE-0180](../issues/CHANGE-0180-shared-worktree-moves-another-agents-head.md)
- Prior delivery [SPEC-0179](SPEC-0179-spec-test-framework-sweep.md), PR #381, merge commit `94a983ec`
- Technology contract [Technology](../TECHNOLOGY.md)

## Implementation strategy

- Strategy: loop
- Rationale: Build and verify the two residuals in one focused pass. Reuse the shipped fixture coverage for the existing pin behavior. Record the failure of each new behavior probe before the change, then run that same probe after the change. The intake records no implementation choice.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: The current checkout is on `main` and contains concurrent edits. Isolate implementation on the dedicated work-item branch when write access and worktree approval are available. The branch-switch probes run in disposable fixture repositories.
- User decision: undecided
- Base ref: main
- Inline review scope: `.aai/SKILL_PR.prompt.md`, `.aai/scripts/branch-guard.mjs`, `.aai/scripts/follow-ups.mjs`, `tests/skills/test-aai-branch-guard.sh`, `tests/skills/test-aai-follow-ups.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `docs/ai/decisions.jsonl` (this correction append), `docs/issues/CHANGE-0180-shared-worktree-moves-another-agents-head.md` (lifecycle), `docs/specs/SPEC-DRAFT-spec-shared-worktree-moves-another-agents-head.md`, and `CHANGELOG.md` (release notes companion).
- Code review: required against `origin/main` over the explicit scope above and any mechanically generated lifecycle companions disclosed by the PR ceremony.

This Planning session can write workspace documents and disposable fixtures. The project's `.git` is read-only and host approval is unavailable. Actual checkout or worktree creation, independent detached proof when required, staging, commits, and publication depend on genuinely authorized infrastructure. Planning may freeze here. Preparation, Validation, and PR delivery each report any infrastructure gate they reach. The owner's merge authority is browser-only.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification |
|-------------|---------|--------------|
| CHANGE-0180 AC-001 | Spec-AC-01 | Branch-guard suite 405 exits 0 after observing exit 7 and expected/actual branch names on an intervening fixture checkout. |
| CHANGE-0180 AC-002 | Spec-AC-02 | Branch-guard suite 462 exits 0 after checking the actual PR prompt command order and exercising guarded stage, commit and push boundaries on fixture branches and a local scratch remote. |
| CHANGE-0180 AC-003 | Spec-AC-03 | Branch-guard suite 406 exits 0 after observing distinct detached and renamed messages and exits 5 and 6. |
| CHANGE-0180 AC-004 | Spec-AC-04 | Branch-guard suites 408 and 463 exit 0. Legacy unpinned calls retain exit and stdout parity and zero Git subprocesses for absent-pin verification. The active write guard permits a legitimate same-branch advance in the same ceremony and adds no interactive or separate ceremony step. |
| CHANGE-0180 AC-005 | Spec-AC-05 | Follow-ups correction arm exits 0 after checking the original ID, the corrected decision, prior close attribution and exact prefix preservation. The real registry projection matches the fixture contract. |
| Planning prompt-corpus companion | Spec-AC-06 | Prompt-diet suite TEST-012 exits 0 with the ledger sum and checkpoint reconciled to any measured prompt growth introduced here. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a plain checkout moves a pinned ceremony to an existing different branch, the verification SHALL exit 7 naming the expected and actual branches and a concurrent session. | done | docs/ai/tdd/spec-shared-worktree-moves-another-agents-head/branch-guard.log | — | Shipped in SPEC-0179 D4. Verify with the existing regression. |
| Spec-AC-02 | WHEN a recorded PR ceremony branch changes between steps, the next guarded staging, commit or push action SHALL refuse before the write, leaving the index, local branch heads and remote refs as they were immediately after the switch. | done | docs/ai/tdd/spec-shared-worktree-moves-another-agents-head/branch-guard.log | — | Residual. Cover direct commands and helpers that stage or push. |
| Spec-AC-03 | WHEN the pinned HEAD is detached or the pinned branch is renamed, verification SHALL distinguish the two conditions from a concurrent checkout by message and exit code. | done | docs/ai/tdd/spec-shared-worktree-moves-another-agents-head/branch-guard.log | — | Shipped in SPEC-0179 D4. Verify with the existing regression. |
| Spec-AC-04 | WHEN a solo ceremony stays on its pinned branch through staging, content commit and push, it SHALL complete with zero guard refusals, zero new prompts and zero separate ceremony steps. An existing unpinned verification SHALL retain its prior stdout and exit and use zero Git subprocesses on the normal checkout fixture. | done | docs/ai/tdd/spec-shared-worktree-moves-another-agents-head/branch-guard.log | — | Reuse the existing unpinned control. Exercise a genuine same-branch commit followed by a guarded push. |
| Spec-AC-05 | WHEN the established cause is recorded through the corrective close command, `follow-ups.mjs list` SHALL project that cause for `fu-head-moved-between-commands`, with status `done`, original closure attribution and the complete old ledger as a byte-exact prefix. | done | docs/ai/tdd/spec-shared-worktree-moves-another-agents-head/follow-ups.log | — | Residual. The original follow-up and closure remain in history. |
| Spec-AC-06 | WHEN this scope increases the measured prompt corpus, the growth ledger SHALL credit the measured byte increase and TEST-012's checkpoint SHALL agree with the resulting total. | done | docs/ai/tdd/spec-shared-worktree-moves-another-agents-head/prompt-diet.log | — | Required companion if prompt bytes grow. |

## Implementation plan

### Guard placement

SPEC-0179 shipped the branch/HEAD pin, mismatch diagnostics, and the shared `checkBranchPin` helper. Its close script checks the pin before closing, and committed-scope verification runs after commit. On the current PR prompt, staging in step 2 precedes either check, the content commit in step 4 precedes its check in 4a, and the raw push in step 5 has no adjacent pin check. The historical close-before-push helper is absent from the current tree. Keep the existing close and committed-blob checks for their original jobs.

Give `branch-guard.mjs --verify-pin --expect-branch <branch>` a ceremony form that reuses the shipped check and its distinct diagnostics. Require a valid pin and a nonempty expected branch matching the branch captured by that ceremony. Take the expected name from its successful initial pin and carry that value through the ceremony. Keep the existing exact-HEAD behavior of bare `--verify-pin`, the existing no-pin behavior of callers that never opt in, and the helper's advance-only behavior for named-branch callers. The latter allows the normal content commit to precede a later check on the same branch.

Name the read-only verifier once in the PR prompt and put it immediately before each relevant write in the same command block with success-conditioned execution. Check scoped staging, helpers that stage or reserve via push, audit unstaging, release-note and close restaging, the content commit and amend path, the initial or resumed push, and the relevant sync/resolution or remediation writes governed by this prompt. Any verifier refusal ends those writes and surfaces its diagnostic. Preserve the existing close and sync gates and the explicit push branch. Keep each guard to one verifier invocation per protected write block with no poll or retry. Measure the fixture control by counting ceremony submissions and checking successful local outcomes. Report the observed check cost if measured.

A check just before a write detects moves between ceremony steps. There is still a scheduling window within a check-and-write block, and unrelated same-branch descendant commits can pass the shipped advance-only check. The existing cooperative lock is separate. This scope leaves locking, worktree setup and merge policy outside the change.

### Registry correction

The original ID is already `done` with `resolved_by: test-framework-sweep`. Its live JSON projection still says the cause was unestablished. Use `close --correct` with the original status and attribution and an evidence-backed `--why` for the corrected decision. `add` requires a new ID, so a separate entry cannot correct this ID's projection. A plain corrective close only edits projected closure attribution.

Allow the existing corrective close to accept a changed, nonblank one-line decision and its `--source` when the item is already terminal. Append one status record through that CLI. Keep the existing attribution-only form and reject repeated identical corrections without appending. The list projection uses the latest valid decision correction for that ID, with original decision text as the fallback for historical records. Show the effective correction in the JSON decision and on the corresponding text row. Prove the write by re-reading and checking the projected decision, status and resolver. Use this command once on the real ledger after the fixture is green:

```sh
node .aai/scripts/follow-ups.mjs close --correct --id fu-head-moved-between-commands --status done --resolved-by test-framework-sweep --why "Two agent sessions shared one checkout. The other session switched to main and reset to origin/main, moving the ceremony's HEAD between commands." --source docs/issues/CHANGE-0180-shared-worktree-moves-another-agents-head.md
```

The historical closure of `fu-head-moved-between-commands` belongs to `test-framework-sweep`. This scope corrects its recorded cause. The open registry contained no item on the scope's subject.

Registry items closed by this scope: none.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
|---------|---------|------|----------------------|-------------|--------|
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-branch-guard.sh | Reuse suite 405. A fixture checkout from the pinned work branch to another live branch exits 7 and names both branches and the concurrent session. | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/test-aai-branch-guard.sh | Add suite 462. Inspect the active PR prompt's guarded write order, including helper and retry call sites. Run the same command form with real Git on a fixture with a local scratch remote. Switch after pinning and before each representative stage, commit and push; assert refusal, unchanged index bytes, local heads and remote refs. In the commit case include a staged change carried across the checkout so an unguarded commit would succeed on the wrong branch. Removing the guard from that command in the fixture copy must redden the storage assertion and a misplaced guard in the prompt copy must redden the ordering assertion. | green |
| TEST-003 | Spec-AC-03 | integration | tests/skills/test-aai-branch-guard.sh | Reuse suite 406. Independent detached and renamed fixtures exit 5 and 6 with their distinct diagnostics. | green |
| TEST-004 | Spec-AC-04 | integration | tests/skills/test-aai-branch-guard.sh | Reuse suite 408. Compare previously unpinned scripts with their fixed pre-CHANGE-0180 tree and count Git subprocesses in absent-pin verification. | green |
| TEST-005 | Spec-AC-04 | integration | tests/skills/test-aai-branch-guard.sh | Add suite 463. Run the guarded stage, commit and push on the original branch with a scratch remote. Guards and writes complete in their existing command blocks. Require remote HEAD to equal the resulting local commit. Include a missing or mismatched pin refusal for the opt-in ceremony form. | green |
| TEST-006 | Spec-AC-05 | integration | tests/skills/test-aai-follow-ups.sh | Add `test_035_correct_decision`. Correct a fixture closed item with the same status and resolver. Check exactly one appended line and the old bytes as a prefix, changed effective decision on the original ID in both list formats, and no bytes appended on an identical repeat. Check the real corrected item and keep the original close/reopen regression arms. | green |
| TEST-007 | Spec-AC-06 | integration | tests/skills/test-aai-prompt-diet.sh | Reuse TEST-012. For positive corpus growth, change the JUSTIFIED_ADDITIONS ledger and its pinned total by the measured increase. | green |

The behavioral seams are the pin producer to real Git writes through the PR prompt, and the append-only registry writer to the real list reader. Shell fixtures cover the branch/index/ref effects with a local bare remote. Provider-specific authentication and the browser merge are outside these probes. A command-boundary check cannot eliminate the scheduling window described above.

## Verification

Run the following using the repository test wrapper from the repository root. Tests that switch branches, mutate a prompt, or push use only disposable fixtures and a scratch remote.

- TEST-001 through TEST-005, with the existing close and sync wiring as regression controls: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-branch-guard.sh 405 406 407 408 453 460 461 462 463 3836` exits 0.
- TEST-006: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-follow-ups.sh test_035_correct_decision` exits 0. Also run `test_023_correct_flag` and `test_032_spec_test_framework_sweep_closure_is_real` with the same wrapper. For the real projection, `node .aai/scripts/follow-ups.mjs list --status all --json --ref live-page-shows-dead-heartbeats-not-live-work` exits 0 and the named item carries the established cause and original closure attribution.
- TEST-007: `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-prompt-diet.sh test_012_growth_sum_matches_ledger` exits 0. Include the prompt byte-delta and credit in evidence if bytes grew.

At planning, the existing focused branch-guard arms 405, 406, 407, 408, 453, 460 and 461 passed. The PR prompt contains no adjacent write verifier and the live registry projection still contains the original unestablished-cause statement. Before changing behavior, record the new RED probes and the fixture mutation in the implementation evidence. Then run the green matrix. Validation independently re-runs the declared and impacted suites under its normal proof gate.

## Evidence contract

Record results under `docs/ai/tdd/spec-shared-worktree-moves-another-agents-head/` for the AC status rows. Include the work-item ref, Spec-AC and TEST IDs, actual command, exit, diagnostics or state comparison, and the tested diff or commit when available. Credit rerun baseline evidence here for shipped outcomes. Require successful validation and dual-verdict code review before handoff to the PR ceremony. Record the exact append-only prefix evidence for the real correction and the proof path when Validation requires an isolated candidate.
