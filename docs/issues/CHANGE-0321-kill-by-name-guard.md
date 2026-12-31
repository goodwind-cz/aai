---
id: kill-by-name-guard
type: change
number: 321
status: done
user_visible: true
capability: kill-by-name-guard
links:
  pr:
    - 836
  commits: []
---

# Agents in Claude Code cannot run pkill or killall

## Summary
- An optional check in Claude Code blocks `pkill` and `killall` for the agent and its sub-agents and tells them to end only an exact PID they started themselves.

## Motivation / Business Value
- On 2026-12-30 a sub-agent ran `pkill -f "<suite>" -u 501`. The macOS `pkill` read the options after the pattern as further patterns. It ended helper processes of the owner's applications and tests of another ride.
- Today only a sentence in a brief forbids the two commands.

## Scope
- In scope: the lists in Confirmed Scope.
- Out of scope: the Won't do list.

## Affected Area
- The optional AAI checks for Claude Code: `.aai/scripts/hook-gate.mjs`, `.aai/scripts/claude-hook-gate.sh`, `.aai/templates/hooks/settings-hooks.json`.

## Desired Behavior (To-Be)
- Where the check is on, `pkill` and `killall` do not start, and the agent reads why and what to do instead. `kill <pid>` still passes.

## Acceptance Criteria
- AC-001: the two commands are blocked in the ordinary forms, for the agent and a sub-agent.
- AC-002: a mere mention of them passes.
- AC-003: the reason names the allowed way.
- AC-004: `aai-bootstrap.sh --with-claude-hooks` installs the check, also in a project that already has the older ones.

## Verification
- `bash tests/skills/test-framework.sh --skill aai-hook-gate --skill aai-hooks-overlay`
- One live headless Claude Code session in a throwaway folder with stub commands.

## Constraints / Risks
- Current rule (context): `.aai/scripts/hook-gate.mjs`, header: gates allow on an internal error and refuse a command above a size limit that could concern them. The new check does the same.
- Risk: a check that blocks a mere mention would get in the way of ordinary work.
- No secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-30

### Will do
- In Claude Code, `pkill` and `killall` are blocked for agents and sub-agents, with a reason that tells them to end only an exact PID they started themselves. It is part of the optional AAI checks for Claude Code (`aai-bootstrap.sh --with-claude-hooks`).

### Won't do
- Codex and other tools.
- Commands hidden inside scripts.
- Switching it on in other projects.

### Behaviour changes
- Where the check is on, `pkill` and `killall` never pass, not even for the agent's own processes. `kill <pid>` still passes.

## Notes
- The check is not switched on in the main checkout by this change.
