---
id: ride-status-and-resume
type: product
capability: ride-status-and-resume
status: current
delivered_by:
  - ride-status-and-resume
  - pr-resume-identity
  - worktree-decision-bound-to-ride
  - state-commands-silent-harm
  - state-file-crlf
spec: docs/specs/SPEC-0264-spec-ride-status-and-resume.md
updated: 2026-12-27
---

# Where a ride stands, and picking it up again

## What it does

One command now answers where the current piece of work (a "ride") stands:
what is happening, what evidence exists, what blocks it and who acts next.
Before, that answer was spread over the state file, the event log, the loop's
tick lines and the agent's own prose. The same command has a second mode that
checks whether the ride's outside effects (the push, the pull request, the
close, the metrics record) already happened, so an interrupted ride does not
repeat them. A plain `/aai-ship` with no argument now continues the ride in
progress instead of starting a different one.

## How to use it

Status of the current ride:

```
node .aai/scripts/ride-status.mjs
```

prints six lines, for example:

```
ride: ride-status-and-resume (intake_change) spec=docs/specs/SPEC-0264-spec-ride-status-and-resume.md ceremony=2
current action: phase=code_review status=in_progress; dispatcher: dispatch rule 11 -> Validation
evidence: validation=not_run; review=not_run required=true; tdd=GREEN mutation_records=20; pr=none
blocker: none
next decision: loop: /aai-loop - dispatch of Validation by rule 11
decisions: strategy=tdd ref=ride-status-and-resume reused=true; worktree=recommended/worktree ref_binding=focus
```

`mutation_records` counts the current record of each test, not the archived
earlier ones.

With no ride in focus the first line reads `ride: none (no current focus)`.
A damaged state file is reported as the blocker `state_invalid`.

Already-done check:

```
node .aai/scripts/ride-status.mjs probe
```

prints `pushed`, `pr_open`, `closed` and `flushed`, each `done`, `not_done`,
`unknown` or `skipped`, with the evidence it used (for example the open pull
request's number). Its last line, `resume:`, says how a
no-argument `/aai-ship` continues: `merge pr=<n>` (the ride is closed, pushed
and its pull request is open), `pr_step5 ref=<slug>` (the ride is closed but
its branch needs pushing, has no pull request, or still needs a PR-number stamp), `loop` (the ride
is still in progress), `pr_lookup_retry ref=<slug>` (the provider could not
establish the PR state for a closed ride), or `none` (no ride to
resume, for example a fresh branch or the base branch). Both modes take
`--json`, `--state <path>` and `--root <dir>`. The probe also takes
`--branch <name>`, `--base <name>` and `--retry-unknown`. Ship uses the latter to retry the
same branch once. If the result remains unknown, the same ride stays
selected until its PR state can be established. The probe verifies the
origin repository and both branch names before reusing a PR. If a create may
have reached the provider but the probe cannot find the PR, automatic
creation stays paused. The create record is shared by worktrees of the same
local clone. Once a matching PR appears, the ride can record its
number in the already closed documents.

Where the agents use it:

- `/aai-ship` with no argument follows the `resume:` line. It continues a ride
  in progress; for a closed ride whose branch or pull request is not out yet
  it checks the existing commit and finishes the pending PR steps. Once the
  number is recorded and pushed, it points to `/aai-merge <n>`. A damaged state file stops it with a
  pointer to `/aai-check-state`. With no ride to resume it picks the next
  roadmap item as before.
- The pull request step runs the check first: a branch already pushed at its
  head is not pushed again, and an open pull request is reported and watched
  instead of creating a second one.
- The autonomous loop prints the status lines after its summary.

## Data model

None. The command reads the existing state file, event log, metrics ledger and
decision ledger and writes nothing in either mode.

## Interfaces and contracts

- New read-only script `.aai/scripts/ride-status.mjs` (Node only, no shell
  launcher). Exit 0 when a report is printed, 2 on a usage error, 1 on an
  internal error.
- The current action and the next decision are taken from the dispatcher's own
  decision function, so the status cannot disagree with what the loop will do.
- The probe asks git and the platform adapter (`gh` on GitHub) read-only
  questions; it never pushes, creates, closes or flushes.
- Routine decisions survive a resume: a strategy recorded for the ride is
  reused (`reused=true`) and a recorded worktree decision is not asked again.
- A worktree decision counts only for the ride it was made for
  (`worktree.ref_id` in the state file). The status line prints
  `ref_binding=focus` for the current ride's own decision, `ref_binding=other`
  for a decision left by another ride, and `ref_binding=none` when no decision
  or no ride is recorded. With `other`, or with a decision recorded by an older
  version that names no ride, the loop asks the worktree question again where
  that question applies (a recommended or required worktree, or a protected
  level 3 ride); the dispatcher's reasons name the cause. `--json` also carries the recorded ride
  as `decisions.worktree.ref_id`.
- A decision that replaces another ride's removes that ride's branch, path and
  review scope from the state file unless the same command names new ones, and
  prints what it removed. The base branch stays, because planning writes it for
  the new ride before the decision; the note names it so that a leftover is seen.
- The state file may have LF or CRLF line endings, for example after an editor on
  Windows saved it. Every command reads both the same way, and a `state.mjs`
  write keeps the one the file has. A file that mixes them is stored with LF; a
  write of a review scope and `set-validation --keep-verdict` refuse it instead.
  The metrics flush, the ride handoff and `check-state.mjs --repair` store LF.
- Technology extraction does not take the focus from a ride:
  `set-focus --type technology_extraction` is refused while a ride is in focus.
- `/aai-ship`, the pull request step and the loop prompts changed as listed
  above.
