---
id: spec-product-doc-check-scope-edges
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: fc86382b96f699b7786297d4e6060d2b4ed9e3f3d9380abc0d1bc943e1ac4ccd
ceremony_level: 2
user_visible: false
product_doc: skip — internal fix of an existing gate; no user-facing product behaviour changes
links:
  requirement: product-doc-check-scope-edges
  intake: docs/issues/ISSUE-DRAFT-product-doc-check-scope-edges.md
  rfc: null
  pr: []
  commits: []
---

# The product-doc check ignores a deleted doc and finds a doc committed earlier on the branch

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-DRAFT-product-doc-check-scope-edges.md` (id `product-doc-check-scope-edges`).
- Code: `.aai/scripts/lib/product-doc-decision.mjs` (`scopeFiles`, `stateScopeFiles`, `evaluateCore`), called unchanged by `.aai/scripts/product-doc-check.mjs` and `.aai/scripts/close-work-item.mjs`; `.aai/scripts/lib/stranded-intakes.mjs` (`mainRef`, reused).
- Rule this scope narrows: `docs/specs/SPEC-0382-spec-product-doc-on-every-path.md` line 87 (Amendment 2, the scope's own file list).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: `fu-pdd-staged-deletion-counts`, `fu-pdd-branch-committed-doc-unseen`. The other P3 follow-ups of `product-doc-on-every-path` stay open per the Won't do list.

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

## Implementation strategy

- Strategy: tdd
- Rationale: both defects reproduce deterministically in the suite's git fixtures; each TEST is written first and observed failing on the pre-change tree.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/product-doc-check-scope-edges` on branch `fix/product-doc-check-scope-edges`.
- User decision: worktree
- Base ref: origin/main
- Inline review scope: `.aai/scripts/lib/product-doc-decision.mjs`, `tests/skills/lib/product-doc-decision-cases.sh`, `tests/skills/test-aai-product-docs.sh`, `CHANGELOG.md`, the intake and this spec, against origin/main.
- Code review required: true

## Scope

D1 (a deleted product doc does not count). When the scope file list is known (not D2's existence fallback of SPEC-0382), `evaluateCore` keeps the capability path or the declared `product_doc` path in the list only when that path is present in the git index (`git ls-files --cached`), in addition to the existing on-disk check. A staged deletion (`git rm --cached`, file left on disk) and a delivery commit that deleted the doc (an untracked copy left on disk) both leave the path out of the index, so the scope refuses with the existing REFUSE text unless a skip reason is recorded (the skip still passes before this point). An unreadable index degrades to today's behaviour plus one NOTE `the git index could not be read; a deleted product doc still on disk is not detected`. The translation check (CHANGE-0307) already reads the canonical doc and its siblings from the index (`readIndexed`), so a sibling staged for deletion is already reported missing: no translation code changes; TEST-7930 pins that behaviour. The following exact lines are a contract (indentation free):
- `const indexed = unavailable ? null : indexedPaths(root, [capabilityPath, declaredPath].filter(Boolean));`
- `if (indexed) diff.files = diff.files.filter((f) => (f !== capabilityPath && f !== declaredPath) || indexed.has(f));`

D2 (a path-list STATE scope includes the branch's own commits). `stateScopeFiles` also reports whether the STATE `code_review.scope` for the focus ref is a path list: at least one path token and no `A..B`/`A...B` range token (a range already names the branch's commits). For a path list, `scopeFiles` adds the branch's own committed file list: `git diff --name-only <fork point> HEAD`, where the fork point is `git merge-base <main ref> HEAD` and the main ref is `mainRef(root)` from `lib/stranded-intakes.mjs` (origin/HEAD's target, else origin/main, else main). Its `sources` gains `branch commits since <main ref>`. No main ref, or a merge base that does not resolve, adds nothing and one NOTE naming why. This narrows Amendment 2 for this one source: committed content of the branch only; the working tree, unstaged edits and untracked files are still never listed, and a checkout at its main ref adds nothing. The following exact line is a contract (indentation free):
- `const branch = fromState.pathList ? branchFiles(root, notes) : [];`

D3 (delivery). `CHANGELOG.md` gains one entry `## [unreleased] — fix: the product-doc check ignores a deleted doc and finds a doc committed earlier on the branch`. At close both follow-ups are closed with `node .aai/scripts/follow-ups.mjs close --id <id> --resolved-by product-doc-check-scope-edges`.

