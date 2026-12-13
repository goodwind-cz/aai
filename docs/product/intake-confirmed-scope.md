---
id: intake-confirmed-scope
type: product
capability: intake-confirmed-scope
status: current
delivered_by:
  - intake-confirmed-scope
spec: docs/specs/SPEC-0378-spec-intake-confirmed-scope.md
updated: 2026-12-13
---

# Every intake ends with a scope you confirm, and delivery is held to it

## What it does

Every intake now ends by showing you, in plain language and in your language, three lists: what the work will do, what it will not do, and what will behave differently (new files or surfaces, changed defaults, CI or workflow changes, effects on other parts). The intake is not final, is not submitted and starts no ride until you confirm that scope. The confirmed scope is saved in the intake document and copied into the spec. Validation and Code Review compare what was delivered with it, and anything delivered beyond it without being announced blocks the pull request. A ride that finds it needs something extra stops and asks you instead of adding it.

## How to use it

Run `/aai-intake "<your need>"` or `/aai-ship "<your need>"` as before. At the end of the intake the agent shows the three lists and asks one question: confirm them, or change them. Reply with your confirmation, or with the changes; the agent asks again after any change. `/aai-ship` asks this question even in autopilot mode, before the ride starts; the merge stays the ride's one later checkpoint. `/aai-ship unattended=true --intake <path>` refuses an intake whose scope is not yet confirmed.

If a ride later needs a deliverable outside the confirmed scope, it pauses with a scope question (options: add it, or skip it). Answer it like any other paused question.

## Data model

- Intake documents (all types) and specs gain a `## Confirmed Scope` section with a `Confirmed by:` line and three sub-lists: `### Will do`, `### Won't do`, `### Behaviour changes`.
- `Confirmed by: pending` marks an intake still waiting for your confirmation; `Confirmed by: <who>, <YYYY-MM-DD>` marks a confirmed one.
- Documents written before this change have no such section and keep working unchanged (grandfathered).

## Interfaces and contracts

- Intake templates under `.aai/templates/` (change, issue, requirement, RFC, research, release, tech debt) and the spec template carry the new section.
- Validation reports carry a confirmed-scope mapping step; code review reports carry a `confirmed-scope` row. An unannounced extra is a blocking finding.
- A mid-ride extra parks the ride with the existing `[HITL-1]` scope question; unattended rides never auto-answer it.
- No script, command-line flag or exit code changed.

## Limits and non-goals

- The rule is carried by the agent instructions; no script checks the section yet (tracked as a follow-up).
- Existing intakes and specs are not rewritten.
- Who merges a pull request is unchanged.

## Links

- Request: docs/issues/CHANGE-0304-intake-confirmed-scope.md
- Spec: docs/specs/SPEC-0378-spec-intake-confirmed-scope.md
- Validation evidence: docs/ai/reports/VALIDATION-20261213T144405Z-intake-confirmed-scope.md
