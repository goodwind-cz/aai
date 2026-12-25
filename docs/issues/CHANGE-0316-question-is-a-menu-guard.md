---
id: question-is-a-menu-guard
type: change
number: 316
status: done
links:
  spec: null
  pr:
    - 787
  commits: []
---

# CHANGE DRAFT: a question to the user is a menu, and a guard keeps it so

## Summary

- The operator contract says "A question is a menu" with a recommended default. It is prose, so an agent can drift away from it, and one did.

## Current Behaviour (evidence, origin/main at 3576660f, 2026-12-24)

- The rule is in `.aai/AGENTS.md` (Operator contract, rule 2) and `.aai/ROLE_COMMON.md` (OPERATOR INTERACTION). The latter allows numbered text only when the harness has no menu tool.
- On 2026-12-23 one menu was interrupted. The agent then asked every later question as a numbered list in text, although the menu tool was available, until the owner asked why.
- Neither text says what a dismissed or interrupted menu means.
- No check looks at the final message. `.aai/templates/hooks/settings-hooks.json` already registers a `Stop` hook (`stop-nudge`), and `.aai/scripts/codex-hook.mjs` handles the Codex `Stop` event. The Claude Code overlay is opt-in.

## Desired Behaviour

- Whenever the user must choose, the agent shows a menu with the recommended option first. If it writes the options into text instead, a guard sends it back once.

## Acceptance Criteria

- AC-001: The rule states that a dismissed or interrupted menu postpones that one question only, and that options in text are allowed only when the harness has no menu tool.
- AC-002: The Stop guard returns the turn with a clear instruction when the final message asks the user to choose from numbered options in text and a menu tool is available.
- AC-003: The guard returns one answer at most once and never blocks a second time. If it cannot read the message, it lets the turn end and says so in its own output.
- AC-004: These do not trigger it: numbered steps, reports and tables without a request to choose; quoted text and code blocks; subagent turns; non-interactive runs; harnesses without a menu tool.
- AC-005: The guard is measured on recorded or hand-made samples in Czech and English, including the messages of 2026-12-23 and 2026-12-24 with private content removed. The spec states its misses and false hits.
- AC-006: It works on Claude Code and Codex where their Stop hooks are installed. The product doc says where it is not active.
- AC-007: A full sweep passes.

## Verification

- Fixture transcripts, RED without the guard; one full sweep.

## Notes

- Planning decides whether the existing `stop-nudge` gate carries the check. Hook files and settings may be protected surfaces; follow their ceremony level.

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (menu answer "Pravidlo i hlídání")

### Will do
- Complete the rule in the AAI canon.
- Add a guard that returns an answer ending in a choice from numbered options in text.

### Won't do
- Block an answer more than once.
- Judge the content or quality of the options.
- Turn the opt-in hooks on in projects that have not enabled them.

### Behaviour changes
- An agent that asks in text is sent back once to ask with a menu. The guard can sometimes do so needlessly.
