---
id: product-docs-enforced
type: product
capability: product-docs-enforced
status: current
delivered_by:
  - CHANGE-0066
  - product-doc-on-every-path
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
docs for already-closed work are not written retroactively, and product-doc
translations are separate work.

Legacy items (the ~106 pre-convention deliveries) are never retroactively
gated — the key is opt-in and absent means unaffected. This does not
generate or draft product-doc prose; it only checks presence/completeness
and renders what already exists. INTERFACES.md extraction automation is out
of scope (future work).

## Links

- Request: docs/issues/CHANGE-0066-product-docs-enforced.md
- Request: docs/issues/CHANGE-0306-product-doc-on-every-path.md
- Spec: docs/specs/SPEC-0092-spec-product-docs-enforced.md
- Validation evidence: docs/ai/tdd/green-20260727T073736Z-close-work-item.log, docs/ai/tdd/green-20260727T073142Z-userguide-rollup.log, docs/ai/tdd/green-20260727T073824Z-layer-profiles.log
