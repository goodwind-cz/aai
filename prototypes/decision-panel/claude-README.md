# Claude Code terminal adapter

Run this prototype on macOS with a logged-in `claude` CLI, Node (tested with 22.23.1) and Python 3. It uses
Python’s standard-library `pty` module for one dedicated interactive terminal; no Python packages are installed. This prototype-specific helper is an explicit exception to the repository’s Node-only runtime contract. It keeps the client's
permission mode and settings. Workspace trust and any required command approval
must be completed normally before the decision menu. It does not inspect or
control other Claude sessions.

From the repository root:

```sh
node prototypes/decision-panel/claude-adapter.mjs \
  --workspace /private/tmp/decision-demo \
  --db /private/tmp/decision-demo/decisions.sqlite \
  --events /private/tmp/decision-demo/events.jsonl
```

The launcher prints its native Claude session ID and starts a loopback panel on
an ephemeral port. The same workspace scopes the broker, HTTP server and Claude
terminal. Answer `1` / `2`, either displayed Czech label, or `atomic` / `partial` in the terminal, or select an option at
the printed panel URL. A panel answer is automatically submitted as ordinary
text to the existing terminal after Claude's native `Stop` hook establishes it
has yielded the menu. Claude then reads the bound answer and calls `apply`.
The browser cannot choose a shell command or another conversation.

The event file records the native hook session ID, the assistant's final text,
and delivery events. Compare its `native_stop` records before and after the
choice with the launch session and broker status. The adapter does not treat
acceptance or its own terminal write as evidence of agent application.

To reopen this demo, use the same paths plus `--session UUID --resume`. A
replayed delivery is safe for the broker's sample effect, whose application is
idempotent. This is a local sample-effect guarantee, not a general guarantee
for arbitrary agent tool side effects. Keep the event file private, since it
contains the dedicated demo's assistant responses.

Run focused checks through the repository wrapper:

```sh
bash .aai/scripts/aai-run-tests.sh node --test prototypes/decision-panel/claude-adapter.test.mjs
```
