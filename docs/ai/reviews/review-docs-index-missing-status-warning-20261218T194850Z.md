# Code Review: docs-index-missing-status-warning

```yaml
review:
  scope: "git diff origin/main...HEAD (HEAD 203be0806efb9b9e5209f0cedbb22fa523e8360a, branch fix/docs-index-nostatus)"
  spec: docs/specs/SPEC-0389-spec-docs-index-missing-status-warning.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/generate-docs-index.mjs:401-404 (D1 hasOwn check, D2 warning text matching the spec verbatim); TEST-9401 tests/skills/test-aai-docs-audit.sh:10353 rc 0 (re-run in this review)" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/generate-docs-index.mjs:211,219,272-281,566,828,835-836 (D3 section, write condition, stdout count); TEST-9402 tests/skills/test-aai-docs-audit.sh:10371 rc 0 (re-run): heading, list line, Drafts row, INDEX.md byte-equality and exit-code equality against the status: draft run, both modes" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "TEST-9402 control half (no D2 line, no violations file for explicit status: draft); full sweep tests/skills/results/test-20261218-191515 rc 0 cited by validation (tree fde124ee = HEAD tree); real-corpus probe in this review: 965 tracked scanned docs, 0 without status" }
      - { ac: confirmed-scope, call: compliant,
          citation: "generate-docs-index.mjs -> Will do 1+2; test-aai-docs-audit.sh -> Will do 3 (tests); CHANGELOG.md -> Will do 3; SPEC-DRAFT spec -> the ride's planning artifact supporting all items; docs/INDEX.md -> generated file (new spec row + one fixture path under Broken references) supporting Will do 3; docs/ai/EVENTS.jsonl -> ride telemetry. No unmapped path. ISSUE-0163 is already on origin/main (not in the diff)." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-0389-spec-docs-index-missing-status-warning.md, line: 0,
          issue: "Residual risks says the empty/null `status:` case 'is recorded as a follow-up', but no follow-up exists: docs/ai/decisions.jsonl (branch and origin/main) has no entry for it (grep for docs-index-missing-status / empty-status / null-status: 0 hits).",
          failure_scenario: "A downstream doc with `status:` (empty) or `status: null` keeps landing in Drafts with no warning (reproduced in a scratch repo: docs/releases/empty.md produced no D2 line), and the only record claiming it is tracked is the spec sentence; once the spec is done nobody picks it up." }
      - { rank: NON-BLOCKING, file: .aai/scripts/generate-docs-index.mjs, line: 499,
          issue: "Under --strict, when any other doc has a hard schema violation (or a row-level AC-status violation, line 516), the run exits 1 before writeViolationsReport (566) and before the warnings block (838), so the missing-status warning is neither printed nor listed. Pre-existing behaviour shared by every warning; the CHANGELOG says the warning is printed 'with and without --strict' without that qualifier.",
          failure_scenario: "Downstream CI runs `generate-docs-index.mjs --strict` over a tree with one unknown-status spec and one status-less release note: the log shows only the FAIL (strict) block; the release note is reported only on the next run after the hard failure is fixed." }
  cannot_verify:
    - { claim: "Behaviour on Windows / CRLF checkouts (path separators in the D2 line and violations list).",
        closes_with: "CI Windows leg green on the PR; the rel path goes through the existing toPosix(), so no new risk is expected." }
    - { claim: "Downstream projects that track docs/INDEX.violations.md will see a new section committed by their pre-commit hook; no real downstream tree was exercised.",
        closes_with: "An aai-sync scratch install with a status-less docs/releases file, regenerated through the hook." }
  overall: pass
```

security_relevant: false

## Scope and spec

- Scope: `git diff origin/main...HEAD` in `/Users/ales/Projects/aai-worktrees/docs-index-nostatus`, two commits (17503b91, 203be080). Changed paths: `.aai/scripts/generate-docs-index.mjs`, `tests/skills/test-aai-docs-audit.sh`, `CHANGELOG.md`, `docs/specs/SPEC-0389-spec-docs-index-missing-status-warning.md`, `docs/INDEX.md` (generated), `docs/ai/EVENTS.jsonl` (telemetry). The intake `docs/issues/ISSUE-0163-docs-index-missing-status-warning.md` is already on origin/main and was read as the requirement.
- Spec: `docs/specs/SPEC-0389-spec-docs-index-missing-status-warning.md` (frozen, ceremony_level 1, spec-lint PASS re-run here).
- Dispatch check: the dispatch states that validation passed and lists the intake's Confirmed Scope. It does not pre-rate findings or exclude areas. The full scope was reviewed.

