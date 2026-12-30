---
id: kill-by-name-guard
type: product
capability: kill-by-name-guard
status: current
delivered_by:
  - kill-by-name-guard
spec: docs/specs/SPEC-DRAFT-spec-kill-by-name-guard.md
updated: 2026-12-30
---

# Agents cannot end processes by name

## What it does

`pkill` and `killall` end every process that matches a name or pattern. An agent that uses them can end your applications or the work of another agent. An optional check in Claude Code blocks both commands, for the main agent and its sub-agents. The agent reads the reason and is told to end only a process it started itself, by its exact PID.

## How to use it

- Run `bash .aai/scripts/aai-bootstrap.sh --with-claude-hooks`. It adds the AAI checks to `.claude/settings.json`. If you did this before the check existed, run it again; it adds only what is missing.
- To switch it off, remove the command that ends in `kill-by-name; fi` from `.claude/settings.json`.

Where the check is on, the two commands never pass, not even for the agent's own processes. `kill <pid>` still passes. Your own terminal is not affected.

## Data model

None.

## Interfaces and contracts

- `bash .aai/scripts/claude-hook-gate.sh kill-by-name`: reads a Claude Code `PreToolUse` event on stdin. Exit 2 blocks the command, with the reason on stderr; exit 0 lets it pass.
- It finds the commands alone or in a longer line, in `$( )`, with a path such as `/usr/bin/pkill`, in `bash -c "..."` and `eval`, and behind `sudo`, `env`, `command`, `nohup`, `timeout`, `xargs` and similar programs.
- A mention passes: quoted text, a commit message, a comment, a heredoc written to a file, `grep pkill`, `command -v pkill`.
- A command longer than 256 KiB that contains one of the two words is blocked without a closer look.

## Limits and non-goals

It is a guard against habit, not a security boundary. These still pass:

- A script file, a Makefile or a program that calls `pkill` itself.
- A script text on standard input, such as `bash <<EOF` or `echo "pkill x" | sh`.
- A name the shell puts together, such as `p=pkill; $p x` or `pk""ill x`, and an alias.
- Runners the check does not know, such as `find -exec`, `watch` or `ssh host "pkill x"`.
- Rare forms the check reads wrongly:
  - `timeout 5 -- pkill x`
  - `ionice --class 3 pkill x`
  - `env -S "pkill x"`
  - a `pkill` after a heredoc with Windows line endings
- Other ways to end processes by name, such as `kill $(pgrep -f x)`. The check does not judge which PID `kill` gets.
- Any command when Node.js is missing or the check itself fails.

It can also block a command that only mentions the names in an unusual place, such as the shell patterns `pkill|killall)` and `(pkill)` of a `case`. Quote the names there.

The check is for Claude Code only. Codex and other tools are not covered. It is not active in a project until you switch it on.

It was tried in a live headless Claude Code session: a `pkill` of the main agent and a `killall` of its sub-agent were both blocked, and a quoted mention passed.

## Links

- Request: [Agents in Claude Code cannot run pkill or killall](../issues/CHANGE-DRAFT-kill-by-name-guard.md)
- Spec: [A gate for pkill and killall](../specs/SPEC-DRAFT-spec-kill-by-name-guard.md)
