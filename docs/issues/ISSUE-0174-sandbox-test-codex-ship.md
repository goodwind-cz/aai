---
id: sandbox-test-codex-ship
type: issue
number: 174
status: done
frozen_sha256: b4aecd5fec8bed609baf5089687cd017bf94a495a5cc9b8f4914ac0e2a71a905
ceremony_level: 0
user_visible: false
links:
  spec: null
  pr:
    - TBD
  commits: []
---

# SANDBOX TEST (do not merge): one line in docs/README.md

SPEC-FROZEN: true

## Summary

- A sandbox test of a Codex ship started from AAI Live. The pull request will be closed unmerged and its branch deleted.

## Current Behaviour

- `docs/README.md` has no sandbox test line.

## Expected Behaviour

- `docs/README.md` ends with the line `Sandbox test line, do not merge.`

## Requirement acceptance criteria

- AC-001: The last line of `docs/README.md` is `Sandbox test line, do not merge.` and nothing else in that file changes.

## Intake verification

- `tail -n 1 docs/README.md`

## Notes

- Documentation only, ceremony level 0. No code, no full test sweep.
- The pull request title starts with `SANDBOX TEST (do not merge)`.
- Stop when the pull request is open. Never merge it.

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (one live sandbox run up to a pull request, relayed by the coordinating agent)

### Will do
- Add the one line to `docs/README.md` and open the pull request.

### Won't do
- Change code, tests, prompts or other documents beyond the ride's own records.
- Merge anything.

### Behaviour changes
- None.

## Technical note

Ceremony justification: Level 0 covers one line of Markdown in `docs/README.md`, with no behavior change and no protected paths touched.

Append `Sandbox test line, do not merge.` followed by LF to `docs/README.md`. The recorded baseline commit already ends this file with LF. Preserve the entire baseline as a byte-for-byte prefix. The product scope is this single append. The ride ends when the pull request titled with the `SANDBOX TEST (do not merge)` prefix is open.

Registry items closed by this scope: none

`fu-live-codex-ship-reaches-pr` tracks the wider sandbox capability and its later disposition. This sandbox ride can supply a live observation for that item, while its scope remains the one-line append and PR checkpoint.

## Implementation strategy

- Strategy: direct
- Rationale: A one-line append can be checked against the pinned Git blob with one targeted byte comparison.

## Isolation and review

- Worktree recommendation: not_needed
- User decision: worktree. The owner selected the existing dedicated checkout on `feature/sandbox-test-codex-ship` with base `main`.
- Code review required: false. This is a trivial documentation change with an unmerged PR checkpoint. The delivery scope is `docs/README.md` and this ride's own records.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Confirmed scope | Verification |
|-------------|---------|-----------------|--------------|
| AC-001 | Spec-AC-01 | Add the one line to `docs/README.md` and open the pull request. | TEST-001 compares the working file with the exact baseline bytes plus the requested final line. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | The working `docs/README.md` equals its bytes at `311e3dcf166ab0311d5209df9c4662f2cff4419c` followed by one `Sandbox test line, do not merge.` line ending in LF. | done | `docs/ai/reports/VALIDATION-20261224T120845Z-sandbox-test-codex-ship.md` | — | TEST-001 |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
|---------|---------|------|----------------------|-------------|--------|
| TEST-001 | Spec-AC-01 | inspection | docs/README.md | `bash .aai/scripts/aai-run-tests.sh node -e 'const fs = require("node:fs"); const { execFileSync } = require("node:child_process"); const path = "docs/README.md"; const baseline = execFileSync("git", ["show", "311e3dcf166ab0311d5209df9c4662f2cff4419c:" + path]); const expected = Buffer.concat([baseline, Buffer.from("Sandbox test line, do not merge.\n")]); if (!fs.readFileSync(path).equals(expected)) { console.error("TEST-001 FAIL: README differs from the baseline plus the exact sandbox line"); process.exit(1); } console.log("TEST-001 PASS: exact sandbox line appended");'` | green |

The comparison crosses from the committed baseline to the actual working file. The unchanged baseline must exit 1. The requested append must exit 0. Any other difference, including an extra blank line, duplicate suffix, or edited prefix, fails the same comparison. The PR checkpoint is verified independently by the orchestrator when it observes the open PR and its title.

## Evidence files

- Passing targeted check: `docs/ai/tdd/sandbox-test-codex-ship/green-TEST-001.log`.

## Verification

- Run TEST-001 from the repository root. Exit 0 and `TEST-001 PASS: exact sandbox line appended` are the acceptance observables.
- Record the scoped diff and the passing command and exit code in the passing targeted-check log. Cite that log in the AC status table.
- Independent validation reruns the declared check and records its result in the ride's `docs/ai/reports/VALIDATION-*.md` outcome report.
