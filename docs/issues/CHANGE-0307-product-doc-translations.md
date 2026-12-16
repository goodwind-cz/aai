---
id: product-doc-translations
type: change
number: 307
status: done
user_visible: true
capability: product-docs-enforced
links:
  pr: []
  commits: []
---

# Change: configurable translations of product docs, kept in step with the canonical doc

## Summary
- Let a project configure translations of its product docs. The product-doc step writes the canonical doc and every configured translation in the same PR, and a gate fails when a translation is missing or older than its canonical doc.

## Motivation / Business Value
- Source: GitHub issue #719 item 7 (https://github.com/goodwind-cz/aai/issues/719). Quoted as data:
  > in the project above the owner wanted Czech copies of every product doc. We now enforce it with a project-local checker and a baseline of the missing pairs. That works, but every AAI project with non-English users will re-invent it.

## Scope
- In scope: the items under Confirmed Scope / Will do.
- Out of scope: making product docs mandatory (intake `product-doc-on-every-path`); translating any document other than `docs/product/**`; machine-translation quality checks.

## Affected Area
- Current rule: `.aai/templates/PRODUCT_TEMPLATE.md` and `.aai/INTAKE_COMMON.md` LANGUAGE POLICY — saved docs are English only; there is no translation mechanism.
- Touched surfaces: `docs/ai/project-config.yaml` (new `product_docs` keys), the product-doc step, docs-audit / pre-PR gate, the docs index and overview (sibling files must not count as separate capabilities).

## Desired Behavior (To-Be)
- Config, off by default:
  ```yaml
  product_docs:
    canonical_lang: en
    translations: []        # e.g. [cs]
    sibling_pattern: "{capability}.{lang}.md"
  ```
- With `translations: [cs]`, writing or updating `docs/product/foo.md` also writes `docs/product/foo.cs.md` in the same PR, with frontmatter `translation_of: foo.md`, `lang: cs`, `source_sha256: <sha256 of foo.md at translation time>`.
- The gate fails when a configured sibling is missing, or when `sha256(canonical) != source_sha256` (stale). The hash changes only together with a real re-translation; no hash-refresh shortcut is offered.
- The coverage report shows per-language coverage.

## Acceptance Criteria
- AC-001: With `translations: [cs]`, a PR that changes `docs/product/foo.md` without updating `foo.cs.md` fails with a stale-translation message naming both files.
- AC-002: A missing `foo.cs.md` for an existing `foo.md` fails with a missing-translation message.
- AC-003: A sibling whose `source_sha256` matches the canonical doc passes.
- AC-004: Without the config, nothing changes for existing projects (no new files, no new failures).
- AC-005: Sibling files are not listed as separate capabilities in the index, the overview or the coverage report.

## Verification
- Fixture tests for AC-001 to AC-005; a scratch downstream install with `translations: [cs]`.

## Constraints / Risks
- Existing projects that turn the option on get a failure for every existing doc without a sibling; a baseline or report-only first mode is needed (Planning decides).
- Depends on where the product-doc step lives; best built after `product-doc-on-every-path`.
- No secret referenced; secrets preflight skipped.

## Confirmed Scope
Confirmed by: owner, 2026-12-16

### Will do
- `product_docs.canonical_lang`, `translations`, `sibling_pattern` in `docs/ai/project-config.yaml`, default off.
- The product-doc step writes every configured translation in the same PR, with `translation_of`, `lang` and `source_sha256` frontmatter.
- A gate for missing and stale translations, with a report-only first mode for projects turning it on over existing docs.
- Per-language coverage in the coverage report; siblings never counted as capabilities.

### Won't do
- Making product docs mandatory (other intake).
- Translating anything outside `docs/product/**`.
- Judging translation quality.

### Behaviour changes
- New optional config keys; with them unset, nothing changes.
- With them set, PRs that touch a canonical product doc must update its siblings, or fail.
- Index, overview and coverage report learn to skip sibling files.

## Notes
- Split from #719 on the owner's choice 2026-12-16. Sequence after `product-doc-on-every-path`.
