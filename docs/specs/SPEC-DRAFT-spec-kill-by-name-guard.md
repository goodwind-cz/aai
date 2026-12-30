---
id: spec-kill-by-name-guard
type: spec
number: null
status: implementing
frozen_sha256: 4671ffe70d72faacc05de63938ec5fd3d82da1530664527bd3a17087c270c3ff
mutation_gate: v1
ceremony_level: 3
user_visible: true
product_doc: docs/product/kill-by-name-guard.md
links:
  requirement: kill-by-name-guard
  rfc: null
  pr: []
  commits: []
---

# A gate for pkill and killall

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `kill-by-name-guard` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only).
- Builds on `spec-hook-enforced-gates` and `spec-hook-gate-on-node`. Both say there are four gates and that a gate only calls existing rules; each gets an amendment.
- Registry items closed by this scope: none. No open item is about `pkill` or `killall`.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-30

### Will do
- In Claude Code, `pkill` and `killall` are blocked for agents and sub-agents, with a reason that tells them to end only an exact PID they started themselves. It is part of the optional AAI checks for Claude Code (`aai-bootstrap.sh --with-claude-hooks`).

### Won't do
- Codex and other tools.
- Commands hidden inside scripts.
- Switching it on in other projects.

### Behaviour changes
- Where the check is on, `pkill` and `killall` never pass, not even for the agent's own processes. `kill <pid>` still passes.

## Implementation strategy

- Strategy: tdd
- Rationale: the behaviour is a table of commands with a verdict each, which gives the first failing test.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: protected files, and another ride is in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `feat/kill-by-name-guard`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

Ceremony level 3: `hook-gate.mjs` and `claude-hook-gate.sh` are in `protected_paths_l3`.

## Observations

Read on 2026-12-30 in the official documentation (code.claude.com/docs, pages permissions, hooks, hooks-guide, permission-modes), Claude Code 2.1.358.

| Question | Deny rule `Bash(pkill *)` | `PreToolUse` hook |
|---|---|---|
| Compound commands, `$( )` | matches every subcommand, also nested | receives the whole text |
| `sudo pkill`, `xargs -n1 pkill` | not stripped, passes | up to the hook |
| `/usr/bin/pkill`, `bash -c 'pkill x'` | documented as not matched | up to the hook |
| `bypassPermissions` | a matching rule still blocks | a deny blocks in every mode, before the mode is checked |
| Sub-agents | the session's rules apply | the same hooks run |
| Reason for the agent | a fixed text that names no way out | exit 2 hands stderr to the agent |
| Time limit or crash | none | the command runs |

- [O1] `aai-bootstrap` merges only the `hooks` key. A deny rule would need a new merge of `permissions`.
- [O2] The other gates match words, not shell syntax: the merge gate denies a mere mention of `git merge`. No existing scanner in `.aai` knows quotes, heredocs and substitutions together.
- [O3] Tried live with stub commands: a deny rule `Bash(pkill *)` blocks `cd /tmp && pkill -x <uuid>` and tells the agent only that the permission "has been denied".
- [O4] In `.aai`, `pkill` and `killall` occur only in warnings against them. Some test suites call `pkill` inside a script file; the gate does not see script files.

## Decisions

### D1: a fifth gate in the hook gate, no deny rule

`kill-by-name` in `hook-gate.mjs`, behind the same launcher and one more `PreToolUse` hook under the `Bash` matcher. The table above decides: only a hook gives a reason and catches the forms by path, behind `sudo` and in `bash -c`. Not both: two mechanisms for one rule would need two switches.

### D2: the text is split as the shell splits it

One pass over the command keeps track of quotes, comments, heredocs, redirections and nested command lists. For each simple command it skips assignments, shell words such as `then`, and known programs that run their arguments (`sudo`, `doas`, `env`, `command`, `builtin`, `exec`, `nohup`, `setsid`, `time`, `nice`, `ionice`, `stdbuf`, `timeout`, `xargs`) with their options. It then compares the base name. The text of `bash -c` and `eval` is judged the same way, up to five levels deep. A word match as in the other gates would block commit messages and `grep pkill`, which happens in this repository.

### D3: no exception

There is no variable or marker that lets the two commands pass. The owner confirmed "never, not even for the agent's own processes".

### D4: errors and size as in the other gates

A missing node or module, an unreadable payload or a crash allows. A command above 262144 characters that holds one of the two names is denied before the scan. The launcher starts no node process for a payload without the names.

## Constitution deviations

