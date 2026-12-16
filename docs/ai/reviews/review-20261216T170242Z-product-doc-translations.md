```yaml
review:
  scope: "git diff HEAD (base f18b3f25, uncommitted) over STATE code_review.scope + tests/skills/test-aai-pr-preflight.sh, plus untracked .aai/scripts/lib/product-translations.mjs, tests/skills/lib/product-doc-translation-cases.sh"
  spec: docs/specs/SPEC-0383-spec-product-doc-translations.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "product-translations.mjs:139 stale check, :116 index read; product-doc-decision.mjs:258-268 verdict merge; TEST-7920, TEST-7921 green (suite rc=0, this review)" }
      - { ac: Spec-AC-02, call: compliant, citation: "product-translations.mjs:144 missing, :165 WARN/REFUSE level; TEST-7922, TEST-7923 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "product-translations.mjs:99-104 bodyHash; product-doc-check.mjs --source-hash (printSourceHash); TEST-7924 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "siblingMatcher off branch product-translations.mjs:60; generate-overview.mjs:444 conditional field, :578 byte-identical HTML when off; docs-audit.mjs:503 null guard; TEST-7925 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "docs-audit-core.mjs:850 and :2154 skip, generate-docs-index.mjs:376, generate-userguide-rollup.mjs:99; TEST-7926 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "product-translations.mjs:188-216 translationCoverage; docs-audit.mjs:502-517; generate-overview.mjs:530-533; TEST-7927 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "project-config.mjs:200-237 key set and validators, :518-523 duplicate/canonical checks; TEST-7928 green; test-aai-project-config.sh rc=0 (existing user_visible_paths cases unchanged)" }
      - { ac: Spec-AC-08, call: compliant, citation: "SKILL_PR.prompt.md step 3c +6 lines; PRODUCT_TEMPLATE.md TRANSLATIONS comment; prompt-diet ledger +437 and TEST-012 pin 94175; TEST-7929 green; test-aai-pr-preflight.sh rc=0" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to the spec surface list: code paths to Will do 1-4, PROFILES/diet ledger/prompt-diet to governance, test-aai-pr-preflight.sh to 'other suites whose assertions pin text' (SKILL_PR byte accounting), EVENTS/roadmap/intake frontmatter/spec to ride records. No unmapped path." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/product-translations.mjs, line: 114,
          issue: "readIndexed() swallows every git failure as 'not in the index'; when git is unavailable or the root is not a work tree, every canonical doc reads null and evaluateTranslations emits only the NOTE '<doc> is not in the index (deleted or never staged)', so translations_gate: enforce silently passes with a misleading reason",
          failure_scenario: "no-git project (supported, cf. test_016) with product_docs.translations: [cs] and STATE code_review.scope naming docs/product/foo.md: evaluateTranslations returns [{NOTE: 'docs/product/foo.md is not in the index (deleted or never staged)...'}] and the check/close pass with a stale or missing sibling (reproduced with a scratch no-git fixture during this review)" }
  cannot_verify:
    - { claim: "Gate verdict when git applies clean/smudge or eol filters (Windows core.autocrlf, .gitattributes text filters): the gate hashes the index blob, --source-hash hashes the working-tree file", closes_with: "a Windows/autocrlf fixture (or a .gitattributes filter fixture) asserting --source-hash equals the gate's hash; bodyHash normalizes CRLF so plain eol conversion should agree" }
    - { claim: "Behaviour where the AAI root is a subdirectory of the git repository (git show :<path> is top-level-relative and scopeFiles returns top-level paths, so no canonical doc would match ^docs/product/)", closes_with: "a subdir-install fixture; this is the pre-existing scopeFiles contract from SPEC-0382, not introduced here" }
    - { claim: "Full sweep green for the candidate", closes_with: "validation r2 sweep ran on proof head 6b4cd913; this review verified the tracked diff and both untracked code files are byte-identical to 6b4cd913 (git diff 6b4cd913 / cmp), so the sweep evidence binds to the reviewed code" }
  overall: pass
```

# Code review: product-doc-translations (CHANGE-0307)

security_relevant: false

## Scope

- Base: f18b3f25 (`change/product-doc-translations`, worktree), candidate uncommitted: `git diff HEAD` over STATE `code_review.scope` plus `tests/skills/test-aai-pr-preflight.sh` (remediation), plus untracked `.aai/scripts/lib/product-translations.mjs` and `tests/skills/lib/product-doc-translation-cases.sh`.
- Spec: `docs/specs/SPEC-0383-spec-product-doc-translations.md` (frozen, D1-D7, Confirmed Scope present).
- Dispatch note: the dispatch named areas worth attention (shared doc scan, index reads, body hash, config parsing, verdict merge, overview byte identity). It did not pre-rate severity or exclude areas; the full scope was reviewed regardless.

