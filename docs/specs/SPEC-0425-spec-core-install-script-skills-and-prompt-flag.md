---
id: spec-core-install-script-skills-and-prompt-flag
type: spec
number: 425
status: done
mutation_gate: v1
frozen_sha256: 6d668f87ead7a733f7c51b3b526ab360968e0490221a113952b267f48abb8f37
ceremony_level: 2
user_visible: true
product_doc: docs/product/aai-update.md
links:
  requirement: core-install-script-skills-and-prompt-flag
  rfc: null
  pr:
    - 828
  commits: []
---

# A core install has no skill without its script, and every shown start command exists

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0187-core-install-script-skills-and-prompt-flag.md` (id `core-install-script-skills-and-prompt-flag`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Earlier ride: SPEC-0415 D1 and D2.
- Registry items closed by this scope: `fu-core-script-wrappers-no-script`, `fu-prompt-file-flag-other-places`.
- Read and left open: `fu-core-skills-md-detail-sections` (neither skill has a detail section), `fu-sync-linked-skill-tree-edges` (link handling, not this rule).

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-30

### Will do
- Extend the existing rule to skills that run a script. A core install does not get a skill whose script it lacks, and an update of a core install removes the unchanged template copy. A project's own or edited skill under that name is never touched. The skill lists of a core install match. The full profile is unchanged.
- Replace the `--prompt-file` flag with invocations that the vendors document. Where nothing documented exists, say how to hand over the prompt file without inventing a flag.

### Won't do
- Move scripts between profiles, add skills or profiles, change what the skills do, or rewrite historical docs (specs, issues, released changelog sections).

### Behaviour changes
- In core installs `/aai-overview` and `/aai-factory-report` disappear instead of failing.
- The emitted gemini command of a routine changes.

## Implementation strategy

- Strategy: tdd
- Rationale: the sync deletes files in a user's project, and an emitted routine runs unattended. Each item has a test that is red on origin/main.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: delivered as a pull request beside another ride.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/core-install-script-skills-and-prompt-flag`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

## Design

### D1. Skills that run a script (`aai-sync.mjs`)

A source wrapper needs one file: the prompt its "Read the file" line names, or the
script its "Run `node .aai/scripts/<x>.mjs` from the project root" line names. In
the core profile a wrapper whose file is not in the `core:` list is unavailable.
Everything that follows for prompt wrappers (SPEC-0415 D1) follows for script
wrappers: not copied, removed from an older install, printed, reported, left out of
the three skill lists.

What counts as the template's own copy differs. A prompt wrapper has a fixed shape,
so its reader tolerates another description. A script wrapper is free text, where an
edit would not show. So only a whole text counts: the current source, or an earlier
text AAI shipped, listed by sha256 in the module (line ends aside). Git history
holds one earlier text for each of the two skills, the same in all four trees. A
text that is neither is the project's and stays, with one `PRESERVE project skill`
line. If a later change of a wrapper forgets to list the old text, the old copy
stays; nothing of a project is lost.

The whole class was measured: of the 44 wrappers in `.claude/skills`, the core
profile has the prompt of 21, lacks the prompt of 21 (already handled)
and lacks the script of two, `aai-overview` and `aai-factory-report`. Core prompts
that name an extended file (`SKILL_TDD` the expert fetch, `SKILL_PR` the friction
protocol) use it as an optional step and say so.

### D2. Start commands

No vendor lists `--prompt-file`. Read or run on 2026-12-30:

- Codex, `codex --help` and `codex exec --help` of 0.172.0: `codex [OPTIONS] [PROMPT]`; `codex exec` reads the instructions from stdin when no prompt is given.
- Gemini CLI, <https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/cli-reference.md>: `gemini "query"` and `cat file | gemini` ("Process piped content"). `docs/cli/headless.md`: headless mode starts in a non-TTY environment. Gemini CLI 0.64.0 in an empty home: the piped form reaches the sign-in check (exit 41), `--prompt-file` ends with the usage text (exit 1).
- Claude Code, `claude --help`: `claude [options] [command] [prompt]`, `-p` for non-interactive output.

So the texts show `<cli> "Read <prompt file> and follow it"`, the form of SPEC-0415
D2, and the emitted gemini runner is `cat "<file>" | gemini`, the shape the codex
runner already has. It is valid in bash and in the PowerShell task. The generic
runner names no CLI, so no documentation exists for it: it shows the same pipe and
says to hand over the text of the file as the CLI documents when it reads no stdin.