Out of scope: `product-doc-check.mjs`, `close-work-item.mjs` (no change, no re-pin), `lib/product-translations.mjs`, prompts, gate defaults, every other follow-up. No new `.aai/**` file (no PROFILES entry); no prompt bytes (no diet ledger change).

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Will do 1 and 3: a deleted doc still on disk | Spec-AC-01 | `bash tests/skills/test-aai-product-docs.sh test_7930_deleted_doc_not_counted` | Exit 0. Staged deletion (uncommitted ride), staged deletion on a dirty main, and a delivery commit that deleted the doc: check and close exit 3 with REFUSE; the same with a skip reason exits 0; a translation sibling staged for deletion is refused as missing. RED on the pre-change tree. |
| Will do 2 and 3: a doc committed earlier on the branch | Spec-AC-02 | `bash tests/skills/test-aai-product-docs.sh test_7931_branch_committed_doc_counted` | Exit 0. Path-list STATE scope with the doc committed earlier on the branch: check exits 0 with nothing staged and with uncommitted staged work; on a dirty main with the doc in a local commit exits 0; on a dirty main whose doc is only edited in the working tree exits 3. RED on the pre-change tree. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the capability product doc is staged for deletion or deleted by the delivery commit AND a copy is still on disk AND no skip reason is recorded THEN `product-doc-check.mjs` and `close-work-item.mjs` SHALL exit 3 with the REFUSE text, for an uncommitted ride on a branch, on a main checkout with unrelated untracked and modified files, and for a `--commit` delivery; WHEN a skip reason is recorded THEN both SHALL exit 0; AND a translation sibling staged for deletion SHALL be refused as missing. | done | docs/ai/tdd/product-doc-check-scope-edges/red-7930.log, docs/ai/tdd/product-doc-check-scope-edges/green-7930.log, docs/ai/tdd/spec-product-doc-check-scope-edges/mutation-TEST-7930.txt | — | |
| Spec-AC-02 | WHEN STATE `current_focus.ref_id` is the ref AND its `code_review.scope` is a path list that does not name the product doc AND the doc was committed earlier on the branch since its fork point THEN `product-doc-check.mjs` SHALL exit 0 with `PASS <ref> docs/product/<capability>.md`, with nothing staged and with uncommitted staged work, and on a main checkout with unrelated untracked and modified files whose doc change is a local commit; WHEN the doc change is only an unstaged working-tree edit THEN it SHALL exit 3. | done | docs/ai/tdd/product-doc-check-scope-edges/red-7931.log, docs/ai/tdd/product-doc-check-scope-edges/green-7931.log, docs/ai/tdd/spec-product-doc-check-scope-edges/mutation-TEST-7931.txt | — | |

## Implementation plan

Add `indexedPaths(root, rels)` (a Set of the given paths present in the index, null on a git error) and the two D1 lines after the existing on-disk filter in `evaluateCore`. Make `stateScopeFiles` return `{ files, pathList }`, add `branchFiles(root, notes)` using `mainRef`, and union `branch` into `files` in `scopeFiles`. Add TEST-7930 and TEST-7931 to `tests/skills/lib/product-doc-decision-cases.sh` and register them in `tests/skills/test-aai-product-docs.sh`.

Test design: fixtures copy the suite's base (vendored layer, bare origin, origin/HEAD set). TEST-7930 reuses `pdd_uncommitted_fixture` (doc on main, ride staged) and runs `git rm --cached` on the doc; the dirty-main arm stays on main with an untracked `notes.txt` and an unstaged edit of a tracked file; the commit arm commits the deletion and leaves an untracked copy, then passes `--commit HEAD`; the translation arm reuses `pdt_fixture` with a current sibling. TEST-7931 writes `docs/ai/STATE.yaml` with `current_focus.ref_id: widget-board` and `code_review.scope` listing `src/widget.js` only.

Seams: the index state git writes (real `git rm --cached`, real commits) to the decision's reading of it; the STATE file the state engine's readers parse (`findBlock`, `fieldRe`) to the scope list; the shared decision to both consumers (TEST-7930 runs the check and the close).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-7930 | Spec-AC-01 | integration | tests/skills/test-aai-product-docs.sh | `bash tests/skills/test-aai-product-docs.sh test_7930_deleted_doc_not_counted`: staged deletion on a branch, staged deletion on a dirty main, a committed deletion with `--commit HEAD` (each with a copy on disk) are refused by the check and the close; a skip reason passes; a staged-deleted translation sibling is refused as missing. RED pre-change: the deletion arms pass. | sed:s/if \(indexed\) diff\.files = /if (false) diff.files = / in .aai/scripts/lib/product-doc-decision.mjs lets a deleted doc count again | green |
| TEST-7931 | Spec-AC-02 | integration | tests/skills/test-aai-product-docs.sh | `bash tests/skills/test-aai-product-docs.sh test_7931_branch_committed_doc_counted`: path-list STATE scope, doc committed earlier on the branch: pass with nothing staged and with staged uncommitted work; dirty main with a local doc commit passes; dirty main with only an unstaged doc edit refuses. RED pre-change: the branch arms exit 3. | sed:s/const branch = fromState\.pathList \? branchFiles\(root, notes\) : \[\];/const branch = [];/ in .aai/scripts/lib/product-doc-decision.mjs drops the branch source | green |

Material untested risk: a branch that both deleted and re-added the doc in separate commits is judged by its net diff and its index state, which is the intended reading. Windows path handling of `git ls-files` output is the same `core.quotePath=false` reading the module already uses.

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree. Logs go under `docs/ai/tdd/product-doc-check-scope-edges/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-product-docs.sh` passes whole; `test-aai-close-work-item.sh` passes unchanged.
- `node .aai/scripts/mutation-run.mjs` per Test Plan row, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep with `AAI_TEST_TIMEOUT=3600` under a machine sweep slot before the PR.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/product-doc-check-scope-edges/`, a mutation record per Test Plan row, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.
