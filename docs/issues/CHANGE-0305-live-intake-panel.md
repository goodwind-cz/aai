---
id: live-intake-panel
type: change
capability: live-agent-dashboard-served-locally
user_visible: true
number: 305
status: done
links:
  pr:
    - 709
  commits:
    - b5c6e91786de7b68515427a02754673fadeeb8d8
---

# The dashboard shows intakes that wait on you

## Summary

- The "Waits on you" area of the aai-live dashboard lists three kinds of intake items, each linked to its pull request or document: stranded intakes, intake pull requests still waiting to merge, and intakes waiting for scope confirmation. Display only.

## Motivation / Business Value

- Owner, 2026-12-13: since SPEC-0377 every intake is meant to land on main at once, and since SPEC-0378 every intake waits for a confirmed scope. Both leave work that waits on the owner (an intake PR that could not auto-merge, an intake stranded on a branch or a pending marker, a draft whose scope is still `pending`), but none of it is visible on the dashboard the owner watches. Today the owner has to run `intake-stranded.mjs` or open GitHub to find it.

## Scope

- In scope: points 1 to 4 of the confirmed scope below, exactly.
- Out of scope: the Won't do list below.

## Affected Area

- aai-live server: `.aai/scripts/aai-live-serve.mjs` (the `/data.json` payload and the classic page's "Waits on you" section) and a new read-only reader module under `.aai/scripts/lib/`.
- The launchers `.aai/scripts/aai-live.{mjs,sh,ps1}` and `generate-live-status.mjs` are not changed: the waits-on-you section lives only in the served page.
- Product doc `docs/product/live-agent-dashboard-served-locally.md`, `docs/USER_GUIDE.md`, `.aai/SKILL_LIVE.prompt.md` (one sentence on the new items), `CHANGELOG.md`.

## Rules found (PROJECT RULES FIRST)

- Stranded intakes are defined by `scanStranded` in `.aai/scripts/lib/stranded-intakes.mjs` (SPEC-0377 D7): remote branches, open or closed-unmerged pull requests and pending markers under `<git common dir>/aai/intake-pending/`. Reused as is.
- Intake submission branches are `codex/intake/<slug>` (`docs/product/intake-documentation-pr.md`, Interfaces). An open PR on such a branch is an intake PR still waiting to merge.
- SPEC-0378 makes scope confirmation observable: every intake template carries `## Confirmed Scope` with the line `Confirmed by: pending` until the user confirms (`.aai/templates/CHANGE_TEMPLATE.md` lines 43-44; `docs/product/intake-confirmed-scope.md`, Data model). A local intake document whose Confirmed Scope section still reads `Confirmed by: pending` is an intake waiting for scope confirmation. No new marker is needed.
- aai-live refresh pattern: the live-status scan is cached for `--live-status-interval` seconds (default 30) and `--no-live-status` turns it off (`.aai/scripts/aai-live-serve.mjs` `readLive`). The page itself polls every 5 s.

## Desired Behavior (To-Be)

- The "Waits on you" section shows, under the existing parked-decision card, up to three groups: stranded intakes, intake pull requests waiting to merge, intakes waiting for scope confirmation. Each item names the intake and links to its pull request (host URL) or to its document.
- A pull request links to its host URL. A document that exists only locally or on a fetched branch links to a read-only page of the dashboard that shows its text; only documents currently listed in the section can be opened that way.
- The intake pull request list comes from `gh pr list`, read in the background at most once per live-status interval, never on every page poll, and never blocking `/data.json`.
- Without `gh`, or on an authentication, network or timeout failure, the pull-request items are not shown and the section shows a visible note naming the reason. Local items (branches, markers, drafts) are still shown.

## Acceptance Criteria

- AC-001: A stranded intake reported by `scanStranded` appears in the dashboard's waits-on-you data and page with a link.
- AC-002: An open pull request on a `codex/intake/*` branch appears as an intake PR waiting to merge, linked to its URL; other open pull requests do not.
- AC-003: A local intake document whose Confirmed Scope section reads `Confirmed by: pending` appears as waiting for scope confirmation, linked to the document; a confirmed one and a document without the section do not.
- AC-004: With `gh` missing, failing authentication or timing out, no pull-request item is shown, the page shows a visible note with the reason, and `/data.json` still answers.
- AC-005: `gh pr list` runs at most once per interval however often the page polls, and not at all with `--no-live-status`.
- AC-006: The dashboard offers no merge, confirm, submit or acknowledge control for these items.

## Verification

- A new test suite with a stubbed `gh` and fixture git remotes (never real GitHub) covers AC-001 to AC-006; the existing aai-live suites keep passing.

## Constraints / Risks

- `gh pr list` with the `files` field is a GraphQL call; at the 30 s default that is two calls per minute while a page is open, none when no page polls.
- Existing aai-live test suites must not reach real GitHub: the ones that run with the live-status scan on get the read turned off.
- No secret referenced.

## Confirmed Scope
Confirmed by: owner, 2026-12-13

### Will do
1. In the dashboard's "waits on you" area, add three kinds of items, each with a link to the PR or doc:
   a. stranded intakes, reusing `lib/stranded-intakes.mjs`, not reimplementing it;
   b. intake PRs that are still waiting to merge (open `codex/intake/*` PRs);
   c. intakes that are waiting for scope confirmation, using what SPEC-0378 makes observable (a local intake document whose Confirmed Scope block reads `Confirmed by: pending`).
2. Reading intake PRs uses `gh`. Without `gh`, or with auth or network failure, those items are not shown and the dashboard says so in a visible note. It never fails silently and never blocks the page.
3. The disclosed behaviour changes below.
4. Product doc for aai-live, user docs, and a CHANGELOG `## [unreleased] — <title>` heading.

### Won't do
- Any control from the dashboard: no merge, confirm, submit or acknowledge buttons for these items.
- Any change to other dashboard sections.
- Any change to the intake scripts' behaviour.

### Behaviour changes
- The dashboard calls `gh pr list` (cached/throttled, following the existing aai-live refresh pattern; no extra network per page refresh beyond what the existing pattern does).
- One new test suite, plus a one-minute bump of the skills-selected-sharded timeout-minutes in `.github/workflows/skill-suite.yml` if TEST-4039 requires it.
- The governance pins it moves.

## Notes

- Scope confirmed by the owner in the ride brief on 2026-12-13 (`/aai-ship`, display only).
- Implementation mode: Planning decides.
- Assumption: the scope-confirmation scan reads the intake directories of the checkout the dashboard serves (its working tree), which is where a draft waiting for confirmation lives; other worktrees are not scanned.
- Implementation note for Will do 1: the doc link is a read-only `GET` route of the loopback server (Host checked as for `/answer`, plain text, listed documents only). It records, changes or submits nothing.
- Assumption: an intake listed as an intake PR waiting to merge is not listed a second time as stranded.