`SKILLS.md`: `--write` never rewrites an existing row, so the generator function and
the committed rows change together.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification |
|---|---|---|
| Will do 1 | Spec-AC-01, Spec-AC-02 | TEST-9960, TEST-9961 |
| Will do 2 | Spec-AC-03, Spec-AC-04 | TEST-9962, TEST-9963 |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a target is synced with the core profile THEN no skill tree SHALL hold a template skill whose script is not installed, and the three skill lists SHALL name exactly the installed skills; the extended profile SHALL install every skill as before. | done | docs/ai/tdd/spec-core-install-script-skills-and-prompt-flag/TEST-9960.green.txt | — | — |
| Spec-AC-02 | WHEN a core sync runs over a target that holds such a skill THEN it SHALL remove a text AAI shipped, print and report it, and SHALL leave every other text and every directory with a further file byte-identical and name it. | done | docs/ai/tdd/spec-core-install-script-skills-and-prompt-flag/TEST-9961.green.txt | — | — |
| Spec-AC-03 | No shipped text and no product doc SHALL name the `--prompt-file` flag; the start commands SHALL be the positional prompt. | done | docs/ai/tdd/spec-core-install-script-skills-and-prompt-flag/TEST-9962.green.txt | — | — |
| Spec-AC-04 | WHEN a routine is emitted for gemini THEN its runner SHALL feed the whole prompt file to `gemini` on stdin without an argument; the generic runner SHALL say how to hand over the file and name no flag. | done | docs/ai/tdd/spec-core-install-script-skills-and-prompt-flag/TEST-9963.green.txt | — | — |

## Implementation plan

- Changed: `.aai/scripts/aai-sync.mjs`, `.aai/scripts/routine-emit.mjs`, `.aai/scripts/lib/skills-catalog.mjs`, `.aai/system/PROFILES.yaml` (comment), `.aai/AGENTS.md`, `.aai/SUBAGENT_PROTOCOL.md`, `SKILLS.md`.
- Tests: `tests/skills/test-aai-layer-profiles.sh`, `tests/skills/test-aai-harness-shims.sh`, `tests/skills/test-aai-routine.sh`, `tests/skills/lib/aai-sync.test.mjs`, `tests/skills/lib/sync-upgrade.test.mjs`, `tests/skills/lib/install-parity-allowlist.tsv`.
- Companions: `docs/product/aai-update.md`, `docs/product/issues-skill.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`, the generated pages and the ledgers.

Frozen contracts this changes, each recorded as an unsigned amendment: SPEC-0035 D3
(wrappers are always synced), SPEC-0310 DR-36 and DR-37 (divergence from the frozen
references), SPEC-0263 D2 (the Codex cell of a generated row).

Seams: `PROFILES.yaml` decides what the script copy and the wrapper copy leave out
(TEST-9960 runs the real sync over the real layer); the frozen bash and PowerShell
references are compared with the module (KR2 of TEST-4013, TEST-3565); an update from
an old release removes the same wrappers (TEST-4018).

`.aai/AGENTS.md` grows by 35 bytes to 24926, under its ceiling of 25000. It is outside
the prompt-diet glob, so no ledger entry is due.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-9960 | Spec-AC-01 | integration | tests/skills/test-aai-layer-profiles.sh | A real core install holds no skill whose script it lacks, its three lists match, and the extended install holds all. | sed:s/from the project root\/m/from the project dir\/m/ in .aai/scripts/aai-sync.mjs ignores scripts | green |
| TEST-9961 | Spec-AC-02 | integration | tests/skills/test-aai-layer-profiles.sh | Shipped texts (current, CRLF, earlier) are removed and reported; an edited body, an edited description, an own text and an added file stay byte-identical. | sed:s/kind === 'script' \? isShippedScriptWrapper\(dstEntry, name, srcEntry\)/kind === 'script' ? true/ in .aai/scripts/aai-sync.mjs deletes the project's skills | green |
| TEST-9962 | Spec-AC-03 | unit | tests/skills/test-aai-harness-shims.sh | No live text names the flag; the start commands are there. | sed:s/claude -p "Read/claude -p --prompt-file "Read/ in .aai/SUBAGENT_PROTOCOL.md puts the flag back | green |
| TEST-9963 | Spec-AC-04 | integration | tests/skills/test-aai-routine.sh | The emitted runner, run with a stub gemini, delivers the whole prompt file on stdin and no argument. | sed:s/harness === 'gemini'/harness === 'gemini-cli'/ in .aai/scripts/routine-emit.mjs drops the gemini form | green |

TEST-008 of the routine suite covers the generic line and all four harness and OS
pairs of the text. The generated catalog row is covered by TEST-3131.

Residual risks: no signed-in Gemini run was made, the stub shows what the CLI gets,
not what the model does. On Windows the shared module runs in the hosted job, not here.

## Verification

- Each test exits non-zero with the scripts and texts of origin/main and 0 with this change.
- `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- Affected suites each round; one full sweep before the close: `env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 AAI_TEST_PARALLEL=3 bash tests/skills/test-framework.sh`.

## Evidence contract

Per test: command, exit code, the red and green output and the mutation record
under `docs/ai/tdd/spec-core-install-script-skills-and-prompt-flag/`; one independent
validation report and one code review over the inline review scope.
