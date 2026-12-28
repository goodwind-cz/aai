---
id: spec-delete-retired-launchers
type: spec
number: null
status: implementing
frozen_sha256: 52479b91d442d23a547e29393f0298575e813d161922b95ee934774692e2890c
ceremony_level: 3
user_visible: true
product_doc: docs/product/node-first-phase5-closeout.md
links:
  requirement: delete-retired-launchers
  rfc: smaller-node-core-and-faster-feedback
  pr: []
  commits: []
---

# Delete the launchers retired in v2026.11.11

SPEC-FROZEN: true

## Links

- Requirement: the intake `delete-retired-launchers` (docs/issues).
- Technology contract: `docs/TECHNOLOGY.md`.
- Changed contracts: SPEC-0273, SPEC-0274 and SPEC-0279, which shipped the launchers for one release, and the inventory list of SPEC-0249. See "Changed contracts".
- Registry items closed by this scope: `fu-delete-retired-legacy-migrations`, `fu-delete-retired-shell-loop-runner`, `fu-delete-retired-pre-commit-checks-ps1`, `fu-test3410-live-size-compare`.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-28

### Will do
- Delete `.aai/scripts/autonomous-loop.sh` and `.ps1`, `aai-canonicalize.sh` and `.ps1`, `migrate-yaml-to-jsonl.sh` and `.ps1`, and `pre-commit-checks.ps1`.
- Delete `.aai/SKILL_CANONICALIZE.prompt.md` and the `aai-canonicalize` skill wrappers in all harness trees.
- Remove the tests that only cover them and their references: PROFILES, WORKFLOW, the docs-audit config and template, AGENTS, SKILLS, the skill catalogue, USER_GUIDE, the suite map and weights, the diet ledger. Tests that also cover living behaviour keep that part.

### Won't do
- Any other skill or script, including `/aai-auto-trigger`, `migrate-state-to-local` and the bash `pre-commit-checks.sh`.
- Edits to historical documents (finished specs, old changelog entries).

### Behaviour changes
- A user who runs one of these gets "file not found" instead of the retirement notice.

## Implementation strategy

- Strategy: loop
- Rationale: a deletion. The two new tests are observed red on the base commit; the rest removes or narrows existing tests.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: `.aai/workflow/WORKFLOW.md` is a protected surface, and other rides run beside this one.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `chore/delete-retired-launchers`, a worktree of its own
- Inline review scope: the diff of the branch against main.
- Code review required: true

## Design

### D1 Callers
A caller is a line of a shipped file that starts one of the seven scripts, reads the prompt, or requires either to exist. The search covers the current tree and the shipped scripts, hook bodies, templates and workflows of every release tag, so a hook installed by an older version is covered. Only one living requirement exists: `validate-skills.mjs` lists the prompt among its required files. That row goes with the prompt.

### D2 What an update does with the old files
The sync already decides this, and nothing in it changes.
- The core profile does not install the prompt or the two migration pairs. A core target of the last release can still hold the wrapper.
- The prompt and the wrappers disappear from a target with its next update.
- A script that the source no longer has stays in the target: the sync prints `PRESERVE target-only script` for it, because it cannot tell it from a script of the project. Such a leftover prints its retirement notice until the user deletes it. A project that updates straight from a release older than v2026.11.11 keeps the full old script, which still runs.

### D3 Tests
- `aai-retired-loop-runner` and its Pester file go. Its one living case, TEST-3408 (section 8 of `AUTONOMOUS_LOOP.md`), moves to `aai-unattended` with its id.
- `aai-legacy-migrations` keeps the `migrate-state-to-local` cases. TEST-3392 now checks all deleted names.
- `aai-pre-commit-checks` keeps the bash cases. The single-creator check in `aai-check-state` covered only the deleted scripts and goes.
- Tests that count skills, suites, prompt bytes or script pairs follow the new numbers.

## Changed contracts

