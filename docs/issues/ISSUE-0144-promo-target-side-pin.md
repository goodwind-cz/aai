---
id: promo-target-side-pin
type: issue
number: 144
status: done
capability: release-command-finish
user_visible: true
links:
  pr: []
  commits: []
---

# Release promotion refuses a submodule pin that only the target branch introduced

## Summary

Release promotion (`docs/ai/release-config.yaml`, `promote: on`) refuses with `promotion-pin-off-source` when the workspace promotion merge keeps a submodule pin that a hotfix on the target branch introduced. That pin is already on the submodule's target branch, so it needs no submodule push. The run should verify the pin against the submodule target and carry on.

## Type

- bug

## Impact

- Who: a project that promotes releases from a release branch (for example develop) to a target branch (for example main), has direct submodules, and lands a hotfix on the target that bumps a submodule pin.
- Severity/priority: P2 (follow-up `fu-promo-target-side-pin`, raised by the code review of the promotion ride and confirmed by the Codex reviewer on PR #644). The refusal happens before any push, so nothing is corrupted. The workspace target never advances until the operator merges the target back into the release branch.

## Current Behavior

Rule in force: `.aai/scripts/lib/release-promotion.mjs` `promoteRelease()` line 213 refuses every pin that is not an ancestor of the submodule's remote source branch:

```js
if (!has(cwd, link.pin) || !ancestor(cwd, link.pin, heads[source])) throw promotionError('promotion-pin-off-source', ...)
```

The pins come from `gitlinks(root, ws.next)`, the tree of the workspace promotion merge. When the target side changed a pin and the release side left it alone, the merge keeps the target-side pin. That pin is reachable from the submodule target but not from the submodule source, so the run refuses.

The spec already names this edge case: `docs/specs/SPEC-0353-spec-release-promote-target.md` line 210, "A submodule's pin changed only on the target side of a workspace merge: verify that pin, do not promote it from source."

## Expected Behavior

- Before it requires source ancestry, the run checks whether the pin is already contained in the observed submodule target head.
- A pin on the submodule target is verify-only: no submodule push, no refusal, reported `up-to-date`. The step-3 check before the workspace push still verifies it.
- A pin reachable from neither the submodule source nor the submodule target still refuses `promotion-pin-off-source` before any push.
- Leases, push order and resume behaviour stay as they are.

## Steps to Reproduce

1. Workspace with submodule `vendor/module`; the submodule remote has `main` (release base) and `master` (promotion target), and the workspace pins a commit on submodule `main`.
2. On the submodule remote, add a commit X that is only on `master`. On the workspace `master`, commit a hotfix that bumps the pin to X.
3. Release v9 from workspace `main` (pin unchanged) with `promote: on`, `promote_target: master`, and run `--confirm`.
4. Actual: `REFUSED: promotion-pin-off-source — Submodule vendor/module pins X, which is not on its main branch`. Workspace `master` is unchanged.

## Verification

- A new test in `tests/skills/lib/aai-release.test.mjs` builds that fixture with local bare repositories. It fails on the current tree with `promotion-pin-off-source`. After the fix it passes: exit 0, workspace `master` contains the release merge, submodule `master` is not pushed, and the output reports the submodule `up-to-date`.
- The existing TEST-6454 case (a pin on neither branch refuses `promotion-pin-off-source` with nothing pushed) stays green.
- `node --test tests/skills/lib/aai-release.test.mjs` and the release suites stay green.

## Constraints / Risks

- Node only: release promotion has no bash or PowerShell twin (`.aai/scripts/lib/release-promotion.mjs` is called from `release-finish.mjs` and `aai-release.mjs`).
- The order of the checks matters: target containment first, then source ancestry. A pin on the source is still promoted as before.
- No secrets referenced.

## Notes

- Source: `docs/ai/decisions.jsonl` follow-up `fu-promo-target-side-pin`, review `docs/ai/reviews/review-20261209T153100Z.md`, Codex comment on PR #644 at `release-promotion.mjs` line 213.
- Out of scope (left open): `fu-promo-preview-skipped-vs-unknown`, `fu-promo-untested-paths`, `fu-promo-spec-d7-and-causes`. They touch other branches of the code (dry-run preview, other refusal paths, spec text) and are not needed for this fix.
- Human intake time: null (autopilot default).