## Commands run (this review)

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/<suite>` for test-aai-product-docs, test-aai-project-config, test-aai-pr-preflight, test-aai-userguide-rollup, test-aai-overview: all rc=0.
- `node .aai/scripts/mutation-gate.mjs --spec docs/specs/SPEC-0383-spec-product-doc-translations.md`: GATE PASS, 10 rows.
- RED and GREEN logs present for TEST-7920..7929 under `docs/ai/tdd/product-doc-translations/`.
- Scratch probes (scratchpad only): bodyHash edge cases (CRLF, BOM, frontmatter at EOF, empty frontmatter), config parse matrix (inline/block, interleaved `user_visible_paths`/`translations` blocks, quoted gate with comment, `pt-BR`, `{capability}.md.{lang}.md`), YAML coercion of `lang: no`/`on` (strings, no coercion), no-git gate run.
- Contract lines of D1, D2, D3, D5, D6 grep-verified present verbatim.

## AC walk

See the YAML block. Every Spec-AC is compliant with a green test and a stored mutation record.

Specific checks requested by the brief:
- **Off-state (AC-04):** `siblingMatcher` returns `() => null` when `langs` is empty, so `scanAuditDocs`, `readStagedDocSet`, the INDEX walk and the rollup admit exactly what they admitted before. A malformed config degrades to off (same as `user_visible_paths`). `translationCoverage` returns null, so `docs-audit --product-coverage` prints nothing new, the overview model has no `translationCoverage` key, and the HTML template emits `${coverage}` followed by the unchanged newline: byte-identical.
- **Other docs/product consumers:** `productCoverage` (keyed by delivered work items), `close-reconcile.mjs:488` (excludes the product family, siblings included), `release-notes-gate.mjs` (treats any `docs/product/` path as user docs, correct for siblings), `product-doc-check.mjs` (filters out the product family after the scan). None still counts siblings as capabilities. `lib/csv-spec.mjs:212` visits `docs/product` for policy rules, not as capabilities; out of scope (Won't do: nothing outside product-doc counting).
- **Index reads:** staged scope: reads the staged blob; committed and merged: index equals HEAD; dirty main with an unstaged edit: index wins (TEST-7921). No git: see NB-1.
- **Body hash vs close stamp:** `close-work-item.mjs applyProductDocMutation` rewrites only the frontmatter head (`split.rest` untouched), so the body hash survives the close stamp. An empty frontmatter (`---\n---\n`) is treated as no frontmatter by `bodyHash`; product docs always carry id/capability keys, so this has no realistic trigger (INFO).
- **project-config:** `user_visible_paths` ok/malformed outcomes are unchanged (project-config suite and SPEC-0382 cases green). Three error texts were reworded (`empty glob` to `empty item`, `list item outside user_visible_paths` to `list item outside a product_docs list`, the list-shape hint); nothing in the repo pins them (INFO).
- **Verdict merge:** `evaluateDecision` only overrides `verdict` (a refuse can never become a pass), appends the translation findings after the decision's own, and `result()` has no derived field that could go stale.

## Findings

### NB-1 (NON-BLOCKING, P3): no-git or failed git read fails open with a misleading NOTE
- `.aai/scripts/lib/product-translations.mjs:114-121` and `:169-172`.
- Failure scenario: a project without git (a supported mode, cf. TEST-016 in this suite) sets `translations: [cs]`; `scopeFiles` still returns the STATE `code_review.scope` list, `git show :docs/product/foo.md` throws, and the gate says `docs/product/foo.md is not in the index (deleted or never staged); its translations were not checked`. Enforce mode passes and the reason given is wrong. Reproduced with a scratch no-git fixture.
- Suggested fix: probe once (`git rev-parse --is-inside-work-tree`); when it fails, emit one NOTE `no git index; product_docs.translations not checked`, and keep the per-doc "not in the index" NOTE for a real absence (`git cat-file -e :<path>`).
- Recommended disposition: (b) promote to a typed follow-up (`fu-pdt-nogit-index-note`, P3). The orchestrator records it; this reviewer files nothing.

### INFO (no gate)
- `bodyHash` with an empty frontmatter block hashes the delimiters too (no realistic trigger, see above).
- The reworded `product_docs` error texts are not pinned anywhere.
- Subdir installs: the gate inherits the top-level-relative path contract of `scopeFiles` (pre-existing, cannot_verify).

## cannot_verify

See the YAML block: eol and filter behaviour on Windows, subdir installs, and the binding of the sweep evidence (closed: byte-identical to proof head 6b4cd913).

## Warning dispositions (H6)

- NB-1: recommended (b) follow-up `fu-pdt-nogit-index-note` (P3). The orchestrator records it before closeout.

## Next steps

- Orchestrator: record NB-1's disposition, then go on to the PR step. The product doc `docs/product/product-docs-enforced.md`, `CHANGELOG.md` (`## [unreleased] — <title>` heading) and `docs/USER_GUIDE.md` are permitted surfaces still to be written after LOOP COMPLETE. They must disclose the body-only hash and the gap between the gate (which reads the index) and the coverage report (which reads the working tree), as the spec requires.
