---
id: spec-live-windows-stop-ends-agents
type: spec
number: 422
status: done
mutation_gate: v1
frozen_sha256: 5e087185223c9c2a59c032e227c784c7092de3072de212eb99e8efeba53078f4
ceremony_level: 2
user_visible: true
product_doc: docs/product/live-agent-dashboard-served-locally.md
links:
  requirement: live-windows-stop-ends-agents
  rfc: null
  pr:
    - 821
  commits: []
---

# AAI Live takes a stop request, so a stop on Windows ends its agents

SPEC-FROZEN: true

## Links
- Requirement: live-windows-stop-ends-agents (docs/issues)
- Extends D4 of `spec-live-reliability` (SPEC-0418): one more trigger for the same shutdown path.
- Technology contract: docs/TECHNOLOGY.md

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-29

### Will do
- `/aai-live stop` first asks the server to stop its own agents and then itself, on the existing path used for signals. Force-ending the process stays as the fallback when the server does not answer or does not exit in a bounded time. The request can be sent only from this computer and a web page must not be able to forge it.

### Won't do
- Remote shutdown.
- A Stop button on the page.

### Behaviour changes
- Agents started from AAI Live on Windows end together with the server.

## Design

- D1 The request is a file, `docs/ai/live/stop-<pid>` in the checkout of the server. The server looks for its own file every 500 ms, accepts by removing it, and then runs the shutdown that the signals run. The file is empty: its content is never read.
- D2 Why no HTTP request. The loopback port is open to every local user, and a token served with the page is readable by whatever reads the page. A secret in a file would need read protection, which a checkout on Windows does not promise. A file as the request itself needs only write protection, and whoever can write into the checkout can already change the script the server runs. No route is added and no request guard changes.
- D3 `aai-live-serve.mjs --stop <pid>` writes the request. It waits up to 30 s for the server to take it, because the live-status scan can block the server for 20 s, and then up to 15 s for the exit, because the shutdown gives agents 8 s. Exit 0 means the process took the request and is gone. Everything else is exit 1 with one line, and a wrong value is exit 2. It removes its file and never ends a process. A request that another caller left waiting serves both: it is neither replaced nor removed.
- D4 Force stays with the stop procedure in `.aai/PLAYBOOK.md`, because only there the listener, its user, script and checkout are checked again right before it. On Windows the procedure sends the request after that check and uses `Stop-Process` only after a non-zero exit and one more look at the listener. A server of an older version never takes the request and so ends up there. macOS and Linux keep SIGTERM.
- D5 A request left behind for an earlier process with the same pid is removed when a server starts.

## Implementation strategy
- Strategy: tdd
- Rationale: the change ends processes; each outcome needs an observed failure first.

## Isolation and review
- Worktree recommendation: required
- Worktree rationale: another ride runs in parallel, and the main checkout holds the owner's running servers.
- User decision: worktree
- Base ref: origin/main
- Worktree branch/path: fix/live-windows-stop-ends-agents in a linked worktree
- Inline review scope: branch diff against origin/main

## Acceptance Criteria Mapping
- Maps to: Will do 1
  - Spec-AC-01: `bash tests/skills/test-aai-live-serve.sh test_9860_stop_request_ends_agents`, exit 0; the same node test in the CI step "Project control dashboard under native Windows".
  - Spec-AC-02: `test_9861_unanswered_stop_request` and `test_9864_shared_stop_request` of the same suite, exit 0.
  - Spec-AC-03: `test_9862_no_http_stop` of the same suite, exit 0.
  - Spec-AC-04: `test_9863_stop_procedure` of the same suite, exit 0.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a stop is requested for a running server the system SHALL end the agents it started with their child processes, SHALL exit 0, and SHALL leave other processes and other servers of the checkout alone. | done | docs/ai/tdd/spec-live-windows-stop-ends-agents/TEST-001-green.log | — | also on native Windows in CI |
| Spec-AC-02 | WHEN the process does not take the request, takes it and does not exit, or does not exist, the request SHALL end with exit 1 within 45 s, SHALL leave no file of its own, SHALL keep a request another caller left waiting, and SHALL end no process. | done | docs/ai/tdd/spec-live-windows-stop-ends-agents/TEST-002-green.log | — | — |
| Spec-AC-03 | The system SHALL not stop on an HTTP request, and WHEN a server starts it SHALL discard a request left for an earlier process with its pid. | done | docs/ai/tdd/spec-live-windows-stop-ends-agents/TEST-003-green.log | — | — |
| Spec-AC-04 | The Windows stop procedure SHALL check the process, send the request, check the listener again after any non-zero exit, and only then use force. | done | docs/ai/tdd/spec-live-windows-stop-ends-agents/TEST-004-green.log | — | procedure text |

## Implementation plan
- `.aai/scripts/aai-live-serve.mjs` (D1 to D3, D5), `.aai/PLAYBOOK.md` (D4).
- `tests/skills/live-project-control.test.mjs`, `tests/skills/test-aai-live-serve.sh`.
- `docs/product/live-agent-dashboard-served-locally.md`, `CHANGELOG.md`.

Seams: the request file is written by one process and taken by another; TEST-001 and TEST-002 run both as real processes. The procedure is text an agent follows; only its order is tested.

Registry items closed by this scope:

- fu-live-windows-stop-leaves-agents

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-live-serve.sh | `test_9860_stop_request_ends_agents`: two real servers of one checkout, one with an agent that ignores SIGTERM and has a child; a request for that one ends all three processes, a process of the test and the other server live | aai-live-serve.mjs `sed:s/if \(takeStopRequest\(\)\) void stop\(\)/if (takeStopRequest()) process.exit(0)/` | green |
| TEST-002 | Spec-AC-02 | integration | tests/skills/test-aai-live-serve.sh | `test_9861_unanswered_stop_request`: a process that never looks for the request, one that takes it and hangs, one that has ended, and invalid pids | aai-live-serve.mjs `sed:s/if \(!taken\(\)\) return fail/if (false) return fail/` | green |
| TEST-003 | Spec-AC-03 | integration | tests/skills/test-aai-live-serve.sh | `test_9862_no_http_stop`: a real server that starts with a request under its own pid; POST and GET with the page token on likely routes; it still answers | aai-live-serve.mjs `sed:s/  takeStopRequest\(\); .*//` | green |
| TEST-004 | Spec-AC-04 | unit | tests/skills/test-aai-live-serve.sh | `test_9863_stop_procedure`: the order of the steps in the playbook, and the product doc no longer says that a stop on Windows leaves the agents | PLAYBOOK.md `sed:s/--stop <pid>/--port <port>/` | green |
| TEST-005 | Spec-AC-02 | integration | tests/skills/test-aai-live-serve.sh | `test_9864_shared_stop_request`: a request of another caller waits for a process that never takes it; a second request keeps it while waiting and after it failed | aai-live-serve.mjs `sed:s/if \(mine\) try/try/` | green |

Residual risks:

- `Get-NetTCPConnection`, `GetOwner` and `Stop-Process` in the procedure are run by an agent and by no test.
- After a stop by force the agents still run; the procedure says so.
- A server whose checkout cannot be written gets no request and is ended by force.
- A checkout on a network share can be written from another computer that has access to it. That computer can also change the script.

## Verification
- The suite above, one full sweep, CI with the Windows jobs. RED and GREEN logs under `docs/ai/tdd/spec-live-windows-stop-ends-agents/`.

## Evidence contract
Each validation, TDD and review artifact records ref_id, the Spec-AC and TEST ids, the command, the exit code, the evidence path and the commit.
