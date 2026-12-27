---
id: ride-completion
type: product
capability: ride-completion
status: current
delivered_by:
  - simple-and-friendly-to-use
  - inherited-workspace-files
  - pr-false-stops
spec: docs/specs/SPEC-0172-spec-simple-and-friendly-to-use.md
updated: 2026-12-27
---

# A ride that finishes, measurably

## What it does

Three things now hold on every ride, and each of them is measured rather than
promised.

**A ride leaves nothing behind.** When work is pushed, a gate checks four
things: no uncommitted files of the ride, no document still open for work that shipped, no
outstanding audit finding, and no follow-up the ride filed about its own
ceremony. If any of them is true the push stops and names what is left. The
check runs on the real path, before the push, not only in tests.

The audit part only stops a push for findings in documents the ride changed:
committed on its branch since it left the base branch, modified, or new and
not yet committed. A finding in any other document is still listed, under a
separate non-blocking heading, and the ride reports it rather than fixing it.

The files part only stops a push for files the ride may have made or changed.
When work starts, AAI records which files are already uncommitted, with a
fingerprint of each one. Before the push, a file on that record that is still
the same is listed under `files_inherited` and does not block, unless one of
these holds:

- it is staged;
- it is in the recorded review scope or inline review scope, or the branch changed it against its base;
- it is a document under `docs/`, anything under `docs/ai/`, `.aai/` or
  `.claude/skills/`, a generated page, the dashboard template, or a source file that now names other
  documents than its committed version. AAI or its documentation pages use these;
- Git itself uses it in this repository: `.gitattributes`, `.gitignore`,
  `.gitmodules`, the hook folder, or a file that a Git setting or an included
  Git config names;
- it cannot be read, or it is a folder with a Git repository of its own.

AAI never adds such a file to the pull request, changes it or deletes it.

**The whole journey is scripted and timed.** One command drives a fresh
throwaway project from intake through freeze, commit, merge, close and audit,
with input closed so nothing can wait on a person. It reports how many steps
ran, how many failed, and how many times something asked a question. The
current answer is 40 steps, 0 failures, 0 questions.

**Documentation changes stop paying for a full test run.** Two file families
were not listed in the map that decides which tests a change needs, so any
change touching them escalated to the ~25-minute full sweep. They are now
mapped to the suites that actually read them, and replaying two real past pull
requests through the map selects real suites and never escalates.

## What you will notice

- A pull request whose diff is documentation or ledgers finishes in minutes
  instead of tens of minutes.
- A push that would have left a draft document behind now stops and says so.
- A push no longer stops for an audit finding that was already on the base
  branch in a document the ride never touched. The finding is still printed.
- A push no longer stops for a file that somebody else left uncommitted before
  the work started. The file is still printed, and every file that does stop
  the push now carries the reason.
- A second push into your own pull request is no longer reported as a conflict
  with itself. Every other open pull request that changes the same generated
  page still stops the push.
- A frozen spec whose intake document only got its number no longer asks the
  owner for a signature. The rename is undone and the frozen hash compared; any
  other change still asks.
- Each release run records a comparable measurement of the journey, so "it
  behaves worse than it used to" becomes a difference between two numbers
  instead of an impression.

## Limits

- The audit part compares against the base branch (the one the pull request
  targets: the recorded one, else the default branch of the remote as Git knows
  it locally, else `main`). A finding the ride
  causes in a document it did not edit is listed as non-blocking; the
  repository-wide audit in CI still fails on it. When the base cannot be
  found, the check runs on the base branch itself, or the base already contains
  the current commit, every finding stops the push again and one NOTE line says why.

- The files part works from the record alone. It compares each uncommitted file
  with one record made when the work started. It does not know who changed a
  file. The check does not find every way in which a listed file can influence
  what is committed, for example through a script, a tool or a Git setting. The
  ride's own code may also depend on a listed file, so tests can pass locally and
  fail in a clean checkout.
- Projects with symbolic links get no benefit from the list. One committed link
  anywhere, or any link in a folder the generated pages are made from (`docs/`,
  `.aai/`, `.claude/skills/`, `tests/`, `services/`, `apps/`, `packages/`,
  `convex/`, `supabase/`), and every uncommitted file stops the push, because a
  file could reach a page through the link. One NOTE line names the link.
- The record is made by the first step of the AAI loop. A ride that already has
  a commit, a spec (also in a subfolder), a finished role, a later phase or a step in its log gets none, and a ride
  that moves to another folder or worktree leaves its record behind. Without a
  record every uncommitted file stops the push, and one NOTE line says why.
  The same happens when the review scope is not recorded in the AAI state at
  that moment, for example because the metrics flush has cleared it.
  The base branch is the recorded one, else the default branch of the remote as
  Git knows it locally, else `main`; when none exists, no record is made.

- The gate trusts the reference it is given. Pointed at the wrong one it
  reports a clean result, so it protects an honest ride rather than defending
  against a dishonest argument.
- The measured journey runs against a throwaway project, not against yours. It
  proves the path works; it does not prove your repository is healthy.
- The reduced pull-request time is measured against past runs. The first real
  documentation-only pull request after this ships is what confirms it.
- A requirement-only pull request still escalates to the full sweep; that file
  family remains unmapped and is tracked separately.

## Data model

- New record file `docs/ai/tests/golden-flow.jsonl`, append-only, one line per
  measured journey. Each line carries when the journey ran, on which version
  and platform, how many steps it took, how many failed, how many questions it
  had to ask, and the four counts of the nothing-left-behind check, plus the
  recent token median and its ceiling.
- The record of the work's start is `aai/ride-start/<ride>.json` inside the Git
  directory of that checkout. Git does not list it and it is never committed.
- No existing file changes shape. The record file is additive, and every
  earlier line stays byte-identical when a new one is appended.

## Interfaces and contracts

- Two new commands: one drives and measures the journey, one checks that
  nothing was left behind. Both are local, read no network, and write only the
  record file named above.
- The nothing-left-behind check answers with a plain report or, with a flag, a
  single machine-readable object; it exits 0 when clean, 1 when something was
  left behind, 2 when it was called wrong. It takes an optional base branch
  to compare against. Its machine-readable object keeps `audit_findings` as
  the blocking count and adds `audit_findings_outside_diff` with its items,
  the base it compared against, and the reason when it could not compare.
  `files_left` stays the blocking count; `files_inherited` with its items,
  `files_left_reasons` and `files_inherited_note` are new.
- The docs audit takes `--changed-from <ref>`: its verdict and exit code then
  count only findings in documents changed since the merge base with that
  ref, and every other finding is listed under "Outside the changed paths".
- The journey command needs a scratch directory of its own. It rebuilds that
  directory on every run, so it refuses one it did not create rather than
  deleting somebody's project.
- The release step now names a missing, stale, or unreadable journey record
  instead of blocking on it.
