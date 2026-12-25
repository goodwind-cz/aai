---
id: spec-question-is-a-menu-guard
type: spec
number: 407
status: done
frozen_sha256: 3afbc68056c5566c4e07a082a42719dc5653965475994881e0ec3e840ede5d8d
ceremony_level: 2
user_visible: true
product_doc: docs/product/question-is-a-menu-guard.md
links:
  requirement: question-is-a-menu-guard
  intake: docs/issues/CHANGE-0316-question-is-a-menu-guard.md
  rfc: null
  pr:
    - 787
  commits: []
---

# A Stop guard sends back a choice written as numbered text

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0316-question-is-a-menu-guard.md` (id `question-is-a-menu-guard`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only).
- Registry items closed by this scope: none.

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (menu answer "Pravidlo i hlídání")

### Will do
- Complete the rule in the AAI canon.
- Add a guard that returns an answer ending in a choice from numbered options in text.

### Won't do
- Block an answer more than once.
- Judge the content or quality of the options.
- Turn the opt-in hooks on in projects that have not enabled them.

### Behaviour changes
- An agent that asks in text is sent back once to ask with a menu. The guard can sometimes do so needlessly.

## Implementation strategy

- Strategy: loop
- Rationale: one small module and its two callers. Every test is shown failing by a recorded mutation run.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: other rides use this machine and touch the same generated pages.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `feat/question-is-a-menu-guard` in `/Users/ales/Projects/aai-worktrees/menu-guard`
- Inline review scope: `.aai/AGENTS.md`, `.aai/ROLE_COMMON.md`, `.aai/scripts/menu-guard.mjs`, `.aai/scripts/codex-hook.mjs`, `.aai/templates/hooks/settings-hooks.json`, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-menu-guard.sh`, `tests/skills/lib/menu-guard.test.mjs`, `tests/skills/fixtures/menu-guard-samples.mjs`, `tests/skills/test-aai-hooks-overlay.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/suite-map.yaml`, `tests/skills/suite-weights.tsv`, `tests/skills/test-aai-hygiene-pack.sh`, `tests/skills/test-aai-merge-cleanup.sh`, `tests/skills/test-aai-suite-select.sh`, `.github/workflows/skill-suite.yml`, `docs/product/question-is-a-menu-guard.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true
- No protected (L3) file is touched: `hook-gate.mjs` and `claude-hook-gate.sh` stay as they are.

## The promise

The guard is a help against habit, not a proof. It looks at the final message of a turn and sends the turn back once when all of this holds:

- The message ends in a numbered list that starts at 1 (`1.`, `1)`, `(1)`, also bold) with at least two items; at most 800 characters follow it.
- It asks for a choice in one of these ordinary forms, in Czech or English:
  - only the first item is marked as recommended, for example `(doporučuju)` or `(recommended)`;
  - the line before the list ends in a question that offers a choice, for example "Jak dál?", "Co dál?", "Chceš ...?", "Mám ...?", "Which option ...?", "How should I proceed?", "Do you want ...?";
  - the line before or the text after the list tells the user to pick, for example "Vyber jednu možnost", "Stačí odpovědět číslem", "Pick one", "Reply with a number", "Which one do you prefer?".

Other wordings can pass, and that is accepted. When in doubt the guard lets the turn end, because a needless extra turn costs the user more than a missed one.

Code blocks, quoted lines, inline code and text inside quotation marks are taken out before the message is judged.

### Measured misses and false hits

| Set | Asks | Missed | Other messages | False hits |
|---|---|---|---|---|
| Rewritten messages | 10 | 0 | 13 | 0 |
| Hand-made | 15 | 4 | 16 | 2 |
| Own history, 2026-10-29 to 2026-12-25 | 192 | 21 | 2109 | 1 |

- "Rewritten messages" are all 22 turn-final messages of 2026-12-23 and 2026-12-24 that hold a numbered list and one of 2026-12-25, with the subject changed and private content removed. They and the hand-made samples are committed in `tests/skills/fixtures/menu-guard-samples.mjs`, and TEST-9602 compares the first two rows with them.
- "Own history" is every turn-final message of this repository's Claude Code sessions on the machine of the ride, 2301 in all, 326 of them with a numbered list. The planning agent of this ride labelled them by reading the lead line, the items and the closing. It is not committed. On the two days of the intake it gives 10 of 10 asks and no false hit in the other 40 messages.
- The question forms were adjusted on this history, so its numbers say how the guard does on what it has seen; on other people's wording it will miss more.
- What it missed there: mostly "čeká na tvé slovo:" before two options (8 of 21), then lists introduced by a plain sentence.

## The vendor contracts

Read on 2026-12-25; Claude Code 2.1.356, Codex 0.172.0.

| Question | Claude Code (https://code.claude.com/docs/en/hooks) | Codex (https://developers.openai.com/codex/hooks) |
|---|---|---|
| How a hook returns the turn | JSON on stdout with `decision: "block"` and `reason`, exit 0 ("Stop decision control") | the same JSON; it "creates a new continuation prompt" from `reason` ("Stop") |
| How it learns that it already did | `stop_hook_active` is `true` "when Claude Code is already continuing as a result of a stop hook"; after eight continuations in a row Claude Code ends the turn itself | `stop_hook_active`: "Whether this turn was already continued by Stop" |
| Where the final message is | `last_assistant_message`; the page says to use it and not the transcript, which "may lag" | `last_assistant_message`, a string or `null` |
| Subagents | they fire `SubagentStop`; `agent_id` is set inside a subagent or an in-process teammate | they fire `SubagentStop` |
| Identity of the user's prompt | `prompt_id` | `turn_id` |
| Message to the user | `systemMessage` | `systemMessage` |

Not in the Stop payload of either: whether a person is present and whether a menu tool exists.

- Claude Code: hooks inherit the environment ("Environment variables a hook inherits"). `CLAUDE_CODE_ENTRYPOINT` was measured in both kinds of session: `cli` in the terminal, `sdk-cli` with `claude -p`, also when `-p` starts inside another session. The variable itself is not documented; its values are, as `app.entrypoint` (https://code.claude.com/docs/en/monitoring-usage). `AskUserQuestion` needs a person ("Tools that require user interaction") and is denied in the `dontAsk` mode.
- Codex: the rollout file at `transcript_path` starts with `session_meta`, whose `source` is `exec` for `codex exec`, `cli` or `vscode` for an interactive session and an object for a subagent. A row of type `additional_tools` lists the tools. `request_user_input` itself says that it works only in Plan mode; `request_user_input_async` works in the default mode. Read from 61 local rollouts. The page warns that this format "isn't a stable interface", so every surprise there means "no menu tool" and the turn ends.

## Design

- A module of its own, `.aai/scripts/menu-guard.mjs`, not the `stop-nudge` gate. That gate promises to never block and lives in two protected files together with the merge gate and its time budget; a separate command keeps that promise and those files untouched.
- Claude Code: the opt-in overlay `settings-hooks.json` gets a second Stop command. A project with the overlay gets it when it runs the bootstrap with `--with-claude-hooks` again; nothing else installs it.
- Codex: `codex-hook.mjs` asks the guard on a Stop event, after the ship continuation. When that continuation sends the turn on, the guard is not asked, so one Stop event gives one answer.
- Once per prompt: `stop_hook_active` other than `false` ends the turn. In addition a create-only file named by session and prompt is written under the Git directory (`aai/menu-guard/`) before the block; if it exists, the turn ends silently; if it cannot be written (no repository, no prompt id, no write access), the turn ends and the guard says so. There is no block without the file, so there is no loop. The files hold no text and are removed after 30 days.
- If the final message or the input cannot be read, the turn ends and the guard says so in `systemMessage`.
- Cost: the Claude Code path reads no transcript. The Codex path reads at most the first MiB of the rollout, and only when the message already looks like a choice. Only the last 16384 characters of the message are matched.
- The instruction names the menu tool, says what to do when the hit was needless or the tool is missing, and says that it comes only once.

### What is seen when it fires

- The agent receives: "Your last message asks the user to choose from numbered options in text. Ask the same question with the menu tool (AskUserQuestion), the recommended option first, without repeating the rest. If it asked for no choice, or you do not have that tool, say so in one short line and end the turn. This check sends a turn back only once."
- The user sees the text list, then the same notice under Claude Code's own heading "Stop hook reported a problem", then the menu; after a needless hit, one short extra line instead of the menu. The heading is Claude Code's and cannot be changed by the hook.
- Seen on 2026-12-25 in one live interactive session of Claude Code 2.1.356 (Haiku) that ran the overlay command from a scratch settings file: list, notice, menu.

### Where it is not active

- Projects without the hooks: Claude Code without the opt-in overlay, Codex without the Stop entry of `codex-hook.mjs`, and every other harness.
- Runs without a person: `claude -p`, the Agent SDK, `codex exec`. Subagents.
- Sessions without a known menu tool: Claude Code in the `dontAsk` mode, Codex outside Plan mode when `request_user_input_async` is not in the tool list.
- A Claude Code session where `AskUserQuestion` was removed by a permission rule is not recognised; the agent then gets one needless extra turn.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification |
|---|---|---|
| AC-001 | Spec-AC-01 | TEST-9601 |
| AC-002 | Spec-AC-02 | TEST-9603, TEST-9606 |
| AC-003 | Spec-AC-03 | TEST-9603, TEST-9604, TEST-9605 |
| AC-004 | Spec-AC-04 | TEST-9602, TEST-9604, TEST-9605 |
| AC-005 | Spec-AC-05 | TEST-9602 and the section "Measured misses and false hits" |
| AC-006 | Spec-AC-06 | TEST-9605, TEST-9606, the product doc |
| AC-007 | Spec-AC-07 | TEST-9608; TEST-9607 for the cost |

Spec-AC-01 belongs to the first Will do item, the others to the second.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | The rule in `.aai/AGENTS.md` and `.aai/ROLE_COMMON.md` SHALL say that a dismissed or interrupted menu postpones only that question and that options in text are allowed only without a menu tool. | done | `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9601.txt` | — | — |
| Spec-AC-02 | WHEN the final message asks for a choice from numbered options in one of the promised forms and a menu tool is available THEN the Stop hook SHALL return the turn with an instruction that names the tool. | done | `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9603.txt`, `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9606.txt` | — | — |
| Spec-AC-03 | The guard SHALL return at most one answer per user prompt, also when its record cannot be written, and WHEN it cannot read the message THEN the turn SHALL end with a message that says so. | done | `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9603.txt`, `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9604.txt`, `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9605.txt` | — | — |
| Spec-AC-04 | Numbered steps, reports and tables without a request to choose in a promised form, quoted text, code blocks, subagents, non-interactive runs and harnesses without a menu tool SHALL let the turn end silently, except for the false hits this spec counts. | done | `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9602.txt`, `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9604.txt`, `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9605.txt` | — | — |
| Spec-AC-05 | The committed samples SHALL include the rewritten messages of 2026-12-23 and 2026-12-24 in Czech and hand-made ones in Czech and English, and this spec SHALL state the misses and false hits. | done | `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9602.txt` | — | — |
| Spec-AC-06 | The guard SHALL work through the overlay command of Claude Code and through `codex-hook.mjs`, and the product doc SHALL say where it is not active. | done | `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9605.txt`, `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9606.txt` | — | — |
| Spec-AC-07 | The guard SHALL read no transcript for Claude Code and at most the first MiB for Codex, SHALL be judged by CPU time against a reference, and one full sweep SHALL pass. | done | `docs/ai/tdd/spec-question-is-a-menu-guard/mutation-TEST-9607.txt`, full sweep test-20261225-160607 at 96ca5af3 rc 0 (157 passed, 1 skipped) | — | — |

## Implementation plan

- `.aai/scripts/menu-guard.mjs`: new. `.aai/scripts/codex-hook.mjs`: the ship continuation becomes a function, the guard follows it.
- The rule text, the overlay, PROFILES, the prompt ledger, the suite map.
- Seams: overlay command and script in a fixture project; `codex-hook.mjs` and the guard with the ship continuation tests of `aai-operator-experience`; bootstrap merge in `aai-hooks-overlay`.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-9601 | Spec-AC-01 | unit | tests/skills/test-aai-menu-guard.sh | `bash tests/skills/test-aai-menu-guard.sh test_9601_rule`: both canon files hold the rule | sed:s/A dismissed or interrupted menu/A menu/ in .aai/ROLE_COMMON.md | green |
| TEST-9602 | Spec-AC-04, Spec-AC-05 | unit | tests/skills/test-aai-menu-guard.sh | `bash tests/skills/test-aai-menu-guard.sh test_9602_samples`: every committed sample is judged as recorded, the known misses and false hits included, and the table of this spec holds their numbers | sed:s/if \(marked\[0\] /if (false && marked[0] / in .aai/scripts/menu-guard.mjs | green |
| TEST-9603 | Spec-AC-02, Spec-AC-03 | integration | tests/skills/test-aai-menu-guard.sh | `bash tests/skills/test-aai-menu-guard.sh test_9603_claude_once`: a block with the instruction, none for the same prompt again, none for a continued turn, none without a writable record | sed:s/if \(claimed\.status === 'held'\) return null;// in .aai/scripts/menu-guard.mjs | green |
| TEST-9604 | Spec-AC-03, Spec-AC-04 | integration | tests/skills/test-aai-menu-guard.sh | `bash tests/skills/test-aai-menu-guard.sh test_9604_claude_not_active`: subagent, print mode, SDK, `dontAsk`, missing message, damaged input | sed:s/ \|\| event\.agent_id// in .aai/scripts/menu-guard.mjs | green |
| TEST-9605 | Spec-AC-03, Spec-AC-04, Spec-AC-06 | integration | tests/skills/test-aai-menu-guard.sh | `bash tests/skills/test-aai-menu-guard.sh test_9605_codex`: through `codex-hook.mjs` with rollout fixtures: interactive with a menu tool, exec, subagent, no list, no tool, Plan mode | sed:s/if \(source !== 'cli' && source !== 'vscode'\) return null;// in .aai/scripts/menu-guard.mjs | green |
| TEST-9606 | Spec-AC-02, Spec-AC-06 | integration | tests/skills/test-aai-menu-guard.sh | `bash tests/skills/test-aai-menu-guard.sh test_9606_overlay`: the command of the overlay in a fixture project, without the script, without node, and with both | sed:s/node \\"\$G\\" claude/node \\"$G\\"/ in .aai/templates/hooks/settings-hooks.json | green |
| TEST-9607 | Spec-AC-07 | unit | tests/skills/test-aai-menu-guard.sh | `bash tests/skills/test-aai-menu-guard.sh test_9607_cost`: a tool list behind the first MiB is not seen, and hostile messages of 1 MiB cost no more CPU than a multiple of a linear reference | sed:s/const ROLLOUT_HEAD = 1048576;/const ROLLOUT_HEAD = 104857600;/ in .aai/scripts/menu-guard.mjs | green |
| TEST-9608 | Spec-AC-07 | integration | tests/skills/test-framework.sh | `AAI_TEST_TIMEOUT=3600 AAI_TEST_PARALLEL=3 bash tests/skills/test-framework.sh`: one full sweep, exit 0 | none, sweep | green |

Material untested risk: an interactive Codex session with its hook trusted was not driven, only its payload and rollout as documented and as found on disk; the desktop and VS Code entry points of Claude Code were not driven; Windows was not run.

## Verification

- Each Test Plan command exits 0, locally and in CI.
- `mutation-run.mjs --replay` on this spec: every record RED.
- One full sweep with `AAI_TEST_TIMEOUT=3600`.
- One live interactive Claude Code session with the hook from a scratch settings file: sent back once, then a menu (done during planning, see above).

## Evidence contract

Loop strategy: green run and mutation record per test under `docs/ai/tdd/spec-question-is-a-menu-guard/`, one independent `VALIDATION-*.md` report, one code review over the inline review scope.