## AC table walk

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | `generate-docs-index.mjs:401-404`: `Object.hasOwn(fm, 'status')`, placed after the no-frontmatter legacy branch and before the default, so legacy docs and docs with a status are unaffected. The warning text matches D2 exactly. TEST-9401 rc 0 (re-run). |
| Spec-AC-02 | compliant | `generate-docs-index.mjs:272-281` (D3 section), `:219` (write condition), `:566/:828` (both call sites), `:835-836` (stdout count, named in D3). Never pushed to `failures`, so placement, default and exit codes are unchanged. TEST-9402 rc 0 (re-run). |
| Spec-AC-03 | compliant | TEST-9402 control half; full sweep rc 0 (cited); real corpus 0 status-less docs, so this repo's own index and violations file are unaffected. |
| confirmed-scope | compliant | Every changed path maps (see the YAML). Won't-do items are respected: no `--strict` failure, no marker or glob, no placement or default change. |

TEST entries: TEST-9401 and TEST-9402 exist, are registered in `DA_MAIN_STEPS` (`test-aai-docs-audit.sh:10622-10623`), and both pass. RED/GREEN logs exist under `docs/ai/tdd/docs-index-missing-status-warning/`. Mutation records replayed by validation.

Deviations from the frozen spec: none in the code. One record gap: the residual-risk sentence says a follow-up is filed, and none is (finding NB-1).

## Findings

### NB-1 (NON-BLOCKING, P3): the empty/null status follow-up the spec says exists was never filed
- File: `docs/specs/SPEC-0389-spec-docs-index-missing-status-warning.md`, Residual risks, first bullet.
- Failure scenario: `status:` empty or `status: null` still defaults to draft silently. Scratch probe: `docs/releases/empty.md` with an empty `status:` line produced no warning. The only record saying this is tracked is the spec sentence, and the ledger has no entry for it.
- Recommended disposition: (b) the orchestrator files it, for example `node .aai/scripts/follow-ups.mjs add --id fu-docsidx-empty-status-silent --ref docs-index-missing-status-warning --severity P3 --what "an empty or null frontmatter status: value still defaults to draft with no warning" --why "the spec's residual risk claims a follow-up exists; ledger has none" --source docs/specs/SPEC-0389-spec-docs-index-missing-status-warning.md`. The id avoids the `fu-index-` prefix because that prefix is a ceremony gate.

### NB-2 (NON-BLOCKING, P3): a --strict abort on another violation hides the new warning
- File: `.aai/scripts/generate-docs-index.mjs:499` (and `:516`).
- Failure scenario: a strict run with one unknown-status doc and one status-less doc prints only the FAIL block. The status-less doc shows up on the next run, after the hard failure is fixed.
- This is pre-existing behaviour for every warning, and the spec scoped D2 to the existing warnings list. Recommended disposition: (d) `accepted residual: --strict stops at the first fatal violation before any warning is printed (pre-existing for all warnings); the missing-status warning surfaces on the next run, so nothing is lost and no exit code is wrong`.

### INFO (non-gating)
- `CHANGELOG.md:33-40` does not mention the extra `, N doc(s) without status` field on the stdout `Wrote docs/INDEX.violations.md (...)` line. That change is in spec D3, and no consumer of the line exists (grep over `.aai/` and `tests/`).
- The `product_doc: skip` reason says no capability's description changes. `docs/product/docs-index-regeneration.md` describes this generator's stderr and violations-file interface. It does not now contradict the change, but it does not describe the new warning class either. The orchestrator may want a one-line addition at close.
- The test helpers follow the suite's existing conventions: `(cd "$d" && ...)` subshell on a `setup_iso_repo` path under an mktemp root, `rm -rf "${d:?}"`, `grep -qxF` for whole-line asserts, and no `| head` pipes under `set -euo pipefail`. `msd_expected_line` reads the allowed values from the fixture's own `DOC_STATUS_ENUM`, so a drift in the enum list stays green by design, while a change to the separator or the wording turns it red.

## cannot_verify
1. Windows/CRLF behaviour of the new line and list. Closes with: the CI Windows leg green on the PR.
2. Effect on downstream repos that track `docs/INDEX.violations.md` (a new committed section). Closes with: an aai-sync scratch install exercised through the hook.

## Warning dispositions (H6)
- NB-1: (b) follow-up to be filed by the orchestrator (suggested id `fu-docsidx-empty-status-silent`; not filed by this read-only reviewer).
- NB-2: (d) `accepted residual: --strict stops at the first fatal violation before any warning is printed (pre-existing for all warnings); the missing-status warning surfaces on the next run, so nothing is lost and no exit code is wrong`.

## Next steps
- Orchestrator: file NB-1, record the NB-2 accepted residual in `code_review.notes`, then run the PR ceremony. The AC rows are flipped at close, per the validation report's AC-flip carve.
