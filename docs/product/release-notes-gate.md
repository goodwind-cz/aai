---
id: release-notes-gate
type: product
capability: release-notes-gate
status: current
delivered_by:
  - release-notes-gate
  - aai-authored-commits-no-notes
spec: docs/specs/SPEC-0229-spec-release-notes-gate.md
updated: 2026-10-29
---

# Release notes gate

## What it does

A pull request that changes a shipped surface must add a new unreleased changelog entry, or say why it has no notes. Shipped surfaces are the AAI layer, GitHub workflows, harness skill trees, root executables, and eight user-facing documentation paths: `README.md`, `AGENTS.md`, `CLAUDE.md`, `CODEX.md`, `GEMINI.md`, `SKILLS.md`, `docs/USER_GUIDE.md`, and anything under `docs/product/`. The first six are the root files `aai-sync` installs into a target; the other two are the pages AAI users read on GitHub. Matching is exact, so `docs/README.md`, `sub/README.md` and `docs/product-notes.md` are not shipped. All other docs paths stay exempt, as do tests and evidence-only changes. The release audit (`aai-release --dry-run`) classifies merged pull requests with the same function. An old unchanged entry, an empty scaffold, and a blank reason do not count.

## How to use it

`/aai-pr` runs the check on the staged patch and the final proposed pull request body before commit or push. To skip notes, put one line in that body: `no-notes: <reason>`. The reason must contain text after the colon. CI runs the same check on the pull request range and body. The skill-suite aggregate now requires `release notes` to succeed on every PR run, including an eligible body-only edit that reuses source validation. The event body is written to a file and checked against the current base/head range; removing an exemption can fail the current run even when source jobs are skipped. This repository does not change branch protection.

## Commits AAI writes itself

The release audit lists every commit since the last tag that changes a shipped path without a pull request number, unless the commit adds notes or carries a `no-notes:` line. AAI's own scripted commits now carry such a line: the release cut (`chore(release): <version>`) and the intake submission (`docs: submit intake <id>`). A test pins every commit call under `.aai/scripts`, so a new script that commits must either write the line or be named as an exemption.

Commits written before that line existed are recognised by what they change, never by their subject alone:

- A vendored layer update. Either the commit rewrote a sync-stamped `.aai/system/AAI_PIN.md` and changed only layer paths, or the project gitignores `.aai/`, its checkout carries a sync-stamped pin, and the commit changed only files `aai-sync` or `aai-bootstrap` write: the `aai-*` skill folders under `.claude/skills/` and `.agents/skills/`, `.codex/skills/`, `.gemini/skills/`, the dynamic skill indexes and `SKILLS.md`. In that gitignored case, an update that also edits `CLAUDE.md`, `AGENTS.md`, `CODEX.md`, `GEMINI.md`, harness settings, a project-owned skill (including one named `aai-project-*`) or `.github/` is still listed. With a tracked pin, the pin rewrite is the witness and any layer path counts.
- A close-work-item close. The commit changed no shipped file other than `docs/product/` pages or `docs/USER_GUIDE.md`, and it either added a `work_item_closed` event or carries a stable AAI ceremony subject (`chore(close):`, `chore(autogen):`, `docs: submit intake`). The subject never exempts a commit on its own.

Anything that also changes code or another shipped document is still listed.

The audit never skips a commit silently. Each commit it skips without notes is printed on stderr as `NOTE: excluded <sha> <subject> (<reason>)`, and `/aai-release` shows those lines in its plan and check output. The reason is the `no-notes:` text from the commit or from its pull request body, `previous release cut`, `vendored layer update` or `AAI ceremony commit`.

## Data model

None.

## Interfaces and contracts

`node .aai/scripts/release-notes-gate.mjs --staged --body-file <path>` checks the index. `node .aai/scripts/release-notes-gate.mjs --base <sha> --head <sha> --body-file <path>` checks a commit range. Exit 0 prints a PASS line. Exit 1 prints `REFUSED: release-notes` and does not execute the body. `isShipped`, `hasNoNotesReason` and `aaiAuthoredExemption` are exports of that module.

## Limits and non-goals

The gate does not merge a pull request and does not cut a release. It does not classify already-merged release ranges. A missing Git history or an unreadable body fails closed.

## Links

- Request: docs/issues/CHANGE-0211-release-notes-gate.md
- Spec: docs/specs/SPEC-0229-spec-release-notes-gate.md
- Validation evidence: docs/ai/reports/VALIDATION-20261013T235143Z-release-notes-gate.md
