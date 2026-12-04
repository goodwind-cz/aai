---
id: live-agent-dashboard-served-locally
type: product
capability: live-agent-dashboard-served-locally
status: current
delivered_by:
  - live-agent-dashboard-served-locally
  - live-workflow-progress
  - local-control-skill-launcher
spec: docs/specs/SPEC-0339-spec-live-workflow-progress.md
updated: 2026-12-04
---

# Local project control dashboard

## What it does

The local board groups drafts, active work, decisions, pull requests and
completed work across the project's Git worktrees. Open a task card to read
its formatted intake or specification, inspect acceptance criteria and
planned tests, or see the validation and review evidence recorded for that
task. Counts summarize recorded criteria. An absent result remains unknown.

## How to use it

In Codex Desktop or Claude Code, ask the agent to run `/aai-live` and open
its local link. A second start reuses the panel for the same checkout.

- `/aai-live status` tells you which panel is running.
- `/aai-live stop` stops the panel for the selected checkout.
- `/aai-live restart` reloads the server from the current checkout after an
  update and keeps the same URL.

Use `--port <port>` to target a panel started on a different port. From a
terminal, you can still start a foreground panel from the project root.

```sh
node .aai/scripts/aai-live-serve.mjs
```

The page refreshes every five seconds. The header offers **EN / CS** and a
**Theme** selector with **System**, **Light**, and **Dark**. The first visit uses
the browser language and system appearance. The browser remembers selections for
that dashboard address. Project documents and agent messages keep their language.

Check **Čeká na tebe** for an action,
then use the state, checkout, or search filters to find tasks. **Nový draft**
creates an intake draft. Write the request in your language. An available
intake agent prepares the saved English draft in a read-only turn. Use
**Přiřadit** to assign an existing draft to an available agent, then select
**Spustit příjem** or **Spustit aai-ship**.
Settings lists detected agents and their supported actions. Codex and
Claude Code have launch adapters. An installed client without an adapter
appears with its availability reason.

A running label means a fresh heartbeat matches the work item, phase and
checkout. Without that signal the panel still shows the recorded phase.
Validation and review are shown only for the focused work item. They describe
recorded outcomes. The roles, tests and session details remain available below.

## AAI skills

Open **Run a skill** (**Spustit skill**) and choose the checkout. The catalog
reads the skills installed in that checkout. Search by name or purpose. The
star at the right pins a skill to the top, and the browser remembers your
choices. Select a row to see its actions and select **Open instructions** to
read the installed guide and any linked AAI instructions.

**Run audit** runs a read-only documentation audit in the selected checkout.
It opens **Run history**, which shows the run's time, outcome and output and
keeps the result after refresh. An interruption shows when the server observed
it. Skills that require a chat workflow show their instructions in the catalog.

## Intake decisions

The CSV and repeated-form intake flows present the existing options and
recommendation when project rules leave a choice open. The same choice can
be sent in the original chat. The applied rule stays with the original
specification. Open **Detail** and choose **Specifikace** to read it.

Parked workflow decisions appear with the requesting task. A recorded menu
shows its options. A question without stored options offers a text answer.

## Pull requests

For a linked GitHub pull request, load its live status from the task. The
owner-directed merge confirms the exact reviewed head. The existing AAI merge
preflight decides whether it can proceed. After a successful merge, the page
shows the merge commit and CI for that commit separately from the PR checks.

## Data model

The board reads project documents, AAI state and runtime ledgers. Local run
records retain the checkout, work item and harness session. AAI's state has
one workflow focus per checkout, so the dashboard admits one browser-run at a
time per checkout. A linked checkout can run its own task.

## Interfaces and contracts

Project actions use a loopback-only endpoint. Agent processes retain their
normal workspace permissions. A blocked permission or required decision
remains visible as a task outcome. Merge requires a distinct owner action.

## Limits and non-goals

The board is served locally. GitHub is the supported platform for the
exact-head merge action. The roadmap covers issue import, usage and cost
views, deployment, update discovery, and authenticated remote access.

## Links

- Workflow progress: `docs/specs/SPEC-0339-spec-live-workflow-progress.md`
- Live panel and answer channel: `docs/specs/SPEC-0167-spec-live-agent-dashboard-served-locally.md`
- Intake rules: `docs/product/intake-project-rules.md`
