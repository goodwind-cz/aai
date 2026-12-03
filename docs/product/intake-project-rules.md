---
id: intake-project-rules
type: product
capability: intake-project-rules
status: current
delivered_by:
  - intake-project-rules
spec: docs/specs/SPEC-0335-spec-intake-project-rules.md
updated: 2026-12-03
---

# Intake decisions from project rules

## What it does

Start an AAI intake with the goal or problem. AAI checks your request against
the rules for the affected component. It uses applicable project instructions
and current requirements, specs or decisions, and checks focused code and
tests when the rule is unclear. One current source is enough. The intake
records the rule and its source.

If an important decision is still missing or applicable sources disagree,
AAI presents a single menu in your language. The first option is recommended
and includes a reason. The alternatives explain the effect of each choice.
AAI records reasonable assumptions for details that are safe to revisit.
Intake time and implementation-mode prompts are available on request.

## How to use it

For these two decisions, use the numbered options in the originating chat
or the same options in the local panel, when available. They share the
recommendation. Once the first answer is accepted, the existing draft and
Planning handoff use it. After an interrupted worker resumes, it reuses
the answer.

For a quick check, give AAI a CSV import request in a test project that
already requires rejecting the whole batch when a row is invalid. The intake
should cite that rule and continue. Repeat with a fresh intake in a project
without that rule. AAI should offer one menu with atomic import and partial
import, with an explanation of what each does for invalid rows.

## Data model

The intake records current rules, assumptions, and accepted choices. CSV and
form intake reuse the existing decision record and draft specification.

## Interfaces and contracts

Chat and the local panel receive the same option IDs, labels, effects, and
recommendation. An explicit choice in the request can proceed to Planning
through the ordinary intake. A choice accepted in the existing decision
flow remains bound to its original intake and session.
