---
id: intake-pr-body-no-notes
type: issue
number: 158
status: done
links:
  pr:
    - 715
  commits: []
---

# An intake PR that carries a regenerated USER_GUIDE fails the release-notes gate because its body has no no-notes line

## Summary

- `.aai/scripts/intake-doc-submit.mjs` writes `no-notes: intake document submission; no shipped behaviour change` into the intake commit message but not into the PR body. The CI release-notes gate (`.aai/scripts/release-notes-gate.mjs`, run from `.github/workflows/skill-suite.yml`) reads the PR body only.
- When an intake PR also carries a regenerated `docs/USER_GUIDE.md` (a user-facing doc in the gate's shipped list), the gate fails and the intake self-merge (SPEC-0379) refuses with exit 4. Observed on intake PR #711.
- `docs/USER_GUIDE.md` on main is out of date with `generate-userguide-rollup.mjs` since #709 (b5c6e917), so every intake regenerates it and drags a USER_GUIDE change into the intake PR, which then hits the first bug.

## Type

- bug

## Impact

- Who: every intake submitted while main's USER_GUIDE is stale (today: every intake). The intake PR stays open until a human edits its body or merges it.
- Severity/priority: P2. Intakes do not reach main on their own, which defeats SPEC-0379.

## Current Behavior

- The PR body the helper creates holds the `AAI intake: <id>` line, a description line and the attribution footer. `hasNoNotesReason(body)` is false, so the gate fails for a PR that touches `docs/USER_GUIDE.md`.
- `node .aai/scripts/generate-userguide-rollup.mjs` on a clean main checkout moves the "Local project control dashboard" entry (its product doc's `updated` changed in #709), so main is not byte-equal to its generator output.

## Expected Behavior

- The intake PR body carries the same `no-notes:` line as the commit, so the gate passes for an intake PR that carries generated docs.
- main's `docs/USER_GUIDE.md` equals its generator output.

## Steps to Reproduce (if applicable)

1) Submit any intake from current main with `intake-doc-submit.mjs`.
2) The PR includes `docs/USER_GUIDE.md`; the "release notes" CI check fails with "missing newly added nonempty unreleased notes or no-notes: reason".
3) The helper's merge wait ends in exit 4.

## Verification

- Command(s) and expected results:
  - `env -u AAI_ROLE node --test tests/skills/lib/intake-doc-pr.test.mjs` passes, including a new case that reads the PR body the stubbed `gh pr create` received and asserts `hasNoNotesReason(body)` and the same `no-notes:` line as the commit. The case fails before the fix.
  - `node .aai/scripts/generate-userguide-rollup.mjs` on the fix branch leaves `docs/USER_GUIDE.md` unchanged.

## Constraints / Risks

- Known risks or constraints:
  - The tests stub `gh`; no test calls a real Git host.
  - No new freshness check is added for USER_GUIDE in this scope; the missing check is recorded as follow-up `fu-userguide-freshness-gate`.
- Secrets preflight results (if any secret referenced): none referenced.

## Notes

- The helper has no PR-body update path; `--recover` is read-only. The create path is the only place the body is written.

## Confirmed Scope

### Will do

- Add the commit's `no-notes:` line to the intake PR body the helper creates.
- A regression test for it that stubs `gh` and fails before the fix.
- Regenerate `docs/USER_GUIDE.md` on main.
- Record follow-up `fu-userguide-freshness-gate` (P3) if no USER_GUIDE freshness check exists.
- Addition (2026-12-13, confirmed by the orchestrator under the owner's standing grant): make `release-dry-run.mjs` `clone()` fetch main's commit from the source before `update-ref`, so the CI release dry-run no longer fails with `nonexistent object` when a pull request's base is behind main (PR #711, run 49159354533), with a regression test that fails before the fix.

### Won't do

- Add a USER_GUIDE freshness check.
- Anything else; other findings become follow-ups.

### Behaviour changes

- Intake PR bodies gain the line `no-notes: intake document submission; no shipped behaviour change`.
- The release dry-run clone fetches one ref from the local source checkout (read-only); origin stays disabled and nothing is pushed.

Confirmed by: orchestrator under the owner's standing grant, 2026-12-13
