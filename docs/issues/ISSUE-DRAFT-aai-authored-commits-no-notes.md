---
id: aai-authored-commits-no-notes
type: issue
number: null
status: draft
capability: release-notes-gate
user_visible: true
links:
  pr: []
  commits: []
---

# Commits AAI authors itself carry a no-notes reason the release audit recognises

## Summary

A downstream release audit lists commits that AAI itself authored as missing release notes. Every commit path where AAI writes the commit message must carry a `no-notes: <reason>` line in the exact form the audit parses, a test must pin that inventory, and historical AAI-authored commits that predate the line must stop being reported.

## Type

- bug

## Impact

- Who: every downstream project that cuts a release with `aai-release` after vendored AAI updates or close ceremonies landed outside a pull request.
- Severity/priority: medium. The release cut refuses `missing-notes` until the operator rewrites history or adds notes by hand (workaround: manual).

## Current Behavior

Reported upstream as GitHub issue https://github.com/goodwind-cz/aai/issues/636 (aai-friction, downstream on v2026.12.06). Reported text, quoted as data:

> AAI-authored commits (close-work-item close ceremony, vendored AAI update) historically had no 'no-notes:' line, so aai-release lists them as missing release notes. Please verify every AAI-authored commit path writes a no-notes reason.

Report metadata: failure_class missing_or_invalid_artifact, skill aai-release / notes-history-audit, impact medium, reproducible true, workaround manual.

Rule in force: `.aai/scripts/release-finish.mjs` `audit()` (around line 197) walks every commit since the previous release tag. A commit without a PR number that changes a shipped surface (`isShipped` in `.aai/scripts/release-notes-gate.mjs` line 12: `.aai/`, harness folders, root shims, `docs/USER_GUIDE.md`, `docs/product/`, root scripts) passes only when it adds rolled CHANGELOG notes or its message body has a line matching `^no-notes:[ \t]*\S` (`hasNoNotesReason`, line 19). Observed AAI commit paths:

- Scripts that commit with a fixed message: `intake-doc-submit.mjs` (`docs: submit intake <id>`; its isolated checkout regenerates `docs/USER_GUIDE.md`, a shipped surface), `aai-release.mjs` and `release-finish.mjs` (`chore(release): <version>`). None writes a `no-notes:` line.
- Commits the operator makes from AAI output: `aai-update.mjs` ends with "commit manually" and suggests no message, so a vendored layer update (all under `.aai/` and the harness folders, rewriting `.aai/system/AAI_PIN.md`) lands with no reason line.
- Historical close ceremony commits in AAI's own history use subjects such as `chore(close): CHANGE-0089 close ceremony (pr #192)` and `chore(close): CHANGE-0147 closed (PR #262, commit 838c8a1)`; neither form is a PR number the audit parses, and the close ceremony stamps `docs/product/` pages.

## Expected Behavior

- Every code path in `.aai/scripts` that creates a commit on a branch writes a `no-notes: <reason>` paragraph the audit's `hasNoNotesReason` accepts; paths that create commits never reachable from a branch (allocator reservation objects, disposable rehearsals, test fixtures) are named exemptions.
- Where AAI hands the commit to the operator (vendored update), its output suggests a commit message that includes the `no-notes:` line.
- A test enumerates every commit-creating call site under `.aai/scripts` and fails when a new one is neither writing a `no-notes:` line nor a named exemption.
- The release audit stops reporting historical AAI-authored commits that predate the line: an unnumbered vendored layer update (changes `.aai/system/AAI_PIN.md`, every shipped path inside the vendored layer) and an unnumbered AAI ceremony commit (stable `chore(close):` / `chore(autogen):` / `docs: submit intake` subject whose shipped paths are only generated docs) are exempt; any commit changing shipped code outside those shapes is still reported.

## Steps to Reproduce

1. In a scratch repository with a release tag, commit a change under `.aai/` that rewrites `.aai/system/AAI_PIN.md` with the subject `chore: update AAI` and no body.
2. Commit a `docs/product/x.md` edit with the subject `chore(close): CHANGE-0001 close ceremony (pr #1)`.
3. Run the release audit (`release-finish.mjs --audit` preview) on that range: both commits are listed as missing notes.

## Verification

- Inventory test fails on the pre-change tree (unlisted or reason-less commit sites) and passes after.
- Behavioural tests: `aai-release` cut commit body and `intake-doc-submit` commit body each contain a `no-notes:` line; `aai-update` next-steps output suggests one; the audit exempts the two historical shapes and still reports a code commit that only borrows a ceremony subject.
- Existing suites for the release notes gate, release, update and intake submit stay green.

## Constraints / Risks

- A parallel change (issue #635) edits `release-finish.mjs` `parseSubject` and adds `--since`; keep audit edits to one call site and put the classifier in `release-notes-gate.mjs`.
- Exemption must never cover a commit changing shipped code by subject alone; files decide.
- No secrets referenced.

## Notes

- Source issue: https://github.com/goodwind-cz/aai/issues/636.
- Assumption: vendored layer = paths `isShipped` classifies under `.aai/`, `.claude/`, `.codex/`, `.agents/`, `.gemini/`, `.github/` plus the root shim files; the pin file is the vendored-update witness because only `aai-sync` rewrites it.
- Assumption: `close-work-item.mjs` itself never commits (verified: no commit call in the file), so it needs no change and its hash pin is untouched.
- Human intake time: null (autopilot default).
