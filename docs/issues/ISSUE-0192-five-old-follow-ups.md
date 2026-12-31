---
id: five-old-follow-ups
type: issue
number: 192
status: done
user_visible: true
capability: telemetry
links:
  pr:
    - 840
  commits: []
---

# Five small defects left open in the follow-up registry

## Summary
- Five open follow-ups were reproduced again on main `80225254` on 2026-12-30. Each one is a small fix in a script this repository ships, or in its test suite.

## Type
- bug

## Impact
- Everybody who works on this repository: the first defect stops CI for all pull requests within days.
- Projects with AAI installed: false audit findings, a loop that repeats a step without effect, an overwritten worktree decision.
- Severity: P2.

## Current Behavior
1. `tests/skills/test-aai-follow-ups.sh` passes the whole `verify-closures --json` output as one command argument. The output has 112,304 bytes and grows by about 3 kB a day. Linux allows 131,072 bytes for one argument.
2. A document was delivered, closed and then reopened by a `doc_lifecycle` event. One later commit such as `chore(close): disclose that <id> was reopened` makes `docs-audit` report `probable-false-open` again.
3. `lane-gate.mjs --sweep-check` prints `outcome=live` for a pull request without a sweep record although it looks nothing up. The CI job then prints `consistent pr_sweep record found`.
4. (a) A closed focus with no work item but with recorded runs, whose flush is refused, gets the Metrics Flush dispatch on every tick. The flush skips it every time.
   (b) With `autonomy: high` a recorded worktree decision that names no ride is replaced by `inline`.
5. The tests audit proposes a non-shell test file (`.test.mjs`, `.Tests.ps1`) for removal although it cannot see the single tests in it.

## Expected Behavior
1. The suite passes its payloads by standard input, so their size does not matter.
2. A commit that changes only records and documents is no delivery of a reopened document. A delivery after the reopen is still found.
3. Both messages say what was checked and what was not.
4. (a) The loop names the `clear-focus` command. (b) The recorded worktree decision stays.
5. A non-shell test file is always kept as `suspect`.

## Verification
- One new test per defect that fails before the fix; the affected suites; one full sweep before close.

## Constraints / Risks
- Current rules (context): `docs/product/telemetry.md` "Interfaces" (rule 4b), `docs/product/autonomy-setting.md` "Interfaces and contracts", `docs/product/tests-audit.md` "What it does", `docs/USER_GUIDE.md` (`probable-false-open`).
- Main risk of item 2: hiding a real false-open. Only commits after a recorded reopen are judged by the paths they change, and every other kind of evidence stays as it is.
- No secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-30

### Will do
- `tests/skills/test-aai-follow-ups.sh` passes large payloads by file or standard input, everywhere in that suite.
- A commit that only talks about a reopened document does not raise the probable-false-open finding again. A document that is really delivered but still open is still found.
- `lane-gate.mjs --sweep-check` and the CI job that runs it print only what is true.
- When nothing can act on a closed focus, the loop names the clear-focus remedy instead of dispatching Metrics Flush again and again.
- `autonomy: high` does not replace a recorded worktree decision with inline.
- Non-shell test files (`.test.mjs`, `.Tests.ps1` and the other kinds without per-function tracing) are always kept as suspect and never proposed for removal.
- Registry bookkeeping: ten named follow-ups are closed with their reason, and the owner's signature is recorded on the three amendments of PR #828.

### Won't do
- GitHub Enterprise support.
- Per-test parsing of Node or Pester files.
- New gates. What the sweep check allows or denies does not change.
- The missing re-confirm step for a ride inside its own worktree; it stays open as a P3 follow-up.
- Any other item of the triage.

### Behaviour changes
- The text of the sweep check and of its CI job.
- The five corrected behaviours listed under Expected Behavior.

## Notes
- Follow-ups addressed: `fu-follow-ups-verify-closures-argv`, `fu-falseopen-rearms-on-disclosure`, `fu-4b-item-absent-with-runs-wedge`, `fu-reask-inside-own-worktree` (the overwrite only), `fu-tests-audit-non-shell-units`.
