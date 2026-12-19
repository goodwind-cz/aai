---
id: intake-numbering-slow-many-branches
type: product
capability: intake-numbering-slow-many-branches
status: current
delivered_by:
  - intake-numbering-slow-many-branches
spec: docs/specs/SPEC-0391-spec-intake-numbering-slow-many-branches.md
updated: 2026-12-19
---

# Fast document numbering in repositories with many branches

## What it does

Numbering a draft no longer slows down as a repository gains branches. To
avoid reusing a number taken on another branch, the allocator reads the
document folders of every `origin/*` branch. It used to start one Git process
per branch and folder, about 2,500 processes in a repository with 493
branches, which took minutes on Windows and made one intake submission last
close to a quarter of an hour. It now reads all of them through a few batched
Git calls (20 calls instead of 2,491 on a 493-branch test repository, 0.6 s
instead of 36.7 s) and picks exactly the same number. Its fetches no longer
download tags or recurse into submodules, a failed fetch is reported instead
of passing silently, and an intake submission regenerates the index, overview
and user-guide pages once instead of twice.

## How to use it

Nothing to configure: `/aai-intake`, `intake-doc-submit.mjs` and the PR
ceremony get the faster scan automatically. A caller that regenerates the
pages itself can skip the allocator's own pass:

```bash
node .aai/scripts/allocate-doc-number.mjs --path docs/issues/ISSUE-DRAFT-my-topic.md --no-page-regen
```

## Data model

None. Document numbers, reservation refs (`refs/aai/docnums/<TYPE>-<NNNN>`)
and the provisional marker are unchanged.

## Interfaces and contracts

- `allocate-doc-number.mjs --no-page-regen`: new optional flag. The draft is
  numbered, renamed and reserved as before; the index, overview and user-guide
  pages are not regenerated. Exit codes unchanged.
- New stderr line when the allocator's `git fetch origin` fails or exceeds the
  network deadline: `WARNING: git fetch origin failed or exceeded <ms> ms ...`.
  Allocation continues on the locally known branches; reservation refs are
  still checked live.
- Allocator fetches always pass `--no-tags --no-recurse-submodules`.

## Limits and non-goals

- The numbers chosen, the reservation protocol and the network deadline
  (`AAI_DOCNUM_NETWORK_TIMEOUT_MS`) are unchanged.
- The submission's isolated worktree still checks out the full tree; a sparse
  checkout is left for a later change after a Windows measurement.
- Submissions still run in the foreground; running them in the background is
  an operator choice, not a default.
- If Git cannot answer the batched read, the allocator falls back to the old
  per-branch listing, which is correct but slow.

## Links

- Request: docs/issues/ISSUE-0164-intake-numbering-slow-many-branches.md
- Spec: docs/specs/SPEC-0391-spec-intake-numbering-slow-many-branches.md
- Validation evidence: docs/ai/reports/VALIDATION-20261219T1226Z-intake-numbering-slow-many-branches.md (local evidence)
