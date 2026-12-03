---
id: spec-aai-update-doctor-after-hooks
type: spec
number: 340
status: done
frozen_sha256: a0001977db5a6a6c7c34bd5a047a6f6b9ebe884b46be1c06e8e54f6d0087d473
ceremony_level: 1
links:
  requirement: aai-update-doctor-after-hooks
  intake: docs/issues/ISSUE-0136-aai-update-doctor-after-hooks.md
  rfc: null
  pr: []
  commits: []
---

# Install update hooks before the Doctor field report

Ceremony justification: This is a bounded change to one updater success path and its skill instructions; the existing hook installer and Doctor remain authoritative.

## Links
- Requirement: docs/issues/ISSUE-0136-aai-update-doctor-after-hooks.md
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy
- Strategy: direct
- Rationale: A small ordering fix with focused regression tests and one real anonymous update probe is sufficient. The tests must still be observed failing against the pre-change updater before counting a green run.

## Isolation and review
- Worktree recommendation: not_needed
- Worktree rationale: The parent ride already uses an isolated, clean checkout for this small fix.
- User decision: inline
- Base ref: main
- Worktree branch/path: codex/aai-update-doctor-after-hooks in /private/tmp/aai-ship-doctor-order.GCuHDt/repo
- Inline review scope: .aai/scripts/aai-update.mjs, .aai/SKILL_UPDATE.prompt.md, tests/skills/test-aai-update-node.sh, tests/skills/lib/aai-update.test.mjs, docs/specs/SPEC-0340-spec-aai-update-doctor-after-hooks.md

## Acceptance Criteria Mapping
- Intake expected behavior maps to Spec-AC-01 through Spec-AC-04 below.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a real update sync succeeds in a fresh Git target with no AAI hooks, the updater SHALL invoke the freshly synced `.aai/scripts/install-pre-commit-hook.mjs` without `--force` before the first Doctor field report, and that report SHALL show the pre-commit, reference-transaction, and pre-push checks as installed. | done | `docs/ai/reports/VALIDATION-20261203T231500Z-aai-update-doctor-after-hooks.md` | — | First-run report is the observable, not a second update. |
| Spec-AC-02 | WHEN the installer is missing, fails, encounters a foreign hook, or finds `ref_guard: declined`, the update SHALL preserve the installer's refusal or opt-out policy, report install failure as nonfatal advice where relevant, and still run Doctor after the install attempt without overwriting a foreign hook. | done | `docs/ai/reports/VALIDATION-20261203T231500Z-aai-update-doctor-after-hooks.md` | — | No change to installer policy. |
| Spec-AC-03 | WHEN the update is a dry-run or sync fails, the updater SHALL neither invoke the hook installer nor create a Doctor report; a second successful update SHALL remain idempotent. | done | `docs/ai/reports/VALIDATION-20261203T231500Z-aai-update-doctor-after-hooks.md` | — | Failed sync retains its existing exit code. |
| Spec-AC-04 | WHEN `/aai-update` runs through the skill, it SHALL use the updater's single hook-install stage, with no second installer invocation after the Doctor report. | done | `docs/ai/reports/VALIDATION-20261203T231500Z-aai-update-doctor-after-hooks.md` | — | Preserve concise user-facing advisory. |

## Implementation plan
- In `.aai/scripts/aai-update.mjs`, add a nonfatal post-sync hook install call using the target's freshly synced Node installer and inherited environment; place it immediately before `doctorReport`, with no `--force` flag. Keep the existing sync failure and dry-run early exits.
- Remove the duplicate post-update hook command from `.aai/SKILL_UPDATE.prompt.md`; explain that the updater owns installation and Doctor follows it. Because this edit should remove prompt corpus bytes, no prompt-diet ledger addition is expected.
- Reuse the real installer in fixture tests across the seam from updater to installed Git hooks and from hooks to Doctor's report. A separate temporary-project probe against public anonymous HTTPS verifies the actual downloaded update path, including the first report.
- Registry items closed by this scope: none. The open updater and hook-installer follow-ups listed by `node .aai/scripts/follow-ups.mjs list` concern other defects.

## Test Plan

The RED observation is a targeted run on the pre-change tree; record the failing command and assertion in the ride evidence before implementation. Each row below names its directly executable command. The first three cases use isolated Git fixtures, not a mocked hook boundary. The last row checks the skill's single invocation contract. A live anonymous HTTPS probe is required as validation evidence but remains outside deterministic CI because it depends on network availability.

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
|---------|---------|------|----------------------|-------------|--------|
| TEST-5301 | Spec-AC-01 | integration | tests/skills/test-aai-update-node.sh | `bash tests/skills/test-aai-update-node.sh test_5301_hook_before_doctor` runs the real updater and freshly synced installer in an empty-hook Git fixture, then asserts all three hook files exist and the first saved Doctor report classifies the three hook checks as present. | green |
| TEST-5302 | Spec-AC-02 | integration | tests/skills/test-aai-update-node.sh | `bash tests/skills/test-aai-update-node.sh test_5302_hook_policy` covers one foreign-hook refusal and one `ref_guard: declined` fixture; it asserts the foreign bytes are unchanged, the refusal is nonfatal and precedes Doctor, and the declined ref guard stays absent while Doctor records that state. Include a missing-installer failure fixture and assert an advisory plus Doctor run. | green |
| TEST-5303 | Spec-AC-03 | integration | tests/skills/test-aai-update-node.sh | `bash tests/skills/test-aai-update-node.sh test_5303_hook_skip_and_rerun` checks dry-run and failed sync leave hooks and reports absent, then runs the successful update twice and asserts no hook rewrite and one Doctor report per update. | green |
| TEST-5304 | Spec-AC-04 | inspection | tests/skills/test-aai-update-node.sh | `bash tests/skills/test-aai-update-node.sh test_5304_skill_single_stage` reads `.aai/SKILL_UPDATE.prompt.md` and asserts it instructs the updater-owned ordering and contains no separate executable hook-install step. | green |

Residual risk: Native Windows hook execution remains covered by hosted CI. Local Bash and PowerShell launchers both delegate to the same Node updater and can be exercised here with the direct CLT Git path. The live HTTPS probe does not replace the deterministic fixture cases.

## Verification
- `bash tests/skills/test-aai-update-node.sh test_5301_hook_before_doctor` through `test_5304_skill_single_stage`: exit 0 and expected fixture assertions; capture outputs under docs/ai/reports for this ride.
- `bash tests/skills/test-aai-update-node.sh`: exit 0 for the existing updater regression suite.
- Run `.aai/scripts/aai-update.sh` in a fresh temporary Git project with public AAI `main` as source over anonymous HTTPS; exit 0, three installed hook files, and first Doctor report free of missing-hook findings. Capture the target's report and command transcript outside the checkout for validation.
- The targeted test is observed failing against pre-change updater before implementation, with the failing assertion and command stored in ride evidence. Direct strategy requires a green targeted rerun and scoped diff, not a stored RED artifact.

## Evidence contract
- Implementation: ref id, Spec-AC and TEST IDs, targeted command exit codes, scoped diff and resulting test output.
- Validation: an authoritative `VALIDATION-*.md` report with `aai-outcome-v1`, suite and anonymous probe commands, exit codes, first Doctor report path, and observed hook state.
- Code review: dual verdict over the explicit review scope and commit range.

SPEC-FROZEN: true
