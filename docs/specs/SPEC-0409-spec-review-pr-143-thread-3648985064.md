---
id: spec-review-pr-143-thread-3648985064
type: spec
number: 409
status: done
frozen_sha256: 067faca5a114482e1811109df6f319185d26c139ce9e11855bdf192a08293fce
ceremony_level: 2
user_visible: false
links:
  requirement: review-pr-143-thread-3648985064
  rfc: null
  pr:
    - 789
  commits: []
---

# Keep friction test records and cleanup inside the fixture

SPEC-FROZEN: true

## Links

- Requirement: docs/issues/ISSUE-0177-review-pr-143-thread-3648985064.md
- Existing contract: docs/specs/SPEC-0078-spec-friction-capture-foundation.md, Spec-AC-08 and TEST-013
- Protocol: .aai/system/FRICTION_PROTOCOL.md, Redaction and privacy policy
- Technology contract: docs/TECHNOLOGY.md

## Confirmed Scope
Confirmed by: project owner, 2026-12-25

### Will do
- Recheck the issue in goodwind-cz/aai, address only the confirmed cause and add focused verification.
- Use a disposable checkout with sentinel observations and an unrelated temporary file. Exercise normal completion, early failure and a filtered run. Compare sentinel contents and confirm only test artifacts are removed.

### Won't do
- No unrelated fixes, manual changes to the original PR or other projects, publication of private reports, automatic resolution of the thread, deployment or merge.

### Behaviour changes
- Test writes and cleanup affect only files owned by the test. The default destination and ignore rules remain covered in an isolated project.
- No additional interfaces or changes to unrelated defaults are intended.

## Implementation strategy

- Strategy: loop
- Rationale: One shell suite owns both the unsafe write and cleanup. A disposable project can demonstrate both failures before the fix and exercise the real CLI and Git afterwards.

Registry items closed by this scope: none

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: Keep the reproduction and regression checks separate from existing local observations.
- User decision: worktree, already recorded for this issue
- Base ref: main
- Worktree branch/path: feature/review-pr-143-thread-3648985064 in the existing dedicated checkout
- Review scope: tests/skills/test-aai-friction.sh and the issue, spec and associated evidence for this ref against main. Independent validation and code review are required.

## Acceptance Criteria Mapping

- Spec-AC-01 addresses Will do item 1. TEST-013 exercises the recorder's default path and the repository's ignore rules in an isolated project.
- Spec-AC-02 addresses Will do items 1 and 2. TEST-021 checks that the suite owns every file it changes, including when the exit trap runs without TEST-013.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN TEST-013 runs, even with an inherited spool override, the copied recorder SHALL exit 0 and create exactly one parseable observation at the fresh fixture's default docs/ai/friction/observations.jsonl. The override SHALL remain untouched. Git SHALL ignore the generated file, report no status entry for it and track docs/ai/friction/.gitkeep. | done | TEST-013 passed, docs/ai/validation/review-pr-143-thread-3648985064/round-2/direct013.log and docs/ai/reviews/review-20261226T003837Z.md | — | TEST-013 |
| Spec-AC-02 | WHEN the suite completes normally, fails early or runs a filter excluding TEST-013, it SHALL leave pre-existing observations.jsonl and an unrelated .tmp-* file byte-identical and remove only its own temporary directory under default cleanup settings. | done | TEST-021 passed, docs/ai/validation/review-pr-143-thread-3648985064/round-2/direct021.log and docs/ai/reviews/review-20261226T003837Z.md | — | TEST-021 |

## Implementation plan

On the reviewed main revision the suite runs the source recorder in TEST-013,
deletes its default file there and unconditionally removes that path and
matching temporary files on EXIT. The recorder resolves its root from its
own module path. Changing the working directory alone still targets the
source project.

1. In tests/skills/test-aai-friction.sh remove all cleanup aimed at the source spool. Retain the existing private mktemp directory, its EXIT trap and KEEP_TEST_DIR behavior.
2. Within that directory build a fresh Git project using the shipped .gitignore and .gitkeep. Copy the recorder and its local dependencies with their relative paths. Clear AAI_FRICTION_SPOOL_DIR for the default-path invocation. Check the newly written file, git check-ignore, path-scoped git status --porcelain and the tracked placeholder. Preserve the source .gitkeep tracking check with a read-only query. Keep fixture Git operations independent of any inherited Git index or work tree.
3. Register a focused regression in the same suite. Run the copied suite against synthetic files only, reach its real EXIT trap and compare sentinel bytes after each invocation. Use selected child tests to avoid a recursive full run. Leave production scripts, ignore rules and other suites unchanged. Use Bash 3.2 and portable Linux/macOS commands.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
|---|---|---|---|---|---|
| TEST-013 | Spec-AC-01 | integration | tests/skills/test-aai-friction.sh | Run test_013_gitignore with no pre-existing fixture record. Prove a single valid default write and Git ignore, status and tracking results. Exercise an inherited override pointed at a separate sentinel through TEST-021. | green |
| TEST-021 | Spec-AC-02 | integration | tests/skills/test-aai-friction.sh | Run test_021_spool_isolation. Check successful TEST-013, a controlled early failure with its expected diagnostic and a successful different selector. Compare both caller files after each exit and verify private cleanup. | green |

Observe RED first in a disposable copy with synthetic sentinel files.
Run the unchanged suite with normal completion, an induced early error
and a filter excluding TEST-013. Observe the missing or changed files
even when the suite exits successfully. Check the inherited override
case separately for a misdirected append. Record the observed exit
codes, diagnostic and comparisons in the implementation evidence.
Never exercise the unsafe version in the working project or seed any
real observation directory. Use a fresh fixture or reseed the disposable
files before each case.

For GREEN repeat those comparisons including the complete no-argument
suite in a disposable checkout. A selected successful TEST-013 covers
the same trap path in the registered regression without running all tests
twice. A missing required fixture file can exercise an early exit 1,
and test_015_help can exercise the other successful selector. Confirm
the intended paths actually ran. One unrelated matching file represents
the wildcard deletion hazard. Concurrent workloads and uncatchable
termination are outside these checks. Private directory ownership
eliminates the need to enumerate or restore concurrent files.

## Verification

Run the following from the repository root after isolation is in place.

- Spec-AC-01 — `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-friction.sh test_013_gitignore` exits 0 with TEST-013 passing.
- Spec-AC-02 — `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-friction.sh test_021_spool_isolation` exits 0 only when all sentinel and cleanup comparisons pass.
- Run `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-friction.sh` for the whole suite, including both registered cases. Require exit 0 and ALL TESTS PASSED. Check the declared companion with `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-layer-profiles.sh` and require exit 0.

## Evidence contract

### Evidence by strategy

For loop, describe the RED observation in the implementation handoff.
Save the green command output and exit codes for both test IDs under
`docs/ai/tdd/review-pr-143-thread-3648985064/` in `green-013.log` and
`green-021.log` or equivalent named logs. Reference the exact proof
paths in the AC table. Include the ref, test and AC IDs, scope and
revision or diff range in the evidence. Report untested platforms.
Complete only after both tests are green, both ACs have terminal
statuses and independent validation and review have recorded their results.
