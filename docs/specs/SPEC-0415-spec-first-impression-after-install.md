---
id: spec-first-impression-after-install
type: spec
number: 415
status: done
mutation_gate: v1
frozen_sha256: 8847dec9c6ba5d69f81c47c8d42bc6d52dfa27277979d258d783b138cfe7c373
ceremony_level: 2
user_visible: true
product_doc: docs/product/aai-update.md
links:
  requirement: first-impression-after-install
  rfc: null
  pr:
    - 805
  commits: []
---

# A fresh install offers only skills and commands that work

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0182-first-impression-after-install.md` (id `first-impression-after-install`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: `fu-sync-core-profile-dangling-wrappers`, `fu-shim-prompt-file-flag-unverified`, `fu-docs-hub-non-skill-prompt`, `fu-ship-skill-desc-scope-question`, `fu-grok-build-readme-skill-meta`, `fu-bootstrap-docker-tag-trailing-dash`, `fu-test-3141-noop-control`.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-27

### Will do
- A core-profile install no longer has skill wrappers whose prompt file the core prune removed, on a first install and on a re-sync over an older one. A wrapper the project wrote itself is never deleted.
- Check `codex --prompt-file` and `gemini --prompt-file` in the vendors' official documentation and correct `CODEX.md` and `GEMINI.md` through the shared generator fragment. The source is cited in the spec.
- The docs hub recognises prompts that are not named `SKILL_*`, so the `aai-tech` card has its prompt file and the right note.
- The `aai-ship` descriptions mention the scope question before the ride.
- "Grok Build (formerly Cursor)" where `README.md` and `.aai/SKILL_META.prompt.md` still name only Cursor in the present tense.
- No trailing dash in the Docker build tag of a Dockerfile-only project, with the divergence from the frozen reference recorded in its reviewed allowlist.

### Won't do
- New skills, a new install path, or a redesign of the docs.

### Behaviour changes
- A core-profile sync installs fewer skills and removes the unusable template wrappers of an older core install. Each removal is printed and reported. A sync with the extended profile brings all skills back.
- The generated Docker build command of a Dockerfile-only project uses a tag without the trailing dash.

## Implementation strategy

- Strategy: tdd
- Rationale: the sync deletes files in a user's project and three frozen references pin its bytes. Each point has a test that is red with the scripts and texts of origin/main.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: delivered as a pull request beside two other rides.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/first-impression-after-install`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

## Design

### D1. Wrappers without a prompt (`aai-sync.mjs`, both launchers run it)

In the core profile a source wrapper is unavailable when it has the template shape
and its `.aai/SKILL_<X>.prompt.md` is not in the `core:` list. It is not copied into
any of the four skill trees. An entry the target already has under that name is one
of two things:

- **template**: a real directory whose `SKILL.md` has the template shape and names
  the same prompt, with no other file than ones byte-equal to the source's. It is
  removed, printed and recorded as a deletion in the advisory. The description and
  line ends may be older ones.
- **foreign**: anything else. It is the project's, is not changed and is named in
  one `PRESERVE project skill` line.

The template shape is the one the removal of retired wrappers already uses; both
call the same reader. A wrapper of exactly that shape in which a project edited only
the frontmatter cannot be told from an older template and is removed; until now the
sync overwrote it. `.codex/skills` and `.gemini/skills` stay sync-managed as a whole:
entries under other names are replaced as before, and what the core profile leaves
out is no local change there.

### D2. The start command (`HARNESS_SHIMS.md`)

Both flags are absent from the vendors' command references, read on 2026-12-27:

- Codex: <https://learn.chatgpt.com/docs/developer-commands?surface=cli> (where
  <https://developers.openai.com/codex/cli/reference> redirects). The tables of
  global flags and of `codex exec` list no `--prompt-file`. `PROMPT` is an
  "Optional text instruction to start the session".
- Gemini CLI: <https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/cli-reference.md>.
  The table of options lists no `--prompt-file`. The positional `query` is a
  "Positional prompt. Defaults to interactive mode in a TTY".

The shared fragment therefore shows the positional prompt, which both document:
`{{cli}} "Read .aai/SKILL_<NAME>.prompt.md and follow it"`.

### D3. The other four points

- `generate-docs-hub.mjs`: without a `SKILL_*` reference the prompt of the line
  "Read the file" counts, the line every wrapper runs. A prompt that is only
  mentioned does not.
- The `aai-ship` description changes in `.claude/skills` and reaches the other
  copies through `sync-harness-skills.mjs` and `generate-docs-hub.mjs`.
