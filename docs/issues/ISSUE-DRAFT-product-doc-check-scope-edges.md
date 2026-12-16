---
id: product-doc-check-scope-edges
type: issue
number: null
status: draft
user_visible: false
links:
  pr: []
  commits: []
---

# Issue: the product-doc check counts a deleted doc and misses a doc committed earlier on the branch

## Summary
- Two scope-list edge cases of the product-doc decision (`.aai/scripts/lib/product-doc-decision.mjs`, shared by `product-doc-check.mjs` and `close-work-item.mjs`), filed as P2 follow-ups on PR #725: a product doc staged for deletion (or deleted in the delivery commit) while still on disk passes as a product-doc change, and a product doc committed earlier on the ride branch is not found when the STATE review scope is a list of paths.

## Type
- bug

## Impact
- Every AAI project whose work items are `user_visible: true`: the gate can pass a scope that removed its product doc (fails open), and it can refuse a scope whose branch did update the product doc (blocks a legitimate close).
- Severity/priority: P2 (both follow-ups).

## Current Behavior
- `fu-pdd-staged-deletion-counts` (source: PR #725 Codex review comment 4947811253): `scopeFiles()` keeps deleted paths (staged deletion, commit deletion) and `evaluateDecision()` only checks that the path exists on disk, so `git rm --cached docs/product/<capability>.md` (file left on disk) or a delivery commit that deletes it while an untracked copy remains passes as a product-doc change.
- `fu-pdd-branch-committed-doc-unseen` (source: docs/ai/reviews/review-20261216T144311Z-product-doc-on-every-path.md NB1): with STATE `code_review.scope` a path list, empty `links.commits` and the doc committed earlier on the branch (not staged now), `product-doc-check.mjs` exits 3 although the branch changed the doc.

## Expected Behavior
- A product doc that the scope deletes does not count as a product-doc change even when a copy is still on disk: the check and the close refuse as for a missing doc, unless a skip reason is recorded.
- When the STATE review scope for the ref is a path list, the branch's own commits since its fork point from the main ref are part of the scope file list, so a product doc committed earlier on the branch counts. Working-tree and untracked state still never count.

## Steps to Reproduce (if applicable)
1) Branch from origin/main where `docs/product/widget-board.md` exists; spec `user_visible: true`, `capability: widget-board`.
2) `git rm --cached docs/product/widget-board.md`, stage a code file: `node .aai/scripts/product-doc-check.mjs --ref <ref>` exits 0 (should exit 3).
3) On another branch commit an update of `docs/product/widget-board.md`, then a code change; STATE focus on the ref with `code_review.scope` listing only code paths: the check exits 3 (should exit 0).

## Verification
- Regression tests RED-first in `tests/skills/test-aai-product-docs.sh` (its case libraries), run with `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-product-docs.sh`: exit 0.
- One full sweep before the PR.

## Constraints / Risks
- Amendment 2 of SPEC-0382 forbids inferring the scope from git-wide state. The branch source is the branch's own committed file list since the fork point, read only when the STATE scope is a path list for the ref; no working-tree or untracked listing is added.
- `close-work-item.mjs` carries a hash pin across suites; the fix stays in the shared library so the pin is not touched unless unavoidable.
- No secret referenced; secrets preflight skipped.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-16

### Will do
- fu-pdd-staged-deletion-counts: a product doc staged for DELETION (or deleted in the delivery commit) but still present on disk must not count as a product-doc change; the check refuses as for a missing doc (unless a skip reason is recorded). Same for a translation sibling under CHANGE-0307's gate if the same code path applies.
- fu-pdd-branch-committed-doc-unseen: when the STATE review scope is a list of paths, a product doc committed earlier on the same branch (not in the current staged set) must still be found as part of the scope; the check must not refuse wrongly. Use the scope's own file list (branch commits since the fork point from origin/main plus staged), never git-wide dirty-tree state.
- Regression tests RED-first in the existing product-docs suite (no new suite), covering: staged deletion with doc still on disk refused; deletion plus skip reason passes; doc committed earlier on branch plus path-list STATE scope passes; UNCOMMITTED-work and dirty-main-with-unrelated-files variants of both.
- Mark both follow-ups resolved per the follow-ups tool.

### Won't do
- Any other follow-up (the P3s stay), any change to translation semantics, gate defaults or prompts beyond a wording fix strictly needed.

### Behaviour changes
- The check refuses one case it wrongly passed (a deleted product doc still on disk) and passes one case it wrongly refused (a product doc committed earlier on the branch under a path-list STATE scope).

## Notes
- Follow-up records: `fu-pdd-staged-deletion-counts` and `fu-pdd-branch-committed-doc-unseen` in docs/ai/decisions.jsonl (ref `product-doc-on-every-path`).
- Rule source: docs/specs/SPEC-0382-spec-product-doc-on-every-path.md line 87 (Amendment 2, the scope's own file list).
- product_doc: skip — internal fix of an existing gate; no user-facing behaviour of the product changes.
