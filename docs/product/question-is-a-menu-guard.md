---
id: question-is-a-menu-guard
type: product
capability: question-is-a-menu-guard
status: current
delivered_by:
  - question-is-a-menu-guard
spec: docs/specs/SPEC-DRAFT-spec-question-is-a-menu-guard.md
updated: 2026-12-25
---

# Questions come as a menu

## What it does

When an agent needs your decision, it should show a clickable menu, not a numbered list you answer by typing. If you dismiss a menu, only that one question is postponed; the next one is a menu again. An optional check in Claude Code and Codex helps with this: when an answer ends in a numbered list to choose from, the check sends it back once and the agent asks with the menu.

## How to use it

- Claude Code: run `bash .aai/scripts/aai-bootstrap.sh --with-claude-hooks`. It adds the AAI hooks to `.claude/settings.json`. If you did this before the check existed, run it again; it adds only what is missing.
- Codex: register `node .aai/scripts/codex-hook.mjs` for the `Stop` event as the [User Guide](../USER_GUIDE.md) shows. If you already have that entry for the ship continuation, the check is active after the update.
- To switch it off, remove the `menu-guard.mjs` command from `.claude/settings.json`, or the `Stop` entry from `.codex/hooks.json` (this also ends the ship continuation).

When it fires in Claude Code, you see the numbered list, then a notice headed "Stop hook reported a problem", then the menu. The heading is Claude Code's own; nothing is broken.

## Data model

One empty record per answer sent back, in `aai/menu-guard/` inside the project's Git directory. Its name is a hash of the session and prompt ids; it holds no text, is never committed and is removed after 30 days.

## Interfaces and contracts

- `node .aai/scripts/menu-guard.mjs claude`: reads a Claude Code `Stop` event on stdin, prints a JSON answer or nothing, and exits 0.
- `node .aai/scripts/codex-hook.mjs`: gives the same answer for a Codex `Stop` event, after the ship continuation.

## Limits and non-goals

- It recognises common wordings in Czech and English: a last list whose first option is marked as recommended, a choice question right before the list, or a request to pick next to it. Other wordings can pass.
- It can send back an answer that asked for nothing. The agent then adds one short line. An example is a report introduced by its own question, such as "Co mám hotové?". On this project's own history of 2301 answers it missed 21 of 192 questions and was wrong once; the wordings were tuned on that history, so expect more misses elsewhere.
- It sends back at most one answer per prompt. If it cannot remember that it did, or cannot read the answer, it lets the turn end and says so.
- It is not active in projects without these hooks, in other tools than Claude Code and Codex, in subagents, in `claude -p`, the Agent SDK and `codex exec`, in Claude Code's `dontAsk` mode, and in Codex sessions without a menu tool that works in the current mode.
- In Claude Code it knows sessions in the terminal, VS Code and the desktop app. In any other kind, for example one started from the web, a phone or another host, it stays silent.
- If you removed the `AskUserQuestion` tool with a permission rule, the check does not know it and can cost one extra turn.
- It does not judge the options.
- Tested in a live Claude Code terminal session. In Codex it was tested with recorded event shapes, not in a live session. The Claude Code desktop and VS Code sessions were not tried.

## Links

- Request: [A question is a menu](../issues/CHANGE-0316-question-is-a-menu-guard.md)
- Spec: [A Stop guard sends back a choice written as numbered text](../specs/SPEC-DRAFT-spec-question-is-a-menu-guard.md)