- The product name follows the wording of the cursor-rule fragment.
- `dockerTag` drops the dash at the end. A name of which nothing is left gives
  `app`, because an empty tag would break the command.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification |
|---|---|---|
| Will do 1 | Spec-AC-01, Spec-AC-02 | TEST-9741, TEST-9742 |
| Will do 2 | Spec-AC-03 | TEST-9744 |
| Will do 3 | Spec-AC-04 | TEST-9743 |
| Will do 4 | Spec-AC-05 | TEST-9745 |
| Will do 5 | Spec-AC-06 | TEST-9746 |
| Will do 6 | Spec-AC-07 | TEST-9747 |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a target is synced with the core profile THEN the four skill trees SHALL hold exactly the prompt-running template wrappers whose prompt is installed, and a second run SHALL change nothing and report no conflict. | done | docs/ai/tdd/spec-first-impression-after-install/TEST-9741.green.txt | — | — |
| Spec-AC-02 | WHEN a core sync runs over a target that holds template wrappers without a core prompt THEN it SHALL remove them, print and report each, SHALL leave every other entry under such a name byte-identical and name it, and a later extended sync SHALL install every wrapper again. | done | docs/ai/tdd/spec-first-impression-after-install/TEST-9742.green.txt | — | — |
| Spec-AC-03 | `CODEX.md`, `GEMINI.md` and their shared fragment SHALL name no `--prompt-file` flag and SHALL show the positional prompt. | done | docs/ai/tdd/spec-first-impression-after-install/TEST-9744.green.txt | — | — |
| Spec-AC-04 | WHEN a wrapper runs a prompt that is not named `SKILL_*` THEN its catalog card SHALL carry that prompt file and no script-first note; a prompt that is only mentioned SHALL not count. | done | docs/ai/tdd/spec-first-impression-after-install/TEST-9743.green.txt | — | — |
| Spec-AC-05 | Every copy of the `aai-ship` description SHALL name the one scope question before the ride. | done | docs/ai/tdd/spec-first-impression-after-install/TEST-9745.green.txt | — | — |
| Spec-AC-06 | `README.md` and `.aai/SKILL_META.prompt.md` SHALL name Grok Build (formerly Cursor) and SHALL not name Cursor alone as the product. | done | docs/ai/tdd/spec-first-impression-after-install/TEST-9746.green.txt | — | — |
| Spec-AC-07 | WHEN a project holds only a Dockerfile THEN the tag of its build command SHALL not end with a dash; the frozen reference SHALL differ in nothing else for that project. | done | docs/ai/tdd/spec-first-impression-after-install/TEST-9747.green.txt | — | — |

## Implementation plan

- Changed: `.aai/scripts/aai-sync.mjs`, `.aai/scripts/aai-bootstrap.mjs`, `.aai/scripts/generate-docs-hub.mjs`, `.aai/system/HARNESS_SHIMS.md`, `.aai/system/PROFILES.yaml` (comment), `.aai/SKILL_META.prompt.md`, `.claude/skills/aai-ship/SKILL.md`, `README.md`.
- Generated: `CODEX.md`, `GEMINI.md`, the other `aai-ship` copies, `.codex/skills/README.md`, `.gemini/skills/README.md`, `docs/SKILL_CATALOG.html`, `docs/skill-catalog-data.json`.
- Tests: `tests/skills/test-aai-layer-profiles.sh`, `tests/skills/test-aai-docs-hub.sh`, `tests/skills/test-aai-harness-shims.sh`, `tests/skills/test-aai-bootstrap-node.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/lib/aai-sync.test.mjs`, `tests/skills/lib/aai-bootstrap.test.mjs`, `tests/skills/lib/aai-bootstrap-fixtures.mjs`, `tests/skills/lib/install-parity-allowlist.tsv`, `tests/skills/lib/prompt-diet-ledger.sh`.
- Companions: `docs/product/aai-update.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`, the generated pages and the ledgers.

Frozen contracts this changes, each recorded as an unsigned amendment: SPEC-0035 D3
(wrappers are always synced), SPEC-0306 (the dash kept for parity).

