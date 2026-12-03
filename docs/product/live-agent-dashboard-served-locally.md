---
id: live-agent-dashboard-served-locally
type: product
capability: live-agent-dashboard-served-locally
status: current
delivered_by:
  - live-agent-dashboard-served-locally
  - live-workflow-progress
spec: docs/specs/SPEC-0339-spec-live-workflow-progress.md
updated: 2026-12-03
---

# Live workflow progress

## What it does

The live panel shows the focused work item's completed steps, current phase
and recorded check results. If a choice is waiting, it appears above the
progress summary. The intake panel follows the choice through to the saved
specification rule.

## How to use it

In Codex Desktop or Claude Code, ask the agent to run `/aai-live` and open
its local link. You can also start it from the project root.

```sh
node .aai/scripts/aai-live-serve.mjs
```

The page refreshes every five seconds. It keeps an actionable decision at the
top. Below it, the focused work item shows reached steps, its recorded phase,
and available validation and review results. Keep the existing chat or panel
open while the agent continues.

A running label means a fresh heartbeat matches the work item, phase and
checkout. Without that signal the panel still shows the recorded phase.
Validation and review are shown only for the focused work item. They describe
recorded outcomes. The roles, tests and session details remain available below.

## Intake decisions

When CSV or repeated form submission intake needs your choice, open the local
link beside the menu in the original chat. The panel shows the project rule
check, the winning choice and the specification write. You can answer once in
the chat or in the panel. The panel shows a completed write after the intake
worker acknowledges it. An old question cannot accept another answer.

## Data model

The project panel reads the focused item and recorded outcomes from local AAI
state and uses existing heartbeat timestamps for live activity. The intake
panel reads the decision and the write acknowledgment for the original task.
Both views reuse the stored data.

## Interfaces and contracts

The existing local project page and its data endpoint refresh together. The
intake panel uses the original status and answer paths.

## Limits and non-goals

Both pages are served locally. The intake panel belongs to its original
session and task. The workflow panel reads that checkout's recorded state.

## Links

- Workflow progress: `docs/specs/SPEC-0339-spec-live-workflow-progress.md`
- Live panel and answer channel: `docs/specs/SPEC-0167-spec-live-agent-dashboard-served-locally.md`
- Intake rules: `docs/product/intake-project-rules.md`
