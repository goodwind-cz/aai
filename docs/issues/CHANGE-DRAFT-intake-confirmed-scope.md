---
id: intake-confirmed-scope
type: change
capability: intake-confirmed-scope
user_visible: true
number: null
status: draft
links:
  pr: []
  commits: []
---

# Every intake ends with a scope the user confirms, and delivery is held to it

## Summary

- Every intake ends with a plain-language scope block of three lists (Will do, Won't do, Behaviour changes). The user confirms it before the intake is final and before any ride starts. The confirmed scope is stored in the intake doc and carried into the spec. Validation and code review compare the delivery against it, and anything delivered beyond it without being announced blocks the PR. A ride that finds mid-work it needs something extra stops and asks the user.

## Motivation / Business Value

- Owner, 2026-12-13: agents repeatedly did more work than was asked, without announcing it. Extra unrequested work costs review time, widens the risk of a change and hides behaviour changes inside an approved PR.
- Today nothing in the intake asks the user to confirm a scope, `/aai-ship` autopilot explicitly asks no intake questions (SKILL_SHIP AUTOPILOT DEFAULTS 1 and 3), and Validation and Code Review check the delivery against the spec's ACs, not against what the user agreed to.

## Scope

- In scope: points 1 to 5 of the confirmed scope below, exactly.
- Out of scope: the Won't do list below.

## Confirmed Scope

Confirmed by: owner, 2026-12-13 (the need was stated with this exact scope and approved as written).

### Will do

1. Every intake type (all `.aai/INTAKE_*.prompt.md`, routed by `.aai/SKILL_INTAKE.prompt.md`) ends with a scope block of three lists, shown to the user in plain language in the user's language: Will do (every deliverable), Won't do (explicit exclusions), Behaviour changes (new files or surfaces, changed defaults, CI or workflow changes, effects on other parts).
2. The intake is not finalized and no ride starts until the user confirms that scope. The confirmed scope is stored in the intake doc and carried into the spec.
3. Validation and code review compare what was delivered against the confirmed scope. Anything delivered beyond it and not announced is a finding that blocks the PR.
4. A ride that discovers mid-work that something extra is needed stops and asks the user (HITL); it never adds it on its own.
5. Canon updates for 1 to 4: `SKILL_INTAKE`, the intake templates, the relevant validation and review prompt wording (and the other canon prompts whose current text contradicts 1 to 4), the user docs, a `## [unreleased] — <title>` CHANGELOG heading, and the governance entries those prompt edits require (prompt diet ledger entry, TEST-012 bump, PROFILES classification for any new `.aai` file), with tests that pin the new wording.

### Won't do

- Rewrite or backfill any existing intake or spec. Docs without the block keep passing (grandfathered).
- Change who merges.
- Add a deterministic script gate (for example a docs-audit check for the block); that is recorded as a follow-up, not built here.
- Any other refactor noticed along the way; each is recorded as a follow-up.

### Behaviour changes

- `/aai-intake` and `/aai-ship` ask one confirmation question at the end of every intake (today `/aai-ship` intake asks none). An unconfirmed intake stays a draft and no ride starts from it.
- New intake docs and new specs carry a Confirmed Scope section.
- Validation and Code Review gain one more blocking check: unannounced delivery beyond the confirmed scope.
- Implementation and remediation roles park on a HITL question instead of adding unplanned scope.
- No script, CI workflow or default configuration changes, except the one below.
- Added 2026-12-13, owner (resolves HITL-1; the only addition): `.github/workflows/skill-suite.yml` job `skills-selected-sharded` `timeout-minutes` 31 -> 32, because the new suite's fallback scheduling weight (512 s) lifts the worst modelled shard to 1574 s and TEST-4039 needs shard + 300 s within the bound.

## Affected Area

- `.aai/SKILL_INTAKE.prompt.md`, `.aai/INTAKE_COMMON.md`, `.aai/INTAKE_*.prompt.md` (eight types), `.aai/templates/*_TEMPLATE.md` used by intake and Planning's spec template, `.aai/SKILL_SHIP.prompt.md`, `.aai/PLANNING.prompt.md`, `.aai/IMPLEMENTATION.prompt.md`, `.aai/VALIDATION.prompt.md`, `.aai/SKILL_CODE_REVIEW.prompt.md`, user docs (`docs/USER_GUIDE.md`, README where intake is described), `CHANGELOG.md`, `tests/skills/`.

## Desired Behavior (To-Be)

- At the end of any intake the agent shows the three lists in plain language and asks the user to confirm or change them. Only after an explicit confirmation is the Confirmed Scope section written as confirmed, and only then does Planning or a ride start.
- Planning copies the confirmed scope into the spec.
- Validation and Code Review list every delivered item that maps to no Will do entry and was not announced in Behaviour changes as a blocking finding.
- A role that finds an unplanned necessity parks on a HITL scope question.

## Acceptance Criteria

- AC-001: SKILL_INTAKE and every INTAKE_*.prompt.md (via INTAKE_COMMON) require the three-list scope block, shown in plain language, as the end of the intake.
- AC-002: The intake is final, and SKILL_SHIP / the loop start a ride, only after explicit user confirmation, recorded in the intake doc; Planning carries it into the spec; a doc without the block (pre-existing) is grandfathered.
- AC-003: VALIDATION and SKILL_CODE_REVIEW compare delivery against the confirmed scope and make unannounced extra delivery a blocking finding.
- AC-004: Implementation (and remediation) wording makes a mid-ride extra need a HITL stop, never a silent addition.
- AC-005: Templates, user docs and a CHANGELOG `## [unreleased] — <title>` heading describe the rule; prompt-corpus governance (diet ledger, TEST-012, PROFILES, ORCHESTRATION <= 40 lines) passes.

## Verification

- Command(s) and expected results:
  - The pin suite for this change plus `aai-prompt-diet`, `aai-hygiene-pack`, `aai-layer-profiles` pass via `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill <name>`.
  - One full sweep before the PR passes.

## Constraints / Risks

- A parallel ride (branch `change/intake-lands-on-main`) edits `intake-doc-submit.mjs` and the intake prompts. Edits to those prompts here stay minimal and additive to ease the later merge; `intake-doc-submit.mjs` is not touched.
- Many suites grep-pin literal lines in the touched prompts; never split a pinned literal.
- Secrets preflight: not applicable (no secret referenced).

## Notes

- Source: owner need of 2026-12-13, approved with an exact scope.
- Project rule (context): `.aai/AGENTS.md` operator contract rule 5 prefers a guard to a note for a lesson that must hold downstream. The owner scoped this change to canon wording; a deterministic guard is a follow-up.
- Human intake time: null (autopilot default).