None. Article 7 is not touched. Article 4: the gate allows on its own errors without a word, as `spec-hook-enforced-gates` records for all gates.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a Bash command would run `pkill` or `killall` directly, after a separator, in a substitution or group, behind an assignment, a redirection or a program of D2, by path, or in the text of `bash -c` or `eval`, THEN the gate SHALL exit 2. | done | docs/ai/tdd/spec-kill-by-name-guard/green-TEST-8911.txt | — | D2 |
| Spec-AC-02 | WHEN a command only mentions the names (quoted text, commit message, comment, heredoc body, search pattern, file name, `command -v`) or runs `kill` with a number, THEN the gate SHALL exit 0 without output. | done | docs/ai/tdd/spec-kill-by-name-guard/green-TEST-8912.txt | — | D2 |
| Spec-AC-03 | The reason SHALL be on stderr and tell the agent to end only a process it started itself, by its exact PID; an internal error SHALL allow. | done | docs/ai/tdd/spec-kill-by-name-guard/green-TEST-8913.txt | — | D3, D4 |
| Spec-AC-04 | A command of 262144 characters SHALL be decided within 4 seconds of CPU time whatever it repeats; one above that holds a name SHALL be denied; one without a name SHALL pass. | done | docs/ai/tdd/spec-kill-by-name-guard/green-TEST-8914.txt | — | D4 |
| Spec-AC-05 | `aai-bootstrap.sh --with-claude-hooks` SHALL add exactly this one hook to a project that has the older ones, and SHALL keep the other settings. | done | docs/ai/tdd/spec-kill-by-name-guard/green-TEST-8915.txt | — | D1 |
| Spec-AC-06 | The product doc SHALL state the switch, the rule and what still passes; the changelog SHALL hold one entry. | done | docs/ai/tdd/spec-kill-by-name-guard/green-TEST-8916.txt | — | D1 |

Every Spec-AC maps to the one Will do item.

## Implementation plan

- `.aai/scripts/hook-gate.mjs`, `.aai/scripts/claude-hook-gate.sh`, `.aai/templates/hooks/settings-hooks.json`.
- `docs/product/kill-by-name-guard.md`, `CHANGELOG.md`, amendments in SPEC-0029 and SPEC-0283.
- Tests: `tests/skills/lib/hook-gate-kill.test.mjs`, `tests/skills/test-aai-hook-gate.sh`, `tests/skills/test-aai-hooks-overlay.sh` (counts), `tests/skills/suite-map.yaml`.

## Test Plan

Command: `bash tests/skills/test-aai-hook-gate.sh <function>`, where the function name starts with `test_<number>`. Every case judges a text; none runs `pkill` or `killall`. TEST-8912 pins what must keep passing and is green before the change.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-8911 | Spec-AC-01 | unit | tests/skills/test-aai-hook-gate.sh | A table of blocked commands | sed:s/if \(SHELLS\.has\(name\)\) return .*$/if (SHELLS.has(name)) return false;/m in .aai/scripts/hook-gate.mjs does not read the text of bash -c | green |
| TEST-8912 | Spec-AC-02 | unit | tests/skills/test-aai-hook-gate.sh | A table of passing commands | sed:s/=== mark\) return e;/=== mark) return from - 1;/ in .aai/scripts/hook-gate.mjs reads a heredoc body as commands | green |
| TEST-8913 | Spec-AC-03 | integration | tests/skills/test-aai-hook-gate.sh | The launcher: verdict, reason, escaped payload, errors | sed:s/^  kill-by-name:.*$//gm in .aai/scripts/claude-hook-gate.sh drops the names from the pre-filter | green |
| TEST-8914 | Spec-AC-04 | unit | tests/skills/test-aai-hook-gate.sh | Repeated shapes at the ceiling, and one above it | sed:s/^  'kill-by-name': \(c\) => .*$/  'kill-by-name': () => false,/m in .aai/scripts/hook-gate.mjs lifts the ceiling | green |
| TEST-8915 | Spec-AC-05 | integration | tests/skills/test-aai-hook-gate.sh | Bootstrap over older settings | sed:s/ kill-by-name; fi/ state-dump; fi/ in .aai/templates/hooks/settings-hooks.json ships no such hook | green |
| TEST-8916 | Spec-AC-06 | integration | tests/skills/test-aai-hook-gate.sh | Product doc and changelog text | sed:s/not even for the agent's own processes/as a rule/ in docs/product/kill-by-name-guard.md weakens the rule | green |

Seam to Claude Code itself: one live headless session in a throwaway project, with stub commands first on PATH and a random UUID as the name. The main agent runs `pkill`, its sub-agent `killall`, and an `echo` mentions the word.

Residual risk: the forms listed in the product doc still pass. `bypassPermissions` mode is taken from the documentation, not tried. Windows was not tried live.

## Verification

- `bash tests/skills/test-framework.sh --skill aai-hook-gate --skill aai-hooks-overlay --skill aai-menu-guard --skill aai-bootstrap-node --skill aai-merge-policy`
- The live session above.
- One full sweep before close.
- PASS: every TEST-xxx green and every Spec-AC in a terminal status.
