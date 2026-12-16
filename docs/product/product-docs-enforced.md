---
id: product-docs-enforced
type: product
capability: product-docs-enforced
status: current
delivered_by:
  - CHANGE-0066
  - product-doc-on-every-path
  - product-doc-translations
spec: docs/specs/SPEC-0092-spec-product-docs-enforced.md
updated: 2026-12-16
---

# Product docs enforced at close, plus a generated USER_GUIDE rollup

## What it does

Every new work item now carries an explicit product-doc decision: Intake and
Planning record whether the scope is user-visible and, if so, either the
product doc it will update or a recorded reason to skip one. Before a pull
request is opened, one deterministic check refuses a user-visible scope that
changes no product doc and records no skip reason, naming the capability and
the template to start from. The same check runs on every path (`/aai-ship`,
`/aai-loop` plus `/aai-pr`, and a manual close), so no entrypoint can skip it.
Close events record which product doc was written or why it was skipped, and
the project overview and `docs-audit --product-coverage` show which delivered
capabilities have a product doc.

A project can also keep translations of its product docs. With translations
configured, the product-doc step writes every language's copy of a doc in
the same change, and a change that updates a product doc without updating its
translations is refused, naming both files. Each translation records which
version of the original it was made from, so an outdated one is caught.
Translations never show up as features of their own, and the coverage report
and the project overview show how far each language is behind.

Closing a user-facing work item now carries a real check: if the primary
request doc opts in with `user_visible: true` and the matching
docs/product/&lt;ref&gt;.md is missing or still has unfilled template sections,
the close ceremony prints a loud warning by default, or refuses outright
(nothing written) when the stricter dial is turned on. Separately,
docs/USER_GUIDE.md now carries a "Delivered features (generated)" section
that is rebuilt automatically every time a work item closes, listing every
real product doc with a link and a one-paragraph summary — so the user guide
can no longer silently drift out of date the way it used to.

## How to use it

Set `user_visible: true` on a change/issue/prd's frontmatter to opt that
scope into the check. Write its product doc at `docs/product/<id>.md` (use
`.aai/templates/PRODUCT_TEMPLATE.md`) with every required section filled in —
an explicit "None." is fine, an empty or `<placeholder>` section is not.
Control strictness in `docs/ai/docs-audit.yaml`:

```yaml
product_doc_gate: report-only   # default: warn only, close still proceeds
product_doc_gate: enforce       # refuse the close until the doc is real
```

The product-doc decision lives in the spec's frontmatter (templates seed it
as `undecided`):

```yaml
user_visible: true
product_doc: docs/product/<capability>.md   # or: skip — <reason>
```

Run the pre-PR check yourself (SKILL_PR step 3c runs it for you):

```bash
node .aai/scripts/product-doc-check.mjs --ref <slug> [--spec <spec-slug>] [--commit <sha>]
```

It reads only the scope's own files: the staged index, the STATE review
scope, the delivery commits named by `--commit` or `links.commits`. Unrelated
dirty or untracked files never change the verdict. With no file list to read
it falls back to "the product doc exists" and prints a NOTE.

To flag user-visible changes on scopes not marked user-visible, list the
paths in `docs/ai/project-config.yaml` (off when unset):

```yaml
product_docs:
  user_visible_paths: [".aai/SKILL_*.prompt.md", "docs/USER_GUIDE.md"]
```

List delivered capabilities by product-doc coverage:

```bash
node .aai/scripts/docs-audit.mjs --product-coverage
```

To keep translations of the product docs, list the languages (off when
unset; nothing changes for a project that does not set them):

```yaml
product_docs:
  canonical_lang: en                      # default en
  translations: [cs]                      # turns translations on
  sibling_pattern: "{capability}.{lang}.md"   # default
  translations_gate: report-only          # optional; default enforce
```

Each translation (for example `docs/product/foo.cs.md`) carries this
frontmatter:

```yaml
translation_of: foo.md
lang: cs
source_sha256: <node .aai/scripts/product-doc-check.mjs --source-hash docs/product/foo.md>
```

The hash covers the original doc's body below its frontmatter, so the
`delivered_by`/`updated` stamp the close writes never makes a translation
outdated. When an original changes, translate it again and record the new
hash; there is no command that only refreshes the hash. A project turning
translations on over existing docs starts with `translations_gate:
report-only`: missing and outdated translations are then warnings, and the
coverage report lists what is left to translate. Remove the key (or set
`enforce`) to make them refusals.

To refresh the USER_GUIDE section by hand (it also runs automatically at
close):

```bash
node .aai/scripts/generate-userguide-rollup.mjs
```

## Data model

