---
id: live-windows-stop-ends-agents
type: change
number: 318
status: done
user_visible: true
capability: live-agent-dashboard-served-locally
links:
  pr:
    - 821
  commits: []
---

# Stopping AAI Live on Windows ends its agents too

## Summary
- `/aai-live stop` first asks the server to end its agents and itself. Ending the process by force stays as the fallback.

## Motivation / Business Value
- On Windows a stop uses `Stop-Process`, which ends the server before it can end its agents. They keep working in a checkout and nobody sees them (fu-live-windows-stop-leaves-agents).

## Scope
- In scope: the stop request, the stop procedure for Windows, the user docs.
- Out of scope: remote shutdown, a Stop button on the page.

## Affected Area
- `.aai/scripts/aai-live-serve.mjs`, `.aai/PLAYBOOK.md` "Live dashboard process ownership", `docs/product/live-agent-dashboard-served-locally.md`.

## Desired Behavior (To-Be)
- The verified server gets a stop request, ends its agents on the path the signals already use, and exits.
- When it does not take the request or does not exit in a bounded time, the stop procedure ends the process by force after it checked the listener again.

## Acceptance Criteria
- AC-001: After a stop request the server, its agent and the agent's child processes are gone, and an unrelated process still runs. Holds on native Windows.
- AC-002: A process that does not take the request, or takes it and does not exit, is reported with a non-zero exit code in a bounded time and is not ended by the request itself.
- AC-003: No HTTP request stops the server.

## Verification
- `bash tests/skills/test-aai-live-serve.sh`, the native Windows step "Project control dashboard under native Windows" in CI, the full sweep.

## Constraints / Risks
- The request can be sent only from this computer and a web page must not be able to forge it. Other local users can reach the loopback port, so an origin check alone does not prove the caller.
- The check of user, script and checkout before any stop stays (`.aai/PLAYBOOK.md`, "Live dashboard process ownership").
- No existing request guard is weakened.
- Servers of older versions do not know the request; the fallback must work for them.
- The stop on macOS and Linux keeps using SIGTERM (SPEC-0418 D4).
- Secrets preflight: no secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-29

### Will do
- `/aai-live stop` first asks the server to stop its own agents and then itself, on the existing path used for signals. Force-ending the process stays as the fallback when the server does not answer or does not exit in a bounded time. The request can be sent only from this computer and a web page must not be able to forge it.

### Won't do
- Remote shutdown.
- A Stop button on the page.

### Behaviour changes
- Agents started from AAI Live on Windows end together with the server.

## Notes
- Follow-up addressed: fu-live-windows-stop-leaves-agents.
