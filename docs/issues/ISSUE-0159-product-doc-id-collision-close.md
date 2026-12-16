---
id: product-doc-id-collision-close
type: issue
number: 159
status: done
links:
  pr:
    - TBD
  commits:
    - 0c935d4a4c58693ef407e290da6cb1f6e3cc129c
---

# Issue: close-work-item reported to deadlock when a product doc's id equals the work item's capability slug

## Summary
- GitHub issue #719 reports that `close-work-item.mjs` deadlocks when a product doc's `id` equals the work item's capability slug. Reproduce on the current AAI version; fix it only if it still reproduces.

## Type
- bug

## Impact
- A close that can never succeed blocks the PR for that work item. If product docs become mandatory (intake `product-doc-on-every-path`), the collision becomes common.
- Severity/priority: medium, pending reproduction.

## Current Behavior
- Reported in issue #719 (quoted as data):
  > when a product doc's `id` equals the work item's capability slug, `close-work-item.mjs` deadlocks.
- Current source already handles two forms of this collision:
  - `.aai/scripts/close-work-item.mjs` `resolveDoc` (around line 321) excludes `docs/product/**` from ref resolution (CHANGE-0088 / SPEC-0105, 2026-07-28, first released in v2026.07.28.1).
  - `findProblems` (around line 1434) resolves the audited doc by path, not id (fu-product-doc-id-collides-with-intake, CHANGE-0188 / SPEC-0182, 2026-09-19).
- The reporting project may run an older AAI layer; the reported path may also be a third form not covered by either fix.

## Expected Behavior
- A product doc sharing its id with the work item's capability slug never blocks or rolls back a close, on any entrypoint.

## Steps to Reproduce (if applicable)
1) Fixture project on current main: a change doc `id: foo`, `user_visible: true`, `capability: foo`; product doc `docs/product/foo.md` with `id: foo`.
2) Run `close-work-item.mjs --ref foo --pr <n>`, with and without `--spec`, and with `product_doc_gate: enforce`.
3) Run the self-verify and `docs-audit --strict` afterwards.

## Verification
- If it reproduces: a regression test for the exact failing path, then a fix at cause.
- If it does not reproduce on current main: record the evidence (commands and output) in this doc and close it as not reproducible on the current version, naming the version that fixed it.

## Constraints / Risks
- The reporter's AAI version is unknown; ask in the issue thread only after the merge write-back, never before.
- No secret referenced; secrets preflight skipped.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-16

### Will do
- Reproduce the reported collision on current main with the fixture above, across `--spec`, without `--spec`, and `product_doc_gate: enforce`.
- If it reproduces: a regression test and a fix at cause in `close-work-item.mjs` or its audit helpers.
- If not: record the evidence and close the doc as not reproducible, naming the fixing version.

### Won't do
- Any change to product-doc rules or gates (intake `product-doc-on-every-path`).
- Renaming existing product docs or work items.

### Behaviour changes
- None if not reproducible; otherwise a close that used to block now succeeds.

## Notes
- Split from #719 on the owner's choice 2026-12-16. This is a fix; the orchestrator confirms its scope under the owner's standing grant of 2026-12-13.
- Resolution 2026-12-16: not reproducible on current main (`fa3c8b31`). Fixed by two earlier changes: `resolveDoc` skips `docs/product/**` when it resolves `--ref` (CHANGE-0088 / SPEC-0105, PR #191, first released in v2026.07.28.1), and the post-close self-verify `findProblems` finds the audited doc by path, not id (CHANGE-0188 / SPEC-0182, PR #385, commit `b477fb3b`, first released in v2026.09.21). A project on a layer older than v2026.09.21 still has the rollback loop; `/aai-update` fixes it.
- Evidence, fixture: a throwaway git repo built with the helpers of `tests/skills/test-aai-close-work-item.sh`. Change doc `id: foo`, `user_visible: true`, `capability: foo`; `docs/product/foo.md` with `id: foo`, `capability: foo`, `status: current`; with `--spec`, a spec `spec-foo`. The matrix covered the change doc under `docs/issues/` and under `docs/specs/` (where it sorts after `docs/product/`), with and without `--spec`, and `product_doc_gate` at report-only and enforce.
- Evidence, current main: in all 8 cases, `node .aai/scripts/close-work-item.mjs --ref foo --pr 7 --commit abc1234 [--spec spec-foo]` printed `close-work-item: closed foo (pr #7, commit abc1234)` (with `--spec`: `closed foo, spec-foo`) and exited 0. The change doc and spec read `status: done`, the product doc stayed `status: current` and gained `delivered_by: [foo]`. Afterwards, `node .aai/scripts/docs-audit.mjs --check --strict` exited 0 with `Verdict: CLEAN` and `Duplicate doc ids: 0`.
- Evidence, before the fix: the same fixture against `.aai/` from `b477fb3b^` (change doc under `docs/specs/`, no `--spec`, report-only) exited 1. Its output was `post-close audit not CLEAN — rolled back. Findings: - foo: cls=tracked-open verdict=aligned reasons=—`, and the change doc stayed `implementing`. Every retry gives the same result: this is the reported deadlock.
- Regression test: `test_issue_0159_capability_equals_ref_id` in `tests/skills/test-aai-close-work-item.sh`. It covers the exact reported shape: capability == ref id == product doc id, `--spec`, enforce, then `docs-audit --check --strict`. TEST-532 already covered the self-verify path, but without `user_visible`, `capability`, `--spec` or enforce. The new test passes on current main and fails against `b477fb3b^` with the rollback above.
