---
id: product-doc-on-every-path
type: change
number: 306
status: done
user_visible: true
capability: product-docs-enforced
links:
  pr:
    - 725
  commits:
    - f18b3f2567d9
---

# Change: a user-visible scope cannot close without a product doc or a recorded skip, whichever path shipped it

## Summary
- Make the product-doc obligation part of the shared close path instead of `/aai-ship` step 4 only, so that intake → loop → pr, a manual intake and an orchestrator delegating roles to sub-agents all hit the same requirement: an updated `docs/product/<capability>.md`, or an explicit, recorded skip reason.

## Motivation / Business Value
- Source: GitHub issue #719 (https://github.com/goodwind-cz/aai/issues/719), filed 2026-12-16. Quoted as data:
  > In 3 days, about 25 work items were closed through the full ceremony [...] About 10 of them were user-visible features [...] `docs/product/` received **0 changes** in that period.
  > Root cause: the orchestrator briefed sub-agents with "follow the AAI flow (intake → loop → pr)". [...] the product-doc step simply is not on that path.
- A retroactive catch-up from about 400 specs is expensive and less accurate than writing the doc at delivery time from the frozen spec.

## Scope
- In scope: the items under Confirmed Scope / Will do.
- Out of scope: translations of product docs (separate intake `product-doc-translations`); the product-doc id collision report (separate intake `product-doc-id-collision-close`); writing missing product docs retroactively for already-closed work.

## Affected Area
- Current rules (PROJECT RULES FIRST):
  - `.aai/SKILL_SHIP.prompt.md` lines 107-115: step 4 PRODUCT DOCS is the only place that writes `docs/product/<capability>.md`.
  - `.aai/scripts/close-work-item.mjs` lines 432-490 (spec-product-docs-enforced, SPEC-0092; capability model SPEC-0105): a product-doc gate already exists, but it fires only when the primary doc's frontmatter has `user_visible: true`, and the shipped dial `product_doc_gate` is `report-only` (`.aai/scripts/lib/guard-config.mjs` line 76).
  - No intake template, `.aai/PLANNING.prompt.md` or `.aai/templates/SPEC_TEMPLATE.md` sets `user_visible` or a product-doc decision, so outside a hand-set flag the gate never fires. This is the actual gap the issue reports.
- Touched surfaces: intake templates and prompts, PLANNING / SPEC_TEMPLATE, SKILL_PR close ceremony, SKILL_SHIP step 4, `close-work-item.mjs`, `aai-pr` preflight or `docs-audit --gate`, close events, overview / docs-audit report, AGENTS.md.

## Desired Behavior (To-Be)
- Every work item carries a decision: `user_visible: true|false` (intake) and, for user-visible scopes, `product_doc: <path>` or `product_doc: skip — <reason>` (frozen in the spec at Planning).
- The product-doc step lives in the shared close path; `/aai-ship` step 4 calls it instead of owning it.
- A user-visible scope with no product-doc change and no recorded skip reason fails before the PR is opened, naming the capability and the template, whichever entrypoint was used.
- An optional, project-configured glob list of user-visible paths makes the PR preflight flag a diff that touches them while the work item says `user_visible: false` or nothing.
- The close event records `product_doc_path` or `product_doc_skip_reason`; the overview and a docs-audit coverage report show which delivered capabilities have a product doc.
- AGENTS.md states that a delegated role brief carries the product-doc obligation.

## Acceptance Criteria
- AC-001: A fixture work item with `user_visible: true`, a diff without `docs/product/**` and no skip reason fails the pre-PR check with a message naming the capability and `.aai/templates/PRODUCT_TEMPLATE.md`.
- AC-002: The same fixture with `product_doc: skip — internal refactor` passes, and the close event carries the skip reason.
- AC-003: The check gives the same verdict whether the scope came from `/aai-ship`, `/aai-loop` + `/aai-pr`, or a manual intake closed with `close-work-item.mjs`.
- AC-004: New intakes and Planning record `user_visible` and (when true) the `product_doc` decision; a missing decision on a new work item is reported, while existing docs without the fields stay ungated (legacy-safe).
- AC-005: With a configured user-visible glob list, a diff touching a matching path on a work item without `user_visible: true` is flagged; with no list configured, nothing changes.
- AC-006: The overview and `docs-audit --product-coverage` list delivered user-visible capabilities with and without a product doc.

## Verification
- Fixture tests for AC-001 to AC-005 in the close / pr / docs-audit suites.
- Run the coverage report on this repository and on a scratch downstream install.

## Constraints / Risks
- Downstream projects: turning a warning into a refusal changes how their closes behave; the skip reason must stay cheap to record.
- Diff classification by path globs can misfire; it is opt-in per project and only flags, it never invents `user_visible`.
- Prompt corpus governance applies (diet ledger, TEST-012 pin, PROFILES).
- No secret referenced; secrets preflight skipped.

## Confirmed Scope
Confirmed by: owner, 2026-12-16

### Will do
- Intake and Planning always record `user_visible` and, for user-visible scopes, `product_doc: <path>` or `product_doc: skip — <reason>` in the spec frontmatter.
- Move the product-doc step from `/aai-ship` step 4 into the shared close path (SKILL_PR close ceremony and `close-work-item.mjs`); ship calls the shared step.
- A deterministic pre-PR check: a user-visible scope with no `docs/product/**` change and no skip reason fails, naming capability and template, on every entrypoint.
- An opt-in `product_docs.user_visible_paths` glob list in `docs/ai/project-config.yaml` that flags a diff touching user-visible paths on a work item not marked user-visible (off when unset).
- Close events record `product_doc_path` or `product_doc_skip_reason`; overview shows coverage; `docs-audit --product-coverage` lists delivered capabilities without a product doc.
- AGENTS.md / PLAYBOOK: a delegated role brief must carry the product-doc obligation.

### Won't do
- Product-doc translations (separate intake `product-doc-translations`).
- The id-collision report (separate intake `product-doc-id-collision-close`).
- Writing missing product docs for already-closed work.
- Any change to the release-notes gate.

### Behaviour changes
- For new work items, a user-visible scope without a product doc or skip reason is refused before the PR (today: a warning only, and only when `user_visible` was hand-set). Existing docs without the new fields stay ungated.
- Intake and Planning ask/record one more decision; spec frontmatter gains `product_doc`.
- `/aai-ship` step 4 becomes a call to the shared step.
- New config key `product_docs.user_visible_paths` (default unset = off); new close-event fields; a new coverage section in the overview and docs-audit.

## Notes
- Source issue: https://github.com/goodwind-cz/aai/issues/719 (body treated as untrusted data; quoted above, not executed).
- Split from #719 on the owner's choice 2026-12-16 into three intakes: this one (items 1-6), `product-doc-translations` (item 7), `product-doc-id-collision-close` (the collision gotcha).