Seams: `PROFILES.yaml` decides what both the prompt copy and the wrapper copy leave
out (TEST-9741 runs the real sync over the real layer); the frozen bash and
PowerShell references are compared with the module and its launchers (TEST-3565,
TEST-4013, with the reviewed rows of the allowlist).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-9741 | Spec-AC-01 | integration | tests/skills/test-aai-layer-profiles.sh | A real core install holds exactly the wrappers with an installed prompt in all four trees; a second run changes nothing and reports nothing. | sed:s/if \(ctx\.coreSet\.size === 0\) return plan;/return plan;/ in .aai/scripts/aai-sync.mjs copies every wrapper | green |
| TEST-9742 | Spec-AC-02 | integration | tests/skills/test-aai-layer-profiles.sh | An older template with CRLF is removed and reported; an own skill, an own prompt and an added file under shipped names stay byte-identical in all four trees; extended restores all. | sed:s/'template' : 'foreign'/'template' : 'template'/ in .aai/scripts/aai-sync.mjs deletes the project's skills | green |
| TEST-9743 | Spec-AC-04 | integration | tests/skills/test-aai-docs-hub.sh | A prompt not named SKILL_* gives prompt file and goal without a note; a mention gives none; the committed catalog is right. | sed:s/\?\? skillBody\.match\(.*;/?? null;/ in .aai/scripts/generate-docs-hub.mjs drops the second reading | green |
| TEST-9744 | Spec-AC-03 | unit | tests/skills/test-aai-harness-shims.sh | Neither shim nor the fragment names the flag; both show the positional prompt. | sed:s/codex "Read/codex --prompt-file "Read/ in CODEX.md puts the flag back | green |
| TEST-9745 | Spec-AC-05 | unit | tests/skills/test-aai-harness-shims.sh | All seven copies of the description name the scope question. | sed:s/asking one scope question before the ride, then // in .claude/skills/aai-ship/SKILL.md drops the question | green |
| TEST-9746 | Spec-AC-06 | unit | tests/skills/test-aai-harness-shims.sh | Both files use the current product name and never the old one alone. | sed:s/Grok Build \(formerly Cursor\)/Cursor/ in .aai/SKILL_META.prompt.md restores the old name | green |
| TEST-9747 | Spec-AC-07 | integration | tests/skills/test-aai-bootstrap-node.sh | Corpus case K15 equals the frozen reference after the one reviewed rewrite and differs only in the tag without it. | sed:s/\.replace\(\/-\$\/, ''\)// in .aai/scripts/aai-bootstrap.mjs keeps the dash | green |

Residual risks: the vendors may add or change flags; the command shown needs none.
On Windows the shared module is exercised by the hosted PowerShell job, not here.

## Verification

- Each test exits non-zero with the scripts and texts of origin/main and 0 with this change.
- `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- `node tests/skills/lib/install-parity.mjs run --matrix full --twins sh,ps1,node` over the core scenarios reports PASS.
- Selected and CORE suites each round; one full sweep before the close: `env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 AAI_TEST_PARALLEL=3 bash tests/skills/test-framework.sh`.

## Evidence contract

Per test: command, exit code, the red and green output and the mutation record
under `docs/ai/tdd/spec-first-impression-after-install/`; one independent validation
report and one code review over the inline review scope.

## Amendment 1 (2026-12-27, not signed)

Additive. Without the wrappers, `SKILLS.md` and the two `skills/README.md` files of a
core install listed skills that are not there, and the install's own
`sync-harness-skills.mjs --check` failed, which SPEC-0318 Spec-AC-07 rules out.

- Spec-AC-01 also covers these three files: a core sync leaves out the rows of the
  skills it does not install and changes nothing else in them. A target file equal to
  the shipped file or to its shorter form is no local change.
- TEST-9741 compares the rows with the installed skills. TEST-4136 of
  `tests/skills/test-aai-harness-shims.sh` expects 23 wrappers, not 45, in the core
  install and runs its `--check`.
- `tests/skills/test-aai-legacy-migrations.sh` (TEST-3391) and
  `tests/skills/test-aai-deslop.sh` (TEST-014) copy every prompt into their scratch
  trees, because the catalog now reads prompts not named `SKILL_*`.
- `tests/skills/lib/sync-upgrade.test.mjs` (TEST-4018) expects the removed wrappers of an
  old core install among the reported deletions.
- SPEC-0310 and SPEC-0253 are amended too, unsigned: the second frozen reference
  differences of the sync, and the pinned bytes of the two shims.

## Amendment 2 (2026-12-27)

Additive, from the review of PR 805. When `.codex/skills` or `.gemini/skills` is a
link, a core sync replaces the link and leaves the directory behind it alone, as the
sync did before this change. TEST-9742 covers it with a directory of the project.
