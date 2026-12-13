---
id: intake-followups
type: issue
number: 157
status: done
links:
  pr:
    - 713
  commits:
    - a941be169ff8349f72cc4860571be17b9742b1ab
---

# Intake follow-ups: the live submit outlasts the merge wait, the idle copy hides beside intakes, and stale wording and links

## Summary

- Five small fixes left behind by SPEC-0377 to SPEC-0380 (intake lands on main, confirmed scope, intake merge fallback, the live intake panel).

## Type

- bug

## Impact

- Who/what is affected: owners who submit an intake from the aai-live dashboard, and readers of `.aai/AGENTS.md`, `docs/product/consumer-config.md` and the aai-live product doc.
- Severity/priority: P3. No data loss; the live submit can be killed while `intake-doc-submit.mjs` is still legitimately waiting for checks, and the dashboard can say "Nothing waits on you." above items that do wait.

## Current Behavior

- `lib/live-project-submit.mjs` kills `intake-doc-submit.mjs` after a fixed 10 minutes, while the helper may wait up to `intake.merge_wait_minutes` (default 30, at most 1440) for the PR's checks. On exit 4 the panel shows only the auto-merge refusal, never the reason the merge itself did not complete (`INTAKE MERGE unavailable: ...`), and a `--recover` retry records the PR as submitted with no hint that it still waits (fu-live-recover-hides-no-automerge; SPEC-0379 review NB-5).
- `.aai/AGENTS.md` says the intake PR "merges by host auto-merge", without the SPEC-0379 fallback or `intake.merge`.
- `docs/product/consumer-config.md` says only the routing override is configurable, which is out of date.
- SPEC-0380 and CHANGE-0305 carry empty `links.pr` and `links.commits` although PR #709 merged them.
- The aai-live product doc's list of skip reasons lacks "outside the checkout"; no test covers the "outside the checkout" and "unreadable" skip reasons.
- The dashboard shows "Nothing waits on you." even when intake items in the same area wait (fu-live-idle-copy-beside-intakes).

## Expected Behavior

- The live submit's timeout follows the configured merge wait plus a safety margin, read through the project-config reader; on exit 4 the panel shows why the merge did not complete.
- The wording and links above are current; the idle message shows only when nothing at all waits.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh` over the selected suites plus CORE; each new test is seen failing before its fix.
- `node .aai/scripts/docs-audit.mjs --strict` is clean after the close of PR #709.

## Constraints / Risks

- Tests stub `gh`; no test reaches GitHub, and no test touches the aai-live servers on 7331/7332.
- `.aai/AGENTS.md` sits near its 25000 B ceiling; the edit stays one sentence.
- No secret referenced.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant, 2026-12-13 (item 5 approved by owner)

### Will do
1. The aai-live intake submit timeout follows `intake.merge_wait_minutes` (default 30, max 1440) plus a safety margin, read through the existing project-config reader, so live never kills a submit that is still legitimately waiting. When the submit stops at exit 4, live shows the reason it stopped, including the "merge did not complete" reasons, not only the auto-merge refusal (fu-live-recover-hides-no-automerge, SPEC-0379 NB-5). Tests that fail before the fix.
2. `.aai/AGENTS.md`: the intake PR sentence matches SPEC-0379 (auto-merge, else wait for checks and merge; `intake.merge` wait/local), one sentence, with the prompt-diet ledger entry and TEST-012 pin. `docs/product/consumer-config.md`: the out-of-date "nothing else configurable" sentence is fixed.
3. SPEC-0380 and CHANGE-0305 get their PR #709 links through `close-work-item.mjs`; `docs-audit --strict` is clean.
4. The aai-live product doc lists the "outside the checkout" skip reason; test cases for the "outside the checkout" and "unreadable" skip reasons.
5. The dashboard shows "Nothing waits on you." only when nothing at all waits: no parked decision and no intake items. Wording otherwise unchanged. A test.

### Won't do
- Anything else: no other dashboard change, and no intake script behaviour beyond item 1's timeout and reason display. Anything else noticed becomes an unfixed follow-up.

### Behaviour changes
- The live submit waits longer: up to the configured cap plus the margin.
- The idle message is hidden while intake items wait.
- The CI timeout may go up by one minute if TEST-4039 requires it.

## Notes

- Follow-ups addressed: fu-live-recover-hides-no-automerge, fu-live-idle-copy-beside-intakes.