The spec frontmatter gains `product_doc: <path> | skip — <reason> |
undecided` next to `user_visible`. The `work_item_closed` event payload gains
optional `product_doc_path` or `product_doc_skip_reason`.
`docs/ai/project-config.yaml` gains an optional `product_docs:` section with
one key, `user_visible_paths` (inline or block glob list; unknown keys are
rejected). The overview data gains a `productCoverage` field.
`product_docs:` also accepts `canonical_lang`, `translations` (inline or
block list of language codes), `sibling_pattern` (must contain `{capability}`
and `{lang}` once, end in `.md`, contain no `/`, and have `.` or `_` on
both sides of each placeholder, the start of the name counting as one) and `translations_gate`
(`enforce` or `report-only`). A translation's frontmatter is
`translation_of`, `lang` and `source_sha256` (SHA-256 of the original's body,
line endings normalized). With translations on, the overview data gains a
`translationCoverage` field.

From the first delivery: two existing surfaces gain optional/additive
fields: the primary work-item doc's frontmatter gains an optional
`user_visible: true|false` key (absent = not gated, safe for every
pre-existing doc); `docs/ai/docs-audit.yaml` gains a `product_doc_gate:
enforce|report-only` key next to the existing `close_gate` dial.

## Interfaces and contracts

- `node .aai/scripts/close-work-item.mjs ...` — new exit code `3`: the
  product-doc gate refused the close (enforce dial, nothing written,
  pre-write only — never a rollback path). Exit codes `0`/`1`/`2` are
  unchanged; a `report-only` warning still exits `0`.
- `node .aai/scripts/product-doc-check.mjs --ref <slug> [--spec <slug>]
  [--commit <sha>]... [--json]` — new CLI. One line per finding
  (`REFUSE`, `WARN`, `FLAG`, `NOTE`), then `PASS <ref> <doc, skip or state>`.
  Exit 0 pass, 3 refuse, 2 usage.
- `close-work-item.mjs` exit `3` now also covers the product-doc decision
  refusal (same verdict and text as the check; nothing written). The dry-run
  JSON carries `productDocDecision`.
- `node .aai/scripts/docs-audit.mjs --product-coverage` — lists each
  delivered user-visible capability as documented, skipped or missing.
  With translations on it also prints a `# Translation coverage` table and
  one line per language: `translation coverage <lang>: <n> product docs,
  <c> current, <s> stale, <m> missing`.
- `product-doc-check.mjs --source-hash <path>` — prints `<hex>  <path>`, the
  hash a translation records. With translations on, `product-doc-check.mjs
  --ref` and `close-work-item.mjs` print `missing translation`, `stale
  translation` or `invalid translation` findings for every original or
  translation the change touches: REFUSE (exit 3) under `enforce`, WARN under
  `report-only`. The check reads both files from the git index (what the
  change will commit), and so is `docs/ai/project-config.yaml` when it is
  there; the coverage report reads the working tree. A malformed config that
  still names `translations` refuses such a change with `invalid translation
  config` (the coverage report prints a NOTE) instead of switching the check
  off.
- `node .aai/scripts/generate-userguide-rollup.mjs [--output <path>]` — new
  CLI. Rewrites only the region between the
  `<!-- AAI:USERGUIDE-ROLLUP:BEGIN ... -->` / `<!-- AAI:USERGUIDE-ROLLUP:END
  -->` markers in docs/USER_GUIDE.md (default target); every other byte in
  the file is untouched. Idempotent: re-running with unchanged product docs
  produces a byte-identical file (no timestamps are written into the marked
  region).
- `docs/ai/docs-audit.yaml` key `product_doc_gate: enforce|report-only`
  (default report-only when absent).

## Limits and non-goals

The refusal applies to work items that carry the new decision fields or a
hand-set `user_visible: true`; older docs without the fields stay ungated.
An `undecided` decision is a warning, not a refusal. When no scope file list
can be determined the check only confirms the doc exists. Missing product
docs for already-closed work are not written retroactively, and only changed
originals and translations are checked: untouched existing docs are listed
by the coverage report, never refused. The translation check does not judge
translation quality and covers only `docs/product/`. Without a usable git
index it cannot read the files and only notes that they were not checked.

Legacy items (the ~106 pre-convention deliveries) are never retroactively
gated — the key is opt-in and absent means unaffected. This does not
generate or draft product-doc prose; it only checks presence/completeness
and renders what already exists. INTERFACES.md extraction automation is out
of scope (future work).

## Links

- Request: docs/issues/CHANGE-0066-product-docs-enforced.md
- Request: docs/issues/CHANGE-0306-product-doc-on-every-path.md
- Request: docs/issues/CHANGE-0307-product-doc-translations.md
- Spec: docs/specs/SPEC-0092-spec-product-docs-enforced.md
- Validation evidence: docs/ai/tdd/green-20260727T073736Z-close-work-item.log, docs/ai/tdd/green-20260727T073142Z-userguide-rollup.log, docs/ai/tdd/green-20260727T073824Z-layer-profiles.log
