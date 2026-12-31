# AAI User Guide

Complete guide for using AAI (Autonomous AI) skills in your projects.

## Table of Contents

- [Getting Started](#getting-started)
- [Agent harnesses and models](#agent-harnesses-and-models)
- [Quick Reference](#quick-reference)
- [Skills Catalog](#skills-catalog)
- [Workflows](#workflows)
- [Roadmap: when and how](#roadmap-when-and-how)
- [Best Practices](#best-practices)
- [Leak-safe test execution](#leak-safe-test-execution)
- [Troubleshooting](#troubleshooting)

---

## Getting Started

### Installation

1. **Install AAI into your project:**
   From the target project directory:

   PowerShell:
   ```powershell
   irm https://raw.githubusercontent.com/goodwind-cz/aai/main/install.ps1 | iex
   ```

   Bash:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/goodwind-cz/aai/main/install.sh | bash
   ```

   Review-first variant:

   PowerShell:
   ```powershell
   irm https://raw.githubusercontent.com/goodwind-cz/aai/main/install.ps1 -OutFile install-aai.ps1
   Get-Content .\install-aai.ps1
   powershell -ExecutionPolicy Bypass -File .\install-aai.ps1
   ```

   Bash:
   ```bash
   curl -fsSLo install-aai.sh https://raw.githubusercontent.com/goodwind-cz/aai/main/install.sh
   less install-aai.sh
   bash install-aai.sh
   ```

   Manual sync alternative:
   ```bash
   cd /path/to/aai
   ./.aai/scripts/aai-sync.sh /path/to/your-project
   ```

   Both `aai-sync.sh` and `aai-sync.ps1` are launchers of one Node module,
   `aai-sync.mjs`, that needs Node.js 22 or later (a launcher refuses without
   it, exit 1, nothing changed). `--profile core|extended` picks the file set;
   the sync refuses before writing anything when the target is the source or
   lies inside it, and when a managed path in the target is a symbolic link
   that leaves the target.

2. **Bootstrap your project (one-time):**
   ```bash
   cd /path/to/your-project
   /aai-bootstrap
   ```
   This detects your architecture and generates optimized skills.

3. **Verify installation:**
   ```bash
   /aai-test-skills
   ```

4. **Optional: register the session-start hook**
   This injects the AAI meta-skill automatically when a new agent session starts.

   Bash / Git-Bash:
   ```json
   {
     "hooks": {
       "SessionStart": [
         {
           "matcher": "startup|resume|clear|compact",
           "hooks": [
             {
               "type": "command",
               "command": "\"${CLAUDE_PLUGIN_ROOT}/hooks/session-start.sh\"",
               "async": false
             }
           ]
         }
       ]
     }
   }
   ```

   PowerShell:
   ```json
   {
     "hooks": {
       "SessionStart": [
         {
           "matcher": "startup|resume|clear|compact",
           "hooks": [
             {
               "type": "command",
               "command": "powershell -ExecutionPolicy Bypass -File \"${CLAUDE_PLUGIN_ROOT}/hooks/session-start.ps1\"",
               "async": false
             }
           ]
         }
       ]
     }
   }
   ```

   Synced files:
   - `hooks/session-start.sh`
   - `hooks/session-start.ps1`
   - `hooks/hooks.json`
   - `hooks/hooks.windows.json`

### Your First Workflow

```bash
# 1. Start a new feature
/aai-intake "Add user authentication with JWT"

# 2. AAI will create a requirement document
# docs/requirements/REQ-001-user-auth.md

# 3. Run TDD cycle
/aai-tdd

# 4. Validate your work
/aai-validate-report

# 5. Share the local runtime report
/aai-share docs/ai/reports/LATEST.md

# 6. If the result is important long-term, promote it into project docs
# examples: docs/decisions/, docs/specs/, docs/knowledge/, docs/archive/analysis/
```

---

## Agent harnesses and models

AAI's skills are files in your repository, not a product feature of any one
agent. That is what makes the workflow portable: the provider and model are
yours to change, and the specs, decisions and project knowledge stay with the
code.

### Where the skills run

| Harness | Skill discovery | Model routing |
|---|---|---|
| Claude Code | slash commands | AAI's own model routing applies |
| Codex | slash commands | AAI's own model routing applies |
| Cursor | shared skill discovery | uses the model you have selected |
| Hermes Agent | trusted project `.agents/skills` ([setup](#hermes-agent)) | uses your Hermes model configuration |
| Antigravity (IDE and CLI) | shared skill discovery | no dedicated AAI model route yet |

Gemini CLI remains supported for eligible enterprise, Cloud and paid-API
users. For Google's free and AI Pro/Ultra plans, Antigravity CLI is the
current path.

### Hermes Agent

Hermes discovers the existing `.agents/skills` catalog in an **extended** AAI
installation once you trust its Git project. Verified on macOS with Hermes
revision `bf0203a794a07aac3ff764972ab9087baa4e4f4e`; its package version
`0.0.0` does not identify compatibility. Other revisions and Windows-native
Hermes are unverified. Core installations are outside this baseline; they hold
only the skills whose prompt or script the core profile installs.

From your AAI source checkout, install or update the project:

```bash
bash .aai/scripts/aai-sync.sh /path/to/your-project --profile extended
```

PowerShell uses the existing paired installer:

```powershell
powershell -NoProfile -File .aai/scripts/aai-sync.ps1 /path/to/your-project -Profile extended
```

**Required once per project and Hermes profile: `hermes skills trust`.** AAI
sync and `/aai-update` copy the skills into `.agents/skills`, but Hermes loads
them only from projects listed in its `skills.trusted_project_dirs`. Until you
trust the project, the AAI skills silently do not appear in the slash menu,
even though the files are on disk. AAI sync never grants trust for you.

Trust only projects whose skill instructions you accept. In the **same Hermes
profile** you will use for work, run:

```bash
hermes --profile work skills trust /path/to/your-project
cd /path/to/your-project
hermes --profile work
```

Replace `work` with your existing profile (or omit `--profile work` on both
commands to use the active profile). Start the session inside that Git
project; a nested directory works too. Select `/aai-intake` in the native
slash menu to load the existing wrapper and its current-project canonical
prompt. Trust alone does not select a workspace.

After an AAI update, run `/reload-skills` in Hermes, or start a fresh session
in the same project and profile. Repeating sync and trust is safe; AAI sync
does not grant trust. Hermes still controls `skills.project_discovery`,
disabled and quarantined skills. Check those settings if entries are missing.
Same-name local collisions follow Hermes precedence/ambiguity rules; resolve
them deliberately. Deprecated wrappers retain their deprecation behavior.

### When your agent does not expose slash commands

A slash command is only a shortcut. Every skill is an ordinary Markdown file
in `.aai/`, and the shortcut does nothing more than tell the agent to read it
and follow it. So where `/aai-intake` is unavailable, this works instead:

> Read the file `.aai/SKILL_INTAKE.prompt.md` from the project root and follow
> its instructions exactly.

The same shape works for every skill — substitute the prompt file for the one
you want (`SKILL_SHIP`, `SKILL_PR`, `SKILL_LOOP`, `SKILL_ISSUES`, and so on;
`ls .aai/*.prompt.md` lists them). The agent reads the same instructions the
slash command would have handed it, so the workflow, the gates and the
evidence trail are identical.

If your agent cannot read repository files on request either, it cannot run
AAI's workflow, and no invocation style will change that.

---

## Quick Reference

### Runtime Reports vs Project Docs

AAI uses two different classes of documentation:

- `docs/ai/reports/` = local runtime evidence only
  - validation reports
  - screenshots
  - migration advisories
  - sync conflict advisories
- `docs/requirements/`, `docs/specs/`, `docs/decisions/`, `docs/knowledge/`, `docs/project-sessions/`, `docs/archive/analysis/` = project-owned documents

**Important:**
- Files in `docs/ai/reports/` should **not** be committed.
- Share them temporarily with `/aai-share` when you need quick review.
- If a report contains durable conclusions, copy the conclusion into a project-owned document and commit that instead.

### Essential Skills (Use Daily)

| Skill | Usage | What it does |
|-------|-------|--------------|
| `/aai-intake` | Start any work | Detects type, creates artifact |
| `/aai-tdd` | Development | RED-GREEN-REFACTOR cycle |
| `/aai-validate-report` | End of work | Validation with screenshots |
| `/aai-share` | Share results | Publish to Cloudflare Pages |
| `/aai-loop` | Autonomous work | Multi-tick autonomous loop |
| `/aai-ship` | State a need, get a PR | Runs intake through review end-to-end, pauses only to open the PR |
| `/aai-roadmap` | Order what is built next | Shows and changes the roadmap through a menu; `/aai-ship` with no argument then takes the next item |
| `/aai-hitl` | Loop asked for you | Surfaces the blocked question and unblocks the loop |
| `/aai-update` | Refresh AAI | Re-sync vendored AAI layer from canonical git `main` |
| `/aai-tech` | After bootstrap | Fill the technology contract `docs/TECHNOLOGY.md` (runs `.aai/TECH_EXTRACT.prompt.md`) |

### Session Management

| Skill | Usage | What it does |
|-------|-------|--------------|
| `/aai-session-journal` | Resume named thread | Durable human-language project discussion trail |
| `/aai-wrap-up` | End session | Capture learnings, propose rules |
| `/aai-replay` | Start session | Surface relevant past learnings |
| `/aai-doctor` | Diagnostics | Full environment health check |

### Discovery & Exploration

| Skill | Usage | What it does |
|-------|-------|--------------|
| `/aai-docs-hub` | Learn skills | Interactive skill catalog |
| `/aai-test-skills` | Verify setup | Test all skills work |
| `/aai-check-state` | See status | View STATE.yaml |
| `/aai-overview` | Explain the project | Plain-language HTML overview: delivered, in flight, waiting on a human |
| `/aai-issues` | Work from the tracker | Fetches, triages and turns open platform issues into intakes |

### Advanced Skills

| Skill | Usage | What it does |
|-------|-------|--------------|
| `/aai-dashboard` | View metrics | Interactive charts |
| `/aai-live` | Watch agents live | Loopback page: who runs, what waits on you, ages; zero tokens |
| `/aai-factory-report` | Factory KPIs | Trended throughput/speed/cost/quality report |
| `/aai-code-review` | Review code | AI-powered review |
| `/aai-docs-audit` | Docs hygiene | Drift detection: claimed vs implemented |
| `/aai-docs-canon` | Docs consolidation | Layered intake/specs/RFCs → canonical per-domain layer + archive |
| `/aai-test-canon` | Test consolidation | Fragmented tests → canonical per-domain suites + RED stubs for gaps |
| `/aai-tests-audit` | Test hygiene | Orphan, duplicate, stale, never-failing and always-skipping tests; archives a test only with proof and your approval |
| `/aai-security-audit` | Security review | Committed secrets, known vulnerabilities for the versions in use, risky scripts; never shows a value, fixes only batches you approve |
| `/aai-pr` | Open a PR | Scope-only staging, staged-vs-scope audit, PR body; never merges |
| `/aai-merge` | Merge and clean up | You name the PR: gates, one pinned merge command, then archive-first cleanup of the merged ride |
| `/aai-release` | Cut and finish a release | Preview safely; confirm the bound release PR through checks, merge, publication verification and cleanup |
| `/aai-profile` | Optimize | Performance analysis |
| `/aai-worktree` | Isolate the work | Create and manage a git worktree for a scope |
| `/aai-bootstrap` | New project | Detect the stack and generate project-specific skills |
| `/aai-flush` | Loop exited early | Move finished work-item data from STATE into METRICS |
| `/aai-routine` | Standing routine | Instantiate a vendored routine (e.g. the morning scryer) for one harness |
| `/aai-feedback-triage` | AAI got in the way | Offline: cluster the local friction spool into a report |
| `/aai-feedback-upsert` | Report upstream | Turn those clusters into redacted GitHub issue drafts |
| `/aai-auto-trigger` | Deprecated | No runtime consumer — use wrapper-description trigger phrases |

### Gates and advisories

Two gates apply a discipline before you claim something; three advisories score, clean or clarify and never block.

| Skill | Usage | What it does |
|-------|-------|--------------|
| `/aai-verify` | Before any "done" | IDENTIFY, RUN, READ, VERIFY, then CLAIM — no claim without having read the result |
| `/aai-debug` | Any failing test | READ, REPRODUCE, ISOLATE, FIX-AT-CAUSE — no fix without a root cause |
| `/aai-scout` | Before implementing | Readiness score 0-100 over five dimensions, GO/HOLD at 70 (advisory) |
| `/aai-deslop` | Before code review | Strip AI slop from the diff — advisory, never blocks |
| `/aai-interrogate` | Plan feels vague | Walk open decisions one question at a time, each with a recommendation (advisory) |

---

## Skills Catalog

### 1. Project Initialization

#### `/aai-bootstrap`
**What:** Detects your project architecture and generates optimized skills.

**When to use:**
- First time using AAI in a project
- After adding new tools (Playwright, Jest, etc.)
- After installing MCP servers

**Example:**
```bash
/aai-bootstrap

# Output:
✅ Detected: TypeScript + Playwright + playwright-mcp
✅ Generated: /aai-test-e2e (with MCP support)
✅ Generated: /aai-test-unit
✅ Generated: /aai-build
```

**Benefits:**
- 90% token reduction for testing/building
- MCP server integration
- Project-specific shortcuts

**Conflicts:** a planned file without the AAI marker (for example a hand-written
skill) is kept as it is and listed under `Not written (unmarked files kept)`; every
other file is still generated and the run exits 1. Keep the file, or rerun with
`--force` to replace exactly the listed files. The Codex and Gemini indexes
(`skills.local/README.md`) in the older `<Agent> local skills index` layout are
regenerated without `--force` unless you edited them; an index with the AAI
heading or marker is always rewritten, so hand edits in it are replaced.

#### `/aai-tech`
**What:** Fills the technology contract `docs/TECHNOLOGY.md` by following
`.aai/TECH_EXTRACT.prompt.md` (stack, commands, constraints from repository evidence).

**When to use:**
- Bootstrap or `/aai-doctor` reports that `docs/TECHNOLOGY.md` is still the template seed
  (`/aai-bootstrap` then offers: run `/aai-tech` now, recommended, or later)
- After a stack change, to regenerate the contract

#### `/aai-update`
**What:** Re-syncs the current project's vendored AAI layer from the `main` branch of its canonical git repository, including private repositories with authenticated access.

**When to use:**
- After upstream AAI changes
- When a project needs the latest prompts/scripts/shims
- Before re-running bootstrap or skill health checks

**Example:**
```bash
/aai-update

# Or preview only:
/aai-update --dry-run
```

**Follow-up:**
- Hermes Agent users: run `hermes skills trust /path/to/your-project` once per
  project and Hermes profile, then `/reload-skills` (see [Hermes Agent](#hermes-agent));
  without trust the updated skills do not appear in Hermes
- `/aai-bootstrap` if you want refreshed project-local dynamic skills
- `/aai-doctor` to verify the environment
- `/aai-test-skills` to verify skill health

**Doctor field report:** every successful (non-dry-run) update ends by running
the freshly vendored doctor and writing a provenance-stamped doctor field report
to `docs/ai/reports/doctor-<UTC>-<machine>.md` (runtime-ignored — it never
dirties your tree; newest 10 kept). The update tail prints one line with the
DOCTOR verdict and the report path. The loop: update → report →
**attach that report file when filing an issue** — it tells maintainers exactly what your
machine looked like, on platforms CI never covers. Opt out with
`post_update_doctor: off` in `docs/ai/update-config.yaml` (you get a named
skip line, never silence); any failure in this step degrades to one named
`DOCTOR-REPORT SKIP` line and never fails the update itself.

**Remote branch cleanup:** after the doctor report, a real (non-preview) update
runs `git fetch --prune origin` in your project, limited to `refs/remotes/origin/*`.
It removes the local copies of branches that no longer exist on origin and prints
how many it removed under `## Remote branch cleanup`. It then lists your local
branches whose upstream is gone, each with the command to delete it
(`git branch -d <name>`); it deletes none of them, so you decide. Tags, `refs/aai/*`,
the remote and your git config are never changed. `--dry-run` prunes nothing. With
no `origin`, no network or a failing fetch you get one `REMOTE-PRUNE SKIP <reason>`
line and the update result is unchanged.

**Note:**
- For private upstream repos, prefer authenticated `gh repo clone` or an authenticated git remote/SSH URL

---

### 2. Intake & Planning

#### `/aai-intake`
**What:** Universal router for starting any work (feature, bug, change, etc.)

**When to use:**
- Starting any new work
- Converting user request to structured artifact

**Example:**
```bash
/aai-intake "Add password reset via email"

# Auto-detects: This is a feature (PRD)
# Creates: docs/requirements/REQ-005-password-reset.md
```

**Supports:**
- Features → PRD
- Bugs → Issue
- Changes → Change doc
- Research → Research doc
- Hotfixes → Hotfix doc
- Tech debt → Tech debt doc
- RFCs → RFC doc
- Releases → Release doc

The intake ends by showing what it will do, what it won't do and what will behave differently, and waits until you confirm that scope. The delivery is checked against it: an unannounced extra blocks the PR, and a ride that needs more asks you.

#### Secrets preflight (`secrets-preflight.mjs`)
**What:** An intake-time helper (SPEC-0045) that confirms a locally referenced
secret is present and non-empty **without ever reading, printing, logging, or
persisting the value**. It is a read-only existence classifier — never a
secrets manager. Use it when an intake or setup step needs to know "is this
credential configured?" before proceeding, and you do not want the value to
touch the transcript.

**Grammar:**
```bash
# Environment variables (one --env per check; repeatable)
node .aai/scripts/secrets-preflight.mjs --env OPENAI_API_KEY --env STRIPE_SECRET

# A config-file key (dotted path). Each --key binds to the most recent --file.
node .aai/scripts/secrets-preflight.mjs --file config.json --key auth.token
node .aai/scripts/secrets-preflight.mjs --file .env.local --key DATABASE_URL

# Mixed, multiple files:
node .aai/scripts/secrets-preflight.mjs \
  --env GITHUB_TOKEN \
  --file config.json --key api.key --key api.secret \
  --file .env --key SESSION_SECRET
```
Supported file formats: `.json` (parsed, dotted-path walk) and `.env` / `.env.*`
(quoting-aware line scan). Any other extension — including `.yaml`/`.yml` — is a
usage error (stdlib-only, no YAML parser).

**Output:** exactly one line per requested check, in request order:
```
env:OPENAI_API_KEY exists
env:STRIPE_SECRET missing
file:config.json#auth.token empty
```
The status is always one of the closed set **`exists` | `empty` | `missing`**
(env unset → `missing`; present but zero-length / JSON `null` → `empty`;
otherwise `exists`). An unreadable or unparseable file classifies every key
against it as `missing` with a fixed `note: <path>: unreadable/parse failed
(content not shown)` on stderr.

**Never-echo guarantee:** references (env names, file paths, keys) are echoed
because they are not secret; the underlying **value is never interpolated into
any output, log line, or exception** — values are only tested for absence and
`.length === 0`. Even an internal error prints only a fixed
`secrets-preflight: internal error (details suppressed)` string.

**Exit contract (informational, non-blocking):** `0` every check classified
(`missing` is a fact, not an error); `2` usage error (no checks, a `--key` with
no preceding `--file`, an unknown flag, or an unsupported format); `1`
unexpected internal error.

---

#### `/aai-issues`

**What:** Fetches open platform issues, triages them, and turns the approved ones into AAI intakes.

**When to use:**
- Work is arriving as GitHub issues rather than as a spoken need
- You want a triage pass before anything enters the pipeline

**Example:**
```bash
/aai-issues
```

**Note:** Every issue becomes an intake only after you approve it — the skill proposes, it does not enrol work on your behalf.

#### `/aai-roadmap`

**What:** Shows and changes the project's roadmap — the ordered list of capabilities to build next — through a menu. You never type a script and never edit the roadmap file: every action is one deterministic step the skill runs for you and checks before it keeps it.

**When to use:**
- You want to see what is next, or put capabilities in the order you want them built
- You want `/aai-ship` with no argument to know what to take next
- You want to turn the paired-maintenance budget on or off
- You want ranked candidates from drafts and friction to choose from (harvest)

**Example:**
```bash
/aai-roadmap
/aai-roadmap add
/aai-roadmap reorder
```

**Note:** Every question is a menu with a recommended default. The actions are show, add, reorder, harvest, done, drop, budget (on, advisory or off) and off. See [Roadmap: when and how](#roadmap-when-and-how) for worked examples.

### 3. Development Workflows

#### `/aai-tdd`
**What:** Enforces RED-GREEN-REFACTOR test-driven development.

**When to use:**
- Implementing any feature
- Writing tests first
- Ensuring code quality

**Example:**
```bash
/aai-tdd

# RED Phase:
- Write failing test
- Evidence: docs/ai/tdd/red-20260308.log

# GREEN Phase:
- Minimal implementation
- Evidence: docs/ai/tdd/green-20260308.log

# REFACTOR Phase:
- Improve code quality
- Evidence: docs/ai/tdd/refactor-20260308.log
```

**Benefits:**
- Guarantees tests exist
- Prevents over-engineering
- Evidence-based completion

#### `/aai-worktree`
**What:** Manages git worktrees for parallel development.

Setup seeds a new linked worktree with an independent copy of the current
installation's AAI engine and skills, including its version/profile pin, before
the first state command runs. Updating the origin later does not change an
existing worktree. Run `/aai-update` explicitly inside that worktree when you
want to update its installation. A later seed refuses differing existing files;
it is not an updater. This setup step applies to linked worktrees created by
`/aai-worktree`, not arbitrary `git worktree add` commands or local clones.

**When to use:**
- Working on multiple features simultaneously
- Long-running branches
- Experimental work

**Commands:**
```bash
/aai-worktree setup login          # Create worktree
/aai-worktree switch login         # Switch to worktree
/aai-worktree list                 # List all worktrees
/aai-worktree cleanup login        # Remove worktree
```

**Benefits:**
- No branch switching overhead
- Parallel development
- Clean isolation per feature

#### `/aai-loop`
**What:** Autonomous multi-tick loop orchestration.

**When to use:**
- Complex multi-step workflows
- Hands-off automation
- Long-running tasks

**Example:**
```bash
/aai-loop

# Reads STATE.yaml
# Dispatches roles (Planning → Implementation → Validation)
# Stops on completion or human input needed
```

#### Ceremony-aware dispatch — the lightweight lane (`ceremony_level`)

**What:** Not every scope needs the full pipeline. A spec can declare a
`ceremony_level` (RFC-0009 / SPEC-0041) in its frontmatter, and the loop's
deterministic dispatcher (`.aai/scripts/orchestration-dispatch.mjs`, `deriveLane`)
routes small scopes through a leaner sequence.

**Declaring it — one frontmatter key in the spec:**
```yaml
---
id: spec-my-change
type: spec
ceremony_level: 1     # 0 | 1 | 2 | 3
---
```

**What each level means:**
- **L0 / L1 — the lightweight lane.** Small, single-surface, reversible scopes.
  The loop runs a leaner pipeline: Implementation → **declared-scope** Validation
  (only the scope the spec names, not a full-suite sweep) → **one** review. L0 is
  the leanest (the tech-note can live in the CHANGE doc; no canonical AC table
  required); L1 is satisfied by a lean AC table (ids + status). Both require a
  `Ceremony justification: ...` body line so the level is a deliberate choice,
  not an accident.
- **L2 / L3 — the full pipeline.** The default. Multi-surface work, engine or
  protected-path changes: full-suite Validation, independent validator, the
  complete review + close ceremony.

**Fail-closed to full:** an **absent, `null`, garbage, or out-of-range** level
resolves to **L2 (full)** — the lean lane is only ever taken on an explicit,
valid `0` or `1`. `spec-lint` also flags an invalid value at freeze
(`ceremony-level-invalid`), and the close gate reports a schema-invalid level.
Legacy specs with no `ceremony_level` behave exactly as before (implicit L2).

#### Parallel multi-agent orchestration

**What:** Each loop tick can run a single agent (default) or fan out to several
agents working independent scopes at once. The loop decides automatically and
**fail-closed** — it only parallelizes work it can prove is non-conflicting.

**How the loop chooses (auto):** before dispatching, `SKILL_LOOP`'s "RUN
ORCHESTRATION" step calls the deterministic selector
`.aai/scripts/orchestration-mode.mjs`. It returns `mode` (single | parallel),
`k` (the fan-out), and the scope `groups`. When `mode=parallel`, the loop routes
the tick to `.aai/ORCHESTRATION_PARALLEL.prompt.md`; when `mode=single` it uses
the normal single-agent `.aai/ORCHESTRATION.prompt.md`.

**The independence rule (when auto goes parallel):** two scopes may run together
only when ALL hold —
- their declared review-scope paths do **not** overlap (a path overlaps another
  if it equals it or is a directory-boundary prefix, e.g. `apps/api/` overlaps
  `apps/api/export/`),
- neither scope is the other's parent/child in the doc links, and
- each scope's path is actually declared and parseable — a **missing, empty, or
  bare-glob** path (`*`, `**`, `*.md`) is treated as *uncertain* and is **never**
  co-scheduled (fail-closed: it can only reduce parallelism, never cause a clash).

Read-only roles (validation, code review) parallelize freely across disjoint
scopes. Write roles (implementation/TDD/remediation) parallelize only when they
are provably disjoint inline, or run in a git worktree (`isolation: worktree`).

**Controls and defaults:**
- `k_max` default is **2** (conservative — parallel fan-out multiplies token/
  compute spend). Raise it to allow wider fan-out; a per-run token/cost budget
  (`max_k_budget`) caps it further.
- **Locks are required:** parallel ticks coordinate writes through the atomic
  scope locks (`.aai/scripts/docs-lock.mjs`). If `docs-lock.mjs` is absent (older
  layer), the selector **degrades to single** (`K=1`) and reports why — it never
  runs parallel without enforceable locks.

**Override:** set `orchestration.mode` in `docs/ai/STATE.yaml` (or pass it as a
loop arg) to one of:
- `auto` (default) — let the selector decide per tick,
- `single` — always one agent per tick (forces single, overrides everything),
- `parallel` — opt in to fan-out, but still **safety-gated**: overlapping or
  undeclared scopes stay sequential (it never bypasses the independence test).

An absent `orchestration` block means `auto` — existing single-scope projects
behave exactly as before.

**Inspecting the locks:** when a parallel tick is running you can see what each
agent holds, and recover after a crash, with the scope-lock CLI:
```bash
node .aai/scripts/docs-lock.mjs list      # show held scope locks (owner, ttl, expired?)
node .aai/scripts/docs-lock.mjs reap      # clear expired locks (a crashed owner self-heals after its TTL)
```
Lock files live under `docs/ai/locks/` (gitignored, per-agent-local). You should
never need to edit them by hand; `reap` recovers a wedged scope if an
orchestrator died mid-tick.

#### `/aai-pr`
**What:** PR ceremony (SPEC-0013). Turns a validated, review-passed scope into
a pushed branch and an opened pull request — with scope-only staging and a
hard merge boundary. It **never merges**; merging is an operator-only action.

**When to use:**
- After validation PASS and code review pass/waived, when the scope is ready
  to leave the working tree
- As the closing step of a loop-driven feature (the loop ends with an open PR)

**No `docs/ai/STATE.yaml` yet?** A fresh clone doing hand-implementation (no
loop, no ride) has no `docs/ai/STATE.yaml` until something creates one — `/aai-pr`'s
branch-guard precondition fails closed on this and names the fix in its own
error, but the two commands are: `node .aai/scripts/check-state.mjs --repair`
(creates `docs/ai/STATE.yaml` from the tracked template) then
`node .aai/scripts/state.mjs set-focus --type <type> --ref <ref-id> --path <primary-path>`.

**Example:**
```bash
/aai-pr

# 1. Derives the in-scope file list from STATE.yaml + the frozen spec
#    (code_review.scope, worktree.inline_review_scope, spec Links)
# 2. Stages ONLY in-scope paths — git add <path> per file
# 3. Staged-vs-scope audit: git diff --cached --name-only must equal the
#    scope list (plus expected companions: docs/INDEX.md, review reports,
#    CHANGELOG.md) or it ABORTS and resets the offenders
# 4. Adds a CHANGELOG.md entry for feat/fix scopes
# 5. Conventional commit referencing the ref id, push, gh pr create
#    with the PR body template (Summary / Scope / Spec-AC table /
#    Review status / Test evidence / Links)
# 6. Reports the PR URL and STOPS
```

**What it refuses to do:**
- `git add -A`, `git add .`, `git commit -a` — forbidden (that is exactly how
  unrelated in-flight files end up in a feature commit)
- Commit before validation PASS + review pass/waived + your explicit
  confirmation
- `gh pr merge`, PR approval, or auto-merge — merging is yours, after your
  own review
- Force-push or history rewrites of a pushed branch

#### Deterministic close ceremony (`close-work-item.mjs`)

**What:** Closing a work item — flipping `status` to `done`, stamping the PR and
commit into `links`, emitting the close event set, and confirming the audit
agrees — used to be hand-improvised prose that agents got subtly wrong (missed
flips, wrong event ref form, un-emitted `ac_evidence`). `.aai/scripts/close-work-item.mjs`
(CHANGE-0037 / SPEC-0053) mechanizes it so a close is **correct by construction**.
The loop's Validation and PR ceremonies now run it automatically — **operators no
longer hand-edit frontmatter or hand-emit close events.**

**What it does, in one transaction:**
1. **Resolves** each doc by its frontmatter slug `id` (the same two-pass scan the
   docs-audit gate uses). Zero or more-than-one match → **fail-closed** usage
   error (exit 2) naming every candidate; it never guesses on an ambiguous or
   duplicate id.
2. **Flips status** off the doc's *actual* on-disk value: `draft` /
   `implementing` / `accepted` → `done`. `done` is a no-op (idempotent); any
   other terminal status (`deferred` / `rejected` / `superseded`) is refused —
   it never silently reopens or repurposes a doc.
3. **Stamps** `links.pr` and `links.commits` (append-if-absent, deduped).
4. **Emits the complete close event set** via `append-event.mjs`, each keyed on
   the doc's **slug `id`** (never the numbered file id — docs-audit matches
   identity on `fm.id`): `doc_lifecycle` (only on a real transition),
   `work_item_closed`, and `ac_evidence --commit <sha>` (for both the primary
   doc and a paired `--spec`). Status-flip is written first, so a still-open doc
   can never carry a `work_item_closed` event mid-close.
5. **Regenerates `docs/INDEX.md` and self-verifies against the REAL docs-audit
   engine** — every closed ref must classify `tracked-done` / aligned with no
   `missing-close-telemetry`.
6. **Rolls back on any drift:** if the self-verify finds a problem, it restores
   every mutated doc byte-for-byte, truncates `EVENTS.jsonl` back to its
   snapshot length, regenerates the INDEX, and exits non-zero. No half-closed
   doc is ever left on disk. It is idempotent — re-running on an already-closed
   item does nothing.

**Grammar:**
```bash
node .aai/scripts/close-work-item.mjs \
  --ref <slug> --pr <N> --commit <sha> \
  [--spec <spec-slug>] [--review <pass|waived|none>] [--dry-run]
```
- `--ref <slug>` — the primary work-item doc's frontmatter `id` (required).
- `--pr <N>` — PR number stamped into `links.pr` (integer, required).
- `--commit <sha>` — delivery commit for `links.commits` and the `ac_evidence`
  event (required).
- `--spec <spec-slug>` — optionally close a paired spec in the **same**
  transaction (both resolve up front; either failure aborts before any write;
  a self-verify failure rolls **both** back).
- `--review <pass|waived|none>` — the `code_review` token for `work_item_closed`
  (default `none`). The validation token is not a flag: it is read from
  `last_validation` in `docs/ai/STATE.yaml` and is `pass`, `waived`, `fail`,
  `not_run`, or `unknown` when STATE proves nothing for this item. It never stops
  a close.
- `--dry-run` — print the planned mutation and event set as JSON, write nothing.

**Exit contract:** `0` closed (or nothing to do); `1` self-verify failed after a
real close (rolled back) or an internal error; `2` usage error — bad flag, an
unresolvable / ambiguous / duplicate id, or a non-done-terminal status (nothing
written).

#### `/aai-release`
**What:** Previews or completes a versioned release. The shell and PowerShell
frontends roll all root `CHANGELOG.md` unreleased sections on an isolated
release branch. Owner confirmation pushes and binds its release PR, waits for
required checks, merges that exact head, verifies CI's tag and release body,
and cleans up safely. See [Release completion](product/release-command-finish.md)
for the development status and platform evidence limits.

**Example:**
```bash
/aai-release --dry-run --version v1.2.3
/aai-release --confirm --version v1.2.3
/aai-release --confirm --version v1.2.3 # resume unfinished stages
/aai-release --confirm --no-remote    # local cut; remote finish skipped
/aai-release --confirm --since aai-adopt # first release: audit only commits after a baseline
```

**Safety and recovery:** Bare invocation and dry-run make zero writes;
dry-run wins alongside confirm. Versions default to UTC CalVer `vYYYY.MM.DD`.
A remote preview refuses if the observed base object is unavailable and prints
a fetch-before-preview remedy. Confirm audits the authoritative remote base
snapshot before creating release refs or a PR, including executable-mode
changes. Missing notes or missing required history/metadata refuse.
`--since <ref>` (PowerShell `-Since <ref>`) sets an audit baseline for a first
release on existing history: commits reachable from it are not audited, a newer
release tag still bounds the audit, and an unknown or unrelated ref refuses.

Confirmation authorizes only the bound release PR/head, with all required
checks passing and no auto/admin bypass. Repeating the printed explicit version
resumes missing stages; if the base moved, that same version is re-cut on the
new base (re-audit, rollup, release-preflight, leased push, same PR). A base
move seen after the CI wait refuses `base-moved` and the next run re-cuts. A
merged PR, a published tag or a rewritten base is never re-cut. The final base observation and GitHub merge
are separate: a base push in between may enter the merge unseen. The command
does not promise atomic base pinning or rollback of a merged PR/published tag.

Cleanup uses a remote head lease and safely advances an available registered
base checkout while preserving unrelated caller bytes. No base checkout is a
named skip. No-remote skips remote completion; repositories without
`release.yml` receive a manual-tagging skip. The client never publishes tags
or releases directly.

**Release notes for pull requests:** `release-notes-gate.mjs` requires a shipped-surface change to add nonempty rollable unreleased notes, or to include `no-notes: <reason>` in the PR body. User-facing documentation counts as shipped: `README.md`, `AGENTS.md`, `CLAUDE.md`, `CODEX.md`, `GEMINI.md`, `SKILLS.md`, the user guide (`docs/USER_GUIDE.md`) and the product pages (`docs/product/`); other docs, the changelog and test-only changes are exempt. Old unchanged notes, empty scaffolds, and blank reasons do not pass. `/aai-pr` runs the gate on the staged patch and the final proposed body. CI checks the PR commit range and body as data. An operator may mark the `release notes` job required. AAI does not change branch protection.

---

#### `/aai-ship`

**What:** Takes a stated need end-to-end autonomously — intake, planning, implementation, validation, review, product docs — opens the pull request on validation PASS with the review gate satisfied (no question asked), and before the ride starts the intake asks you to confirm its scope; it pauses at exactly one checkpoint, at the merge.

**When to use:**
- You can describe the need in a sentence and want the whole pipeline run for it
- You do not want to dispatch each role by hand

**Example:**
```bash
/aai-ship "the release notes should name the PR that shipped each change"
```

**Note:** It never merges. The one checkpoint sits at the merge: the pull request is already open, and the merge button stays yours.

### 4. Quality & Validation

#### `/aai-validate-report`
**What:** Validates work and generates report with screenshots.

**When to use:**
- End of feature development
- Before sharing results
- Evidence collection

**Example:**
```bash
/aai-validate-report

# Output:
✅ Report: docs/ai/reports/validation-20260308T100000Z.md
✅ Latest alias: docs/ai/reports/LATEST.md
📸 Screenshots: 3 files
```

**Includes:**
- Test results
- Screenshots
- Metrics
- Pass/fail status

**Outcome backcheck:** A Validation PASS report also includes one
`aai-outcome-v1` block. It inventories the material constraints from the
original request, links each one to a source citation and observed evidence,
and records the result. Before a PASS is handed off, AAI re-checks the report,
source and evidence bytes. A missing or stale report, an omitted or weakened
constraint, a changed local target, a preview without required read-back, or a
wrong persistence target keeps the result from becoming PASS. Repository-only
work needs only repository evidence; do not add GUI, account, or persistence
fields that do not apply.

**Storage policy:**
- Output goes into `docs/ai/reports/` as local runtime evidence.
- Treat that folder as ephemeral and uncommitted.
- If the validation result changes project knowledge or delivery state, promote the durable summary into:
  - `docs/specs/`
  - `docs/decisions/`
  - `docs/knowledge/`
  - `docs/archive/analysis/`

#### `/aai-code-review`
**What:** AI-powered code review for security, performance, style.

**When to use:**
- Before committing
- Reviewing PRs
- Security audits

**Example:**
```bash
/aai-code-review                   # Review local changes (clean diff scope)
/aai-code-review --pr 42           # Review a GitHub PR's diff
```

**One pass, two verdicts (SPEC single-dual-verdict-review):**
- spec_compliance: pass|fail — diff vs the frozen AC table, per-AC citations
- code_quality: pass|fail — real defects with file:line + failure scenario
- cannot_verify: mandatory list of claims the diff alone cannot substantiate

**Finding severity:**
- BLOCKING: must fix before merge (fails the verdict)
- NON-BLOCKING: needs a disposition (remediate or promote — warnings policy)

#### Quality gates & optional advisory skills

Two **gates** (apply a discipline before you claim something is done) and three
**advisory** skills (score/clean/clarify — advisory only, they never block):

- **`/aai-verify`** — the verification-before-completion gate. Before ANY
  completion claim (Implementation hand-off, TDD GREEN, Validation verdict),
  apply IDENTIFY → RUN → READ → VERIFY → then CLAIM. No "done" without having
  run the thing and read the result.
- **`/aai-debug`** — the systematic-debugging root-cause gate. For any failing
  test, bug, or validation finding, apply READ → REPRODUCE → ISOLATE →
  FIX-AT-CAUSE. No fix without an identified root cause (no symptom patches).
- **`/aai-scout`** *(advisory)* — optional readiness score before implementation:
  0–100 over five dimensions (scope clarity, pattern familiarity, dependency
  awareness, edge cases, test strategy) with a GO/HOLD advisory at 70. Never blocks.
- **`/aai-deslop`** *(advisory)* — optional, after implementation and before code
  review: remove AI slop, scoped by `--diff` (current diff) or `--all`
  (`.aai/`'s scripts and system config only, not the whole `.aai/` tree —
  class-4 unrequested-surface only) —
  neither is a default, ask-and-stop if the scope is not named — obvious
  comments, defensive try/catch on trusted paths, premature abstraction,
  unrequested features, annotations on untouched code. Behavior must stay
  unchanged (suite still passes).
- **`/aai-interrogate`** *(advisory)* — optional at spec freeze (or when a plan
  feels underdetermined): walk open decisions one question at a time, each with a
  recommended answer; codebase-resolvable ones are inferred silently, and every
  decision is appended to `docs/ai/decisions.jsonl`.

```bash
/aai-verify        # gate a completion claim with evidence
/aai-debug         # root-cause a failing test before fixing
/aai-scout         # readiness 0-100, GO/HOLD at 70 (advisory)
/aai-deslop        # strip AI slop, --diff or --all scope (ask-and-stop if neither given, advisory)
/aai-interrogate   # resolve open spec decisions one at a time (advisory)
```

#### `/aai-docs-audit`
**What:** Docs hygiene and drift detection (RFC-0002). Classifies every
prefixed doc under `docs/` and compares what each doc claims (frontmatter
`status`, AC Status table) against reality (commits via
`git log --grep="<DOC-ID>"`, `ac_evidence` events in EVENTS.jsonl).
Reports only — never edits a doc unless you approve each change in
remediation mode.

**When to use:**
- Periodic docs hygiene review (weekly, or before a release closeout)
- After inheriting or merging a large docs backlog ("what is actually
  implemented and what is not?")
- First run after `/aai-update` in a project that never audited its docs
- When a backlog row says Done but you do not trust it

**Example:**
```bash
/aai-docs-audit                    # full audit, digest in chat
/aai-docs-audit remediate          # interactive cleanup, per-item approval
/aai-docs-audit verify CHANGE-048  # semantic check of one doc's ACs
                                   # against the actual code (expensive;
                                   # one doc per invocation)

# Direct engine calls:
node .aai/scripts/docs-audit.mjs --list      # per-doc classification table
node .aai/scripts/docs-audit.mjs --check     # CI gate (exit 1 on hard fails)
node .aai/scripts/docs-audit.mjs --quick     # cheap counts, no git probes
node .aai/scripts/docs-audit.mjs --path docs/specs   # scope to a subtree
node .aai/scripts/docs-audit.mjs --gate SPEC-0011    # close-time gate (below)
node .aai/scripts/docs-audit.mjs --lint-body         # body-lint digest (below)
```

**Close-time gate (`--gate <DOC-ID>`, SPEC-0011):** an offline structural
predicate over one doc's AC Status table, run **before** a `status: done`
flip. It fails (exit 1) on: missing AC Status table, a non-terminal row, a
done row with empty Evidence, or an invalid Review-By method. Exit 0 = pass,
exit 2 = the id resolves to no scanned doc. The loop runs it automatically
(VALIDATION done-flip, METRICS_FLUSH, wrap-up advisory, and the implementer's
pre-handoff self-check); run it yourself before hand-closing a doc:
```bash
node .aai/scripts/docs-audit.mjs --gate CHANGE-0007
# GATE PASS: AC Status table complete ...        (exit 0)
# GATE FAIL — the AC Status table is not reconciled:   (exit 1, reasons listed)
```
`--gate-file <file>` gates an explicit file path instead of resolving by id —
this is what the pre-commit hook uses on the materialized STAGED blob, so a
clean worktree copy cannot mask a dirty staged one.

**Body lint (`--lint-body`, SPEC-0013):** three rules over governed docs —
stray tool markup (`</content>`, `<result>` and friends), unbalanced code
fences (a fence still open at EOF), and leftover template placeholders.
Fenced blocks and inline code spans are masked first, so documentation that
*quotes* such markup (like this guide) is never flagged. Report-only by
default; `--strict` promotes findings to exit 1. `--lint-body-file <file>` is
the pure single-file predicate (exit 1 findings / 0 clean / 2 unreadable),
again used by the pre-commit hook against staged content.

For fast feedback on the body-lint parser alone, run the direct Node cases:

```bash
bash .aai/scripts/aai-run-tests.sh node --test tests/skills/lib/docs-audit-body.test.mjs
```

For the complete docs-audit skill suite, including CLI rendering, hooks,
predicates and corpus checks, run:

```bash
AAI_TEST_PARALLEL=1 bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-docs-audit
```

For bounded local runs, set `AAI_TEST_TIMEOUT=120` for the direct command and
`AAI_TEST_TIMEOUT=900` for the skill suite. The direct cases use in-memory
Markdown strings and do not replace the broader audit suite. The
[body-lint test pilot](analysis/docs-audit-node-test-pilot.md) records the
five-pair focused measurement and the separate one-off integration checks.

**What the audit now reports** (report-only verdicts, never hard-fail):
- `missing-close-telemetry` — a done doc with no `work_item_closed` close
  event in EVENTS.jsonl (close events — `work_item_closed`,
  `code_review_completed` — are appended via `append-event.mjs` at closeout)
- `review-claim-unbacked` — a `Review-By: code-review` claim with no
  corroborating event or report artifact
- near-miss AC table WARNING — an almost-canonical table (e.g.
  `Evidence (TEST)` columns, non-canonical headings) is called out explicitly
  instead of being silently misread
- `duplicate-doc-id` — two (or more) scanned docs share the **same frontmatter
  `id`** (SPEC-0057). Because AAI matches doc identity on `fm.id`, colliding ids
  let events, close telemetry, and audit verdicts land on the wrong doc, so the
  audit surfaces every collision (id + the paths that share it). This is a
  **verdict-only** finding: it moves the digest verdict to **NEEDS-TRIAGE** but
  the **`--check` / CI exit stays 0** (it is not a hard fail). **Remediate** by
  renaming the offending spec's id to the collision-proof `spec-<slug>` form
  (see the spec-lint note below) and backfilling any telemetry that was written
  under the shared id.

**Reading the verdicts:**
- `tracked-done` — doc says done and evidence agrees (implemented)
- `tracked-open` — legitimately in progress (draft/implementing/frozen)
- `probable-false-done` — doc claims done, evidence disagrees
- `probable-stale-open` — open doc untouched past `stale_after_days`;
  possibly shipped elsewhere and never closed
- `probable-false-open` — open doc (draft/implementing/accepted) whose
  delivery is already evidenced (a later feat/fix/chore commit mentioning it,
  an `ac_evidence` event, a `work_item_closed` event, or a fully terminal
  evidenced AC table — a done row's Evidence cell counts even when it also
  cites a `docs/ai/tdd/` proof log, as long as it also carries a
  delivery-grade citation: a git-verified commit hash or a PR reference);
  confirm delivery, then run the close ceremony. After a reopen, a commit that
  changes only records does not count as delivery: issue, spec, requirement,
  RFC and release documents, `docs/ai/` except its `.yaml` files, and the
  `docs/INDEX*.md` pages
- `probable-partial` — spec marked done without the mandated AC table
- `orphan` — doc without canonical frontmatter (new ones fail `--check`)

**Configuration** (`docs/ai/docs-audit.yaml`, committed; without it the
audit runs report-only and nothing hard-fails):
```yaml
legacy_until_date: 2026-06-12   # docs first committed before this soft-warn;
                                # newer/untracked docs hard-fail --check
stale_after_days: 90            # open doc with no activity for this long
                                # becomes a stale candidate
plan_scan_mode: lenient         # docs/plans/** without frontmatter are
                                # operator plan files, not orphans
                                # (strict: flag them as orphans)
scan_exclude: []                # extra path globs to skip
backlog_globs: []               # operator plan files to cross-check Done
                                # claims against (read-only)
review_by_methods: []           # extra Review-By method labels beyond
                                # TDD/Loop/code-review/manual/deferred/
                                # PlaywrightSuites/Validation/...
category_prefixes:              # filename segments treated as scopes,
  - PHASE                       # not IDs (DECISION-PHASE-0-scope ->
  - MILESTONE                   # unique slug ID + scope PHASE-0)
  - EPIC
close_gate: report-only         # report-only | enforce — pre-commit hook
                                # behavior when a STAGED status:done flip
                                # fails --gate-file: warn vs abort commit
body_lint: report-only          # report-only | enforce — same for staged
                                # governed docs failing --lint-body-file
docs_ai_canon_extra: []         # extra names allowed as DIRECT children of
                                # docs/ai/, on top of the vendored
                                # .aai/system/DOCS_AI_CANON.list
```

**docs/ai canon.** The audit enumerates the direct children of `docs/ai/`
against `.aai/system/DOCS_AI_CANON.list` (the vendored inventory of allowed
dirs and files). Anything else is reported as a non-canonical entry with a
remediation hint — an invented `docs/ai/hitl/` is told that HITL decisions
belong in `docs/decisions/DECISION-*.md`, a run-output dir is told to move
under `tdd/`, `validation/` or `reports/`. The class is **report-only**: it
adds a `- docs/ai non-canonical: N (…)` summary line and a detail section
(both only when N > 0, so clean repos are byte-identical), and never changes
the verdict or the exit code. It runs under `--quick` too. Register a
legitimate project-specific entry in `docs_ai_canon_extra:` rather than
editing the vendored list, which `/aai-update` overwrites.

The two gate keys are consulted by the **callers** (the AAI pre-commit hook
and the closeout skills), not by the script — `--gate`/`--lint-body-file`
always return the raw predicate exit code. Under `report-only` (the default,
also when the key or file is absent) the hook prints a warning and lets the
commit through; under `enforce` it aborts the commit. Either way the hook
checks the **staged blob**, not your worktree.

**Three modes, three questions:**
- audit (default) — "do recorded claims still match the traces?" (script:
  frontmatter/AC table vs commits and EVENTS; cheap, repo-wide)
- remediate — "fix the metadata I approve" (frontmatter, statuses, AC rows)
- verify — "is this claim actually true in the code?" (agent reads each AC,
  probes the codebase, runs existing tests; expensive, one doc at a time;
  `implemented` requires positive evidence — path:line or a passing test)

**Typical retro-cleanup workflow:**
1. Create the config with `legacy_until_date` set to today.
2. `/aai-docs-audit` — read Orphans + Drift report (each row carries
   evidence and a suggested next step).
3. `/aai-docs-audit remediate` — approve fixes item by item; every applied
   change is logged to EVENTS.jsonl.
4. For docs where you do not trust the claims at all (probable-false-done
   with N acceptance criteria), `/aai-docs-audit verify <DOC-ID>` — the
   agent reconciles each AC against the code and you approve the result.
5. Re-run until CLEAN; wire `--check` into CI to keep it that way
   (template: `.aai/templates/DOCS_AUDIT_TEST_TEMPLATE.md`).

**Where it runs automatically:**
- Intake saves are gated (`--check --strict --path <artifact>`)
- Every `/aai-loop` tick surfaces counts (`--quick`, never blocks)
- `/aai-doctor` CAT-11 reports docs hygiene state

---

#### Doc-number reservation & merge guard (CHANGE-0035 / SPEC-0047)

**What:** `.aai/scripts/allocate-doc-number.mjs` reserves the candidate
`TYPE-NNNN` number **in origin** before renaming the local DRAFT, so two
clones racing to allocate the same number can never both win.

**How it works:**
- The allocator creates a create-only ref
  `refs/aai/docnums/<TYPE>-<NNNN>` in `origin` before stamping/renaming the
  local DRAFT (`git push --force-with-lease=<ref>: origin <unique-commit>:<ref>`).
  Single refs need no atomic-push support. Default coupled families add
  `--atomic` to claim every member together. Ref existence is the semaphore;
  the unique commit identifies the attempt during recovery.
- Candidate numbers are computed over a union of local docs, the base ref,
  ALL fetched `origin/*` branch trees, and existing reservation refs — a
  number taken only on an unmerged origin branch (or held by a naked
  reservation ref) is never re-granted.
- If the push is rejected (the ref already exists), the allocator retries
  the next free number (capped at 50 attempts).
- **Offline / no push permission:** allocation still proceeds, but the doc's
  frontmatter is stamped `number_reserved: false` and a WARNING is printed
  (fail-open with a visible tax, never a silent collision). Complete the
  reservation later:
  ```bash
  node .aai/scripts/allocate-doc-number.mjs --reserve --path docs/issues/CHANGE-0042-my-topic.md
  ```
  Success removes the `number_reserved` line; if the ref now exists (someone
  else claimed it in the meantime), the command exits 4 naming the
  collision — re-run allocation to get a fresh number.

**Merge guard (`--guard`, two NEW predicates on top of the existing
no-DRAFT / duplicate-number checks):**
- **Cross-branch collision** — a staged governed doc's `TYPE-NNNN` already
  exists on the base ref (`--base-ref`, default `origin/main`; CI passes the
  PR's target branch) under a DIFFERENT slug `id` → exit 4.
- **Unreserved marker** — any governed doc still carrying
  `number_reserved: false` → exit 4, naming the doc and the `--reserve`
  command to complete it.

Both predicates ride the existing `doc_number_guard` dial in
`docs/ai/docs-audit.yaml` (`enforce` | `report-only`) and the existing
pre-commit host / CI wiring — no new wiring point.

**Coupled doc families (optional):** declare families that should share ONE
counter in `docs/ai/docs-audit.yaml`:
```yaml
coupled_families:
  - CHANGE+SPEC-CHANGE
```
Next-free is then computed over the UNION of taken numbers across every
member of the group, and the reservation push covers ALL member refs in one
atomic push (all-or-nothing — a collision on ANY member retries the whole
set). AAI core ships this key ABSENT; this repo does not enable coupling.
Links-based pairing (frontmatter `links:`) remains the authoritative pairing
model — coupling is additive.

**Azure Repos:** Azure Repos does not advertise atomic push, so on Azure
every `git push --atomic` stops in the git client with `fatal: the receiving
end does not support --atomic push` before any ref is sent. The git-lfs line
`Locking support detected on remote` printed just before it is an advisory,
not the cause. When the project's platform resolves to Azure, the allocator
therefore reserves without `--atomic`: one create-only push per ref, in
sorted ref order. A coupled family that collides part-way deletes the refs it
already claimed in that attempt (only while they still point at its own
reservation commit) and retries the whole family at the next number only
when every owned claim is confirmed released. Failed or uncertain cleanup
leaves a provisional allocation and names the affected ref. The
platform resolves to Azure when `docs/ai/pr-config.yaml` records
`platform: azure` (use this for an Azure DevOps Server on its own hostname),
or, with no record, when `origin` is a `dev.azure.com`, `ssh.dev.azure.com`
or `*.visualstudio.com` URL. Every other platform keeps the transport
described above. When the Azure push is refused for another reason, the
warning quotes the remote's own lines verbatim, leaves out the git-lfs
advisory (and says so) and masks credentials in URLs. A doc stamped
`number_reserved: false` by the earlier failure completes with
`node .aai/scripts/allocate-doc-number.mjs --reserve --path <doc>`; the merge
guard then passes.

**Network deadlines and recovery:** Every allocator push, fetch and
`ls-remote` has a separate 30000 ms deadline. Set
`AAI_DOCNUM_NETWORK_TIMEOUT_MS` to an integer from 1 through 300000 to change
it; invalid values warn and use 30000. A timeout can mean the server accepted
the push: the allocator queries the exact attempted refs and compares their
SHAs with its unique reservation commit. Confirmed ownership succeeds;
confirmed foreign claims may advance to the next number after safe cleanup.
Missing, mixed or inconclusive outcomes remain provisional. Azure rollback
checks ownership before each SHA-leased delete and rechecks failed releases.
An unresolved timeout never clears `number_reserved: false` through `--reserve`.
Several bounded calls can make the complete operation exceed one deadline.

**Scan cost in a large repository:** The allocator fetches `origin` without tags
and without submodule recursion, and names a failed or timed-out fetch in a
`WARNING` (it then scans the locally known `origin/*` branches; reservation refs
are still queried live). It reads the governed `docs/` trees of every
`origin/*` branch through a few `git cat-file` batches instead of one `git
ls-tree` per branch and directory, so the number of Git processes no longer
grows with the branch count. `--no-page-regen` numbers the draft without
regenerating the index, overview and user-guide pages; `intake-doc-submit.mjs`
passes it because it regenerates those pages itself.

**Slug-handle discipline lint (report-only, never blocks):**
```bash
node .aai/scripts/spec-lint.mjs --slug-handles
```
Warns when a session-artifact filename (`docs/ai/reviews/`,
`docs/ai/reports/`, `docs/ai/briefs/`, `tests/`) embeds a governed
`TYPE-NNN(N)` token with no corresponding numbered doc yet — a nudge to keep
using the slug (`CHANGE-036-review.md`) instead of baking in a number before
it is confirmed reserved.

---

#### Spec structure lint (`spec-lint.mjs`) — `spec-id-shape` & the `spec-` id convention

**What:** `.aai/scripts/spec-lint.mjs` is a deterministic, **report-only**
structural lint for `docs/specs/**` (AC-id uniqueness/sequence, status tokens,
Test-Plan → Spec-AC mapping, `ceremony_level` enum, and more). It runs as an
advisory line at spec freeze and in Validation. **The precise contract:**
spec-lint itself never writes a file and never blocks anything — but
`spec-freeze.mjs` reads a **named subset of spec-lint's rules as freeze
preconditions** (`ac-without-test`, `frozen-without-strategy`,
`unresolved-clarification`) and refuses the freeze at exit 3, writing nothing,
when one of them fires. Every other rule stays purely advisory.

```bash
node .aai/scripts/spec-lint.mjs                 # all docs/specs/**/*.md (type: spec)
node .aai/scripts/spec-lint.mjs --path <file>   # lint exactly one file
node .aai/scripts/spec-lint.mjs --json          # machine-readable
# Exit: 0 clean | 1 findings | 2 usage error
```

**The `spec-id-shape` finding + the `spec-` id convention (SPEC-0058):** a
spec's frontmatter `id` must be **`spec-<change-slug>`** (or the legacy numbered
`SPEC-NNNN` form) — **never a bare slug**. A bare slug collides with the id of
the change/issue the spec came from (both would be, e.g., `my-feature`), which
is exactly the `duplicate-doc-id` collision the audit flags above. `spec-lint`
catches it at freeze:
```yaml
# spec frontmatter — WRONG (bare slug, collides with its change id):
id: docs-audit-duplicate-doc-id
# RIGHT (spec- prefixed, cannot collide):
id: spec-docs-audit-duplicate-doc-id
```
A `type: spec` doc whose `id` is neither `SPEC-NNNN` nor `spec-`-prefixed
produces:
```
[spec-id-shape] spec id "docs-audit-duplicate-doc-id" is a bare slug
  (neither the numbered SPEC-NNNN form nor a spec-<slug> id) — rename it to
  spec-<change-slug> so it cannot collide with its change/issue id
```
(An empty/missing id is docs-audit's boundary, not this check's.)

**The `strategy-evidence-mismatch` finding — evidence scales with the strategy
(CHANGE-0122):** what a spec may DEMAND follows the implementation strategy it
recorded. `tdd`/`hybrid` owe a stored RED artifact plus the full matrix
(unchanged); `direct` owes targeted regression tests green plus the scoped
diff — **no stored RED artifact**; `untested` owes the recorded rationale plus
the scoped diff. When a `direct`/`untested` spec's evidence-bearing sections
(AC Status, AC Mapping, Test Plan, Verification, Evidence contract) still
demand a RED log/artifact/proof, a `docs/ai/tdd/` path, `tdd-evidence-check`,
or a TDD cycle, spec-lint says so at freeze instead of review discovering it
three agents later:
```
[strategy-evidence-mismatch] implementation strategy is "direct" but
  "## Verification" demands stored RED / TDD-cycle evidence: "..." — a direct
  ride owes targeted regression tests green + the scoped diff, not a stored
  RED artifact
```
The strategy is read from the spec's own `- Strategy:` line (or frontmatter
`strategy:`); a caller that knows STATE's value can pass it explicitly:
```bash
node .aai/scripts/spec-lint.mjs --path <spec> --strategy direct
```
Per-strategy guidance rows (the `### Evidence by strategy` table
SPEC_TEMPLATE ships) and sentences that explicitly waive the artifact never
fire it, and an unknown or `undecided` strategy fails **open** — no finding.

**Mark it, do not assert it — the clarification marker (CHANGE-0144):** a spec
vocabulary with no way to say *"I could not verify this"* makes an unverified
claim read exactly like a verified one. The canonical marker is one spelling,
written where the claim would go:

```
[NEEDS-CLARIFICATION: does the close gate read this field, or only the index?]
```

Hyphenated, uppercase, bracketed, **case-sensitive**, and matched on the
opening token — a bare `[NEEDS-CLARIFICATION]` or an unterminated one still
counts (fail closed). Lowercase, the spaced upstream spelling
(`NEEDS CLARIFICATION`) and ordinary prose are **not** markers.
**Resolution is deletion:** answer the question, write the answer as the claim,
and remove the marker — there is no "resolved" annotation form, so every
resolution is a diff hunk a reviewer can read.

Three rules fire, on **in-flight documents only**
(`draft`/`proposed`/`accepted`/`implementing` — a terminal doc is history):

| Rule id | Severity | What it says |
|---|---|---|
| `unresolved-clarification` | **BLOCKING at freeze** | one finding per live marker, with its 1-based line and the question text; `spec-freeze.mjs` refuses at exit 3 and writes nothing |
| `clarification-cap-exceeded` | advisory | more than **3** markers in one document: one finding at the fourth, naming the count, the cap and the trim order |
| `ac-vague-term` | advisory **forever** | an AC Status **Description** cell carrying `scalable`, `secure`, `robust` or `quickly` (whole word) |

Trim to the cap in this priority order:
`scope > security/privacy > UX > technical detail`.
And never spend a marker on one of the five **DON'T-ASK defaults** — this repo already decided each, so asking is pure ceremony:

| # | Never ask about | The recorded default |
|---|---|---|
| 1 | data retention | every durable artifact is an append-only plain file (Constitution art. 3) |
| 2 | performance budgets | acceptance criteria here are pass/fail command observables, not SLOs |
| 3 | error handling | degrade gracefully with an explicit report, fail fast with context (art. 4) |
| 4 | auth / authorization | there is no auth surface; the CLI inherits your `gh auth` session (art. 7) |
| 5 | integration patterns | `docs/TECHNOLOGY.md` is the contract — read it, never ask |

**Specimens are exempt.** A marker inside a fenced code block or an inline code
span is documentation, not an occurrence — which is how this section, the spec
and the test fixtures can name the vocabulary without flagging themselves. The
mask that produces the exemption replaces the hidden characters with spaces but
**preserves newlines and `|`**, so no line number and no table cell count moves,
and it feeds only these three rules.

`fast` is deliberately **not** in the vague-word list. Measured: in this corpus
`grep -rInE '^\|.*\bfast\b' docs/specs/*.md` returns 12 table rows across 6
specs and all 12 are domain vocabulary ("fails fast", "fast path", "LANE
fast") — a 12/12 false-positive rate, zero true positives. The row count moves
with the corpus; the zero-true-positive result is the part that decides. Any future word must
clear the same measurement.

**What this gate does NOT catch — read this before trusting it:**

1. **A confident false assertion is invisible.** The defect that motivated the
   change (CHANGE-0140 asserted that only `aai-feedback-status.mjs` survived,
   when all three feedback engines exist) carried **no marker**, so it passes
   every rule here, cleanly. Nothing in spec-lint inspects whether a claim is
   TRUE. This is not a false-claim detector; what changes that shape is the
   authoring rule (mark it, do not guess) plus the reviewer's own verification.
2. **Resolution is not verified.** Deleting a marker satisfies the gate whether
   or not anyone answered the question. You get a visible diff, not honesty.
3. **A marker added AFTER the freeze blocks nothing** — the precondition runs
   only on a real status transition. It is reported, never enforced.
4. **Spelling variants are invisible** (lowercase, spaced, prose).
5. **Intake documents are gated by nothing automatic**: no pipeline lints
   `docs/issues/**`; point `--path` at one yourself.
6. **`ac-vague-term` reads only the AC table's Description cell** — not the AC
   Mapping bullets, not the Summary, not any narrative section.
7. **The question's quality is not judged**: a marker asking a DON'T-ASK
   question blocks the freeze exactly as hard as a good one.
8. **Backticking a marker satisfies the gate.** The specimen exemption cannot
   distinguish a genuine code specimen from a marker someone wrapped in
   backticks to make the freeze go through — verified: the spec freezes at
   exit 0 with the marker text still in the file. That escape is cheaper and
   LESS visible in a diff than deleting the marker, so treat a newly
   backticked marker in review the way you would treat a deleted one.

---

#### `/aai-docs-canon`

Consolidates **layered** documentation — where an original intake spawned a
chain of specs, sub-specs, addendums, and corrections — into a single
**canonical "current state" layer**, categorized by functional domain. Use it
when there is no single final view of what a feature does today and readers must
trace breadcrumbs across folders and superseded files (RFC-0003 / SPEC-0002).

`/aai-docs-audit` keeps the *existing* doc set honest; `/aai-docs-canon`
*restructures* it into a working reference. They compose: audit first, then
canonicalize.

**Two phases (human gate between them):**
```bash
# Phase 1 — analyze + propose (writes nothing under docs/canonical|_archive)
node .aai/scripts/docs-canon.mjs --phase1 [--targets docs/specs,docs/rfc]
#   builds a supersession/dependency graph, proposes an AI domain map, and
#   HALTS. Review docs/ai/docs-canon.proposal.json, then persist an approved
#   map to docs/ai/docs-canon.map.json with "approved": true.

# Phase 2 — synthesize + canonicalize (only on an approved map)
node .aai/scripts/docs-canon.mjs --phase2
#   writes one canonical doc per domain to docs/canonical/<domain>.md with the
#   five fixed layer sections (Overview/Intent · UI · Processes · Data model ·
#   Superseded decisions), moves originals to docs/_archive/ with status:
#   archived + a canonical: back-pointer, and records hashes for drift.

# Re-run drift check / resolution
node .aai/scripts/docs-canon.mjs --drift            # report drifted domains (exit 1 if any)
node .aai/scripts/docs-canon.mjs --phase2 --resync  # re-synthesize drifted domains from current sources
```

**What it guarantees:**
- The risky judgment call (domain boundaries) is **human-approved**; the
  mechanical merge is automated.
- Originals are never destroyed — moved to `docs/_archive/` and linked
  bidirectionally (`sources:` ↔ `canonical:`).
- Superseded docs are **harvested** into a "Superseded decisions" audit trail,
  not silently dropped.
- An unsafe approved map (one source in two domains, destination collision)
  **aborts before any file is moved** — no partial mutation.
- Re-runnable: unchanged domains are skipped; changed sources are reported as
  drift and never silently overwritten.

**Integration:** canonical docs are surfaced in `docs/INDEX.md` under a
"Canonical layer" section; `docs/_archive/` is excluded from the active
docs-audit scan, so archived docs are not mis-flagged as orphans.

---

#### `/aai-test-canon`

The test-side twin of `/aai-docs-canon` (RFC-0006 / SPEC-0008). Consolidates
tests fragmented per-change/issue (scattered across `tests/skills/`,
`tests/self-hosting/`, ...) into a single canonical "current state" suite per
functional domain in `tests/canonical/`, anchored on the approved docs-canon
domain map. Use it when no single suite answers "what does this feature's
test coverage look like today".

**Two phases (human gate between them):**
```bash
# Phase 1 — analyze + propose (writes nothing under tests/canonical|_archive)
node .aai/scripts/test-canon.mjs --phase1
#   builds a traceability matrix (test -> domain), emits a coverage-gap report
#   (acceptance criteria with no covering test), proposes a per-domain test
#   map, and HALTS. Review docs/ai/test-canon.proposal.json, then persist an
#   approved map to docs/ai/test-canon.map.json with "approved": true.

# Phase 2 — consolidate + canonicalize (only on an approved map)
node .aai/scripts/test-canon.mjs --phase2
#   consolidates each domain's tests into tests/canonical/<domain>.sh, MOVES
#   originals (tracked git move) to tests/_archive/ with a back-link, and
#   scaffolds a failing/pending RED stub for each uncovered acceptance
#   criterion — hand-off to /aai-tdd for GREEN. Verifies the canonical suite
#   still runs via existing runners BEFORE archiving; aborts otherwise.

# Re-run drift check / resolution
node .aai/scripts/test-canon.mjs --drift            # report drifted domains
node .aai/scripts/test-canon.mjs --phase2 --resync  # re-synthesize drifted domains
```

**What it guarantees:**
- Domain boundaries are human-approved (HITL gate); the mechanical
  consolidation is automated.
- Originals are never destroyed — moved to `tests/_archive/` with a
  `# Canonical:` forward pointer.
- Phase 2 never implements GREEN — uncovered criteria become RED stubs and go
  to `/aai-tdd`.
- Tests it cannot confidently map land in an `unclear` bucket and stay in
  place until you assign a domain.
- Re-runs are idempotent: unchanged domains are skipped; changed sources are
  reported as DRIFT and never silently overwritten (`--resync` resolves
  deliberately).

If `docs/canonical/` is absent (docs-canon has not run), Phase 1 degrades
gracefully and maps against raw `docs/` instead of blocking.

#### `/aai-tests-audit`

The reducing counterpart of `/aai-test-canon`: test-canon reorganises tests,
the tests audit finds the ones you can do without. It reports orphan,
duplicate, stale, never-failing and always-skipping tests with evidence, and
for each one whether removing it is proven safe (every acceptance criterion
and every mutation it catches stays covered by another test). The report
writes only its own files under `docs/ai/reports/`.

```bash
node .aai/scripts/tests-audit.mjs                      # report (read-only)
node .aai/scripts/tests-audit.mjs --propose <id>,<id>  # batch with proof
node .aai/scripts/tests-audit.mjs --approve --by "<you>"
node .aai/scripts/tests-audit.mjs --apply              # git mv to tests/_archive/
node .aai/scripts/tests-audit.mjs --verify             # full sweep + mutation gate
```

A test without proof is `suspect` and kept; a test no criterion describes is
never touched; nothing is deleted. A red `--verify` stops every later batch.
See `docs/product/tests-audit.md`.

#### `/aai-security-audit`

Reports committed secrets (files and history, rule and place only), known
vulnerabilities for the versions the repository uses, and risky shell and Node
patterns. The advisory lookup sends package names only. A part that could not
be checked makes the verdict `INCOMPLETE`.
The shell and Node patterns are best effort: an ordinary command can be missed
too, so a clean result is no proof of safety.

```bash
node .aai/scripts/security-audit.mjs                       # report (read-only)
node .aai/scripts/security-audit.mjs --offline             # send nothing
node .aai/scripts/security-audit.mjs --public flask,@babel/* # allow names no file shows to be public
node .aai/scripts/security-audit.mjs --propose <id>,<id>   # confirmed findings only
node .aai/scripts/security-audit.mjs --approve --by "<you>"
node .aai/scripts/security-audit.mjs --red <id> --test "<command>" --test-file <path>
node .aai/scripts/security-audit.mjs --green <id>          # after the fix
node .aai/scripts/security-audit.mjs --verify              # tests + full sweep
```

Secrets are never changed by the skill: rotate them at their provider. See
`docs/product/security-audit.md`.

---

### 5. Publishing & Sharing

#### `/aai-share`
**What:** Publishes Markdown documents to Cloudflare Pages.

**When to use:**
- Sharing validation reports
- Publishing documentation
- Team collaboration

**Example:**
```bash
/aai-share docs/ai/reports/LATEST.md

# Output:
✅ Published!
🔗 URL: https://aai-reports-abc123.pages.dev
```

**Supports:**
- Markdown with embedded images
- GitHub-style CSS
- Dark mode
- Mobile-friendly

**Recommended usage:**
- Share `docs/ai/reports/LATEST.md` for temporary validation review.
- Share project-owned docs for durable collaboration:
  - `docs/requirements/*.md`
  - `docs/specs/*.md`
  - `docs/decisions/*.md`
  - `docs/project-sessions/*.md`
  - `docs/research/*.md`

**Do not treat shared runtime reports as canonical docs:**
- `docs/ai/reports/` is evidence storage, not your long-term documentation source.

**Requirements (one-time):**
```bash
npm install -g wrangler
wrangler login
```

---

### 6. Metrics & Analytics

#### `/aai-live`
**What:** A locally served page (loopback only, zero LLM tokens) that refreshes itself every 5 s and shows what waits on you first, then every agent with a live heartbeat, then sessions and spend.

**When to use:**
- A ride is running and you want to see where it is without asking in the CLI
- You suspect an agent is waiting on a decision from you

**Example:**
```bash
/aai-live
# or: node .aai/scripts/aai-live-serve.mjs --port 7331
# prints http://127.0.0.1:7331/ — open it; Ctrl-C stops it
```

Stopping the server, also by closing its terminal, ends the agents you started from the page.

**Shows:**
- Waits on you: the pending `human_input` question and how long STATE has carried it
- Waits on you, intakes (links only, no buttons): **Intake pull requests waiting to merge** (open
  `codex/intake/*` PRs), **Stranded intakes** (not on main, as `intake-stranded.mjs --prs` reports them) and
  **Intakes waiting for scope confirmation** (`Confirmed by: pending`). The PRs come from `gh pr list`, read
  in the background at most once per `--live-status-interval` (off with `--no-live-status`); without `gh` or
  on a failure the section shows `Intake pull requests not shown: <reason>`
- Agents: ride, role, last heartbeat message, age (stale after 120 s, never hidden)
- Sessions and spend from the existing live-status data

**Decision options:** a parked decision shows one button per option only when
the parking role passed them structurally:
`state.mjs set-human-input --required true --question "<q>" --option "<label>" ... [--recommended <n>]`
(1 to 10 options, at most one recommended). They are stored as the
`human_input.options` list in STATE. The page never guesses options out of
the question text, and the free-text box always stays under the buttons, on
the classic page and in the project panel. A question written by an older
agent that ends in `AAI_OPTIONS [json]` is still read for one release and
shown without the marker (follow-up `fu-live-aai-options-legacy-removal`).

**Update AAI from the catalog:** Open **Run a skill** (**Spustit skill**),
choose the primary checkout and select **/aai-update**. The catalog checks
the source recorded in `.aai/system/AAI_PIN.md` and shows the installed and
source commits, check time and availability. Supported sources are
credential-free HTTPS repositories or available local Git checkouts. A check
is read-only. **Update AAI** (**Aktualizovat AAI**) is the explicit checkpoint
that applies the checked source revision to the checkout; a changed source
or pin requires a fresh check. Canonical repositories, linked worktrees and
busy checkouts explain why the action is unavailable.

The updater continues after the panel closes. **Run history** keeps its
outcome and output; restarting never retries it automatically. After success,
review `git diff`, the AAI pin and any sync conflict report, run `/aai-doctor`,
then `/aai-live restart` to load the updated server. After failure or
interruption, inspect the receipt and `git status` before a manual retry.
Updates do not commit your changes.

**Claude ship and edit allowlist:** a Claude Code run started from the panel
gets four allowed shell rules (`node .aai/scripts/*`, `bash .aai/scripts/*`,
`git *` and `gh *`) and an explicit deny on `gh pr merge`. There is
no permission bypass, and Live passes no settings flag and writes no settings
file itself. A command the
host denies is recorded and the run ends as blocked; the task card shows up to
five denied commands under the error.

**Dedicated worktree:** a ship started from a primary checkout runs in its own
linked worktree, so a second ship from the same checkout is accepted instead
of refused. A failed preparation reports the worktree error and leaves any
existing path or branch unchanged.

**Cancel and hand over:** a ship in a live state shows **Cancel run**
(**Zrušit běh**) and **Hand over** (**Předat jinam**). Cancel ends the run as
cancelled; **Hand over** ends it as handed over, for when you continue the work
elsewhere. Neither button appears once a run is cancelled, handed over, moved,
done or has a pull request.

**Progress record:** each run keeps a bounded record of recent rows (kind,
time, text), served as JSON on loopback only, so a long ship stays inspectable
without growing without limit. Showing it in the task panel is follow-up
`fu-live-run-progress-log-ui`.

**Codex ship:** a Codex ship runs in its own clone beside the repository, with
the network on, so it can commit, push and open the pull request. It cannot
write your main repository, but it can read your files and use your signed-in
GitHub account, merging included. Do not run git inside that clone; Live never
deletes it. Details: [What a Codex ship can reach](product/live-agent-dashboard-served-locally.md#what-a-codex-ship-can-reach).

**Refuses:** any `--host` beyond loopback (exit 2); a busy port (exit 1).
Explicit catalog actions can write receipts and update the selected checkout.

#### `/aai-dashboard`
**What:** Interactive HTML dashboard with metrics visualization.

**When to use:**
- Monthly reviews
- Performance analysis
- Team reporting

**Example:**
```bash
/aai-dashboard --publish

# Generates: docs/dashboard.html
# Publishes: https://aai-reports-dashboard.pages.dev
```

**Visualizes:**
- Token usage over time (line chart)
- TDD cycle duration (bar chart)
- Worktree efficiency (pie chart)
- Publishing stats (area chart)
- Skill usage frequency (horizontal bar)

#### `/aai-factory-report`
**What:** Self-contained HTML factory-efficiency report built deterministically
from the local ledgers (`docs/ai/METRICS.jsonl` + `docs/ai/EVENTS.jsonl`, zero
network).

**Shows:** four KPI families — **throughput** (what the factory delivers),
**speed** (how fast), **token cost**, and **quality** — each as an overall
rollup plus a per-ISO-week trend. The page refreshes itself at every work-item
close, so it stays a continuous overview rather than a one-off snapshot.

**When to use:**
- Weekly/monthly factory-efficiency review ("are we delivering faster or
  cheaper than last month?")
- Sharing a trend picture with stakeholders

**When to use it vs `/aai-dashboard`:** the factory report answers "how
efficiently is the factory running over time" (trended KPIs per ISO week);
`/aai-dashboard` answers "what did individual runs do" (per-run operations,
token and duration charts). Reach for the report for trends, the dashboard for
per-run drill-down.

**Example:**
```bash
/aai-factory-report

# Generates: docs/ai/factory-report.html (+ factory-report-data.json)
```

#### `/aai-merge`
**What:** The directed merge and its safe cleanup. `/aai-merge <PR>` is the one
place an agent merges, and only on your explicit word for that one PR. For an
open PR it checks the gates (open, not draft, the head you judged, green
checks, mergeable, a recorded review sweep) and prints the single pinned
`gh pr merge --squash --match-head-commit <sha>` command; the prompt runs
exactly that line. For a merged PR it proves the merge reached the base branch,
then tidies the leftovers: superseded draft copies are archived (never
deleted), the base checkout is fast-forwarded without losing your dirty files
or ledger lines, the focus is cleared only if it was this PR's work item, and
the finished worktree and local branch are removed without force. A second run
reports what is already done.

**When to use:** after you have reviewed a PR and want it merged and cleaned up
in one step, or after you merged it yourself and want the leftovers handled.
`/aai-ship` and the loop never call it.

**Example:**
```bash
/aai-merge 433
```

Remote branch deletion and drafts that differ from what was merged stay your
decision; the report lists them under `remaining`.

#### `/aai-profile`
**What:** Performance profiling and optimization suggestions.

**When to use:**
- Optimizing workflows
- Identifying bottlenecks
- Token usage analysis

**Example:**
```bash
/aai-profile aai-intake           # Profile single skill
/aai-profile --workflow           # Profile full workflow
/aai-profile --history --days 30  # 30-day trends
```

**Tracks:**
- Token usage (input/output/cached)
- Execution time
- Memory (disk usage)
- Cache hit rates

**Outputs:**
- Bottleneck detection
- Optimization suggestions
- Performance trends

---

#### `/aai-overview`

**What:** Renders a plain-language project overview as a self-contained HTML page — what the factory has delivered, what is in progress, and what is waiting on a human decision — with links to the specs and the evidence behind each claim.

**When to use:**
- Someone outside the loop asks what this project has actually produced
- You want the in-flight and human-blocked work in one place

**Example:**
```bash
/aai-overview
```

**Note:** Generated from the local ledgers, no network. Publishable with `/aai-share`.

**Age of work:** every card shows when the item was created and how long it has been open (`created 2026-12-10 · open for 3 days`), or when it was realized and how long that took (`created 2026-12-01 · realized 2026-12-05 (4 days)`). The dates come from git history only. "Open for" counts to the date of the HEAD commit (UTC), so the same commit always shows the same numbers. A date git cannot tell, for example in a shallow clone, reads `unknown`. The same dates are in the `Work age` section of the local `docs/INDEX.audit.md`, but not in the committed `docs/INDEX.md`. See `docs/product/open-work-age.md`.

### 7. Automation & Integration

#### `/aai-auto-trigger` (deprecated)
**What:** DEPRECATED — the `.claude/triggers.json` mechanism this skill
configured has no runtime consumer, so triggers wired there never fire
(grep-proven in SPEC-0013 D8). Invoking it now explains the deprecation.

**Instead:** put trigger phrases directly into the target skill wrapper's
`description:` frontmatter (`.claude/skills/<name>/SKILL.md` plus the
`.codex`/`.gemini` mirrors) — that is the channel native skill-matching
actually reads. Example: the `aai-wrap-up` wrapper carries "wrap up",
"end session", "done for today", "hotovo", "konec", "bye" in its description.

Full notice: `.aai/SKILL_AUTO_TRIGGER.prompt.md`.

---

#### `/aai-routine`

**What:** Instantiates a vendored, agent-neutral standing routine (for example the morning scryer) for a named harness, on demand.

**When to use:**
- You want a recurring routine wired for a specific agent client
- You are setting one up deliberately, not as a side effect of anything else

**Example:**
```bash
/aai-routine
```

**Note:** On-demand only by design — it never runs from bootstrap, from sync, or from any automatic path.

### 8. Session Management (pro-workflow)

#### `/aai-doctor`
**What:** Comprehensive environment health check — broader than `/aai-check-state`.

**When to use:**
- After AAI sync or setup
- When something seems broken
- Onboarding new team members

**Hook note:**
- `[CAT-09] Pre-Compact Hook` checks whether the pre-compact helper exists and appears configured.
- Session-start hook registration is separate and user-managed; use `hooks/hooks.json` for Bash/Git-Bash or `hooks/hooks.windows.json` for native PowerShell as the template.

**Example:**
```bash
/aai-doctor

# Output:
[CAT-01] Core Files:        ✓ 7/7 present
[CAT-02] Role Prompts:      ✓ 4/4 present
[CAT-03] Universal Skills:  ✓ 21/21 healthy
[CAT-04] Dynamic Skills:    ⚠ none (run /aai-bootstrap)
[CAT-05] Knowledge:         ✓ 3 files
[CAT-06] STATE.yaml:        ✓ HEALTHY
[CAT-07] Telemetry:         ✓ 3 files
[CAT-08] Git:               ✓ clean on main
[CAT-09] Pre-Compact Hook:  ⚠ not set up

Overall: HEALTHY (2 warnings)
```

**Windows self-test, environment and agent-CLI probe (CHANGE-0135):**
Three more categories, additive to the 13 above:
- `CAT-14` Windows Self-Test — on a real Windows host with `pwsh` or
  `powershell.exe` available, runs the real `.aai/scripts/aai-run-tests.ps1`
  wrapper three times (success, timeout, induced spawn failure) and reports
  each arm; anywhere else it is a named `SKIP` that spawns nothing.
- `CAT-15` Windows Environment — reports case-colliding environment variable
  groups (the `Path`/`PATH` class of defect), installed PowerShell engines
  and versions, Git Bash candidates and which one would be picked, and the
  WSL tri-state (absent / present-no-distro / functional). Also `SKIP` off
  Windows.
- `CAT-16` Agent CLI Probe — reports `claude`/`codex`/`gemini` as PRESENT
  with their real `--version` output or ABSENT, on every platform. The four
  `SUBAGENT_PROTOCOL` capability fields (`multi_agent_backend`,
  `spawn_agent_available`, `spawn_model_catalog`, `fork_turns_supported`)
  are always reported as the literal string `UNKNOWN` with a reason — they
  are resolved at runtime inside an agent session and are genuinely not
  observable from the child process `/aai-doctor` spawns, so they are never
  guessed as true/false or inferred from which CLI happens to be installed.

`--json` adds a structured `detail` object to each of these three
categories; the default text report stays one `CAT-NN STATUS reason` line
per category with no detail lines.
`--strict` is a new opt-in flag: without it, `/aai-doctor` keeps its
existing exit code contract (0 on clean/warnings-only, 1 on any FAIL); with
it, it also exits 1 when any category is WARN, and 0 only when every
category is PASS or SKIP.

A green `CAT-14` proves the wrapper contract holds on THIS machine, right
now — it does not prove the same for a different Windows machine (different
WSL/Git-for-Windows/PowerShell state). See `docs/product/aai-doctor.md`
for the full "what it proves / what it does not" statement.

#### `/aai-replay`
**What:** Surfaces relevant past learnings before starting work.

**When to use:**
- Starting a new feature (especially similar to past work)
- Before implementation phase
- When you want to avoid past mistakes

**Example:**
```bash
/aai-replay authentication

# Output:
RELEVANT LEARNINGS FOR: authentication
From LEARNED.md:
  • [2026-03-06] Always test token expiry edge cases
From PATTERNS.md:
  • Auth endpoints: rate-limit to 5 req/min per IP
From Decisions:
  • DEC-005: Chose JWT for session tokens
```

#### `/aai-session-journal`
**What:** Creates or updates a named project discussion thread in `docs/project-sessions/`.

**When to use:**
- You want a named session you can return to later
- Multiple agents will work from subsets of information
- You want a human-readable decision trail in your working language
- You do not want continuity to depend on vendor chat history alone

**Example:**
```bash
/aai-session-journal "Authentication redesign"

# Output:
SESSION JOURNAL UPDATED
- Session: Authentication redesign
- File: docs/project-sessions/2026-07-28-authentication-redesign.md
- Index: docs/project-sessions/INDEX.md
- Next resume point: Decide whether to split auth UX from token lifecycle work
```

#### `/aai-wrap-up`
**What:** End-of-session ritual that captures learnings.

**When to use:**
- End of work session
- Before context gets lost
- After completing a feature

**Example:**
```bash
/aai-wrap-up

# Output:
SESSION SUMMARY
───────────────
Completed:
• [Feature] Password reset (REQ-010)
• [TDD] 12 tests → all green

Proposed rule: "Always test token expiry for auth features"
Add to docs/knowledge/LEARNED.md? [y/n]: y
✓ Rule added

NEXT SESSION
────────────
Suggested focus:
• Profile editing (REQ-008)
```

---

### 9. Maintenance & Testing

#### Docs index (`docs/INDEX.md`)
**What:** An auto-generated catalog of all `docs/{issues,rfc,specs,requirements,releases}/**`
documents — status, progress, overdue reviews, broken refs, orphans. The file is
marked `auto-generated, DO NOT EDIT`; never hand-edit it.

**How it stays fresh — three independent mechanisms:**
- **Intake** regenerates it automatically after saving a new artifact (so a fresh
  `CHANGE`/`RFC`/`SPEC`/… immediately appears in the index).
- **Manual** — run it any time after editing docs by hand:
  ```bash
  node .aai/scripts/generate-docs-index.mjs
  ```
- **Pre-commit hook (opt-in)** — see below. Catches `docs/` edits made *outside*
  intake (manual status changes, validation lifecycle updates, etc.).

#### Docs-index pre-commit hook (opt-in)
**What:** A `.git/hooks/pre-commit` hook that regenerates and stages `docs/INDEX.md`
on every commit that touches `docs/`. Catches `docs/` edits made outside intake
(manual status changes, validation lifecycle updates, etc.).

**Installed automatically by `/aai-update`** on a successful sync — no prompt. This
is safe: the installer is idempotent and will **not** overwrite a pre-existing
non-AAI `pre-commit` hook (it leaves a foreign hook untouched and reports it).
`/aai-doctor` reports its state (category CAT-12). You only need the commands below
to install it manually (e.g. before your first update) or to remove it.

**Install / uninstall:**
```bash
bash .aai/scripts/install-pre-commit-hook.sh            # install (idempotent)
bash .aai/scripts/install-pre-commit-hook.sh --force    # overwrite an existing hook
bash .aai/scripts/install-pre-commit-hook.sh --uninstall # remove the AAI hook
# Windows: .aai/scripts/install-pre-commit-hook.ps1 (a launcher of the same Node module)
```
Both files are launchers of one Node module, `.aai/scripts/install-pre-commit-hook.mjs`, and need Node.js 22 or later; without it they refuse and change nothing.
It refuses to overwrite a non-AAI `pre-commit` hook unless you pass `--force`. The `--uninstall` of the ref-guard is undone by the next plain install unless the guard is declined.

#### The `main` ref-guard (installed by the same command)

**The installer above writes a SECOND hook**, and `/aai-update` installs it for you
without asking — so read this before your next commit on `main`.

**What:** a `reference-transaction` hook (marker `AAI:REF-GUARD`) that
**refuses any update to `refs/heads/main`** unless `AAI_GIT_WRITE=1` is set on that
one command. Feature branches and tags are untouched; nothing changes in normal
work. It exists because branch protection stops a *push* but nothing stopped a
local `commit`, `reset --hard`, `merge` or `stash` from moving `main` under you —
and `--no-verify` walked straight past the pre-commit hook. A reference-transaction
hook runs where the ref is actually written, so it also survives nesting and
subshells.

**Where it lives:** in your repository's *effective* hooks directory — the one git
itself resolves. That is usually `.git/hooks`, but `core.hooksPath` moves it
anywhere, and a linked worktree keeps its hooks in the shared git directory rather
than beside the worktree. Do not assume a path; ask git for yours:

```bash
git rev-parse --git-path hooks/reference-transaction
```

The installer writes to exactly that path, and if it cannot leave a hook git will
actually run there, it **fails loudly instead of exiting 0** — a guard that
reports success while being inert is worse than no guard.

**What you will see** when it fires — this is the guard working, not a broken repo:

```
AAI:REF-GUARD refused this refs/heads/main update.
```

**When you genuinely mean it**, set the variable for that single command:

```bash
AAI_GIT_WRITE=1 git commit -m "..."   # deliberate, one command, not exported
```

PowerShell has no `VAR=value command` prefix syntax, so on Windows scope the
variable to a child process instead — this keeps the same "one command, not
exported" property, because `$env:` set inside `-Command` dies with that process:

```powershell
pwsh -NoProfile -Command '$env:AAI_GIT_WRITE=1; git commit -m "..."'
```

**Known limit, worth knowing before it surprises you:** the refusal stops the *ref*
update, not the work git has already done to your files. `git reset --hard` and
`git stash push` complete their worktree half and are refused only afterwards, so
your working tree can change even though `main` did not move. Check `git status`
after a refusal rather than assuming nothing happened.

**Removing it:** the `--uninstall` above removes **both** hooks.

```bash
bash .aai/scripts/install-pre-commit-hook.sh --uninstall
pwsh .aai/scripts/install-pre-commit-hook.ps1 -Uninstall   # Windows
```

`/aai-doctor` reports the guard's live state as category **CAT-17**, and it checks
the hook git would actually execute — it resolves `core.hooksPath`, verifies the
executable bit, and runs the hook to confirm it really refuses. A hook that is
present but inert is reported as **not armed**, not as a pass.

#### `/aai-test-skills`
**What:** Tests all AAI skills to ensure they work.

**When to use:**
- After AAI updates
- Troubleshooting issues
- CI/CD validation

**Example:**
```bash
/aai-test-skills

# Output:
Total:   7
Passed:  7 (100%)
Failed:  0 (0%)
Skipped: 0 (0%)
```

**Tests:**
- Dependency checks
- Skill functionality
- Integration tests
- Output validation

#### `/aai-flush`
**What:** Flushes completed metrics to METRICS.jsonl.

**When to use:**
- Manual state cleanup
- After interrupted workflows
- Metrics synchronization

**Example:**
```bash
/aai-flush

# Moves completed work from STATE.yaml to METRICS.jsonl
# Cleans up state
```

#### `/aai-docs-hub`
**What:** Generates interactive skill catalog.

**When to use:**
- Learning available skills
- Team onboarding
- Skill discovery

**Example:**
```bash
/aai-docs-hub

# Generates: docs/SKILL_CATALOG.html
# Interactive, searchable, with examples
```

#### `/aai-check-state`
**What:** Views current STATE.yaml.

**When to use:**
- Checking workflow status
- Debugging
- Understanding current task

**Example:**
```bash
/aai-check-state

# Displays:
- Current task
- Workflow phase
- TDD cycle status
- Metrics
```

#### Runtime state CLI (`state.mjs`)
**What:** `.aai/scripts/state.mjs` is the transactional writer for
`docs/ai/STATE.yaml` (SPEC-0012). All loop roles (Planning, Implementation,
Validation, Remediation, TDD, Orchestration, Metrics Flush) now mutate state
through its closed-set subcommands instead of free-text YAML edits: atomic
tmp+rename writes, integrity refusal on a corrupt STATE (exit 1), enum
validation, and comment/key-order-preserving edits.

**When you would touch it:** normally never — the loop drives it. Operator
cases: a manual HITL fix (answering a blocked question by hand), unblocking a
wedged verdict during a hand-driven remediation, or scripted inspection/setup.
Examples:
```bash
# Clear a human-input block by hand (what /aai-hitl does under the hood)
node .aai/scripts/state.mjs set-human-input --required false

# Reset a FAILED verdict block for re-validation
node .aai/scripts/state.mjs reset-block last_validation
# A pass/waived verdict is guarded — the command REFUSES to clobber it:
node .aai/scripts/state.mjs reset-block code_review
# state: reset-block: REFUSED — code_review.status is "pass" (not fail) ...
node .aai/scripts/state.mjs reset-block code_review --force   # explicit human decision only

# Record a strategy decision made outside the loop
node .aai/scripts/state.mjs set-strategy --selected tdd --rationale "operator call"
```
(`log-tick` also exists but is loop-internal — it appends to
`docs/ai/LOOP_TICKS.jsonl` and never touches STATE.)

**Strict flags:** every subcommand rejects flags outside its declared set — a
misspelled `--evidnce` fails loud with exit 2 and prints the valid set,
instead of silently dropping your data. Exit contract: 0 success (including
idempotent no-ops), 1 integrity refusal (file preserved byte-identical),
2 usage/validation error before any write.

**Rule:** never hand-edit `STATE.yaml`. If you absolutely must, run
`node .aai/scripts/check-state.mjs` afterwards (or `/aai-check-state`, with
`REPAIR:` prefix to auto-fix) before the next loop tick.

#### `/aai-hitl`
**What:** Human-in-the-loop resolver.

**When to use:**
- When autonomous loop pauses
- Answering blocking questions
- Manual decision points

**Example:**
```bash
/aai-hitl

# Reads blocked question from STATE.yaml
# Collects your answer
# Saves decision artifact
# Unblocks loop
```

#### Self-hosting contract and smoke tests
**What:** AAI develops itself with AAI. The ownership model separates three
layers so sync never clobbers project content:

- **Canonical authoring layer** (vendored, sync-managed): `.aai/*.prompt.md`, `.aai/templates/*`, `.aai/system/*`, `.aai/scripts/*`.
- **Project-generated layer** (project-owned, never overwritten): `docs/TECHNOLOGY.md`, `docs/requirements/*`, `docs/specs/*`, `docs/decisions/*`, `docs/knowledge/*`, `docs/project-sessions/*`.
- **Runtime layer** (machine-written): `docs/ai/STATE.yaml`, `docs/ai/*.jsonl`, `docs/ai/reports/**`.

See `.aai/system/SELF_HOSTING.md` for the full contract and
`tests/fixtures/target-project/` for the disposable sync fixture.

**Verify packaging (canonical repo only):**
```bash
bash tests/self-hosting/test-self-hosting-smoke.sh
# or:
powershell -ExecutionPolicy Bypass -File tests/self-hosting/test-self-hosting-smoke.ps1
```

---

#### `/aai-feedback-triage` and `/aai-feedback-upsert`

**What:** The two-step path for reporting AAI-layer problems upstream to the canonical repository.
`/aai-feedback-triage` is step 1: an offline pass that reads the local friction spool, scores and clusters the observations, and writes a LOCAL report — no network, no GitHub writes.
`/aai-feedback-upsert` is step 2: it turns those clusters into redacted, deduplicated, budget-capped GitHub issue drafts.

**When to use:**
- The AAI layer itself got in your way and the lesson belongs upstream, not in this project

**Example:**
```bash
/aai-feedback-triage
/aai-feedback-upsert          # prepare-only: writes drafts, opens nothing
```

Publishing is a separate, deliberately awkward call — one prepared draft at a time, named by its fingerprint:

```bash
node .aai/scripts/aai-feedback-upsert.mjs --publish <fingerprint> --confirm
```

**Note:** `--publish` takes the draft's fingerprint as its argument and `--confirm` is required on top of it. Omit either and nothing is published; there is no flag that opens every draft at once.

## Workflows

### End-to-end autopilot (/aai-ship)

The shortest path from a stated need to a PR is the ship autopilot:

```bash
/aai-ship "Add user profile page with avatar upload"
```

It chains intake -> loop (planning, implementation, validation, review) ->
product docs -> pull request, opened automatically on validation PASS with
the review gate satisfied (no question asked), behind exactly ONE approval
surface at the merge (scope, diff stat, evidence links, the PR URL —
merging stays operator-only); before the ride starts the intake asks you to
confirm its scope. Autopilot defaults are recorded, never
silent: the intake metrics question is skipped, and the worktree gate
auto-resolves (`optional`/`not_needed` -> inline, `recommended` ->
worktree) — except `required` recommendations and ceremony L3 scopes,
which always stop for a human. Genuine judgment calls (HITL-1..6) still
pause the ride; answer them and re-run `/aai-ship` to resume. The agent
never merges — that stays operator-only.

An opted-in **unattended** ride (`unattended=true` plus an existing
`--intake <path>` — never free text) additionally resolves its own QUALITY
questions through `.aai/scripts/unattended-gate.mjs` (RFC-0014 D1) — how to
fix a defect, worktree isolation, review findings — while any question about
scope, cost or irreversibility still parks for a human. It requires a
declared run budget up front (`preflight` refuses to start without one) and
may chain rides up to `max_prs` (default 3, cap 5) so a night yields several
pull requests to review by morning.

Two supporting surfaces:

- `/aai-overview` (or `node .aai/scripts/generate-overview.mjs`) renders
  `docs/ai/overview.html` — a plain-language page of delivered items (with
  spec/validation/review links), in-progress work, and anything waiting on a
  human decision. Publish it with `/aai-share` for stakeholders.
- `.aai/system/MODEL_ROUTING.yaml` binds dispatch tiers to concrete model ids
  (mechanical -> small/cheap, standard -> mid, premium -> top; per-role
  overrides supported, plus lane-scoped `<Role Name>@lightweight` overrides
  that win only on a ceremony L0/L1 (lightweight-lane) dispatch for that
  role — resolution order is `roles[role@lane] -> roles[role] -> tiers[tier]
  -> null`, and configs without any `@lane` key resolve exactly as before).
  Every dispatch now carries `suggested_model`; delete the file to fall back
  to tier hints only. Keep it in sync with `.aai/system/PRICING.yaml` so
  routed runs stay costable.
- Delivered user-visible scopes leave a product artifact at
  `docs/product/<ref>.md` (functional description, data model, interfaces —
  from `.aai/templates/PRODUCT_TEMPLATE.md`), so end-user documentation
  accumulates per feature instead of drifting.

### Complete Feature Development

```bash
# 0. Replay relevant past learnings
/aai-replay "user profile"

# 1. Resume or create project discussion thread
/aai-session-journal "User profile and avatar flow"

# 2. Intake
/aai-intake "Add user profile page with avatar upload"
# Creates: docs/requirements/REQ-006-user-profile.md

# 3. Create worktree (optional, for parallel work)
/aai-worktree setup user-profile

# 4. TDD cycle
/aai-tdd
# RED → GREEN → REFACTOR with evidence

# 5. Code review
/aai-code-review
# Checks security, performance, style

# 6. Validate
/aai-validate-report
# Generates report with screenshots

# 7. Open the pull request
/aai-pr
# Scope-only staging + staged-vs-scope audit + gh pr create
# Reports the PR URL and stops — YOU merge it after your own review

# 8. Share
/aai-share docs/ai/reports/LATEST.md
# Returns: https://aai-reports-xyz.pages.dev

# 9. Cleanup worktree (after the PR is merged)
/aai-worktree cleanup user-profile

# 10. View metrics
/aai-dashboard --publish

# 11. Update project discussion thread and wrap up session
/aai-session-journal "User profile and avatar flow"
/aai-wrap-up
# Captures learnings, proposes rules, prepares next session
```

### Bug Fix Workflow

```bash
# 1. Intake
/aai-intake "Fix login redirect loop on mobile"
# Creates: docs/issues/ISSUE-012-login-redirect.md

# 2. TDD (write failing test first)
/aai-tdd
# RED: Test reproduces bug
# GREEN: Fix bug
# REFACTOR: Improve code

# 3. Validate
/aai-validate-report

# 4. Review
/aai-code-review

# 5. Share
/aai-share docs/ai/reports/LATEST.md
```

### Research & Documentation

```bash
# 1. Intake
/aai-intake "Research best database for high-volume time-series data"
# Creates: docs/research/RESEARCH-003-timeseries-db.md

# 2. Complete research (manual work)

# 3. Share findings
/aai-share docs/research/RESEARCH-003-timeseries-db.md
# Team can review at shared URL
```

### Autonomous Workflow

```bash
# 1. Start autonomous loop
/aai-loop

# 2. Monitor progress
/aai-check-state

# 3. Resolve human decisions if needed
/aai-hitl

# 4. Loop completes automatically
# A finished scope ends with an OPEN pull request (/aai-pr ceremony) —
# the loop never merges; merging is your action after your own review.
```

For an unattended ride with a declared run budget use `/aai-ship` with `unattended=true` and an existing intake.

Validate skill readiness and evidence with `.aai/scripts/validate-skills.sh` / `.aai/scripts/validate-skills.ps1`.

---

## Roadmap: when and how

The roadmap is an ordered list of the capabilities your project builds next. It lives in `docs/ai/roadmap.yaml`, and you work with it through `/aai-roadmap` and `/aai-ship`; the file itself is never edited by hand. It has three postures, and you choose by what you create:

| Posture | How you get it | What it does |
|---------|----------------|--------------|
| No roadmap | Do nothing (the default) | Nothing is ordered and nothing is consulted; every ride is admitted as before |
| Roadmap without a budget | `/aai-roadmap add` | The list orders the work; `/aai-ship` with no argument takes the next item; rides are never refused for being out of order |
| Roadmap with a budget | `/aai-roadmap add` first, then `/aai-roadmap budget` and pick on | As above, plus every capability is paired 1:1 with one maintenance ride, and the gate refuses a maintenance ride whose capability has not started and an off-roadmap fix |
| Roadmap with an advisory budget | `/aai-roadmap add` first, then `/aai-roadmap budget` and pick advisory, with a threshold | As without a budget, plus `/aai-ship` with no argument may answer `propose_maintenance` once waiting maintenance reaches the threshold or relates to the capability just closed; the gate never refuses for it |

What the skill runs underneath: each menu action is one script call (`ride-select.mjs show`, `roadmap-edit.mjs add|move|done|drop|budget|off`, `roadmap-propose.mjs harvest|write`), and every write is checked by `ride-select.mjs validate` and undone if it fails.

### Example 1: no roadmap

You have just installed AAI and have no roadmap. State a need and the factory rides it, exactly as before:

```
/aai-ship "the export should include the creation date"
```

Nothing asks about a roadmap. The gate prints `ADMIT <name> — roadmap absent (docs/ai/roadmap.yaml): gate not consulted`, and the ride report's `ride gate:` line reads `roadmap absent, gate not consulted (autopilot default)`. When you later want order, run `/aai-roadmap`: it prints `no roadmap` and offers a menu whose recommended default is to add your first capability.

### Example 2: a roadmap without a budget

You want three capabilities built in a fixed order and no maintenance pairing:

```
/aai-roadmap add          # pick the capability, accept the default position (the end)
/aai-roadmap add          # again, for the second and third
/aai-roadmap              # show: the next item, what is done, what waits
/aai-ship                 # no argument: takes the next item on the roadmap
```

A capability you only named has no document yet. `/aai-ship` with no argument then files its intake for you under the roadmap name (the name on the list becomes the intake's id) and rides it through to the pull request; the next `/aai-ship` moves on to the following item. When a ride ships a capability that is not yet on the list, `/aai-ship` appends it for you and says `roadmap: appended <name>` in its report; during the close ceremony, before the push, the item is marked done. Fixes and chores are admitted at any time. To change the order later, run `/aai-roadmap reorder`.

### Example 3: a roadmap with a budget

You want every capability paired with one maintenance ride (the 1:1 budget) so tidy-up work keeps pace with new work:

```
/aai-roadmap add          # the first capability (a roadmap must exist before a budget can be switched on)
/aai-roadmap budget       # pick "on" (the skill explains the pairing in one line)
/aai-ship                 # no argument: takes the next item on the roadmap
```

With the budget on, `/aai-ship` for a maintenance ride whose capability has not started is refused with the reason, and an off-roadmap fix is sent to the backlog; you can override once with a stated reason, which is logged. Add more capabilities with `/aai-roadmap add` (or let `/aai-roadmap harvest` rank candidates from your drafts); switch the budget off again with `/aai-roadmap budget` (the pairing lines stay in the file, inactive, so switching back loses nothing). To drop the roadmap entirely, `/aai-roadmap off` asks for confirmation and recommends keeping it.

### Example 4: an advisory budget

You want a reminder when maintenance is piling up, but never a refusal:

```
/aai-roadmap budget       # pick "advisory"; accept the recommended threshold
/aai-ship                 # no argument: takes the next item, or a proposal
```

`/aai-roadmap budget` runs `ride-select.mjs waiting --json` first and offers its `recommended_threshold` as the default, then writes `mode: advisory` and `maintenance_threshold` into the roadmap. The gate behaves exactly as without a budget — nothing is ever refused. When waiting maintenance (open P1/P2 follow-ups and open issue/techdebt intakes) reaches the threshold, or an open follow-up references the capability you most recently closed, `/aai-ship` with no argument answers `propose_maintenance` instead of the usual next item; it offers one menu with two options — (1, recommended) ride the proposed item, or (2) continue with what `/aai-ship` would otherwise have taken — and asks nothing else. The gate never refuses for it, and the proposal repeats on the next `/aai-ship` until it is acted on or the trigger clears.

---

## Best Practices

### When to Use Each Skill

**Daily use:**
- `/aai-intake` - Start everything
- `/aai-tdd` - All development
- `/aai-validate-report` - End of work
- `/aai-share` - Team sharing

**Weekly use:**
- `/aai-dashboard` - Review metrics
- `/aai-factory-report` - Factory efficiency trends
- `/aai-code-review` - PR reviews
- `/aai-test-skills` - Health check

**Monthly use:**
- `/aai-profile` - Optimization

**Setup (one-time):**
- `/aai-bootstrap` - Project init
- `/aai-auto-trigger` - Deprecated (use wrapper-description trigger phrases)

### Token Optimization

1. **Use `/aai-bootstrap` first**
   - Generates optimized project-specific skills
   - 90% token reduction for common tasks

2. **Prefer wrapper-description trigger phrases**
   - Enrich a skill wrapper's `description:` with the phrases users actually say
   - Example: the `aai-wrap-up` wrapper auto-invokes on "wrap up" / "end session"

3. **Use worktrees for parallel work**
   - Isolated contexts
   - No repeated setup

4. **Profile regularly**
   - `/aai-profile` identifies bottlenecks
   - Follow optimization suggestions

### Team Collaboration

1. **Share via `/aai-share`**
   - Temporary review: `docs/ai/reports/LATEST.md`
   - Durable collaboration: decision documents, specs, research findings, project session journals

2. **Use `/aai-dashboard` for reviews**
   - Weekly team metrics
   - Performance trends
   - Success rates

3. **Standardize with shared wrapper trigger phrases**
   - Team-wide phrases in the skill wrapper descriptions
   - Consistent workflows

### Quality Gates

1. **Always use `/aai-tdd`**
   - Guarantees test coverage
   - Evidence-based

2. **Run `/aai-code-review` before commits**
   - Catches security issues
   - Maintains style

3. **Generate `/aai-validate-report`**
   - Proof of completion
   - Shareable temporary evidence
   - Promote durable conclusions into project-owned docs before commit

4. **Warnings have teeth**
   - A code-review PASS with WARNINGs is not a free pass: every WARNING must
     be either remediated or recorded as an explicit decision
     (decisions.jsonl / a follow-up ref). `/aai-wrap-up` surfaces any
     unrecorded ones, so they cannot silently evaporate at session end.
   - Implementers reconcile the spec's AC-Status table and run
     `docs-audit.mjs --gate <DOC-ID>` as a self-check **before** handing off
     to validation — this is why validations now tend to pass first-try
     instead of bouncing on unreconciled tables (SPEC-0011/SPEC-0012).

---

## Git hooks the installer writes (and what they invoke)

`bash .aai/scripts/install-pre-commit-hook.sh` (or the `.ps1` launcher; both run
the Node module `install-pre-commit-hook.mjs` and need Node.js 22 or later) writes
three hooks into the directory git itself resolves (`git rev-parse --git-path
hooks/<name>`, so `core.hooksPath` and linked worktrees are honoured). Each is
recognised by its own marker — a marker counts only when it opens a line
(column 0), so a hook that merely mentions one in a comment or a string is
foreign — and the installer never rewrites a byte outside an AAI marker on a
plain run: a foreign hook in a selected slot is refused by name (with
`--print`, `--print guard-checks`, `--print ref-guard` or `--print pre-push`
to hand-merge) and is never deleted by `--uninstall`; an AAI hook that predates
the guard block is upgraded in place by inserting the block after its shebang,
and a later block revision replaces only the bytes between `# AAI:GUARD-CHECKS
BEGIN` and `END` (in both the `.sh` and the `.ps1` installer, non-UTF-8 bytes
and line endings outside the block survive as they were). A hook whose markers
are inverted, unpaired or duplicated, or that starts with a byte-order mark, is
refused by name and left byte-identical.

| Hook | `--hooks` token | Marker | What it invokes |
|------|-----------------|--------|-----------------|
| `pre-commit` | `index` | `AAI:INDEX-AUTOGEN`, with an `AAI:GUARD-CHECKS` block first | `.aai/scripts/pre-commit-checks.sh` on every commit, then `docs/INDEX.md` regeneration on commits touching `docs/` |
| `reference-transaction` | `ref-guard` | `AAI:REF-GUARD` | refuses a `refs/heads/main` update unless `AAI_GIT_WRITE=1` is set on that command |
| `pre-push` | `close-gate` | `AAI:CLOSE-GATE` | `.aai/scripts/close-reconcile.mjs --check` over every pushed range |

**Behaviour changes on your next `/aai-update`** (the installer runs after every
successful sync; nothing here is a fix you can miss):

1. `pre-commit-checks.sh` now runs on every commit — before this, the
   installed hook never reached it. Its secrets detection now **blocks** a
   commit carrying a detected secret (it used to go through), and the
   doc-numbering guard's findings appear on every commit that carries an
   unnumbered draft.
2. Roughly four seconds are added per commit (the doc-numbering guard's own
   cost, measured).
3. `doc_number_guard: enforce` became merge-point-aware: it blocks on the
   default branch only. On any other branch the guard prints its findings plus
   one line, `Doc-numbering guard: enforce applies on <default> only; on
   <branch> this is report-only`, and lets the commit through — the AAI flow
   commits drafts on branches by design (numbering is assigned at merge). The
   shipped default stays `report-only`.

**Secrets detection.** CHECK 2 of `pre-commit-checks.sh` judges the value of a keyed assignment, not the file name: references (`${X}`), placeholders, plain words under a key that names no secret, labels with blanks and plain URLs pass, a credential-shaped value blocks, and an AWS key id, a GitHub token or a private key block blocks in any file. A path containing `.env`, `credentials` or `secret` is read like any other file; only key files (`.key`, `.pem`, `.p12`, `.pfx`, `.jks`, `.keystore`) and binary blobs still block by name. Every finding prints a line number and a fingerprint, never the value. A reviewed false positive is exempted in the project-owned file `docs/ai/secrets-allowlist.txt` (`path <glob>` or `fingerprint <hex>` per line, read from the index, never written by sync or update; a catch-all glob blocks loudly) instead of `git commit --no-verify`. Details: `docs/product/pre-commit-secrets-gate.md`.

**The pre-push close gate.** For each pushed ref the hook resolves the default
branch (`refs/remotes/origin/HEAD`, else `main`, and it says so), then runs
`close-reconcile.mjs --check` over one range: a default-branch push as
`<remote sha>..<local sha>` (a first push as `<local>^..<local>` — so a default
branch that holds a single commit cannot make its first push under
`close_gate: enforce`: its `<local>^` does not exist, the range cannot be
resolved, and enforce treats "the gate could not run" as a refusal; make that
first push with the pushed commit at `report-only`, or after a second commit),
any other ref as `merge-base(origin/<default>, local)..local`. The verdict rides the existing
`close_gate` dial, read from the **pushed commit's** `docs/ai/docs-audit.yaml`
(never the worktree copy): `report-only` prints and allows; `enforce` refuses
a push to the **default branch only** — feature-branch pushes are always
report-only, because WIP pushes legitimately precede the close ceremony.
`node` absent, the script absent or an unresolvable range each print an
`AAI:CLOSE-GATE NOTE:` line rather than failing silently. A server-side PR
merge (GitHub, Azure DevOps) never runs a local hook; the one command a CI job
needs for merge-time detection is
`node .aai/scripts/close-reconcile.mjs --check --range <before>..<after>` — no
CI file is vendored.

**Azure DevOps merge subjects.** `close-reconcile.mjs` resolves the PR number
from a closed grammar table: GitHub's trailing `(#N)` and Azure's `Merged PR
N: <title>`, selected by `--platform github|azure` or by the origin URL
(`pr-platform.mjs`). An unrecognised host tries both and, on a miss, refuses by
name: `reason=pr-number-unknown platform=unknown grammars-tried=github,azure —
no shipped grammar matches this host; add one to close-reconcile.mjs`.

**`/aai-doctor` CAT-18 Guard Wiring** reports a shipped guard with no caller:
for `pre-commit-checks.sh` and `close-reconcile.mjs` it checks that the hook
git would run carries the marker and is executable, and names the installer
command when it does not.

---

## Leak-safe test execution

A long `/aai-loop` can orphan hung test process trees: `vitest run` does not exit
when a suite leaves open handles, the launching agent's shell call returns with
output captured, but nothing kills the spawned process *group* — so the hung tree
is orphaned and grows unbounded (observed: ~40 trees / ~5.6 GB after a 17-tick
run). AAI closes this with a four-part contract (SPEC-0009). Every
externally-spawned test process must be in a **killable group**, **resource
bounded**, **reaped on the step boundary**, and **accounted for**.

1. **Killable group + timeout — the wrapper.** Run test/build commands through
   `bash .aai/scripts/aai-run-tests.sh <cmd> [args...]`. It starts a new **process
   group**, runs the command as the group leader, arms an inline timeout
   (`AAI_TEST_TIMEOUT`, default 300s — macOS has no GNU `timeout`), and on every
   exit path TERMs then KILLs the whole group. It returns the command's **real
   exit code**, or **124** on timeout (so a *hung* run is distinguishable from a
   *failed* one). A leaky child that backgrounds work and exits 0 still leaves no
   survivor. On Windows, `.aai/scripts/aai-run-tests.ps1` (CHANGE-0133)
   canonicalizes the process environment (collapsing any duplicate-cased key,
   e.g. a `Path`/`PATH` pair) before every spawn, and turns a genuine spawn
   failure into an explicit **125** exit with one `AAI-SPAWN-ERROR: [<branch>]
   <exception>` stderr line — never a fake 124 for a command that never ran.
   The POSIX wrapper also exits **125**, with one `AAI-XDG: REFUSED` line and
   without starting the command, when it can make no private
   `XDG_CACHE_HOME`.
   (**78** stays reserved for "no usable POSIX interpreter found" — no run
   attempted at all.)

2. **Bounded forks.** When Vitest is detected, `/aai-bootstrap` emits leak-safe
   config guidance — `pool: 'forks'`, `poolOptions.forks.maxForks: 2`,
   `minForks: 1`, `teardownTimeout: 10_000` — bounding a run to ~300–400 MB
   instead of ~1.5 GB. Bootstrap never overwrites an existing Vitest config; you
   apply the guidance yourself.

3. **Scoped reaper — workspace + etime, never global.**
   `.aai/scripts/aai-reap-tests.sh` is a defence-in-depth sweep the loop runs
   after a test-running tick. It kills **only** `vitest`/`esbuild` processes whose
   command line matches the current workspace path (`$PWD`, overridable via
   `AAI_REAP_WORKSPACE`) **and** that are older than the step-start age threshold
   (`AAI_REAP_MIN_AGE_SECS`), so a sibling subagent's in-flight run is never
   killed. It is **never** a bare `pkill -f vitest`. The reaper runs on Node
   (`aai-reap-tests.mjs` behind the two launchers); without Node the launchers
   refuse with exit 1 and reap nothing.

4. **Tick-log accounting.** The loop records `lingering_procs` (post-reap
   workspace vitest/esbuild count) and `free_memory` in each tick log line, so a
   process or memory leak is visible in `docs/ai/LOOP_TICKS.jsonl` rather than
   growing silently across ticks.

Generated `aai-test-unit` / `aai-test-e2e` skills are already wrapped, and both
`/aai-loop` and validation route discovered test commands through
`.aai/scripts/aai-run-tests.sh` and reap with `.aai/scripts/aai-reap-tests.sh` on
the step boundary.

### Approval allowlist: two stable prefixes (CHANGE-0139)

Agents invoke tests with exactly one canonical command shape per platform,
always from the repository root. Allowlist these two command prefixes once in
your agent harness, and every canonical invocation matches them forever:

- `powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1`
- `bash .aai/scripts/aai-run-tests.sh`

The fixed repo-root literal prefix is what approval allowlists match - a stable command shape is approved once, a varying one re-prompts forever.
An agent that varies the shape per call (CWD-relative `..\..\` paths, direct
`bash.exe`, ad-hoc quoting) re-triggers the approval dialog on every call and
bypasses the wrapper's environment canonicalization, watchdog, and exit
contract.

---

## Troubleshooting

### Common Issues

#### "Skill not found"
**Solution:**
```bash
# Re-sync AAI
cd /path/to/aai
./.aai/scripts/aai-sync.sh /path/to/your-project

# Re-bootstrap
cd /path/to/your-project
/aai-bootstrap
```

#### "Dependency missing"
**Solution:**
```bash
# Check what's missing
/aai-test-skills

# Install missing tools:
npm install -g wrangler    # For /aai-share
```

#### "Wrangler authentication failed"
**Solution:**
```bash
wrangler logout
wrangler login
# Re-authenticate in browser
```

#### "Tests failing"
**Solution:**
```bash
# Verbose test output
/aai-test-skills --verbose

# Test specific skill
/aai-test-skills --skill aai-tdd

# Check STATE.yaml
/aai-check-state
```

#### "Dashboard not generating"
**Solution:**
```bash
# Check METRICS.jsonl exists
ls docs/ai/METRICS.jsonl

# If empty, run some workflows first
/aai-intake "test"
/aai-tdd
/aai-validate-report

# Then generate dashboard
/aai-dashboard
```

### FAQ

**Q: Can I add another workflow doc?**
A: No. Only `.aai/workflow/WORKFLOW.md` is canonical; no other document may
redefine or summarize the workflow.

**Q: Where do I list technologies? Can I assume them?**
A: `docs/TECHNOLOGY.md` is the authoritative technology contract (created and
updated by the tech prompts). Never assume technologies — consult it first.

**Q: Where should older analyses go?**
A: Move them to `docs/archive/analysis/` and treat them as immutable; do not
extend archived analyses.

### Getting Help

1. **View skill catalog:**
   ```bash
   /aai-docs-hub
   open docs/SKILL_CATALOG.html
   ```

2. **Test skills:**
   ```bash
   /aai-test-skills --verbose
   ```

3. **Check documentation:**
   - This guide: `docs/USER_GUIDE.md`
   - TODO/roadmap: `docs/TODO.md`

---

## Friction feedback loop (RFC-0012)

AAI can capture where the **framework itself** rubs — a contradictory prompt, a
broken AAI script, a missing template — and, with you in the loop, turn that into
an upstream GitHub issue so the framework gets fixed for everyone. It is **safe by
construction**: capture is silent and offline, only structured/redacted data is
stored, and **no issue is ever filed without your explicit confirmation.**

### How it flows

1. **Capture (silent, automatic, offline).** While you work, a skill that hits an
   AAI-owned failure records one structured observation to a local, untracked
   spool (`docs/ai/friction/observations.jsonl`). No prose is stored by default,
   no network, no token. You will not notice it — that is intentional (shadow
   mode). Let it accumulate real data for a couple of weeks before acting on it.

2. **Discover — how you know there is anything to do.** You do not have to
   remember. At the end of a session `/aai-wrap-up` surfaces a one-line nudge, and
   you can check anytime:
   ```bash
   node .aai/scripts/aai-feedback-status.mjs
   # e.g. "friction feedback: 12 observation(s) captured · 2 draft(s) pending
   #       your --confirm · gh: ready"
   ```
   It is silent when nothing has been captured.

3. **Triage (local, offline).** Turn the raw spool into a scored, de-duplicated
   local report:
   ```bash
   node .aai/scripts/aai-feedback-triage.mjs
   ```
   (In Claude Code this is also invocable as the `/aai-feedback-triage` skill.)
   Clusters that clear the threshold are marked `review_candidate`. Nothing leaves
   your machine.

4. **Prepare drafts (still no write).** Turn `review_candidate`s into ready-to-file,
   **transmit-redacted**, deduplicated issue drafts — this writes local files only:
   ```bash
   node .aai/scripts/aai-feedback-upsert.mjs
   # -> writes docs/ai/friction/pending-issues/<fingerprint>.md and prints the
   #    exact confirmed-write command for each -- or "not offered: no description"
   #    for a cluster whose record carries no certified one-line description
   ```
   (In Claude Code this is also invocable as the `/aai-feedback-upsert` skill.)
   A filed issue always carries one certified description as its leading
   blockquote (one line, up to 500 characters, through the same fail-closed
   redactor); a record with no description is never filed, because a
   metadata-only body is something a maintainer cannot act on.

5. **Review, then file — the only step that touches GitHub, and only on your
   `--confirm`.** Read the draft in `docs/ai/friction/pending-issues/`, and if you
   approve, file it. If the draft says `blocked_no_description`, the agent drafts
   the line for you (what you expected, what you observed, where) and runs
   `--propose`; the engine certifies it with the same redactor, stores it next to
   the draft and prints it with the approve command, without any GitHub call.
   You approve by running that command, edit the stored file first to change the
   line, or delete it to reject it. You can also write the line yourself:
   ```bash
   node .aai/scripts/aai-feedback-upsert.mjs --publish <fingerprint> --confirm
   # the agent's draft step, for a record that carries no summary of its own:
   node .aai/scripts/aai-feedback-upsert.mjs --propose <fingerprint> --description agent-line.txt
   # approve it as printed (or pass a line you wrote yourself):
   node .aai/scripts/aai-feedback-upsert.mjs --publish <fingerprint> --confirm --description docs/ai/friction/pending-issues/<draft>.description.txt
   ```
   The upsert ledger records whether the filed line was `agent-drafted-owner-approved`
   or `owner-written`.
   This is the single mutating GitHub call. It re-runs the redaction + a
   per-installation budget check immediately before filing; a description the
   redactor refuses (a path, a key, an address) is refused naming the reason,
   with no GitHub call made.

### GitHub authentication (prerequisite)

The engine **holds no token**. It shells out to the GitHub CLI (`gh`) and borrows
**your** authenticated session, so before you publish you must:
```bash
gh auth login
```
Your token lives only in `gh`'s own credential store — never in AAI config, the
spool, or the repo. If `gh` is missing or not logged in, the status nudge and the
publish command tell you plainly (`run: gh auth login`), preparation still works
offline, and a publish attempt fails closed (it refuses to file rather than risk a
duplicate or an unauthenticated call).

### What is and isn't stored

Persisted per observation: OS family, AAI/Node version, the skill + phase, the
failure class, a fingerprint, and (schema v2) leak-free signal fields
(impact/confidence/reproducible/workaround, a shape-restricted `evidence_ref`). An
optional one-line human `summary` is **off by default**; when enabled it passes a
hard, fail-closed redactor. Configure destination repo, budget, labels, and the
summary opt-in in `.aai/feedback.yaml`. Nothing is ever sent without your
confirmation.

`evidence_ref` may hold a local document path. The path stays in the local record:
a public report shows an AAI document number or nothing. A comment you write on the
issue by hand is not checked, so do not name documents of your project in it.

---

## Docs health & umbrella progress (docs-audit)

`node .aai/scripts/docs-audit.mjs` reports the health of the `docs/` layer. Three
surfaces are worth knowing:

**Rollout progress.** An in-flight umbrella (an RFC or PRD with child specs) shows
only a coarse `status: implementing` — it never tells you *how far along* it is.
Every audit run now adds a rollup:

```
- Rollout: RFC-0012 10/11 · RFC-0013 2/2
```

That is `done/total` **child docs** per non-terminal umbrella (any doc whose
`links.rfc` / `links.requirement` names the parent, matched by slug **or** numbered
id). `docs-audit --list` expands it into a `### Rollout progress` table with a
percentage. It is **report-only** — it never changes the exit code. For the phases
that have *no child doc yet* (not-started work the rollup can't see), keep a
human-maintained `## Rollout Status` table in the umbrella's body (RFC_TEMPLATE
ships a stub).

**Closeout candidates.** When every spec linked to a non-terminal umbrella is
`done`, the audit suggests advancing the umbrella to `done` — unless its
`## Rollout Status` table still lists a not-started phase (then it holds off).
Report-only; act on it with the close ceremony.

**Stale-brief sweep.** Planning emits a per-work-item brief under
`docs/ai/briefs/` (a gitignored handoff). `node .aai/scripts/prune-stale-briefs.mjs`
removes briefs whose work item is terminal or orphaned while keeping live ones;
`/aai-wrap-up` runs it automatically at session end, so briefs never accumulate.
`--dry-run` previews; it is best-effort and never fails a caller.

---

## Next Steps

1. **Complete the getting started workflow above**
2. **Explore the skills catalog:**
   ```bash
   /aai-docs-hub
   /aai-share docs/SKILL_CATALOG.html
   ```
3. **Add trigger phrases to the skill wrappers your team uses most**
4. **Generate your first dashboard**
5. **Share your first validation report**
   ```bash
   /aai-share docs/ai/reports/LATEST.md
   ```

6. **Promote anything durable before commit**
   - decisions -> `docs/decisions/`
   - implementation constraints -> `docs/specs/`
   - reusable facts -> `docs/knowledge/`
   - human discussion trail -> `docs/project-sessions/`
   - broader write-up -> `docs/archive/analysis/`

---

## Scaling profile (verified by the universality proof, 2026-07-27)

AAI's layer was exercised end-to-end on a virgin non-AAI project (a
40-line Node CLI bootstrapped via `install.sh`): deterministic dispatch,
STATE transactions, TDD RED/GREEN evidence, independent-validation
recording, close ceremony, metrics flush with live `prompt_hash`, and the
generated INDEX / overview / USER_GUIDE rollup all ran unmodified. Proof
journal: docs/project-sessions/2026-07-27-universality-proof.md.

Pick ceremony weight by project scale — the machinery is identical, only
the dials move:

- **Tiny / personal (one file to a few modules).** Ceremony L0-L1: at
  L0 the intake and frozen spec may be a single short doc; at L1 keep
  them separate but minimal (a one-screen spec with an AC table is
  enough); review `waived` with a
  recorded rationale; validation = deterministic test runs. Product docs
  only for `user_visible: true` scopes (the close gate warns in
  report-only mode by default — flip `product_doc_gate` to `enforce` once
  the guide matters to real users).
- **Team / product (multi-module, CI).** Ceremony L2 defaults: frozen
  specs with AC tables, maker≠checker validation on an independent model,
  dual-verdict review, CHANGELOG discipline, CI impact selection
  (suite-map) once the test suite passes ~10 suites.
- **Platform / regulated (protected surfaces).** Add L3 protected-path
  listing (`docs/ai/docs-audit.yaml` `protected_paths_l3`) so state
  engines, migration scripts and workflow contracts always fail CLOSED
  into full ceremony: full verification plus operator sign-off at merge
  time (in CI impact selection the same trigger escalates to the full
  suite run).

Two bootstrap caveats found by the proof (tracked as intakes
CHANGE-0074/CHANGE-0075): a virgin target has no `docs/ai/STATE.yaml`
and the layer ships no template — the first orchestration tick must
hand-create it from the canonical schema (until
`node .aai/scripts/check-state.mjs --repair` learns to create it); and
the USER_GUIDE rollup silently excludes product docs that fail the
placeholder predicate — run `node .aai/scripts/close-work-item.mjs` (or
read its gate warning) to see which section is missing.

---

**Last Updated:** 2026-07-27
**Version:** 1.6
**Status:** Current

<!-- AAI:USERGUIDE-ROLLUP:BEGIN (auto-generated by generate-userguide-rollup.mjs, do not edit by hand) -->

## Delivered features (generated)

### Clear errors and one close per pull request

When AAI cannot reserve a document number on the server, the warning says what it tried, why it failed and what to do next. It tells four causes apart: unsupported by the server, permission, connection (or no answer in time), and unknown. Before, every failure gave the same advice to run the command again. Recording the number of a new pull request also works on the first run now, so the close no longer runs twice.

[Product doc](product/pr-ceremony-errors-and-stamp.md) · [Spec](specs/SPEC-0432-spec-pr-ceremony-errors-and-stamp.md)

### Usage & cost telemetry

The factory records what each run cost and under which instructions it ran, surfaces those numbers in reports and the stakeholder overview, and makes every capture gap loud instead of silent. Three delivered pieces make up one capability:

[Product doc](product/telemetry.md) · [Spec](specs/SPEC-0089-spec-token-economics-end-to-end.md)

### `/aai-update` refreshes the vendored AAI layer and ends with a doctor field report

`/aai-update` is the one-command refresh of a project's vendored AAI layer: it materializes the canonical AAI repository's `main` (or a chosen ref), runs the layer sync into the current project, and prints concise post-sync evidence with changed files, the updated AAI pin, and any conflict advisory. The summary compares the contents of `.aai/` before and after the sync, including files excluded by Git. It lists added, modified, and removed files. An update that only refreshes the pin's timestamp or temporary source path leaves the vendored change list empty. For other project paths, the summary shows Git's working-tree status. The summary identifies any scope it could not verify. The updater leaves commits to the user.

[Product doc](product/aai-update.md) · [Spec](specs/SPEC-0124-spec-update-doctor-field-report.md)

### An autonomy setting under which routine stops take the recommended option and log it

A project can set `autonomy: high` in `docs/ai/project-config.yaml`. Three routine stops then stop waiting for the owner and take the option they already mark as recommended: the review round cap (the ride is split), the worktree decision of a ceremony level 3 ride, and the optional closing questions of an intake. Every such pick is written to `docs/ai/decisions.jsonl` and printed as one `AUTO-PICKED` line, and `ride-status.mjs` lists the picks of the current ride. A project can also set its own review round budget with `round_budget:`. The merge, the release, the level 3 checkpoint before merge and the level 3 review waiver stay with the owner at every setting.

[Product doc](product/autonomy-setting.md) · [Spec](specs/SPEC-0371-spec-autonomy-setting-auto-picks-recommended.md)

### Agents cannot end processes by name

`pkill` and `killall` end every process that matches a name or pattern. An agent that uses them can end your applications or the work of another agent. An optional check in Claude Code blocks both commands, for the main agent and its sub-agents. The agent reads the reason and is told to end only a process it started itself, by its exact PID.

[Product doc](product/kill-by-name-guard.md) · [Spec](specs/SPEC-0428-spec-kill-by-name-guard.md)

### Local project control dashboard

The local board groups drafts, active work, decisions, pull requests and completed work across the project's Git worktrees. Open a task card to read its formatted intake or specification, inspect acceptance criteria and planned tests, or see the validation and review evidence recorded for that task. Counts summarize recorded criteria. An absent result remains unknown.

[Product doc](product/live-agent-dashboard-served-locally.md) · [Spec](specs/SPEC-0339-spec-live-workflow-progress.md)

### Reuse of local suite results

A local test run can skip a suite whose result is already known: when a suite passed earlier and nothing it read has changed since, the framework reports it as REUSED, names the run it came from and points at that run's log, instead of executing it again. A reused result is never reported as a new execution, and the full sweep before close, CI, main, nightly and release always execute every suite.

[Product doc](product/precise-suite-evidence-reuse.md) · [Spec](specs/SPEC-0266-spec-precise-suite-evidence-reuse.md)

### Complete and resume a release

The release command prepares a release PR, merges its bound head after the host’s checks or branch policies allow it, verifies publication, and cleans up safely. Repeating confirmation with the same explicit version resumes unfinished stages. Hosted proof: ps1-quality runs 39016764123, 39020377328 and 39022783097 passed on Windows PowerShell 5.1, Windows pwsh 7 and Linux (20 consecutive native-capture repetitions, no skips); the worktree-identity probe passed on win32.

[Product doc](product/release-command-finish.md) · [Spec](specs/SPEC-0233-spec-release-command-finish.md)

### Tests audit: find redundant tests and archive them only with proof

`/aai-tests-audit` is the test counterpart of `/aai-docs-audit`. It runs `node .aai/scripts/tests-audit.mjs` and reports five kinds of finding, each with the test file, the test function where there is one, the TEST-ids that point at it and the evidence:

[Product doc](product/tests-audit.md) · [Spec](specs/SPEC-0397-spec-tests-audit-with-remediation.md)

### Every shipped script is a thin launcher or kept native on purpose

The AAI layer's shell and PowerShell scripts used to carry two copies of the same logic. After this change every script under `.aai/scripts` is either a thin launcher of one Node module (20 code lines or fewer, no policy of its own) or sits on a short, public list of scripts that stay native, each with a stated reason. A check that runs on every pull request fails when a new script is neither. Three smaller things ship with it: `aai-release.ps1` becomes a thin launcher and its module reads the PowerShell flag forms, the failure message of `/aai-share` no longer prints a run of 8 or more consecutive characters of `CLOUDFLARE_API_TOKEN` or `CLOUDFLARE_API_KEY`, nor an ESC byte (characters an unterminated escape consumes can still leave shorter fragments), and the install-path parity harness now also runs the shipped sync and update launchers and checks, on the native Windows job, that the update leaves no oddly named directory behind and that the sync records Windows paths in the Windows spelling.

[Product doc](product/node-first-phase5-closeout.md) · [Spec](specs/SPEC-0311-spec-node-first-phase5-closeout.md)

### Platform-portable PR ceremony

Bootstrap records which git host the project lives on (GitHub, Azure DevOps, unknown or none) once, and `/aai-merge` follows that record: a directed merge and the post-merge cleanup now work on Azure DevOps as well as on GitHub, without ever calling `gh` there.

[Product doc](product/platform-portable-pr.md) · [Spec](specs/SPEC-0103-spec-platform-portable-pr.md)

### Windows test wrapper stops lying about timeouts it never caused

On Windows, running the factory's test/build commands goes through `.aai/scripts/aai-run-tests.ps1`, which hands off to the same process-group-safe wrapper macOS and Linux use. A downstream report found that on some Windows machines the process environment can carry the same variable twice under different capitalization (both `Path` and `PATH`) — invisible in an ordinary PowerShell prompt, but fatal to the exact dictionary the wrapper needs to build before launching anything. Before this fix, that collision made the wrapper crash before the wrapped command ever ran, and it reported the run as **timed out** — the same code used for a test suite that genuinely hangs — so a person or an AI agent debugging the failure would look for a slow test instead of the real cause, burning real time chasing a phantom hang. The wrapper now cleans up any duplicate-cased environment variable before it launches anything, and if a launch still cannot start for some other reason, it reports that honestly with its own distinct signal instead of pretending the run timed out.

[Product doc](product/windows-test-wrapper.md) · [Spec](specs/SPEC-0120-spec-ps1-wrapper-path-dup.md)

### Owner-defined merge lanes

By default an AAI agent never merges a pull request; merging is the operator's job. A repository owner can now write down, in one project-owned file, which kinds of pull requests the agent may merge on its own, for example "a change that only touches content or design files, with green CI, a recorded bot sweep and the requester's GitHub approval". Each such rule is a lane, and each lane must point at a decision the owner signed. Anything outside every lane, and anything touching architecture (containers, dependencies, migrations, CI, credentials) as the owner defines it, still goes to the operator. With no policy file, nothing changes. A requester without a GitHub account can approve in chat: a gateway holding its own bot credential submits the approval, the lane lists that bot in `delegated_approvers`, and the approval counts only when its review body carries one `AAI-RELAY chat=<platform>:<message-id> requester=<platform>:<user-id>` line. The bot credential must stay out of reach of agent tools: an agent that can read it can write that review itself. On a single host this is a guardrail, not a security boundary; branch protection remains the real one.

[Product doc](product/configurable-merge-policy-lanes.md) · [Spec](specs/SPEC-0207-spec-configurable-merge-policy-lanes.md)

### Pre-commit secrets gate

Before a commit, the AAI pre-commit checks read every staged file, as the commit records it, and block the commit when a line looks like a credential. The gate judges the value, not the file name and not the word next to it. A translated label such as `Forgot your password?`, a variable reference such as `${DB_PASSWORD}`, a placeholder such as `<your-api-key>` and a plain URL are not credentials and commit. A real-looking value behind a key such as `api_key`, `password`, `secret_key`, `access_token` or `private_key` blocks. A project exempts a reviewed false positive in one committed allowlist file instead of passing `git commit --no-verify`, which would switch off every other check as well.

[Product doc](product/pre-commit-secrets-gate.md) · [Spec](specs/SPEC-0316-spec-secrets-gate-false-positives.md)

### A ride that finishes, measurably

Three things now hold on every ride, and each of them is measured rather than promised.

[Product doc](product/ride-completion.md) · [Spec](specs/SPEC-0172-spec-simple-and-friendly-to-use.md)

### Where a ride stands, and picking it up again

One command now answers where the current piece of work (a "ride") stands: what is happening, what evidence exists, what blocks it and who acts next. Before, that answer was spread over the state file, the event log, the loop's tick lines and the agent's own prose. The same command has a second mode that checks whether the ride's outside effects (the push, the pull request, the close, the metrics record) already happened, so an interrupted ride does not repeat them. A plain `/aai-ship` with no argument now continues the ride in progress instead of starting a different one.

[Product doc](product/ride-status-and-resume.md) · [Spec](specs/SPEC-0264-spec-ride-status-and-resume.md)

### Tests cannot touch a container daemon unless they opt in, and clean up only what they provably created

Tests run through the AAI test wrapper can no longer reach a Docker, podman (remote) or nerdctl daemon by default: the wrapper points every command at daemon addresses that do not exist. A project whose tests genuinely need a daemon sets `AAI_TEST_DOCKER=1`. Its tests then label the containers, volumes and networks they create with the run id the wrapper hands them, and when the command ends (normally, on a failure, a timeout or Ctrl-C) the wrapper removes exactly those objects. Every object is re-checked one by one before it is removed, so nothing the run did not create, and nothing that existed before the run, is ever deleted. This replaces an earlier, never-merged draft whose own mutation test wiped a real daemon.

[Product doc](product/test-residue-safe-cleanup.md) · [Spec](specs/SPEC-0303-spec-test-residue-safe-cleanup.md)

### Review scopes for file names with spaces and commas, and validation waivers written by a command

The list of files a review covers can now hold file names with spaces, commas, semicolons or accented letters. A few names are refused, for example one with a backslash or a control character. Each path is written on its own and every tool reads back exactly that path. A scope that could be read in two ways is refused when it is written, instead of failing later while the pull request is being opened.

[Product doc](product/typed-review-scope-and-waiver.md) · [Spec](specs/SPEC-0408-spec-typed-scope-and-waiver-writes.md)

### Questions come as a menu

When an agent needs your decision, it should show a clickable menu, not a numbered list you answer by typing. If you dismiss a menu, only that one question is postponed; the next one is a menu again. An optional check in Claude Code and Codex helps with this: when an answer ends in a numbered list to choose from, the check sends it back once and the agent asks with the menu.

[Product doc](product/question-is-a-menu-guard.md) · [Spec](specs/SPEC-0407-spec-question-is-a-menu-guard.md)

### Security audit: secrets, known vulnerabilities and risky scripts, fixed only with your approval

`/aai-security-audit` runs `node .aai/scripts/security-audit.mjs` and reports three kinds of finding, each with its place, its evidence and a status (`confirmed`, `unverified` or `false-positive`):

[Product doc](product/security-audit.md) · [Spec](specs/SPEC-0410-spec-security-audit-with-remediation.md)

### Docs index regeneration

The docs index generator rebuilds `docs/INDEX.md` from the frontmatter of the project documents, on every docs commit through the installed pre-commit hook and on demand. A document whose frontmatter breaks the schema (for example an unknown `status`) cannot be indexed, so the generator leaves it out and keeps going. That used to be easy to miss: the one line about the dropped document sat in the middle of a long list of standing warnings. The generator now prints the dropped documents as a block at the very end of its output, headed `DROPPED from docs/INDEX.md`, with one line per document and one line telling you how to fix it. Documents that sit in no index section (coverage gaps) are summarised in a single line; the full list stays in the index under "Coverage gaps".

[Product doc](product/docs-index-regeneration.md) · [Spec](specs/SPEC-0314-spec-index-schema-warning-prominence.md)

### Flow metrics: stalls of rides outside AAI Live, and CI records after an AAI Live merge

The flow metrics of [flow-metrics-waits-stalls-ci](flow-metrics-waits-stalls-ci.md) had two gaps. A ride run outside AAI Live, for example a ride a coordinator started as a sub-agent, recorded no stall when it stopped without a pull request or a question. A pull request merged in the AAI Live panel got no CI record. Both are now recorded. A coordinator that sees a ride finish without a pull request, a question or a refusal records the stall from the ride's own state, and the ride's next state write records its end. A merge confirmed in the AAI Live panel by the merge call itself starts the CI recorder in the background: the merge never waits for it, and a recorder failure is one warning line. One stall is never recorded twice, whichever tool sees it first.

[Product doc](product/flow-metrics-chat-stalls-live-merge.md) · [Spec](specs/SPEC-0393-spec-flow-metrics-chat-stalls-live-merge.md)

### Flow metrics: owner waits, stalled rides, CI time and reruns

The metrics now record three kinds of waiting that used to show only in chat history. How long a question parked for the owner waited for its answer. How long a ride run in AAI Live sat stalled after it ended without a pull request or a parked question. How long each merged pull request waited on CI, how many times CI was rerun, and which jobs needed the reruns. Each closed work item's metrics record carries the wait and stall times, each merged pull request gets its own CI record, and the factory report shows all three with the jobs rerun most often over a chosen window. A time whose start or end was never recorded is written as `unknown`, never guessed.

[Product doc](product/flow-metrics-waits-stalls-ci.md) · [Spec](specs/SPEC-0392-spec-flow-metrics-waits-stalls-ci.md)

### Fast document numbering in repositories with many branches

Numbering a draft no longer slows down as a repository gains branches. To avoid reusing a number taken on another branch, the allocator reads the document folders of every `origin/*` branch. It used to start one Git process per branch and folder, about 2,500 processes in a repository with 493 branches, which took minutes on Windows and made one intake submission last close to a quarter of an hour. It now reads all of them through a few batched Git calls (20 calls instead of 2,491 on a 493-branch test repository, 0.6 s instead of 36.7 s) and picks exactly the same number. Its fetches no longer download tags or recurse into submodules, a failed fetch is reported instead of passing silently, and an intake submission regenerates the index, overview and user-guide pages once instead of twice.

[Product doc](product/intake-numbering-slow-many-branches.md) · [Spec](specs/SPEC-0391-spec-intake-numbering-slow-many-branches.md)

### Bootstrap writes what it can, and points to a one-command technology contract

`/aai-bootstrap` looks at a project and writes the project's own dynamic skills (unit tests, build, lint and so on), the skill indexes for Codex and Gemini, and the `.gitignore` entries. Two things changed.

[Product doc](product/bootstrap.md) · [Spec](specs/SPEC-0387-spec-bootstrap-partial-and-tech.md)

### Every intake lands on main at once

Every requirement, issue, or change request reaches `main` and `docs/INDEX.md` as soon as it is written. `/aai-intake` prepares one commit in a separate checkout of the current remote `main`: the numbered intake plus the generated documentation pages it updates, nothing else. By default (`intake.merge: push`) it pushes that commit straight to `main`, which takes seconds and needs no pull request. When `main` refuses the push (branch protection, a ruleset or a missing permission), AAI opens a documentation pull request with the same commit instead. On GitHub it then turns on auto-merge, so the PR merges by itself once the required checks of `main` pass. Where the repository does not allow auto-merge, a background process waits for the PR's checks and merges the PR when they pass, so the agent does not wait and no repository setting is needed. The intake stays in draft status. Planning and implementation happen afterwards, in their own branch or worktree.

[Product doc](product/intake-documentation-pr.md) · [Spec](specs/SPEC-0344-spec-intake-documentation-pr.md)

### `/aai-doctor` diagnoses the real Windows and agent-CLI environment it runs on

`/aai-doctor` (`node .aai/scripts/aai-doctor.mjs`) is the AAI environment health check — a deterministic, zero-dependency script that reports one `PASS`/`WARN`/`FAIL`/`SKIP` line per category plus an overall verdict. The original 13 categories cover core files, role prompts, skills, knowledge files, `STATE.yaml` health, telemetry, git status, hooks, the RFC-0001 migration matrix, docs hygiene and vendored-layer drift.

[Product doc](product/aai-doctor.md) · [Spec](specs/SPEC-0122-spec-doctor-win-selftest.md)

### Product docs enforced at close, plus a generated USER_GUIDE rollup

Every new work item now carries an explicit product-doc decision: Intake and Planning record whether the scope is user-visible and, if so, either the product doc it will update or a recorded reason to skip one. Before a pull request is opened, one deterministic check refuses a user-visible scope that changes no product doc and records no skip reason, naming the capability and the template to start from. The same check runs on every path (`/aai-ship`, `/aai-loop` plus `/aai-pr`, and a manual close), so no entrypoint can skip it. Close events record which product doc was written or why it was skipped, and the project overview and `docs-audit --product-coverage` show which delivered capabilities have a product doc.

[Product doc](product/product-docs-enforced.md) · [Spec](specs/SPEC-0092-spec-product-docs-enforced.md)

### How long open work has been open

The project overview now shows, for every open draft and document, when it was created and for how many whole days it has been open, and for every realized item when it was created, when it was realized and how many days that took. The dates come from git history only, so they cannot drift from what actually happened. Every new intake also records a creation event, and each closed work item's metrics record carries its lead time, split into waiting, work and merge wait.

[Product doc](product/open-work-age.md) · [Spec](specs/SPEC-0381-spec-open-work-age.md)

### Every intake ends with a scope you confirm, and delivery is held to it

Every intake now ends by showing you, in plain language and in your language, three lists: what the work will do, what it will not do, and what will behave differently (new files or surfaces, changed defaults, CI or workflow changes, effects on other parts). The intake is not final, is not submitted and starts no ride until you confirm that scope. The confirmed scope is saved in the intake document and copied into the spec. Validation and Code Review compare what was delivered with it, and anything delivered beyond it without being announced blocks the pull request. A ride that finds it needs something extra stops and asks you instead of adding it.

[Product doc](product/intake-confirmed-scope.md) · [Spec](specs/SPEC-0378-spec-intake-confirmed-scope.md)

### The agent drafts a friction issue's description; the owner approves it

A friction issue filed upstream carries one certified line describing the problem. Before this change the owner had to type that line by hand, within the redactor's ASCII-only character set. Now the agent drafts it from the cluster's own fields and hands it to the engine, which certifies it with the same fail-closed redactor, stores it next to the pending draft and shows it verbatim with the exact command that files it. The owner approves by running that command, edits the stored line first, or deletes it to reject it. Nothing is published without the owner's `--confirm`, and the redactor and its allow-list are unchanged.

[Product doc](product/feedback-upsert-agent-drafted-description.md) · [Spec](specs/SPEC-0372-spec-feedback-upsert-agent-drafted-description.md)

### Ride cleanup: remove only what a ride labelled

A ride now leaves nothing behind on the machine. The test wrapper tags every run with the ride's ref, tests label the Docker containers, volumes, networks and images they create with `aai.ride=<ref>`, and temporary test folders carry the ref in their marker. When the ride ends (`/aai-merge` after a merge, or `/aai-worktree cleanup` for an abandoned ride) a sweep removes exactly those labelled resources and nothing else. An empty or malformed ref refuses before any Docker call, so a sweep can never mean "everything". A running container is never removed.

[Product doc](product/ride-cleanup-labelled-resources.md) · [Spec](specs/SPEC-0375-spec-ride-cleanup-labelled-resources.md)

### A lean path to a pull request for one commit that is already tested, and a stated reason for every lane

A fix that someone already committed and tested outside a ride used to enter `/aai-pr` with no spec, so it got the full level-2 ceremony: planning, full validation, review and the full sweep. Now `/aai-pr` first checks whether that change is one well-defined shape: exactly one commit ahead of the base, a clean working tree, a small diff that touches no protected file, and a passing test-framework run recorded for exactly that commit's tree. If it is, the ride records ceremony level 1 with a generated justification and takes the existing level-1 path. Validation still re-runs the tests on the pull request head, and one review still runs. If it is not, nothing changes.

[Product doc](product/pr-fast-lane-existing-commit.md) · [Spec](specs/SPEC-0369-spec-pr-fast-lane-existing-commit.md)

### Project hard rules in every agent shim

A project can keep its few non-negotiable rules in one project-owned file, `docs/ai/project-overrides/hard-rules.md`. The AAI sync (install and `/aai-update`) writes those rules into a marked block right after the title of every agent instruction shim: `AGENTS.md`, `CLAUDE.md`, `CODEX.md`, `GEMINI.md`, `.github/copilot-instructions.md` and `.cursor/rules/aai.mdc`. After a context compaction some harnesses keep only that shim in context, so the rules stay in front of the agent. The block also tells the agent to re-read `.aai/AGENTS.md` and `docs/knowledge/LEARNED.md` after a compaction or a new ad-hoc request, to route every repository change through the AAI path, and to carry the block into sub-agent briefs. Every sync rebuilds the block from the file, so it is never lost.

[Product doc](product/shim-hard-rules.md) · [Spec](specs/SPEC-0367-spec-shim-hard-rules.md)

### Ride start lists STATE work items nobody has touched for two weeks, and one command closes or parks each

Work items in `docs/ai/STATE.yaml` used to stay `in_progress` for months, and a later `/aai-pr` ride had to reset its scope by hand so it would not package an old item. Now every open work item (status `planned`, `in_progress` or `blocked`) gets an age: the days since its last recorded activity, read from `docs/ai/EVENTS.jsonl` and `docs/ai/METRICS.jsonl`. An item older than the threshold (14 days by default), or with no activity at all, is listed once at ride start with a recommended action and the one command for it. You choose close, park or keep; nothing is closed or parked on its own.

[Product doc](product/stale-state-work-items-warning.md) · [Spec](specs/SPEC-0373-spec-stale-state-work-items-warning.md)

### AAI attribution on commits, pull requests and issue comments

Commits, pull request bodies and issue write-back comments that AAI writes in a project now end with an AAI attribution. It replaces the harness default "Generated with Claude Code" footer and the `Co-Authored-By: Claude` and `Claude-Session` commit trailers. The line names the factory, then the model and the harness: `Powered by AAI (claude-opus-5-5, Claude Code)` on a pull request or issue comment, and the git trailer `Powered-by: AAI (claude-opus-5-5, Claude Code)` on a commit. A project can change the text or turn it off with one config key, for example for licensing reasons.

[Product doc](product/aai-attribution-footer.md) · [Spec](specs/SPEC-0366-spec-aai-attribution-footer.md)

### Follow-up registry on the decision ledger

Deferred work used to disappear. When a review found something real but the ride did not fix it, the deferral was written as free prose inside a decision entry — 14 such clauses had accumulated against exactly one typed entry, and nothing in the toolchain could list any of them. One lesson recorded that way was repeated verbatim as a defect one ride later.

[Product doc](product/aai-decisions.md) · [Spec](specs/SPEC-0129-spec-followup-registry.md)

### Intake decisions from project rules

Start an AAI intake with the goal or problem. AAI checks your request against the rules for the affected component. It uses applicable project instructions and current requirements, specs or decisions, and checks focused code and tests when the rule is unclear. One current source is enough. The intake records the rule and its source.

[Product doc](product/intake-project-rules.md) · [Spec](specs/SPEC-0335-spec-intake-project-rules.md)

### Select tests by risk

Planning chooses cases for rules that can fail in meaningfully different ways. The Test Plan names a representative input, the failure it detects, and the observable response or state. Existing assertions can cover these cases. Validation checks the plan against the affected rules and confirms that the selected tests observe the intended effects.

[Product doc](product/risk-based-test-plan.md) · [Spec](specs/SPEC-0336-spec-risk-based-test-plan.md)

### Doc-number reservation on Azure Repos

Projects hosted on Azure Repos can number their documents again. The allocator reserves each display number in `origin` before it renames a draft, and until now it always did that with an atomic push, which Azure Repos does not support: every doc stayed provisional and the merge guard blocked the pull request. When the project's platform is Azure, the allocator now reserves with plain create-only pushes, one per reserved ref, so two clones still cannot take the same number. A refusal for any other reason now shows the remote's own message instead of the git-lfs advisory that used to appear first.

[Product doc](product/azure-rejects-doc-number-reservation-push.md) · [Spec](specs/SPEC-0320-spec-azure-rejects-doc-number-reservation-push.md)

### Operating an AAI ride in Codex

During an AAI ride, the agent reports the last verified result, what is happening now, and whether an operator decision is needed. When the client supports clickable options, an actual decision uses that interface. AAI remembers a closed ride when the PR provider is temporarily unavailable and rechecks the same branch before publishing, even if a newer close commit is still local.

[Product doc](product/codex-ship-operator-experience.md) · [Spec](specs/SPEC-0327-spec-codex-ship-operator-experience.md)

### Skill descriptions name the prompt that runs them

Agent harnesses (Claude Code, Codex, Gemini and others) show only a skill's one-line description until the skill is loaded. Every AAI skill wrapper now ends that line with a pointer to what actually runs it, for example `Run by reading .aai/SKILL_SHIP.prompt.md first.`. An agent that acts on the listed summary alone still learns where the real instructions are. A check in `sync-harness-skills.mjs --check` fails when a shipped wrapper loses its pointer, points at a missing file, or grows past the length harnesses accept. `/aai-ship` also no longer ends a turn silently: every turn ends with a pull request, a decision block, a printed stop, the question for the need, or while it waits for a dispatched role to return.

[Product doc](product/harness-skill-discovery.md) · [Spec](specs/SPEC-0318-spec-skill-description-canonical-prompt-pointer.md)

### First-run onboarding: technology contract pointer, working lint skill, fresh-project TECH_EXTRACT

The first run on a freshly synced project now points you to the one step that is easy to miss: filling the technology contract. `/aai-doctor` reports a warning when `docs/TECHNOLOGY.md` is still the unfilled template seed, and `/aai-bootstrap` ends its summary with the same pointer, so the contract no longer stays empty without anyone noticing. Bootstrap also generates a lint skill that works for a project with only a legacy `.eslintrc*` config, and the TECH_EXTRACT prompt says what to do when `docs/ai/STATE.yaml` does not exist yet.

[Product doc](product/project-onboarding.md) · [Spec](specs/SPEC-0317-spec-onboarding-tech-contract-and-lint-gaps.md)

### The git hook installer runs on Node behind thin launchers

The hook installer puts the three AAI git hooks into the hooks directory git actually uses (`git rev-parse --git-path hooks/<name>`, which follows `core.hooksPath` and linked worktrees):

[Product doc](product/pre-commit-installer-on-node.md) · [Spec](specs/SPEC-0308-spec-pre-commit-installer-on-node.md)

### The AAI layer sync runs on Node behind thin launchers

The layer sync copies the vendored AAI layer (`.aai/`, the harness skill folders, the root shims, the managed `.gitignore` blocks, the Session-start hooks) from a source checkout into a project, prunes files the source no longer ships, and writes the AAI pin and a conflict advisory. It is what `/aai-update`, `install.sh` and `install.ps1` run. It now runs as one Node.js module behind two small launchers instead of two separate bash and PowerShell scripts that used to drift. The files a sync writes are the same as before; each behaviour that differs from the old scripts is a numbered, tested decision. Node.js 22 or later is now required: without it both launchers refuse, print an install hint and change nothing.

[Product doc](product/sync-on-node.md) · [Spec](specs/SPEC-0310-spec-sync-on-node.md)

### The AAI layer updater runs on Node behind thin launchers

`/aai-update` refreshes a project's vendored AAI layer from the canonical repository: it fetches the source (a local checkout, or a clone through gh, git, then an anonymous git clone), runs the source's sync into the project, and prints the changed files, the AAI_PIN lines, the newest conflict report, the doctor field report and the next steps. It now runs as one Node.js module behind two small launchers. The bash and PowerShell copies of the updater used to drift; they now share one behaviour. Each launcher keeps running the sync it ran before (`aai-sync.sh` from the shell launcher, `aai-sync.ps1` from PowerShell). Node.js 22 or later is now required: without it, both launchers refuse, print an install hint and change nothing.

[Product doc](product/update-on-node.md) · [Spec](specs/SPEC-0307-spec-update-on-node.md)

### Project bootstrap runs on Node, with a native Windows launcher

Bootstrap looks at a project (languages, package manager, task runners, test and build tools, authentication hints) and writes the project's own dynamic skills, such as a ready-made unit-test or build command, plus the local skill indexes and the runtime `.gitignore` block. It now runs as one Node.js module behind two small launchers, a shell one and a new PowerShell one, so Windows users can bootstrap without Git Bash. The files it writes are the same, byte for byte, as the previous bash bootstrap produced, except for a short list of documented corrections (for example, a credential file without a recognized variable name no longer stops the run silently). Node.js 22 or later is now required: without it, both launchers refuse, print an install hint and change nothing.

[Product doc](product/bootstrap-on-node.md) · [Spec](specs/SPEC-0306-spec-bootstrap-on-node.md)

### Docs close gate

Before a governed doc (an issue, change, debt, requirement, RFC, release or spec) is flipped to `status: done`, the close gate checks that its acceptance criteria are reconciled: every row terminal, every done row evidenced, every Review-By valid. A spec is checked against its own `## Acceptance Criteria Status` table. An intake doc (an issue, change or other non-spec doc) that has no AC table of its own is checked through its linked spec instead, because that is where its acceptance table lives: every linked spec must pass, and the output names the spec that decided. An intake doc with neither its own table nor a linked spec fails and says what is missing.

[Product doc](product/docs-close-gate.md) · [Spec](specs/SPEC-0297-spec-issue-gate-via-spec.md)

### A project-owned config that keeps a routing exception across updates

`/aai-update` replaces the shipped model routing table (`.aai/system/MODEL_ROUTING.yaml`) on every update, by design. A project that needs a different model for one role on one harness now puts that exception in `docs/ai/project-config.yaml`, a file that belongs to the project and that no sync or update writes, seeds or deletes. The orchestration dispatch applies the exception on top of the shipped table for the running harness only, and `/aai-doctor` reports it as CAT-22 Project Config. A project without the file sees no change at all.

[Product doc](product/consumer-config.md) · [Spec](specs/SPEC-0290-spec-consumer-config-routing-override.md)

### Routing and pricing tables that say how old they are

The two tables that decide which model each factory role runs on (`.aai/system/MODEL_ROUTING.yaml`) and what that run costs (`.aai/system/PRICING.yaml`) now carry a machine-readable freshness stamp, and the doctor reports when either table has gone past its refresh cadence, when a stamp is missing or malformed, or when a table cannot be read. A change to a routed model id or a price without a newer stamp fails the pricing test suite, so stamping is part of changing the table. Keeping the tables current is a central, monthly job in the upstream repository (the ROUTING_REFRESH routine), delivered to projects by `/aai-update`; projects do not maintain the tables themselves. The first refresh (2026-11-13) moved every harness section to the vendors' current model ids and corrected stale prices. On 2026-11-14 the owner bound three newer models: Gemini mechanical/standard `gemini-3.6-flash` (the replacement Google names for `gemini-3-flash-preview`), Gemini premium, Planning, Code Review and the validator alternate `gemini-4-carbon`, and Codex mechanical and Metrics Flush `gpt-5.6-luna`.

[Product doc](product/routing-table-freshness.md) · [Spec](specs/SPEC-0289-spec-routing-tables-have-an-owner-and-a-seam.md)

### Universal standing routines

Lets an operator turn a vendored, agent-neutral routine template (for example the morning "scryer" digest) into a concrete scheduled-agent installation for any harness, on demand. Previously the morning scryer existed only as a hand-rolled Anthropic-cloud trigger config: not reproducible, not reviewable, not portable off Claude Cloud, and never test-fired at creation. Now the routine is a plain, git-diffable file in the repo, and `/aai-routine` renders it into the exact payload the operator needs to install — a Claude cloud routine spec block, or a crontab line + headless-CLI runner (macOS/Linux) / Windows Scheduled Task (Windows) for Codex, Gemini, or any other CLI agent. Nothing is installed automatically: the skill only prints text for the operator (or the harness's own scheduling skill) to install, and it never runs from bootstrap, sync, or any automatic path.

[Product doc](product/universal-routines.md) · [Spec](specs/SPEC-0115-spec-universal-routines.md)

### One registry for the per-provider instruction files

Every coding agent AAI supports reads its own small instruction file in the project root: `CLAUDE.md`, `AGENTS.md`, `CODEX.md`, `GEMINI.md`, `.github/copilot-instructions.md` and `.cursor/rules/aai.mdc`, which the Agents Window of Grok Build (formerly Cursor) reads. Each one only points the agent at the canonical guide in `.aai/`. They used to be kept by hand, and they drifted: the Copilot file still listed 20 of the 42 skills, one of them already renamed.

[Product doc](product/provider-adapter-registry.md) · [Spec](specs/SPEC-0253-spec-provider-adapter-registry-slice.md)

### AAI skills in Hermes Agent

Hermes Agent can discover and select the shared AAI skills in a trusted Git project. The existing wrappers load the current project's canonical prompts; no additional skill catalog or installer is required.

[Product doc](product/hermes-agent-skill-discovery.md) · [Spec](specs/SPEC-0259-spec-hermes-agent-skill-discovery.md)

### Release notes gate

A pull request that changes a shipped surface must add a new unreleased changelog entry, or say why it has no notes. Shipped surfaces are the AAI layer, GitHub workflows, harness skill trees, root executables, and eight user-facing documentation paths: `README.md`, `AGENTS.md`, `CLAUDE.md`, `CODEX.md`, `GEMINI.md`, `SKILLS.md`, `docs/USER_GUIDE.md`, and anything under `docs/product/`. The first six are the root files `aai-sync` installs into a target; the other two are the pages AAI users read on GitHub. Matching is exact, so `docs/README.md`, `sub/README.md` and `docs/product-notes.md` are not shipped. All other docs paths stay exempt, as do tests and evidence-only changes. The release audit (`aai-release --dry-run`) classifies merged pull requests with the same function. An old unchanged entry, an empty scaffold, and a blank reason do not count.

[Product doc](product/release-notes-gate.md) · [Spec](specs/SPEC-0229-spec-release-notes-gate.md)

### Merge a named pull request and clean up after it

`/aai-merge <PR>` finishes a ride in one step. It checks the pull request you named, merges it only because you asked for that exact pull request, and then cleans up after it. For an already merged pull request it does the cleanup alone.

[Product doc](product/directed-merge-and-post-merge-cleanup.md) · [Spec](specs/SPEC-0218-spec-directed-merge-and-post-merge-cleanup.md)

### CI test impact selection

CI used to run the whole `tests/skills/` framework (~50 suites, ~25 minutes) on every single push to a pull request — including review-fix pushes that touch one file. A weekend of iteration on one PR could burn 12+ CI-hours this way.

[Product doc](product/ci-test-impact-selection.md) · [Spec](specs/SPEC-0097-spec-ci-test-impact-selection.md)

### Downstream autopilot: rides ask nothing until the merge

In a project that vendors AAI, `/aai-intake` and `/aai-ship` are the two entry points. A ride taken from them now runs intake, planning, implementation, tests, validation, review and product documentation without asking the owner about two things that belong to the canonical repository's own governance: a capability roadmap the project never wrote, and an owner signature on a specification amendment made mid-ride. The one human checkpoint stays at the merge.

[Product doc](product/downstream-autopilot.md) · [Spec](specs/SPEC-0200-spec-downstream-rides-ask-no-governance-questions.md)

### Roadmap: an ordered list of what to build next

A project can now keep a roadmap: an ordered list of the capabilities it wants built, in the order it wants them. You work with it through `/aai-roadmap`, which shows the list and offers a menu for every change, and through `/aai-ship`, which with no argument takes the next item on the list. Nobody edits the roadmap file by hand and nobody has to type a script.

[Product doc](product/roadmap.md) · [Spec](specs/SPEC-0202-spec-roadmap-serves-downstream-projects.md)

### Validation of original requirements and saved results

AAI validation compares the original request with the implementation specification and checks evidence for the exact delivered result. Required gaps, unknown results, changed saved files and stale dynamic observations prevent an accepted completion report. Repository changes use a concise evidence record; external-save requirements apply only when the requested outcome needs them.

[Product doc](product/original-request-outcome-backcheck.md) · [Spec](specs/SPEC-0183-spec-original-request-outcome-backcheck.md)

### Stale-checkout warning before intake

Before any AAI intake (change, bug, RFC, hotfix, techdebt, research, PRD, or release) asks its first question, the factory now checks — read-only — whether the checkout you're drafting against is behind. It compares your current branch against its upstream and every initialized submodule against its own remote, using a real `git fetch` rather than trusting a possibly-stale local cache. If anything is behind, you see one named line per stale ref (which branch or submodule, and by how many commits) before the first question is asked. If nothing is behind — the common case — you see nothing at all: no extra noise on a clean run. Either way, intake proceeds to check the request and project rules. You decide whether to pull first or keep going.

[Product doc](product/intake-staleness-preflight-warning.md) · [Spec](specs/SPEC-0158-spec-intake-staleness-preflight-warning.md)

### Deslop pass — removing AI slop, and finding code nobody asked for

`/aai-deslop` is an advisory pass that strips characteristic AI-generated noise from a change before review: comments that restate the next line, defensive try/catch around trusted internal calls, abstractions introduced for a single caller, behavior nobody asked for, and reformatting of untouched lines. It never blocks and never gates — skipping it is always a valid outcome.

[Product doc](product/aai-deslop.md) · [Spec](specs/SPEC-0132-spec-deslop-scope-and-unrequested-engine.md)

### Factory performance report

Answers "how efficiently is the factory running" in one self-contained page: **what it delivers** (throughput), **how fast** (speed), **at what cost** (tokens), and **at what quality** — each as an overall rollup plus a per-ISO-week trend, computed deterministically from the local ledgers (METRICS.jsonl + EVENTS.jsonl, zero network). The page refreshes itself at every work-item close, so it is a continuous overview, not a one-off snapshot.

[Product doc](product/factory-performance-report.md) · [Spec](specs/SPEC-0108-spec-factory-performance-report.md)

### Workflow metrics dashboard

Turns the local metrics ledger (`docs/ai/METRICS.jsonl`) into one self-contained interactive HTML page of per-run operational charts: token usage over time, per-skill usage frequency and cost, TDD cycle durations, worktree distribution, and publishing timeline. Token totals are real even though the ledger rarely records decomposed input/output numbers — harness usage captured as an undecomposed `usage_total_tokens=<N>` note on a run is parsed and reported as a total (never fabricated into an input/output split). Chart sections whose source data is absent across the whole dataset show a named "No data recorded in this dataset" state instead of an empty axis, so a blank chart always means "nothing recorded", never "broken page".

[Product doc](product/aai-dashboard.md) · [Spec](specs/SPEC-0127-spec-reporting-docs-true-up.md)

### Validation stops re-running the whole suite twice

Independent validation used to re-run the ENTIRE discovered test suite on every ride, even the small ones — a proof that CI produced again minutes later on the same commit. Now, on a small/typo-fix ride (the two lightest ceremony levels), the validator runs only the tests the change actually declares plus targeted probes on the seams it touches, instead of the whole repository's suite. Bigger, riskier rides keep the full independent re-run exactly as before — nothing about their depth changed. Alongside that, the factory's rule for running validation in a separate, unbiased agent no longer depends on which AI harness you're using — it detects what that harness can actually do (does it support spawning a sub-agent? with a different model? with no shared context?) and picks the strongest isolation it can, falling back gracefully rather than guessing from a name. And when a validation run asks for a different model than the implementer used, the factory now records both "what model we asked for" and "what model we actually got" — so if a platform silently substitutes a different model than requested, that's visible in the numbers instead of being mistaken for genuine independence.

[Product doc](product/validation-cost-calibration.md) · [Spec](specs/SPEC-0119-spec-validation-cost-calibration.md)

### Live status dashboard

Answers what the existing three generators (dashboard, factory-report, overview) cannot: **what is running NOW**, **what it has cost TODAY**, and **how much official plan-quota headroom is left** — with zero LLM tokens, zero network calls, node stdlib only. It reads harness session transcripts (Claude Code, Codex, Gemini CLI) through a per-harness parser registry and renders one self-contained page, `docs/ai/live-status.html`, plus its machine-readable twin `docs/ai/live-status-data.json`. It is strictly OPTIONAL: nothing in the ride path (close-work-item, the autonomous loop, CI) ever invokes it, and it is never coupled to ride ceremony.

[Product doc](product/live-status-dashboard.md) · [Spec](specs/SPEC-0114-spec-live-status-dashboard.md)

### Small changes stop paying the full ceremony price

Every ride used to pay a flat ~42-minute pipeline floor (two full CI rounds plus a 10-minute external-review window) no matter how small the change. Now a **deterministic gate** (`lane-gate.mjs`) checks four machine-readable predicates and, when ALL hold, the ride takes a **fast lane**:

[Product doc](product/lightweight-e2e-lane.md) · [Spec](specs/SPEC-0112-spec-lightweight-e2e-lane.md)

### Leaked runaway shells die at the next session start

Agent sessions can leak detached processes: a load test or background job whose cleanup lived AFTER the workload dies with its timed-out parent shell, and the leftover process spins on CPU unowned, invisibly, for days (the motivating incident: 37 busy-loops, ~15 cores, ~4 days).

[Product doc](product/orphan-sweep.md)

### Answering the factory from anywhere

When a ride hits a decision only you can make, the factory no longer has to sit blocked at a terminal waiting for you. If the scope has a linked GitHub issue or PR, the blocking question — with its `[HITL-<n>]` token and the enumerated answer options — is posted as **one comment on that thread**, the ride parks, and whichever session runs next picks up your reply and continues. You answer from a phone, hours later; the factory resumes on its own.

[Product doc](product/async-hitl-platform-comments.md) · [Spec](specs/SPEC-0111-spec-async-hitl-platform-comments.md)

### Choosing how much rigor an implementation gets

At the end of every intake, AAI now **asks you how to implement** — with a recommendation — instead of silently defaulting to the full TDD loop:

[Product doc](product/implementation-mode-choice.md) · [Spec](specs/SPEC-0109-spec-implementation-mode-choice.md)

### Staying current with AAI releases

A project built on AAI finds out that a newer AAI release exists **as a side effect of normal use** — nobody has to remember to run an update command. The existing SessionStart hook runs a best-effort, non-blocking check every time a session opens (throttled so it is not a network hit every time). A local config decides what happens:

[Product doc](product/auto-update-config.md) · [Spec](specs/SPEC-0106-spec-auto-update-config.md)

### Skills catalog (docs hub)

`docs/SKILL_CATALOG.html` is a searchable, self-contained page listing every AAI skill with its description, model hint and Goal extract. It is generated deterministically from the live `.claude/skills/` tree and regenerated automatically at every work-item close, so it can no longer drift out of date (the old hand-authored catalog was missing 8 of 35 skills).

[Product doc](product/docs-hub-generator.md) · [Spec](specs/SPEC-0102-spec-docs-hub-generator.md)

### Issue triage skill (/aai-issues)

`/aai-issues` pulls the open issues sitting on your project's git hosting platform, triages each one, and — after you approve a short list — starts the normal intake process for the ones you picked. It runs only when you invoke it; it never fires automatically from the autonomous loop. On GitHub it lists real open issues today. On Azure DevOps it explains that work items live in Azure Boards (not repo issues) and points you at the `az boards` commands instead of pretending to fetch something that doesn't exist there. On any other or unrecognized git host it tells you plainly that it can't fetch issues and to paste them in by hand or use `/aai-intake`.

[Product doc](product/issues-skill.md) · [Spec](specs/SPEC-0104-spec-issues-skill.md)

### Product docs (capability-keyed doc family)

Product docs — the user-facing "what shipped" layer — are a first-class doc family: keyed by user capability, scanned by docs-audit, listed in docs/INDEX.md under a Product section, and updated in place as multiple rides extend one capability.

[Product doc](product/product-docs-capability-model.md) · [Spec](specs/SPEC-0105-spec-product-docs-capability-model.md)

### Dev-progress view in the overview: what the factory is doing right now

The stakeholder overview page (`docs/ai/overview.html`) already showed what was delivered and what was in progress, but nothing about the ride actually running right now. It now adds an "In flight now" section: the current focus (what it is, what type of work, what phase it is in), a strategy chip, a worktree chip, a validation-status chip, a review-status chip, and a compact table of the last 5 loop ticks (role, scope, duration, harness), newest first. On a fresh clone, or whenever there is nothing actually running, the section is simply absent — no error, no empty placeholder.

[Product doc](product/dev-progress-hub.md) · [Spec](specs/SPEC-0093-spec-dev-progress-hub.md)

### Learned-append gate: structurally enforced append-only self-learning

`docs/knowledge/LEARNED.md` is the project's running list of corrections and learnings, loaded into every session to avoid repeating mistakes. Until now, anything writing to it — human or automated — was a free-form file edit, so an automated "self-improvement" step could in principle rewrite or delete an existing rule while adding a new one. This change adds a small, dependency-free gate that a write MUST pass: the resulting file has to be byte-exactly the current file plus new content appended at the end — any rewrite, reordering, mid-file insertion, or deletion is refused outright, with nothing written. The end-of-session wrap-up flow now routes every confirmed rule through a short review pass and then this gate, instead of editing the file directly.

[Product doc](product/learned-append-gate.md) · [Spec](specs/SPEC-0095-spec-learned-append-gate.md)

### Role output contracts (deterministic EXPECT validation)

Every dispatched subagent must end with a structured result block. Until now, only another model read it — a malformed or incomplete block cost an expensive round of confusion. The factory now validates each returned result block deterministically (no model call): required fields, status enum, ISO-UTC timestamps, duration arithmetic (including the negative-duration corner), and at least one evidence entry with an integer exit code. A violating block is rejected with machine-readable reasons and one re-prompt before anything reaches the shared state.

[Product doc](product/role-output-contracts.md) · [Spec](specs/SPEC-0094-spec-role-output-contracts.md)

### Friction feedback loop, activated (default-on capture + wrap-up triage)

The factory's self-improvement loop (RFC-0012) had complete infrastructure and zero data: capturing a friction observation depended on an agent remembering to do it mid-failure. Capture is now the DEFAULT action at four deterministic hook points — a validation FAIL, a remediation dispatch, a canon-file gate/lint/CI failure, and a canon-surface check failure during implementation. Session wrap-up then turns any captured observations into a triage report with proposed intake one-liners, so recurring friction becomes backlog instead of folklore.

[Product doc](product/friction-capture-default-on.md) · [Spec](specs/SPEC-0088-spec-friction-capture-default-on.md)

<!-- AAI:USERGUIDE-ROLLUP:END -->

## PR provider readiness

The PR ceremony checks the selected repository before numbering documents, staging, committing or pushing. It reads Azure client/installed azure-devops extension/repository access, or GitHub client/authentication/repository access. It never installs extensions or acquires credentials. A failure stops the ceremony with a named remedy. Successful repository read access leaves permission to create a future PR unknown.

For an explicit check, put schema version 1, absolute `repo_root`, selected `remote_name`, current `source_branch` and a distinct `target_branch` in a UTF-8 JSON file. Azure also requires `organization_url`, `project` and `repository`; GitHub requires `repository` as owner/name. Run `node .aai/scripts/pr-preflight.mjs --input <file> --json`. The timeout defaults to 10000 ms per probe; `--timeout-ms` accepts 100 through 60000. Exit codes: 0 read verified or generic/local fallback, 2 identity refusal, 3 capability/access refusal, 124 timeout. A null remote explicitly selects the existing local-only route. Generic routes report their automation limitation and invoke neither provider client.


### Codex ship continuation (project-local opt-in)

A ship ride continues executable work in the same turn; a real question uses the
client's native choice tool when available, with identical numbered text options
otherwise. An unknown PR lookup retries the same closed ride and never creates
a duplicate. Directed merge remains bound to the named PR and expected head.

Codex command hooks can additionally request one continuation when the assistant
stops early. This is off by default. In a trusted project, add the following to
`.codex/hooks.json` (merge with any existing hooks); approve Codex's project hook
trust prompt. No global hook or background process is installed by AAI:

```json
{
  "hooks": {
    "UserPromptSubmit": [{"hooks": [{"type": "command", "command": "node .aai/scripts/codex-hook.mjs"}]}],
    "Stop": [{"hooks": [{"type": "command", "command": "node .aai/scripts/codex-hook.mjs"}]}],
    "Interrupt": [{"hooks": [{"type": "command", "command": "node .aai/scripts/codex-hook.mjs"}]}]
  }
}
```

Only an explicit `$aai-ship` or `/aai-ship` invocation with an already active
ride arms the current session and turn. The hook adds the exact session/turn
arguments to the model's context. Before dispatching work, waiting, asking a
question, or reporting a checkpoint, the ride disarms via
`node .aai/scripts/codex-hook.mjs disarm <session> <turn>`.
After all work returns and a runnable step remains, the ride can call
`node .aai/scripts/codex-hook.mjs ready <session> <turn>`.
That positive readiness signal is required; a hook cannot infer whether a
subagent is still running. Fresh intake without a preexisting active ref yields.

The Stop event must match the armed session, turn, cwd and active ride, with
`stop_hook_active: false`; Plan mode, Interrupt, parked/invalid state, completed
checkpoints and unknown context yield. The hook atomically claims that turn
before reading eligibility, so duplicate deliveries cannot continue twice.
Runtime metadata stays under the Git directory (`aai/codex-stop/`), separate
from tracked project files and STATE. Do not copy hook event data from another
session. Turn contexts expire after 24 hours; later hook invocations reap only
owned expired context, claim and temporary files. No active ride creates no
context. Remove the three entries to opt out.

The same `Stop` entry also runs the menu check: an answer that ends in a numbered
list to choose from is sent back once so that the agent asks with the menu. See
[Questions come as a menu](product/question-is-a-menu-guard.md), also for the
Claude Code setup.

The payload and output follow [Codex command hook documentation](https://developers.openai.com/codex/hooks#stop).
Automated tests exercise actual JSON payloads and local CLI behavior. Native
choice rendering, project trust and live desktop Stop delivery remain manual
client checks; availability depends on the installed client.
