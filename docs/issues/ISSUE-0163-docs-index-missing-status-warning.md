---
id: docs-index-missing-status-warning
type: issue
number: 163
status: draft
user_visible: true
links:
  pr: []
  commits: []
---

# Docs index silently files a document without a status key under Drafts

## Summary
- Source: https://github.com/goodwind-cz/aai/issues/740 (aai-friction report, low impact). The issue text, quoted as data:

  > Docs index: a scanned doc whose frontmatter has no status key is silently listed under Drafts (status defaults to draft), with no warning, even under --strict. Expected: report it like an unknown status, or support a frontmatter marker or exclude glob for non-lifecycle content such as release-notes files.

- Cause: `.aai/scripts/generate-docs-index.mjs` reads `(fm.status ?? 'draft')`, so a missing key becomes `draft` with no report. An unknown status value is reported; a missing one is not.
- `docs/releases` is a scanned directory, so downstream release-notes files with frontmatter but no `status` land in Drafts and look like open work.

## Steps to reproduce
1. Add a tracked `docs/releases/notes.md` whose frontmatter has `id` but no `status`.
2. Run `node .aai/scripts/generate-docs-index.mjs` (with and without `--strict`).
3. The doc is listed under Drafts; no warning is printed and nothing appears in `docs/INDEX.violations.md`.

## Expected
- The run prints a warning naming the file and the fix (add a `status:` line with one of the allowed values), in both modes.
- The doc is listed in `docs/INDEX.violations.md`.

## Project rules (context)
- Status handling: `.aai/scripts/generate-docs-index.mjs` scan loop (`fm.status ?? 'draft'`, the unknown-status `failures` branch, `warnings`).
- The docs-audit wrapper surfaces index warnings: `.aai/SKILL_DOCS_AUDIT.prompt.md`, `.aai/scripts/docs-audit.mjs`.

## Acceptance Criteria
- AC-001: A scanned doc with frontmatter but no `status` key produces a warning naming its path and the allowed values, with and without `--strict`.
- AC-002: That doc is listed in `docs/INDEX.violations.md`; its placement in `docs/INDEX.md` (Drafts) and the exit code are unchanged in both modes.
- AC-003: A doc with an explicit `status: draft` produces no new warning; existing docs-index and docs-audit suites stay green; the new behaviour is pinned by a test.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-18

### Will do
- Warn about a missing `status` key (path plus allowed values) in both modes.
- List such docs in `docs/INDEX.violations.md`.
- Tests; CHANGELOG `[unreleased]` entry.

### Won't do
- Failing `--strict` on a missing status: downstream release-notes files without `status` would turn every strict run red. Revisit together with an exclusion mechanism.
- A frontmatter marker or exclude glob for non-lifecycle content (new capability, needs the owner's word).
- Changing where the doc is placed in the index, or the default status.

### Behaviour changes
- New warning line and a new `docs/INDEX.violations.md` entry for docs without a `status` key. No exit-code change.
