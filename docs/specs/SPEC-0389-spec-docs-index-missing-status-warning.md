---
id: spec-docs-index-missing-status-warning
type: spec
number: 389
status: done
mutation_gate: v1
frozen_sha256: e17dbad9d854e472fdf20fa48ed3a42a45cc3d69f224d6748a828d7c6ab6ae2c
ceremony_level: 1
user_visible: true
product_doc: skip — a new warning line and a new section of the generated docs/INDEX.violations.md report; no capability's functional description, data model or contract changes, and the CHANGELOG entry carries the consumer-visible note
links:
  requirement: docs-index-missing-status-warning
  intake: docs/issues/ISSUE-0163-docs-index-missing-status-warning.md
  rfc: null
  pr: []
  commits: []
---

# Docs index warns about a scanned doc without a status key

SPEC-FROZEN: true

Ceremony justification: one script (`.aai/scripts/generate-docs-index.mjs`) gains a report-only warning and a report section; no exit code, placement or default changes, no protected L3 path, and the tests live in the existing docs-audit suite.

## Links

- Requirement: `docs/issues/ISSUE-0163-docs-index-missing-status-warning.md` (id `docs-index-missing-status-warning`).
- Code: `.aai/scripts/generate-docs-index.mjs` (scan loop `fm.status ?? 'draft'`, `warnings`, `writeViolationsReport`).
- Tests: `tests/skills/test-aai-docs-audit.sh` (isolated-repo index arms, helpers `setup_iso_repo`, `isp_gen`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only; Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about a missing frontmatter status in the index.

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

## Implementation strategy

- Strategy: tdd
- Rationale: the behaviour is a deterministic outcome of the generator over an isolated git fixture (stderr lines, the violations file, the index bytes, the exit code). Each case is written first and observed failing on the pre-change tree (no warning, no violations file), and each Test Plan row carries a mutation that must turn it red.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/docs-index-nostatus` on branch `fix/docs-index-nostatus`; no protected L3 path is touched.
- Base ref: origin/main
- Inline review scope: `.aai/scripts/generate-docs-index.mjs`, `tests/skills/test-aai-docs-audit.sh`, `CHANGELOG.md`, the intake and this spec, against origin/main.
- Code review required: true

## Scope

D1 (detection). In the scan loop, a doc whose parsed frontmatter has no `status` key (`!Object.hasOwn(fm, 'status')`) is recorded in a new `missingStatus` list. Its status still defaults to `draft` and it is placed exactly as today. A `status:` line with an empty or `null` value is outside this scope (see Residual risks).
The following exact line prefix is a contract with the mutation column (indentation free):
- `if (!Object.hasOwn(fm, 'status')) {`

D2 (warning). Each such doc adds one entry to the existing `warnings` list, printed in the `N warning(s):` block in both modes:
`no frontmatter status (indexed as draft): <path> — add a status: line with one of <allowed values>`
where `<allowed values>` is `[...DOC_STATUS_ENUM].join(', ')`, the list the existing Fix line names.

D3 (violations report). `writeViolationsReport` gains a fourth argument. When `missingStatus` is non-empty the file is written (also when nothing else is) with a section:
`## Missing frontmatter status (indexed as draft)`, one explanatory line naming the allowed values, then one `- <path>` line per doc. The stdout `Wrote docs/INDEX.violations.md (...)` line adds `, N doc(s) without status`.
The following exact line prefix is a contract (indentation free):
- `if (missingStatus.length > 0) {`

D4 (unchanged). Exit codes in both modes, `docs/INDEX.md` bytes (the doc stays in Drafts with status `draft`), and `--strict` behaviour stay as today; a missing status is never added to `failures`.

D5 (companions). CHANGELOG `## [unreleased] — <title>` heading entry. No prompt-corpus bytes and no new `.aai/**` file, so neither companion obligation applies. Product doc: skipped (frontmatter).

Non-goals: an exclude marker or glob; failing `--strict`; the docs-audit engine's own status handling.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Intake AC-001, Will do 1 | Spec-AC-01 | `bash tests/skills/test-aai-docs-audit.sh test_9401_missing_status_warns` | Exit 0; default and `--strict` stderr each hold the D2 line for the fixture path with the allowed values. RED: no such line. |
| Intake AC-002, Will do 2 | Spec-AC-02 | `bash tests/skills/test-aai-docs-audit.sh test_9402_missing_status_violations` | Exit 0; the violations file lists the path under the D3 heading; index bytes equal the explicit-draft run; exit codes equal. RED: no violations file. |
| Intake AC-003, Will do 3 | Spec-AC-03 | `bash tests/skills/test-aai-docs-audit.sh test_9402_missing_status_violations` and the whole suite | Explicit `status: draft` gives no D2 line and no violations file; existing suite cases unchanged. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a tracked doc under a scanned directory has frontmatter without a `status` key THEN `generate-docs-index.mjs` with and without `--strict` SHALL print on stderr the D2 warning line naming that doc's path and the allowed values. | done | TEST-9401 green, base-tree RED, mutation reddens; full sweep test-20261218-191515 rc 0; `docs/ai/reports/VALIDATION-docs-index-missing-status-warning.md` | — | D1, D2 |
| Spec-AC-02 | WHEN that doc is scanned THEN `docs/INDEX.violations.md` SHALL list its path under `## Missing frontmatter status (indexed as draft)`, and `docs/INDEX.md` bytes and the exit code SHALL equal those of the same run where the doc declares `status: draft`, in both modes. | done | TEST-9402 green (violations heading and path, index bytes and exit codes equal the status draft run), base-tree RED, mutation reddens; full sweep test-20261218-191515 rc 0; `docs/ai/reports/VALIDATION-docs-index-missing-status-warning.md` | — | D3, D4 |
| Spec-AC-03 | WHEN the doc declares `status: draft` THEN the run SHALL print no D2 line and write no violations file; the existing docs-audit suite cases SHALL stay green. | done | TEST-9402 control arm green; docs-audit suite rc 0; 965-doc corpus run prints no missing-status warning; `docs/ai/reports/VALIDATION-docs-index-missing-status-warning.md` | — | D4 |

## Implementation plan

- Scan loop: after the `!fm` legacy branch, record the missing key and push the D2 warning before the status default.
- `writeViolationsReport(skipped, acStatusViolations, nearMissWarnings, missingStatus)`: include `missingStatus` in the write-or-remove condition and add the D3 section; extend the stdout summary condition and line.
- Tests: two arms in `tests/skills/test-aai-docs-audit.sh`, registered in `DA_MAIN_STEPS`.
- Edge cases: a doc with only `id` (repro of the intake, under `docs/releases`); `--strict` on the same fixture; explicit `status: draft` control.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9401 | Spec-AC-01 | integration | tests/skills/test-aai-docs-audit.sh | `test_9401_missing_status_warns`: an isolated repo with a tracked `docs/releases/notes.md` whose frontmatter has `id` and no `status`; the default run and the `--strict` run each exit 0 and their stderr holds the exact D2 line for `docs/releases/notes.md` with the allowed values. RED pre-change: no such line. | target .aai/scripts/generate-docs-index.mjs; `sed:s/if \(!Object\.hasOwn\(fm, 'status'\)\) \{/if (false) {/` drops the detection and the warning assertion must fail | green |
| TEST-9402 | Spec-AC-02, Spec-AC-03 | integration | tests/skills/test-aai-docs-audit.sh | `test_9402_missing_status_violations`: the same fixture; in both modes `docs/INDEX.violations.md` holds the D3 heading and `- docs/releases/notes.md`, the notes row sits in the Drafts table of `docs/INDEX.md`; then the doc gains `status: draft`: both modes print no D2 line, write no violations file, and the index bytes and exit codes equal those of the first runs. RED pre-change: no violations file. | target .aai/scripts/generate-docs-index.mjs; `sed:s/if \(missingStatus\.length > 0\) \{/if (false) {/` drops the section and the violations assertion must fail | green |
Seams crossed: the scan loop to the violations companion file the operator and docs-audit readers open (TEST-9402 reads the real file); the scan loop to the committed index (byte comparison against the explicit-draft run).

Residual risks and why the cases suffice:
- `status:` with an empty or `null` value also defaults to `draft` silently; the confirmed scope names a missing key only, so this case keeps today's behaviour and is recorded as a follow-up.
- One fixture doc stands for the class "frontmatter without status"; the directory (`docs/releases`) is the intake's repro, and detection does not depend on the directory.

## Verification

- RED: each Test Plan selector exits non-zero on the pre-change tree; logs under `docs/ai/tdd/docs-index-missing-status-warning/red/`.
- GREEN: each selector exits 0, logs under `docs/ai/tdd/docs-index-missing-status-warning/green/`.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-docs-audit.sh` exits 0.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal.

## Evidence contract

Per artifact: ref_id `docs-index-missing-status-warning`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/docs-index-missing-status-warning/` (RED and GREEN logs) and the mutation records. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block. Code review: one dual-verdict review over the inline review scope.

### Evidence by strategy

| Strategy     | Evidence this spec may demand                                   |
|--------------|-----------------------------------------------------------------|
| tdd / hybrid | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the full verification matrix — unchanged |
| loop         | per-TEST-xxx green runs; RED-proof observed, storage optional    |
| direct       | targeted regression tests green (exit codes) plus the scoped diff — NO stored RED artifact, NO matrix beyond the declared versions |
| untested     | the recorded strategy rationale plus the scoped diff — no test suites demanded for the scope itself |
