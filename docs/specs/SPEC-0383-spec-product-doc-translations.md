---
id: spec-product-doc-translations
type: spec
number: 383
status: done
mutation_gate: v1
frozen_sha256: dbc51bcef6f4b2a553cb863a36ec2a1528468d56a57fae5cdc89a57607b7987c
ceremony_level: 2
user_visible: true
product_doc: docs/product/product-docs-enforced.md
links:
  requirement: product-doc-translations
  intake: docs/issues/CHANGE-0307-product-doc-translations.md
  rfc: null
  pr: []
  commits: []
---

# Configurable product-doc translations, kept in step with the canonical doc

SPEC-FROZEN: true

## Links

- Intake: `docs/issues/CHANGE-0307-product-doc-translations.md` (ref `product-doc-translations`). Its `## Confirmed Scope` is owner-confirmed (owner, 2026-12-16) and is copied below unchanged.
- Builds on: SPEC-0382 (`spec-product-doc-on-every-path`, merged as PR #725): `.aai/scripts/lib/product-doc-decision.mjs` (`scopeFiles`, `evaluateDecision`, `productCoverage`), `.aai/scripts/product-doc-check.mjs`, `docs-audit.mjs --product-coverage`, the overview coverage section and `product_docs.user_visible_paths` in `.aai/scripts/lib/project-config.mjs`. This scope extends those seams; it adds no parallel check, scan or report.
- Code read: `.aai/scripts/lib/product-doc-decision.mjs`, `.aai/scripts/product-doc-check.mjs`, `.aai/scripts/close-work-item.mjs` (decision block, `resolveDoc`, the `delivered_by`/`updated` stamp into the product doc's frontmatter), `.aai/scripts/lib/project-config.mjs` (`product_docs:` section), `.aai/scripts/lib/docs-audit-core.mjs` (`scanAuditDocs`, `admitScanFile`, `readStagedDocSet`), `.aai/scripts/lib/docs-model.mjs` (`DOC_FAMILIES`, `DOMAIN_SLUG_RE`), `.aai/scripts/generate-docs-index.mjs` (doc walk, Product section), `.aai/scripts/generate-userguide-rollup.mjs` (`loadProductDocs`), `.aai/scripts/docs-audit.mjs` (`runProductCoverage`), `.aai/scripts/generate-overview.mjs` (`buildModel`, `renderHtml`), `.aai/SKILL_PR.prompt.md` step 3c, `.aai/templates/PRODUCT_TEMPLATE.md`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites, git CLI).
- Registry items closed by this scope: none. `follow-ups.mjs list` shows three open items from the previous ride (`fu-pcov-capability-from-spec`, `fu-pdd-declared-path-vs-capability`, `fu-pdd-inline-links-commits`); none concerns translations, and fixing them would change CHANGE-0306 behaviour beyond what translations need, so they stay open.

## Confirmed Scope

Copied unchanged from the intake.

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

## Design decisions

D1 (config). `lib/project-config.mjs` extends the existing `product_docs:` section with four keys next to `user_visible_paths`:
- `canonical_lang`: a language code (`^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$`), default `en`.
- `translations`: a list of language codes, inline (`[cs, de]`) or block (`    - cs`), default empty. A code equal to `canonical_lang`, a repeated code or a malformed code is a config error.
- `sibling_pattern`: a file-name pattern, default `{capability}.{lang}.md`. It must contain `{capability}` once and `{lang}` once, end in `.md`, contain no `/`, use only `[A-Za-z0-9._-]` outside the placeholders, and keep at least one character that a capability slug cannot hold (anything outside `[a-z0-9-]`, for example the `.` of the default) outside the placeholders and the `.md` suffix, so a sibling name can never also be a canonical capability doc name (`{capability}-{lang}.md` is rejected: `foo-cs` is a valid slug). Amended after the PR review (PR #727): each placeholder must also have `.` or `_` on both sides (the start of the name counts), so a sibling name has exactly one (capability, lang) reading (`{lang}-{capability}.translation.md` with `[pt, pt-br]` is rejected: `pt-br-widget` reads two ways).
- `translations_gate`: `enforce` or `report-only`, default `enforce` (D4).
An unknown key or a malformed value marks the file malformed like every other section. The parser returns `productDocs: { userVisiblePaths, canonicalLang, translations, siblingPattern, translationsGate }`. Translations are ON only when `translations` is non-empty; every other key is inert without it. The following exact line is a contract (indentation free):
- `if (!SIBLING_SEPARATOR_RE.test(stripped)) return 'sibling_pattern must keep a character outside [a-z0-9-] (such as ".") next to the placeholders, so a sibling name is never a capability slug';`

D2 (the sibling and its hash). A new module `.aai/scripts/lib/product-translations.mjs` holds the only implementation. For a canonical doc `docs/product/<capability>.md` (top level, `<capability>` matching `DOMAIN_SLUG_RE`, and not itself a sibling) and a configured language `<lang>`, the sibling is `docs/product/<sibling_pattern with both placeholders filled>`. Its frontmatter carries `translation_of: <capability>.md`, `lang: <lang>` and `source_sha256: <64 lowercase hex>`; other keys are allowed and ignored. `source_sha256` is the SHA-256 of the canonical doc's BODY: the bytes after the closing frontmatter `---` line, with CRLF normalized to LF and a leading BOM removed (the whole text when there is no frontmatter). The body, not the whole file, because `close-work-item.mjs` stamps `delivered_by` and `updated` into the canonical doc's frontmatter at every close; a whole-file hash would make every sibling stale at the close that wrote it. This narrows the intake's "sha256 of foo.md" to the translatable content and is disclosed here, in CHANGELOG and in the product doc. `product-doc-check.mjs --source-hash <path>` prints `<hex>  <path>` for a canonical doc and exits 0 (read-only, writes nothing): the product-doc step needs it to record the hash; no command rewrites a sibling's hash. The following exact line is a contract (indentation free):
- `return crypto.createHash('sha256').update(body).digest('hex');`

D3 (the gate, inside the shared decision). `evaluateDecision()` gains the translation check, so `product-doc-check.mjs --ref` and `close-work-item.mjs` give the same verdict with no edit to `close-work-item.mjs`. When translations are on and the scope file list (`scopeFiles`, unchanged: delivery commits, STATE `code_review.scope`, the staged index; never git-wide state) is known, the capabilities checked are those of every canonical doc and every sibling in that list. For each, the canonical doc and each configured sibling are read from the git INDEX (`git show :<path>`; after a commit or merge the index equals HEAD), never the working tree, so an unstaged or untracked file never decides. Per (capability, lang):
- the sibling is not in the index: `missing translation: docs/product/<cap>.md has no <lang> translation at <sibling> (product_docs.translations); write it in the same change with translation_of, lang and source_sha256 frontmatter`;
- its `translation_of`, `lang` or `source_sha256` is absent or wrong: `invalid translation: <sibling> must carry translation_of: <cap>.md, lang: <lang> and the 64-hex source_sha256 of docs/product/<cap>.md`;
- its `source_sha256` differs from the canonical body hash: `stale translation: <sibling> was translated from an older docs/product/<cap>.md (source_sha256 <12 hex> != <12 hex>); re-translate it from the current docs/product/<cap>.md in the same change`;
- a canonical doc not in the index (deleted by the scope): one NOTE, its siblings are not checked.
Each finding is level REFUSE under `translations_gate: enforce` and WARN under `report-only`. A REFUSE makes the verdict `refuse` whatever the product-doc decision said; the decision's own findings come first, so the close's one REFUSED line names the decision refusal when both apply. With translations on and no scope file list, one NOTE says the translations were not checked. With translations off the function adds nothing. Amended after the PR review (PR #727): the gate reads `docs/ai/project-config.yaml` from the index as well (the working tree only when the config is not in the index or git cannot be read), so an unstaged config edit never decides it; and a malformed config that still names `product_docs` `translations` gives, for a scope that touches `docs/product/`, one REFUSE `invalid translation config: docs/ai/project-config.yaml is malformed (<errors>) ...` instead of silently switching the check off (the coverage report prints a NOTE). The following exact lines are a contract (indentation free):
- `if (src !== want) return staleText(canonRel, sibRel, src, want);`
- `const level = tc.gate === 'report-only' ? 'WARN' : 'REFUSE';`
- `verdict: extra.some((f) => f.level === 'REFUSE') ? 'refuse' : base.verdict,`
- `const text = git(root, ['show', `:${rel}`]);`

D4 (report-only first mode). `translations_gate: report-only` is the switch for a project turning translations on over existing docs: the same findings print as WARN lines (the check exits 0, the close warns and proceeds), and `docs-audit.mjs --product-coverage` lists every doc still missing or stale. Removing the key (or `enforce`) makes the same findings refuse. The default is `enforce`, so setting `translations` alone gives the confirmed behaviour change (a PR touching a canonical doc must update its siblings or fail). The gate judges only docs the scope touches; untouched existing docs are reported by the coverage report, never refused.

D5 (siblings are not docs of their own). One predicate, `siblingTest(root)` in the new module (always false when translations are off), is applied by every consumer that lists product docs:
- `docs-audit-core.mjs`: `scanAuditDocs` and `readStagedDocSet` skip siblings, so they are never audited as product docs (no product-frontmatter violation, no duplicate id), never resolve as a `--ref`, and never enter `productCoverage` or the INDEX audit sections;
- `generate-docs-index.mjs`: the doc walk skips siblings, so the INDEX Product section lists only canonical docs;
- `generate-userguide-rollup.mjs`: siblings never become a USER_GUIDE rollup entry.
`productCoverage()` keeps skipping the product family (siblings included). The following exact line is a contract (indentation free):
- `if (isSibling(rel)) continue;`

D6 (per-language coverage). `translationCoverage(root)` returns null when translations are off; else `{ canonicalLang, languages, docs: [{ path, capability, langs: { <lang>: current|stale|missing } }], summary: { <lang>: { docs, current, stale, missing } } }` over every canonical doc in `docs/product/` (working tree: a report of the tree, not a gate; an invalid sibling counts as stale). `docs-audit.mjs --product-coverage` prints, after its existing output and only when translations are on, a `# Translation coverage (canonical <lang>)` table (`| Product doc | <lang> | ... |`) and one line per language `translation coverage <lang>: <n> product docs, <c> current, <s> stale, <m> missing`; exit 0. `generate-overview.mjs` adds a `translationCoverage` field to the model only when translations are on, and a "Translation coverage" section listing canonical docs (never sibling paths) with the same per-language counts. With translations off both outputs are byte-for-byte what they were. The following exact line is a contract (indentation free):
- `const state = sib === null ? 'missing' : translationProblem(canonRel, sibRel, lang, sib, want) ? 'stale' : 'current';`

D7 (canon wiring). `.aai/SKILL_PR.prompt.md` step 3c: with `product_docs.translations` set, the step writes every configured translation of the doc it wrote or updated in the same change, at the `sibling_pattern` path, with `translation_of`, `lang` and `source_sha256` (from `product-doc-check.mjs --source-hash`) frontmatter; a stale sibling is re-translated, never only re-hashed; siblings are staged with the doc. `.aai/templates/PRODUCT_TEMPLATE.md`'s convention comment names the sibling frontmatter and the gate. Prompt governance: a JUSTIFIED_ADDITIONS entry in `tests/skills/lib/prompt-diet-ledger.sh` and the bumped TEST-012 pin in `tests/skills/test-aai-prompt-diet.sh`; `.aai/system/PROFILES.yaml` classifies the new module as core (imported by core scripts).

Non-goals: product docs becoming mandatory; any file outside `docs/product/`; judging translation quality; a hash-refresh command; changing the CHANGE-0306 decision, `scopeFiles`, `close-work-item.mjs`, `lib/guard-config.mjs` or the release-notes gate.

## Surface list (every path this scope may change, mapped to Will do)

Anything outside this list is an unannounced extra under the confirmed-scope rule.

| Path | Will do | Why |
|------|---------|-----|
| `.aai/scripts/lib/product-translations.mjs` (new) | 2, 3, 4 | D2, D3, D5, D6: siblings, hash, gate findings, sibling predicate, coverage. |
| `.aai/scripts/lib/project-config.mjs` | 1 | D1: the four keys. |
| `.aai/scripts/lib/product-doc-decision.mjs` | 3 | D3: the translation check inside `evaluateDecision`. |
| `.aai/scripts/product-doc-check.mjs` | 2 | D2: `--source-hash`. |
| `.aai/scripts/lib/docs-audit-core.mjs`, `.aai/scripts/generate-docs-index.mjs`, `.aai/scripts/generate-userguide-rollup.mjs` | 4 | D5: skip siblings. |
| `.aai/scripts/docs-audit.mjs`, `.aai/scripts/generate-overview.mjs` | 4 | D6: per-language coverage. |
| `.aai/system/PROFILES.yaml` | governance | Classify the new module. |
| `.aai/SKILL_PR.prompt.md`, `.aai/templates/PRODUCT_TEMPLATE.md` | 2 | D7. |
| `tests/skills/test-aai-product-docs.sh`, `tests/skills/lib/product-doc-translation-cases.sh` (new, sourced, no new suite) | 1 to 4 | The tests of this scope. |
| `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh` | governance | Diet ledger and TEST-012 pin. |
| other suites whose existing assertions pin text this scope changes | governance | Each edit is listed in the implementation return. |
| `docs/product/product-docs-enforced.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md` | 2, 3, 4 | Product doc (this scope is user-visible), user docs, one `## [unreleased] — <title>` heading. |
| Ride records (`docs/specs/` this spec, `docs/issues/` the intake's `user_visible` and `capability`, `docs/ai/` ledgers, reports, generated index and overview pages, `docs/ai/roadmap.yaml` ship-append) | — | The factory's own ride bookkeeping. |

Not changed: `.aai/scripts/close-work-item.mjs` (no hash re-pin), `.aai/scripts/lib/guard-config.mjs`, `.aai/scripts/release-notes-gate.mjs`, `scopeFiles`, every product doc other than `product-docs-enforced.md`.

## Implementation strategy

- Strategy: tdd
- Rationale: the gate sits on the close path of every ride in projects that turn it on, and the sibling skip changes what the shared doc scan admits. A wrong verdict blocks valid closes or lets a stale translation through, and a wrong skip changes outputs for projects that never opted in. Each case is observed failing first, and every Test Plan row gets a `mutation-run.mjs` record. Fixtures are scratch git repositories with a bare `origin` (`symbolic-ref HEAD`, local `user.email`/`user.name`) or a scratch `aai-sync` install; no test touches the real tree or a Git host.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: a PR-bound, multi-surface change to the shared close path and the doc scan. The ride already runs in its own worktree.
- User decision: worktree (made by the dispatching orchestrator before the ride; autopilot default)
- Base ref: origin/main
- Worktree branch/path: `change/product-doc-translations` at `/Users/ales/Projects/aai-worktrees/product-doc-translations`
- Inline review scope: `.aai/scripts/lib/product-translations.mjs`, `.aai/scripts/lib/project-config.mjs`, `.aai/scripts/lib/product-doc-decision.mjs`, `.aai/scripts/product-doc-check.mjs`, `.aai/scripts/lib/docs-audit-core.mjs`, `.aai/scripts/generate-docs-index.mjs`, `.aai/scripts/generate-userguide-rollup.mjs`, `.aai/scripts/docs-audit.mjs`, `.aai/scripts/generate-overview.mjs`, `.aai/system/PROFILES.yaml`, `.aai/SKILL_PR.prompt.md`, `.aai/templates/PRODUCT_TEMPLATE.md`, `tests/skills/test-aai-product-docs.sh`, `tests/skills/lib/product-doc-translation-cases.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`
- Code review required: true

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01 (Will do 3). Verification: TEST-7920, TEST-7921.
- Intake AC-002 maps to Spec-AC-02 (Will do 3). Verification: TEST-7922, TEST-7923.
- Intake AC-003 maps to Spec-AC-03 (Will do 2, 3). Verification: TEST-7924.
- Intake AC-004 maps to Spec-AC-04 (Will do 1). Verification: TEST-7925.
- Intake AC-005 maps to Spec-AC-05 (Will do 4). Verification: TEST-7926.
- Will do 4 (per-language coverage, no intake AC) maps to Spec-AC-06. Verification: TEST-7927.
- Will do 1 (the config keys, no intake AC) maps to Spec-AC-07. Verification: TEST-7928.
- Will do 2 (the product-doc step writes translations, no intake AC) maps to Spec-AC-08. Verification: TEST-7929.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `translations: [cs]` is configured and a scope changes the body of `docs/product/foo.md` without updating `docs/product/foo.cs.md` the system SHALL make `product-doc-check.mjs` exit 3 with a REFUSE `stale translation` line naming both files and `close-work-item.mjs` exit 3 with nothing written, for a committed scope, an uncommitted staged scope and a close after merge on a dirty main; a change to the canonical doc's frontmatter alone SHALL NOT make its sibling stale. | done | docs/ai/tdd/product-doc-translations/green/TEST-7920-green.log | — | D2, D3 |
| Spec-AC-02 | WHEN a scope changes `docs/product/foo.md` and no `docs/product/foo.cs.md` is in the index (absent, or present only as an untracked file) the system SHALL refuse with a `missing translation` line naming both files; WHEN `translations_gate: report-only` is set the same stale and missing findings SHALL print as WARN lines and the check and the close SHALL exit 0. | done | docs/ai/tdd/product-doc-translations/green/TEST-7922-green.log | — | D3, D4 |
| Spec-AC-03 | WHEN the sibling's `source_sha256` equals the value `product-doc-check.mjs --source-hash docs/product/foo.md` prints (the SHA-256 of the canonical body) the system SHALL make the check and the close exit 0 with no translation finding; a sibling with a wrong `lang` SHALL refuse with an `invalid translation` line. | done | docs/ai/tdd/product-doc-translations/green/TEST-7924-green.log | — | D2, D3 |
| Spec-AC-04 | WHEN a downstream install made by `aai-sync.sh` has no translation config the system SHALL print no translation line from `product-doc-check.mjs` or `docs-audit.mjs --product-coverage`, keep listing a `docs/product/foo.cs.md` file in the INDEX Product section exactly as before, write no `translationCoverage` field into the overview data and leave the tree unchanged after the read-only check and report. | done | docs/ai/tdd/product-doc-translations/green/TEST-7925-green.log | — | D1, D5, D6 |
| Spec-AC-05 | WHEN `translations: [cs]` is configured and `docs/product/foo.cs.md` carries only the sibling frontmatter the system SHALL list `foo.md` and not `foo.cs.md` in the INDEX Product section, keep `docs-audit.mjs --check --strict` at exit 0, add no USER_GUIDE rollup entry for the sibling, and list no sibling as a capability row in the coverage report or the overview. | done | docs/ai/tdd/product-doc-translations/green/TEST-7926-green.log | — | D5 |
| Spec-AC-06 | WHEN translations `[cs, de]` are configured over three canonical docs the system SHALL print a translation coverage table and one summary line per language with the exact current, stale and missing counts in `docs-audit.mjs --product-coverage`, and the overview data and page SHALL carry the same counts. | done | docs/ai/tdd/product-doc-translations/green/TEST-7927-green.log | — | D6 |
| Spec-AC-07 | The config parser SHALL accept `canonical_lang`, inline and block `translations`, a quoted `sibling_pattern` and both `translations_gate` values, and SHALL mark the file malformed for an unknown key, a translation equal to `canonical_lang`, a malformed language code, a pattern without `{lang}`, a pattern with `/`, the slug-colliding pattern `{capability}-{lang}.md` and an unknown gate value. | done | docs/ai/tdd/product-doc-translations/green/TEST-7928-green.log | — | D1 |
| Spec-AC-08 | `.aai/SKILL_PR.prompt.md` step 3c SHALL instruct writing every configured translation in the same change with `translation_of`, `lang` and `source_sha256` from `product-doc-check.mjs --source-hash`, and `.aai/templates/PRODUCT_TEMPLATE.md` SHALL name the sibling frontmatter; the prompt governance suites SHALL pass. | done | docs/ai/tdd/product-doc-translations/green/TEST-7929-green.log | — | D7 |

## Implementation plan

- `lib/product-translations.mjs`: `translationConfig(root)`, `siblingRel`, `siblingMatcher`, `siblingTest(root)`, `canonicalCapability(rel)`, `bodyHash(text)`, `translationProblem(...)`, `evaluateTranslations({ root, files, tc })`, `translationCoverage(root, tc?)`. Imports only `node:` modules, `project-config.mjs` and `docs-model.mjs` (no cycle: neither imports `docs-audit-core.mjs`).
- `lib/project-config.mjs`: track the open block-list key instead of a boolean; parse and validate the four keys; extend `absentProductDocs()`.
- `lib/product-doc-decision.mjs`: rename the body to an inner function and wrap it (D3); accept an optional `translations` argument for callers, default `translationConfig(root)`.
- `product-doc-check.mjs`: `--source-hash <path>` (exclusive with `--ref`).
- Consumers (D5, D6) as listed. Edge cases: a sibling whose canonical was deleted (NOTE), a canonical created in the scope (missing siblings), a CRLF canonical (same hash as LF), a quoted `source_sha256`, an uppercase hex value (compared lowercase), translations configured but no scope list (NOTE), `docs/product/README.md` (not a capability), a malformed config (translations off, as with `user_visible_paths`).

## Test Plan

All cases live in `tests/skills/lib/product-doc-translation-cases.sh`, sourced by `tests/skills/test-aai-product-docs.sh` (no new suite, so no new shard weight).

| Test ID  | Spec-AC    | Type        | File path (expected) | Description | Mutation | Status  |
|----------|------------|-------------|----------------------|-------------|----------|---------|
| TEST-7920 | Spec-AC-01 | integration | tests/skills/test-aai-product-docs.sh | `test_7920_stale_translation_refused`: main holds `widget-board.md` and a current `widget-board.cs.md`, config `translations: [cs]`; (a) a committed scope changes the canonical body only: the check (`--commit HEAD`) exits 3 with a `stale translation` line naming both paths, the close exits 3 and intake, spec and EVENTS are byte-identical; (b) the same change staged and uncommitted: the check exits 3; (c) a scope changing only the canonical frontmatter (`delivered_by`): exit 0, no translation line. RED: no translation check, (a) and (b) exit 0. | target `.aai/scripts/lib/product-translations.mjs`; `sed:s/if \(src !== want\) return staleText/if (false) return staleText/` and arm (a) must pass | green |
| TEST-7921 | Spec-AC-01 | integration | tests/skills/test-aai-product-docs.sh | `test_7921_close_after_merge_reads_index`: a branch updating the canonical and re-translating the sibling is merged into main; on main with an unrelated untracked file and an UNSTAGED edit to the canonical body, the check and the close with `--commit <merge sha>` exit 0; a second merged scope that changed only the canonical body is refused (exit 3) by both. RED: the second scope passes. | target `.aai/scripts/lib/product-translations.mjs`; `sed:s/const text = git\(root, \['show', `:\$\{rel\}`\]\);/const text = fs.readFileSync(path.join(root, rel), 'utf8');/` and the first arm must refuse | green |
| TEST-7922 | Spec-AC-02 | integration | tests/skills/test-aai-product-docs.sh | `test_7922_missing_translation_refused`: a staged scope updates `widget-board.md` with no sibling anywhere: exit 3 with `missing translation` naming both paths; the same with `widget-board.cs.md` present only as an untracked file: still exit 3; a scope creating a new canonical `gadget.md` without a sibling: exit 3 naming `gadget.cs.md`. RED: exit 0.; amended after the PR review (PR #727): an unstaged edit of the config to `translations: []` still refuses the staged change, and a malformed config naming translations refuses with `invalid translation config` | target `.aai/scripts/lib/product-translations.mjs`; `sed:s/if \(sib === null\) return missingText/if (false) return missingText/` and the missing arms must stop refusing | green |
| TEST-7923 | Spec-AC-02 | integration | tests/skills/test-aai-product-docs.sh | `test_7923_report_only_mode_warns`: the TEST-7920 (a) and TEST-7922 first arms with `translations_gate: report-only`: the check exits 0 with WARN lines `stale translation` and `missing translation`, the close exits 0 with those warnings on stderr. RED: no WARN line. | target `.aai/scripts/lib/product-translations.mjs`; `sed:s/const level = tc\.gate === 'report-only' \? 'WARN' : 'REFUSE';/const level = 'REFUSE';/` and the check must exit 3 | green |
| TEST-7924 | Spec-AC-03 | integration | tests/skills/test-aai-product-docs.sh | `test_7924_current_translation_passes`: `--source-hash docs/product/widget-board.md` prints a value equal to an independent `node:crypto` SHA-256 of the body and equal for a CRLF copy; a scope updating the canonical and staging a sibling with that hash: the check and the close exit 0 with no translation line; a sibling with `lang: de`: exit 3 with `invalid translation`. RED: no `--source-hash` option. | target `.aai/scripts/lib/product-translations.mjs`; `sed:s/return crypto\.createHash\('sha256'\)\.update\(body\)/return crypto.createHash('sha256').update(text)/` and the hash assertion must fail | green |
| TEST-7925 | Spec-AC-04 | e2e | tests/skills/test-aai-product-docs.sh | `test_7925_no_config_downstream_unchanged`: `aai-sync.sh <scratch> --profile extended` into a fresh git repo with no `product_docs` translation keys, a user-visible change doc, `docs/product/widget-board.md` and a product-shaped `docs/product/widget-board.cs.md`, committed; a staged canonical change: `product-doc-check.mjs` prints no translation line, `docs-audit.mjs --product-coverage` prints no `Translation coverage`, `git status --porcelain` is identical before and after both; `generate-docs-index.mjs` lists `docs/product/widget-board.cs.md` in the Product section; `generate-overview.mjs` writes no `translationCoverage` key; the installed `product-doc-check.mjs --source-hash` works (the install carries the feature, switched off). RED: the installed layer has no `--source-hash` (exit 2); the off-state assertions also hold on the old tree, so the mutation is what proves the default-off branch holds them. | target `.aai/scripts/lib/product-translations.mjs`; `sed:s/const langs = Array\.isArray\(pd\.translations\) \? pd\.translations : \[\];/const langs = ['cs'];/` and the INDEX assertion must fail | green |
| TEST-7926 | Spec-AC-05 | integration | tests/skills/test-aai-product-docs.sh | `test_7926_siblings_not_capabilities`: config `translations: [cs]`, a canonical and a sibling with only `translation_of`/`lang`/`source_sha256`: INDEX Product lists the canonical and not the sibling; `docs-audit.mjs --check --strict` exits 0; `generate-userguide-rollup.mjs` output has no sibling link; `--product-coverage` and `overview-data.json` `productCoverage` have no row for a sibling. RED: the sibling is indexed and fails the product-frontmatter check. | target `.aai/scripts/generate-docs-index.mjs`; `sed:s/if \(isSibling\(rel\)\) continue;/void 0;/` and the INDEX assertion must fail | green |
| TEST-7927 | Spec-AC-06 | integration | tests/skills/test-aai-product-docs.sh | `test_7927_per_language_coverage`: config `translations: [cs, de]`; `alpha` (cs current, de missing), `beta` (cs stale, de current), `gamma` (none): `--product-coverage` prints `translation coverage cs: 3 product docs, 1 current, 1 stale, 1 missing` and `translation coverage de: 3 product docs, 1 current, 0 stale, 2 missing`; `overview-data.json` `translationCoverage.summary` holds the same counts; the HTML has a `Translation coverage` section and no sibling path. RED: no section. | target `.aai/scripts/lib/product-translations.mjs`; `sed:s/const state = sib === null \? 'missing'/const state = sib === null ? 'current'/` and the counts must change | green |
| TEST-7928 | Spec-AC-07 | unit | tests/skills/test-aai-product-docs.sh | `test_7928_config_keys_parse`: `loadProjectConfig` over fixtures: the inline and the block `translations` forms with `canonical_lang`, a quoted `sibling_pattern` and each gate value read status ok with the parsed values; each of an unknown key, `translations: [en]` with `canonical_lang: en`, `translations: [Czech]`, a pattern without `{lang}`, `{lang}/{capability}.md`, `{capability}-{lang}.md` and `translations_gate: strict` reads malformed. RED: every new key is an unknown key.; amended after the PR review (PR #727): also `{lang}-{capability}.translation.md` with `[pt, pt-br]` and `{capability}.x{lang}.md` read malformed | target `.aai/scripts/lib/project-config.mjs`; `sed:s/\^\[\._\]\$/[\s\S]*/` and the ambiguous-edge arms must read ok (amended after the PR review, PR #727: the edge rule now also rejects the slug-colliding pattern, so the original separator mutation no longer reddens) | green |
| TEST-7929 | Spec-AC-08 | unit | tests/skills/test-aai-product-docs.sh | `test_7929_product_doc_step_writes_translations`: SKILL_PR step 3c names `product_docs.translations`, `translation_of`, `source_sha256` and `product-doc-check.mjs --source-hash`; PRODUCT_TEMPLATE names `translation_of` and `sibling_pattern`; `test-aai-prompt-diet.sh` and `test-aai-layer-profiles.sh` exit 0 (run in Validation). RED: no wording. | target `.aai/SKILL_PR.prompt.md`; `sed:s/--source-hash/--src-hash/g` and the wiring assertion must fail | green |

Residual risks:
- A sibling's freshness is a hash of the canonical body at translation time; the gate cannot tell a real re-translation from an agent that only re-hashed. The step text forbids it; translation quality is out of scope.
- The coverage report reads the working tree and the gate reads the index; they can disagree while a change is unstaged. Both are named in the product doc.
- A project that already keeps `foo.cs.md` files with product frontmatter and then turns translations on sees them leave the INDEX Product section and the audit scan, and the gate refuses them until they carry the sibling frontmatter; the report-only mode is the documented way in.
- A whitespace-only body change makes every sibling stale; the hash is deliberately exact.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-product-docs.sh` exits 0.
- `test-aai-close-work-item.sh`, `test-aai-docs-audit.sh`, `test-aai-overview.sh`, `test-aai-userguide-rollup.sh` (if present), `test-aai-docs-index.sh` (if present), `test-aai-prompt-diet.sh`, `test-aai-layer-profiles.sh`, `test-aai-project-config.sh` (if present) exit 0 under `env -u AAI_ROLE`.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, and the delivery matches the surface list.

## Evidence contract

Per artifact: ref_id `product-doc-translations`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/product-doc-translations/` (RED and GREEN logs) and the mutation records. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.

### Evidence by strategy

Strategy `tdd`: a stored RED artifact per AC-gating test under `docs/ai/tdd/`, the GREEN runs, a mutation record per Test Plan row, and the verification matrix above.
