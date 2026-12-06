---
id: live-agent-dashboard-served-locally
type: product
capability: live-agent-dashboard-served-locally
status: current
delivered_by:
  - live-agent-dashboard-served-locally
  - live-workflow-progress
  - local-control-skill-launcher
  - live-update-catalog
  - live-index-status
  - live-submit-intake
spec: docs/specs/SPEC-0339-spec-live-workflow-progress.md
updated: 2026-12-06
---

# Local project control dashboard

## What it does

The local board groups drafts, active work, decisions, pull requests and
completed work across the project's Git worktrees. Open a task card to read
its formatted intake or specification, inspect acceptance criteria and
planned tests, or see the validation and review evidence recorded for that
task. Counts summarize recorded criteria. An absent result remains unknown.

The board follows the selected checkout's generated `docs/INDEX.md` sections:
**Drafts**, **In progress** and **Done**. Research intakes appear alongside other
work items. A recorded phase, decision or PR signal remains visible separately;
it does not move a document between these groups. In progress without a current
run does not imply an active agent.

A newly saved draft absent from the index appears in **Local drafts** and can
be reopened there. Once the index includes its path, it appears once in Drafts.
A completed intake keeps **Continue with aai-ship** on its ordinary task card.
Use **Submit to project** (**Poslat do projektu**) on a local draft to create
a documentation-only PR through the same submission path as `aai-intake --submit`.
The card shows progress and the confirmed PR. After a panel restart, an interrupted
submission checks the original attempt at the host. Once the PR is merged and
the selected checkout is updated, the card uses the indexed document and keeps
one entry in **Drafts**. The local file stays available on disk.

Passive copies are collapsed across checkouts; independent running checkouts
remain visible. Standalone **Agent runs** have their own section and do not enter document totals. Use the checkout filter to inspect each copy and its actions.

A missing, invalid or provably stale index is reported on the board. A valid
stale index retains its existing placements. Document fallback is labeled;
viewing the board never regenerates the index or stages local drafts. The
project overview uses the same placement rules. It lists tracked drafts
awaiting indexing under Local drafts, alongside the indexed groups and release
history.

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

### Updating AAI

Select **/aai-update** to see whether the installed AAI revision is current,
an update is available, or its source could not be checked. The entry shows
the installed and source commits, source, ref and check time. Discovery is a
cached read-only check separate from board refreshes; opening the catalog
never applies an update.

The source comes from the selected checkout's AAI pin. Supported sources are
credential-free HTTPS repositories and usable local Git checkouts, including
local `file:` URLs stamped by an earlier update. The panel offers no source
or ref override. A canonical AAI repository, a linked worktree, an unavailable
source or a checkout occupied by another skill explains why updating is
unavailable. Update from the project's primary checkout.

**Update AAI** (**Aktualizovat AAI**) is the explicit checkpoint that applies
the checked source revision through the installed updater. If the source or
pin changes after the check, check again before applying. The updater syncs
the AAI layer and installed skills into the selected checkout. It does not
commit your changes.

The update continues if you close the page or stop the panel. **Run history**
retains its outcome and diagnostic output; reopening the panel does not
replay it. After success, inspect `git diff`, `.aai/system/AAI_PIN.md` and any
`docs/ai/reports/sync-conflicts-*.md` report. Run `/aai-doctor`, then use
`/aai-live restart` to load the updated server. The catalog checks the new
pin after completion. After failure or interruption, inspect the receipt
and `git status`, then run `/aai-doctor` before choosing a manual retry.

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
views, deployment, and authenticated remote access.

## Links

- Workflow progress: `docs/specs/SPEC-0339-spec-live-workflow-progress.md`
- Live panel and answer channel: `docs/specs/SPEC-0167-spec-live-agent-dashboard-served-locally.md`
- Intake rules: `docs/product/intake-project-rules.md`
