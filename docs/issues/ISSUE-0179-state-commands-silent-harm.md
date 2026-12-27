---
id: state-commands-silent-harm
type: issue
number: 179
status: done
user_visible: true
capability: ride-status-and-resume
links:
  pr:
    - 799
  commits: []
---

# Commands that write AAI state silently do the wrong thing

## Summary
- Seven registered findings about commands that write the ride record or carry ledger lines. Each one ends with exit 0 although the result is wrong.

## Type
- bug

## Impact
- Every project that uses AAI. The worst case removes committed ledger lines from another checkout.
- Severity: medium. The way state is written changes.

## Current Behavior
Read in the code of origin/main at 4ad446f1. Each point is reproduced by a test before it is fixed.
- `fu-reconcile-path-case-reads-absent`: `reconcile-telemetry.mjs --events docs/ai/events.jsonl` on a file system that ignores letter case finds the file but not its committed version. It takes the whole ledger for uncommitted and removes the committed lines from the source checkout. Run once by hand on macOS: a ledger with two committed lines was left empty.
- `fu-reset-block-force-eats-block`: `state.mjs reset-block last_validation --force code_review` resets only the first block. `--force` takes the next word as its value.
- `fu-worktree-decision-keeps-old-details`: `set-worktree --user-decision` records the decision for the new ride and keeps the branch, path, base and review scope of the previous ride.
- `fu-tech-extract-focus-clobber`: the technology extraction prompt ends with `set-focus`, which replaces the focus of a ride in progress.
- `fu-append-run-started-guard`: `append-run` accepts a start before the previous run of the same ride ended, with no word about it.
- `fu-set-strategy-ref-shape`: `set-strategy --ref ""` with no focus writes an empty ride.
- `fu-clearfocus-announces-unwritten-phase`: `clear-focus` reports `phase=closed status=done` also when the work item has no such field, or when there is no work item.

## Expected Behavior
- Each command does the right thing, or changes nothing and says what to do.

## Steps to Reproduce (if applicable)
1) Run the calls named above in a disposable repository.
2) Compare the STATE file or the ledger with the message and exit code.

## Acceptance Criteria
- AC-001: No ledger path spelling makes `reconcile-telemetry.mjs` remove a committed line. A ledger that really is not committed is still carried.
- AC-002: `reset-block` acts on every block it is given, wherever `--force` stands.
- AC-003: A decision for a new ride does not present the scope, path or branch of another ride as its own. What the new ride's own planning wrote stays.
- AC-004: Technology extraction leaves the focus of a ride in progress alone.
- AC-005: A run that starts before the previous run of its ride ended is not recorded silently. Runs that really overlap are still recorded.
- AC-006: `set-strategy` never records an empty or malformed ride.
- AC-007: `clear-focus` reports only what it wrote, and closes a work item that lacked the fields.
- AC-008: A refused write leaves the file identical byte for byte. A successful one changes only its own fields, also in a file with CRLF line endings.

## Verification
- Focused tests that fail on origin/main and pass with the fix, each with a negative control; one full sweep; CI.

## Constraints / Risks
- Protected state writer (`.aai/scripts/state.mjs`), so ceremony level 3.
- A new refusal must not hit a call that a prompt, script or test makes today.
- Letter case behaves differently per file system. Linux is proven by CI.
- Secrets preflight: no secret is referenced.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-27; batch chosen by the owner

### Will do
- Fix the seven findings named above, each reproduced first by a test that fails on origin/main. A finding that does not reproduce is closed with that proof instead.

### Won't do
- Rewrite existing STATE files or ledgers, or change the STATE format.
- Change who may decide or sign anything.
- Add a function or a setting.

### Behaviour changes
- A command that would do the wrong thing either does the right one or refuses with a message that says what to do. The CHANGELOG names each new refusal.

## Notes
- STATE edited by hand in forms the AAI tools never write is out of scope, beyond not making it worse.
- A finding that needs more than this stays open and is reported.
