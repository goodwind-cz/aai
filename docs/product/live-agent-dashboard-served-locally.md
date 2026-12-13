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
  - live-intake-panel
spec: docs/specs/SPEC-0339-spec-live-workflow-progress.md
updated: 2026-12-13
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
The card shows progress and the confirmed PR. A submission runs for the
configured `intake.merge_wait_minutes` plus 10 minutes. When the PR stays open,
the card says why: auto-merge was not enabled, the merge did not complete (with
the helper's reason), or, after a recovery, the intake's pending reason as it
stood when the submission stopped (the PR link shows whether it merged since). After a panel restart, an interrupted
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

## Ship runs

**Spustit aai-ship** from the primary checkout first prepares a dedicated
linked worktree, `<repo>-feature-<ref>` on branch `feature/<ref>`, through
the standard worktree setup. The agent runs there with a new session, and the
primary checkout's files and HEAD stay as they were. The original run row
ends as **moved** and the worktree's own card carries the live run. A ship
that is already in its own dedicated worktree runs in place. An existing path
or branch with that name is refused and left untouched.

On Claude Code a ship or edit turn runs with an explicit allowlist:
`node .aai/scripts/*`, `bash .aai/scripts/*`, `git` and `gh`, with
`gh pr merge` denied. Live passes no bypass mode and no settings flag, and it
writes no settings file. Any command the host denies is recorded on the run.
A run that ends without a pull request after a denial is **blocked**, and the
card lists up to five denied commands. A Codex ship under `workspace-write`
cannot write `.git` or reach the network, so it does not open a pull request
yet.

**Cancel run** (**Zrušit běh**) and **Hand over** (**Předat jinam**) end a
running or parked ship with a reason. The agent's process group receives
SIGTERM and, after a short grace, SIGKILL; on Windows, which has neither, the
agent's whole process tree is force-ended at once (`taskkill /T /F`). Until the
ended agent has exited, a new start or resume in that checkout is refused
(409, **Předchozí agent se v tomto checkoutu ještě ukončuje.**). A late result from that agent never
overwrites a later run of the same task. A parked question of an ended run
disappears and can no longer resume it. **Přiřadit** starts the task again.
A run owned by another live Live server is refused with that server's port
and pid. Cancel it from that server.

Each autonomous run keeps a bounded progress record: the newest 200 tool
calls, messages, denials and the final result, without tool output. It stays
readable after the run ends. The panel does not display it yet.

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

Parked workflow decisions appear with the requesting task. Their options come
only from the list the parking role stored with
`state.mjs set-human-input --option "<label>" ... [--recommended <n>]`: one
button per option, at most one marked recommended, and a text answer under
them. The question text is never searched for options, so a question without
stored options shows only the text answer. A question from an older agent that
ends in `AAI_OPTIONS [json]` is still read for one release, shown without the
marker.

## Intakes that wait on you

The **Waits on you** section lists intakes that wait on the owner, under the
parked-decision card. Each item links to its pull request, or to its document
as plain text served by the panel. The section holds links and text only: it
never merges, confirms or submits anything. "Nothing waits on you." shows only
when nothing at all waits: no parked decision and no intake item.

- **Intake pull requests waiting to merge**: open pull requests on a
  `codex/intake/` branch, the branch `/aai-intake` submits on. One appears
  when auto-merge was not enabled and the PR waits for a human merge.
- **Stranded intakes (not on main)**: what `intake-stranded.mjs --prs`
  reports: intakes added on a fetched remote branch, in an open or
  closed-unmerged pull request, or only in a pending marker. An intake shown
  as waiting to merge is not repeated here.
- **Intakes waiting for scope confirmation**: intake documents in the served
  checkout whose `## Confirmed Scope` still reads `Confirmed by: pending`.

The pull requests are read with `gh pr list` (the open list and the
closed-unmerged list) in the background, at most once per live-status
interval (`--live-status-interval`, 30 s by default), and only while a page
polls. `--no-live-status` turns the read off. Without `gh`, or when it fails
authentication, the network or its 20 s timeout, no pull-request item is
shown and the section says so: `Intake pull requests not shown: <reason>`.
Branches, markers and drafts are still listed. An intake draft the panel will
not read (over 1 MiB, a link, outside the checkout, or unreadable) is named in a note,
`Intake document not scanned for scope confirmation: <path> (<reason>)`, so a
skipped document never looks like an empty queue. Remote branches are as of the
last `git fetch`; the panel never fetches.

## Pull requests

For a linked GitHub pull request, load its live status from the task. The
owner-directed merge confirms the exact reviewed head. The existing AAI merge
preflight decides whether it can proceed. After a successful merge, the page
shows the merge commit and CI for that commit separately from the PR checks.

## Data model

The board reads project documents, AAI state and runtime ledgers. Local run
records retain the checkout, work item and harness session. AAI's state has
one workflow focus per checkout, so the dashboard admits one browser-run at a
time per checkout. A linked checkout can run its own task. A run row also
records the denied commands, the dedicated worktree a ship moved to, the
serving port and a per-claim run id. Progress rows sit beside the run rows in
the same gitignored ledger. A parked decision's options live in STATE as
`human_input.options`, one item per option with `label` and `recommended`; the
dashboard reads them and never writes STATE. The intake items are read from
git, the pending markers under `<git common dir>/aai/intake-pending/`, the
intake documents of the served checkout and `gh pr list`; nothing is stored.

## Interfaces and contracts

Project actions use a loopback-only endpoint. `POST /project/cancel` takes
exactly `worktree`, `ref` and `reason` (`cancel` or `handover`).
`GET /project/progress/<worktree id>/<ref>` returns `{ rows: [{ ts, kind, text }] }`
oldest first. Claude ship and edit turns get the allowlist above. Other agent
turns keep their normal workspace permissions. A blocked permission or required decision
remains visible as a task outcome. Merge requires a distinct owner action.
`/data.json` carries `intakes`: `pull_requests` (`status` `ok`, `pending`,
`unavailable` or `off`, with `reason`), `waiting_prs`, `stranded`,
`scope_pending` and `notes`. `GET /intake-doc/<key>` returns a document listed
there as `text/plain`, 404 for any other key and 403 for a non-loopback Host.

## Limits and non-goals

The board is served locally. A Codex ship cannot yet reach a pull request.
The progress record has no panel view yet. GitHub is the supported platform for the
exact-head merge action. The roadmap covers issue import, usage and cost
views, deployment, and authenticated remote access.

## Links

- Workflow progress: `docs/specs/SPEC-0339-spec-live-workflow-progress.md`
- Live panel and answer channel: `docs/specs/SPEC-0167-spec-live-agent-dashboard-served-locally.md`
- Ship permissions, worktree and cancel: `docs/specs/SPEC-0357-spec-live-claude-ship-denied-shell.md`
- Decision options: `docs/specs/SPEC-0361-spec-decision-menu-options-parser.md`
- Intake rules: `docs/product/intake-project-rules.md`
- Intakes that wait on you: `docs/specs/SPEC-0380-spec-live-intake-panel.md`