- SPEC-0273: TEST-3389, 3390, 3391, 3393, 3394 and 3398 are removed; 3388, 3392, 3395, 3397, 3399 and 3400 keep the part on `migrate-state-to-local`. The removal of a retired wrapper by the sync stays covered in `aai-sync-seed` and by TEST-9871.
- SPEC-0274: TEST-3403 to 3407 and 3409 to 3415 are removed; 3408 moves.
- SPEC-0279: TEST-3448, 3449 and 3450 are removed; 3456 to 3461 keep the part on the bash checks.
- SPEC-0249: TEST-2624 no longer requires a row for `autonomous-loop` and `pre-commit-checks`, which are not pairs any more. The four rows of the deleted pairs leave the inventory in RFC-0017, which must match the tree.
- SPEC-0283: TEST-3511 expects the protected lists and the guards line without the PowerShell checks.
- SPEC-0310: TEST-4018 expects no deletion item for a wrapper of a deleted skill in the `.codex` and `.gemini` trees, which the sync replaces as a whole.
- SPEC-0286, SPEC-0287 and SPEC-0288: TEST-3614, TEST-3631 and TEST-3648 no longer run TEST-3398 and TEST-3410, which are removed. The prompt-size checks they repeat stay in the same tests.
- SPEC-0313: the plan fixture of TEST-4039 loses the deleted suite.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | The seven scripts, the prompt and the four wrapper directories are not in the tree, and no living tracked file names one of them. | done | docs/ai/tdd/delete-retired-launchers/red.log, docs/ai/tdd/delete-retired-launchers/green.log | — | Living: every tracked file except tests, the changelog and historical documents. |
| Spec-AC-02 | WHEN a target installed from the last release is updated from this tree, in the core and in the extended profile, the update SHALL exit 0 and leave no `aai-canonicalize` wrapper and no wrapper whose prompt is missing. | done | docs/ai/tdd/delete-retired-launchers/red.log, docs/ai/tdd/delete-retired-launchers/green.log | — | — |
| Spec-AC-03 | WHEN the update ends, a retired script already in the target SHALL be left in place with a PRESERVE line, and a fresh install SHALL hold none of them. | done | docs/ai/tdd/delete-retired-launchers/red.log, docs/ai/tdd/delete-retired-launchers/green.log | — | — |
| Spec-AC-04 | The parts of the changed suites that cover living behaviour still pass, and the skill, suite, prompt-byte and pair counts match the tree. | done | docs/ai/tdd/delete-retired-launchers/red.log, docs/ai/tdd/delete-retired-launchers/green.log | — | — |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-3392 | Spec-AC-01 | integration | tests/skills/test-aai-legacy-migrations.sh | No deleted path is tracked and no living file names one. Positive control: a fixture file that names one is reported. RED on the base commit. | put a deleted name back into `.aai/AGENTS.md` | green |
| TEST-9871 | Spec-AC-02, Spec-AC-03 | integration | tests/skills/test-aai-legacy-migrations.sh | Installs the last release (`a71abf9f`, v2026.12.26) into a scratch target and syncs this tree over it, in both profiles, and checks exit code, wrappers, prompt and scripts; then a fresh install of each profile. RED on the base commit. | keep the wrapper directory in the source copy | green |
| TEST-3408 | Spec-AC-04 | integration | tests/skills/test-aai-unattended.sh | The moved case passes unchanged. | drop `/aai-ship` from section 8 | green |
| TEST-3458 | Spec-AC-04 | integration | tests/skills/test-aai-pre-commit-checks.sh | The bash checks stay wired and protected after the PowerShell file is gone. | remove the bash file from the protected list | green |
| TEST-3133 | Spec-AC-04 | integration | tests/skills/test-aai-harness-shims.sh | The live catalogue lists the remaining wrappers once. | drop one row of `SKILLS.md` | green |

## Verification

- The suites above, then the suites selected for the diff, then one full sweep: exit 0.
- `node .aai/scripts/docs-audit.mjs --check --strict`: CLEAN.
- Once by hand: a target of the last release runs its own `aai-update.sh` against the committed branch, in both profiles. Exit 0 and no dangling wrapper.
- PASS: every test green and every Spec-AC in a terminal status.

## Residual risks

- A project that starts one of the scripts from its own cron job or CI fails after it deletes the leftover. The owner accepted this.
- A target whose own `docs/ai/docs-audit.yaml` lists `pre-commit-checks.ps1` as protected keeps the line. It matches no file and has no effect.
