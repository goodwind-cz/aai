---
id: intake-numbering-slow-many-branches
type: issue
number: 164
status: draft
user_visible: true
links:
  pr: []
  commits: []
---

# Intake submission spends minutes numbering the draft in a repository with many branches

## Summary
- Downstream report (fh-workspace, Windows): one intake submission takes almost 15 minutes, waiting on the number assignment, and blocks the next intake. Quoted as data:

  > Tak už to dobíhá strašně dlouho to čeká na timeouty na přidělení čísla, jedno odesílání skoro 15 minut. Mezitím nemůžu dělat další intake.

- fh-workspace has 493 branches on origin, 1,018 `refs/aai/docnums/*` refs and five submodules. Intake PRs there merge in about 5 s, so the host is not the bottleneck.
- Causes found in `.aai/scripts/allocate-doc-number.mjs`:
  - `originBranchNumbersAllDirs` ran one `git ls-tree` per origin branch and governed directory (493 x 5 = about 2,465 Git processes; measured 2,491 calls and 36.7 s on a 493-branch fixture on macOS, so minutes on Windows).
  - The widened `git fetch origin` fetched tags and recursed into submodules under the 30 s network deadline, and a failure was silent.
  - `intake-doc-submit.mjs` regenerated the index, overview and user-guide pages after the allocator had already regenerated them.

## Expected
- The branch scan costs a bounded number of Git processes, independent of the branch count, with the same numbers chosen.
- Allocator fetches skip tags and submodules; a failed fetch is named.
- Pages are regenerated once per submission.

## Acceptance Criteria
- AC-001: With 30 origin branches (one doc nested two levels deep), allocation skips every branch-only number and runs no per-branch `ls-tree`; at most 6 `cat-file` calls.
- AC-002: When the batch read fails, the per-ref `ls-tree` listing gives the same result.
- AC-003: Every allocator fetch carries `--no-tags --no-recurse-submodules`; a failing `git fetch origin` prints a WARNING and allocation still exits 0.
- AC-004: `--no-page-regen` numbers the draft without regenerating pages; `intake-doc-submit.mjs` passes it; the default still regenerates.
- AC-005: Existing doc-numbering, reservation, intake and intake-doc-pr suites stay green.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-19

### Will do
- Batch the origin/* branch scan through `git cat-file`, cached per run, with an `ls-tree` fallback.
- `--no-tags --no-recurse-submodules` on allocator fetches; WARNING on a failed origin fetch.
- `--no-page-regen` allocator flag, used by `intake-doc-submit.mjs`.
- Tests, CHANGELOG and USER_GUIDE.

### Won't do
- Changing which numbers are chosen, the reservation protocol or the network deadline.
- A sparse or no-checkout isolated worktree in `intake-doc-submit.mjs` (needs a Windows measurement first).
- Running the submission in the background by default (prompt change; recommended as an operator workaround).

### Scope extension (disclosed)
- Agent-harness rm wrapper on PATH: TEST-3880 message attribution and TEST-3885 low-ulimit arm not applicable; confirmed by the orchestrator 2026-12-19. Test-only change in `tests/skills/test-aai-pre-commit-checks.sh` (TEST-3919 shares the TEST-3880 attribution); `pre-commit-checks.sh` is unchanged (follow-up `fu-precommit-lowfd-native-rm`).
- aai-run-tests watchdog kill race (TEST-007e red on clean main, bash 3.2); confirmed by the orchestrator 2026-12-19. `.aai/scripts/aai-run-tests.sh` stops its watchdog by ending the watchdog's sleep instead of signalling the subshell; new TEST-4170.

### Behaviour changes
- New WARNING line when the allocator's origin fetch fails; new `--no-page-regen` flag. Same numbers, far fewer Git processes.
