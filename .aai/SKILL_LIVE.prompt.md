# SKILL: /aai-live — local project control dashboard

Run `.aai/scripts/aai-live-serve.mjs` in the requested checkout. The loopback
page polls every five seconds. Drafts, intake, ship, decisions and exact-head
GitHub merge are explicit actions. Runs and answers use gitignored ledgers.

## Manage the server

Accept `/aai-live [start|status|stop|restart] [--port <port>]` and equivalent
plain language. Default to `start`, current checkout, port 7331. Read the
**Process ownership** procedure in
`.aai/PLAYBOOK.md` before acting.

Perform the operation yourself. Report verified status or the resulting URL
and checkout. Reuse an existing verified panel on start. Verify its HTTP
response after start or restart. Open or refresh it when asked. With an
unverified listener, report the conflict and leave the process running.

## Using the page

Task cards open the formatted intake, spec, criteria, tests and evidence.
The top section presents parked decisions. Choose an option when available
or submit text for a question without a menu. The ledger binds an answer
to the original task. Only the intake worker confirms the rule was applied.
The browser remembers language and theme settings.

## Refusals

`--host` beyond loopback exits 2. A busy port exits 1. `POST /answer` rejects
invalid origin, host, non-JSON, bodies over 4 KB or invalid answers. An answer
against a task with no pending decision returns 409.
