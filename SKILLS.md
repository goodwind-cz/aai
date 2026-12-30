# AAI Skills Reference

This document describes all universal skills included in the AAI framework.
Skills are session-scoped, multi-step prompts that compose workflow actions into reusable commands.

Hermes Agent uses the shared `.agents/skills` catalog after project trust.
See [Hermes setup and refresh](docs/USER_GUIDE.md#hermes-agent).

## Quick Reference

The table lists the full set of universal skills; rows are unnumbered on purpose
so the list cannot drift from a hard-coded count. The source of truth is the
set of wrapper directories in `.claude/skills/`.

| Skill | Description | Claude | Codex / Gemini |
|-------|-------------|--------|----------------|
| aai-check-state | Validate STATE.yaml health before running roles | `/aai-check-state` | `"Read .aai/SKILL_CHECK_STATE.prompt.md and follow it"` |
| aai-intake | Route new work to the correct intake form | `/aai-intake` | `"Read .aai/SKILL_INTAKE.prompt.md and follow it"` |
| aai-loop | Run autonomous Planning-Implementation-Validation cycles | `/aai-loop` | `"Read .aai/SKILL_LOOP.prompt.md and follow it"` |
| aai-hitl | Resolve human-in-the-loop pauses and record decisions | `/aai-hitl` | `"Read .aai/SKILL_HITL.prompt.md and follow it"` |
| aai-bootstrap | Detect project architecture and generate dynamic skills | `/aai-bootstrap` | `"Read .aai/SKILL_BOOTSTRAP.prompt.md and follow it"` |
| aai-update | Re-sync vendored AAI layer from canonical git `main` | `/aai-update` | `"Read .aai/SKILL_UPDATE.prompt.md and follow it"` |
| aai-validate-report | Generate validation report with screenshots | `/aai-validate-report` | `"Read .aai/SKILL_VALIDATE_REPORT.prompt.md and follow it"` |
| aai-share | Publish Markdown reports to Cloudflare Pages | `/aai-share` | `"Read .aai/SKILL_SHARE.prompt.md and follow it"` |
| aai-tdd | Enforced RED-GREEN-REFACTOR test-driven development | `/aai-tdd` | `"Read .aai/SKILL_TDD.prompt.md and follow it"` |
| aai-worktree | Manage git worktrees for parallel development | `/aai-worktree` | `"Read .aai/SKILL_WORKTREE.prompt.md and follow it"` |
| aai-flush | Flush metrics from STATE.yaml to METRICS.jsonl and clean up | `/aai-flush` | `"Read .aai/SKILL_FLUSH.prompt.md and follow it"` |
| aai-test-skills | Run the AAI skill test framework and suites | `/aai-test-skills` | `"Read .aai/SKILL_TEST_SKILLS.prompt.md and follow it"` |
| aai-docs-hub | Generate documentation hub and skill catalog pages | `/aai-docs-hub` | `"Read .aai/SKILL_DOCS_HUB.prompt.md and follow it"` |
| aai-auto-trigger | Suggest and auto-trigger relevant skills for context | `/aai-auto-trigger` | `"Read .aai/SKILL_AUTO_TRIGGER.prompt.md and follow it"` |
| aai-dashboard | Build metrics dashboard artifacts from telemetry | `/aai-dashboard` | `"Read .aai/SKILL_DASHBOARD.prompt.md and follow it"` |
| aai-code-review | Run AI-assisted code review on PRs/changes | `/aai-code-review` | `"Read .aai/SKILL_CODE_REVIEW.prompt.md and follow it"` |
| aai-profile | Profile workflows for token/time optimization | `/aai-profile` | `"Read .aai/SKILL_PROFILE.prompt.md and follow it"` |
| aai-doctor | Environment health check (files, skills, git, knowledge) | `/aai-doctor` | `"Read .aai/SKILL_DOCTOR.prompt.md and follow it"` |
| aai-replay | Surface relevant past learnings for current context | `/aai-replay` | `"Read .aai/SKILL_REPLAY.prompt.md and follow it"` |
| aai-session-journal | Create or resume a named human-readable project discussion session | `/aai-session-journal` | `"Read .aai/SKILL_SESSION_JOURNAL.prompt.md and follow it"` |
| aai-wrap-up | Session wrap-up with learnings capture and next steps | `/aai-wrap-up` | `"Read .aai/SKILL_WRAP_UP.prompt.md and follow it"` |
| aai-docs-audit | Docs hygiene and drift audit (orphan/false-done/stale) | `/aai-docs-audit` | `"Read .aai/SKILL_DOCS_AUDIT.prompt.md and follow it"` |
| aai-docs-canon | Consolidate layered docs into a canonical per-domain layer | `/aai-docs-canon` | `"Read .aai/SKILL_DOCS_CANON.prompt.md and follow it"` |
| aai-test-canon | Consolidate fragmented tests into a canonical per-domain suite | `/aai-test-canon` | `"Read .aai/SKILL_TEST_CANON.prompt.md and follow it"` |
| aai-pr | Scope-audited commit, push, and PR creation (never merges) | `/aai-pr` | `"Read .aai/SKILL_PR.prompt.md and follow it"` |
| aai-ship | End-to-end autopilot: need to an open PR, with ONE checkpoint at the merge (never merges) | `/aai-ship` | `"Read .aai/SKILL_SHIP.prompt.md and follow it"` |
| aai-overview | Generate the stakeholder project-overview page (delivered / in progress / waiting on you) | `/aai-overview` | `node .aai/scripts/generate-overview.mjs` |
| aai-verify | Verification-before-completion gate (IDENTIFY-RUN-READ-VERIFY-CLAIM) | `/aai-verify` | `"Read .aai/SKILL_VERIFY.prompt.md and follow it"` |
| aai-debug | Systematic-debugging root-cause gate (READ-REPRODUCE-ISOLATE-FIX-AT-CAUSE) | `/aai-debug` | `"Read .aai/SKILL_DEBUG.prompt.md and follow it"` |
| aai-scout | Optional pre-implementation readiness score 0-100, GO/HOLD advisory at 70 (never blocks) | `/aai-scout` | `"Read .aai/SKILL_SCOUT.prompt.md and follow it"` |
| aai-deslop | Optional AI-slop removal pass before review (diff scope or --all for .aai/'s scripts+system config, not the whole tree, ask-and-stop if neither given), behavior unchanged (never blocks) | `/aai-deslop` | `"Read .aai/SKILL_DESLOP.prompt.md and follow it"` |
| aai-interrogate | Optional plan decision-walk, one pre-answered question at a time, ledger to decisions.jsonl (never blocks) | `/aai-interrogate` | `"Read .aai/SKILL_INTERROGATE.prompt.md and follow it"` |
| aai-issues | On-demand: fetch, triage, and (after one approval checkpoint) turn open platform issues into approved intakes | `/aai-issues` | `"Read .aai/SKILL_ISSUES.prompt.md and follow it"` |
| aai-feedback-triage | Offline friction triage: reads the local friction spool, scores/clusters observations, writes a LOCAL report (no network) — step 1 to report AAI-layer problems/friction upstream to the canonical repo | `/aai-feedback-triage` | `"Read .aai/SKILL_FEEDBACK_TRIAGE.prompt.md and follow it"` |
| aai-feedback-upsert | Turns triage clusters into redacted, deduplicated, budget-capped GitHub issue DRAFTS for the canonical repo; DEFAULT WRITES NOTHING — filing only via explicit `--publish <fp> --confirm` — step 2 to report AAI-layer problems/bugs upstream to the canonical repo | `/aai-feedback-upsert` | `"Read .aai/SKILL_FEEDBACK_UPSERT.prompt.md and follow it"` |
| aai-routine | On-demand: render a vendored standing-routine template (e.g. the morning scryer) into the harness-appropriate installation payload, merge-rights gated on a decisions.jsonl authorization record | `/aai-routine` | `"Read .aai/SKILL_ROUTINE.prompt.md and follow it"` |
| aai-factory-report | Use when the user wants a continuous factory-efficiency overview — what the AAI factory delivers, how fast, at what token cost, and at what quality, trended over time — rendered as a self-contained HTML page from the METRICS and EVENTS ledgers. Run via node .aai/scripts/generate-factory-report.mjs. | `/aai-factory-report` | `node .aai/scripts/generate-factory-report.mjs` |
| aai-live | Use when you want to watch, in a browser, what every AAI agent is doing right now and whether anything waits on you — a locally served page, zero tokens, refreshes itself. Run by reading .aai/SKILL_LIVE.prompt.md first. | `/aai-live` | `"Read .aai/SKILL_LIVE.prompt.md and follow it"` |
| aai-merge | Use when the owner directs you to merge a named pull request, or when a pull request is already merged and its leftovers (draft copies, base checkout, focus, worktree, branch) need safe cleanup. Runs the open-PR gates and prints the one pinned merge command, or the archive-first idempotent cleanup of a merged PR. Merges only on the owner's explicit invocation for that one PR. Run by reading .aai/SKILL_MERGE.prompt.md first. | `/aai-merge` | `"Read .aai/SKILL_MERGE.prompt.md and follow it"` |
| aai-release | Use when a validated scope is ready to ship a release — rolls CHANGELOG.md [unreleased] into a versioned section, commits, tags, publishes a GitHub release, and pushes, behind an operator-gated confirm with a safe default dry-run. Run by reading .aai/SKILL_RELEASE.prompt.md first. | `/aai-release` | `"Read .aai/SKILL_RELEASE.prompt.md and follow it"` |
| aai-roadmap | Use when the user wants to see, order or change the project's roadmap (the ordered list of capabilities to build next), set up or switch off the maintenance budget, or harvest roadmap candidates from drafts and friction. Every action is a menu with a recommended default; nothing is hand-edited. Trigger phrases - "roadmap", "what is next", "plan the order", "add to the roadmap". Run by reading .aai/SKILL_ROADMAP.prompt.md first. | `/aai-roadmap` | `"Read .aai/SKILL_ROADMAP.prompt.md and follow it"` |
| aai-security-audit | Use when the repository may hold committed secrets, dependencies or CI actions with known vulnerabilities, or risky shell and Node patterns, or for a periodic security review. Reports each finding by place and evidence, never a secret value; fixes only batches the owner approves. Run by reading .aai/SKILL_SECURITY_AUDIT.prompt.md first. | `/aai-security-audit` | `"Read .aai/SKILL_SECURITY_AUDIT.prompt.md and follow it"` |
| aai-tech | Use when docs/TECHNOLOGY.md is still the template seed (bootstrap or /aai-doctor says so) or the technology contract needs regenerating from the repository - extracts the stack, commands and constraints into docs/TECHNOLOGY.md. Trigger phrases - "technology contract", "fill TECHNOLOGY.md", "tech extract". Run by reading .aai/TECH_EXTRACT.prompt.md first. | `/aai-tech` | `"Read .aai/TECH_EXTRACT.prompt.md and follow it"` |
| aai-tests-audit | Use when tests/ may hold orphan, duplicate, stale, never-failing or always-skipping tests, for a periodic test hygiene review, or to shrink the suite without losing coverage. Reports each finding with evidence and a removal proof; moves tests to tests/_archive/ only in the operator-approved remediation mode. Run by reading .aai/SKILL_TESTS_AUDIT.prompt.md first. | `/aai-tests-audit` | `"Read .aai/SKILL_TESTS_AUDIT.prompt.md and follow it"` |

## Skills in Detail

### aai-check-state

Validates `docs/ai/STATE.yaml` for structural correctness before any role runs.
Use when you suspect state corruption or before starting a new work session.

```bash
# Claude
/aai-check-state

# Codex
codex "Read .aai/SKILL_CHECK_STATE.prompt.md and follow it"
```

### aai-intake

Routes new work to the correct intake form (PRD, Change, Issue, Hotfix, TechDebt, Research, RFC, Release).
Asks minimal questions to classify the request and produce a structured document.

```bash
# Claude
/aai-intake

# Codex
codex "Read .aai/SKILL_INTAKE.prompt.md and follow it"
```

### aai-loop

Runs autonomous Planning -> Implementation -> Validation -> Remediation cycles.
Continues until a stop condition is met: `project_status=paused`, `human_input.required=true`, or `last_validation.status=pass`.

```bash
# Claude
/aai-loop

# Codex
codex "Read .aai/SKILL_LOOP.prompt.md and follow it"
```

### aai-hitl

Resolves human-in-the-loop pauses. Reads the blocking question from STATE.yaml, surfaces it to the human, records the decision in `docs/decisions/DECISION-*.md` and `docs/ai/decisions.jsonl`, then unblocks STATE.yaml.

```bash
# Claude
/aai-hitl

# Codex
codex "Read .aai/SKILL_HITL.prompt.md and follow it"
```

### aai-bootstrap

Detects project architecture (package manager, test frameworks, build tools, CI/CD) and generates optimized dynamic skills in `.claude/skills/`. Also refreshes cross-agent discovery indexes for Codex and Gemini.

```bash
# Claude
/aai-bootstrap

# Codex
codex "Read .aai/SKILL_BOOTSTRAP.prompt.md and follow it"
```

**Generated skills** (examples): `aai-test-e2e`, `aai-test-unit`, `aai-build`, `aai-lint`, `aai-deploy`.

### aai-update

Re-syncs the current project's vendored AAI layer from the `main` branch of the canonical git repository. Supports private upstream repositories by preferring authenticated checkout, reports any sync conflict advisory, and recommends post-update checks such as `/aai-bootstrap`, `/aai-doctor`, and `/aai-test-skills`.

```bash
# Claude
/aai-update
/aai-update --dry-run

# Codex
codex "Read .aai/SKILL_UPDATE.prompt.md and follow it"
```

### aai-validate-report

Generates a validation report with screenshots and executable evidence. Produces a Markdown report suitable for sharing.

```bash
# Claude
/aai-validate-report

# Codex
codex "Read .aai/SKILL_VALIDATE_REPORT.prompt.md and follow it"
```

### aai-share

Publishes Markdown reports (with embedded images) to Cloudflare Pages. Returns a public shareable URL. Useful for sharing validation reports, decisions, or documentation.

```bash
# Claude
/aai-share docs/ai/reports/VALIDATION_REPORT.md

# Codex
codex "Read .aai/SKILL_SHARE.prompt.md and follow it"
```

**Prerequisites:**
- Cloudflare account with Pages enabled
- Wrangler CLI installed and authenticated (`npx wrangler whoami`)

**First-time setup:**

```bash
# 1. Create free Cloudflare account at https://dash.cloudflare.com/sign-up

# 2. Install Wrangler CLI
npm install -g wrangler

# 3. Authenticate (opens browser)
wrangler login

# 4. Verify
npx wrangler whoami

# 5. Create Pages project
wrangler pages project create aai-reports
```

**Features:**
- Automatic Markdown to HTML conversion via `share-convert.mjs` (zero dependencies)
- Image support (copies referenced assets to publish dir)
- Per-project branch isolation (repo name → `<repo>.aai-reports.pages.dev`)
- Free hosting on Cloudflare Pages (unlimited sites, 500 builds/month)
- Publishing records saved to `docs/ai/published/history.jsonl`

### aai-tdd

Enforced RED-GREEN-REFACTOR test-driven development cycle with evidence capture at each phase.

```bash
# Claude
/aai-tdd

# Codex
codex "Read .aai/SKILL_TDD.prompt.md and follow it"
```

**Phases:**
1. **RED** — Write a failing test, capture evidence to `docs/ai/tdd/red-*.log`
2. **GREEN** — Minimal implementation to pass the test, capture evidence
3. **REFACTOR** — Improve code quality without changing behavior, capture evidence

**Prerequisites:** `STATE.yaml` must have `current_focus` and `active_work_items` set.

Inspired by the [Superpowers framework](https://github.com/obra/superpowers).

### aai-flush

Flushes completed work item metrics from `docs/ai/STATE.yaml` into the append-only `docs/ai/METRICS.jsonl` ledger and cleans up stale state. Normally triggered automatically by the loop after a PASS validation, but use this skill manually when:
- The loop exited before completing the flush
- You validated manually outside the loop
- STATE.yaml has stale metrics or done work items that need cleanup

```bash
# Claude
/aai-flush

# Codex
codex "Read .aai/SKILL_FLUSH.prompt.md and follow it"
```

### aai-worktree

Manages git worktrees for parallel isolated development. Avoids branch-switching overhead when working on multiple tasks simultaneously.

```bash
# Claude
/aai-worktree setup <task-name>
/aai-worktree switch <task-name>
/aai-worktree list
/aai-worktree cleanup <task-name>
/aai-worktree sync <task-name>

# Codex
codex "Read .aai/SKILL_WORKTREE.prompt.md and follow it"
```

**Commands:**
- `setup` — Create new worktree with AAI state initialized
- `switch` — Move between existing worktrees
- `list` — Show all active worktrees
- `cleanup` — Remove completed worktree, archive STATE.yaml
- `sync` — Rebase worktree on base branch

### aai-doctor

Performs a comprehensive environment health check of the entire AAI project: core files, role prompts, skills, knowledge files, STATE.yaml, telemetry, git status, and pre-compact hook configuration. Broader than `/aai-check-state` which only validates STATE.yaml invariants.

```bash
# Claude
/aai-doctor

# Codex
codex "Read .aai/SKILL_DOCTOR.prompt.md and follow it"
```

Inspired by [pro-workflow](https://github.com/rohitg00/pro-workflow) `/doctor` command.

### aai-replay

Surfaces relevant past learnings for the current work context. Reads STATE.yaml to determine focus, then searches `docs/knowledge/LEARNED.md`, `docs/knowledge/PATTERNS.md`, `docs/knowledge/FACTS.md`, and `docs/ai/decisions.jsonl` for keyword matches. Shows only relevant results.

```bash
# Claude
/aai-replay                    # Auto-detect context from STATE.yaml
/aai-replay authentication     # Search for specific topic

# Codex
codex "Read .aai/SKILL_REPLAY.prompt.md and follow it"
```

Inspired by [pro-workflow](https://github.com/rohitg00/pro-workflow) `/replay` command.

### aai-session-journal

Creates or updates a named project discussion journal in `docs/project-sessions/`. This is the durable, agent-neutral place for human-readable rationale, ongoing discussion context, and resume notes in the user's language. It is intentionally separate from runtime state and from formal delivery artifacts.

```bash
# Claude
/aai-session-journal "Authentication redesign"

# Codex
codex "Read .aai/SKILL_SESSION_JOURNAL.prompt.md and follow it"
```

Use it when:
- you want a named session you can return to later
- multiple agents will work from subsets of information
- you need a human-language trail of why direction changed
- you want continuity that does not depend on vendor chat history

Outputs:
- `docs/project-sessions/INDEX.md`
- `docs/project-sessions/<YYYY-MM-DD>-<slug>.md`

### aai-wrap-up

Session wrap-up ritual that captures learnings, summarizes accomplishments, proposes new rules for `docs/knowledge/LEARNED.md`, checks for uncommitted work, and prepares context for the next session. Can be auto-triggered when the user says "bye", "done", "hotovo", etc.

```bash
# Claude
/aai-wrap-up

# Codex
codex "Read .aai/SKILL_WRAP_UP.prompt.md and follow it"
```

Inspired by [pro-workflow](https://github.com/rohitg00/pro-workflow) `/wrap-up` command.

### aai-docs-audit

Docs hygiene and drift audit (RFC-0002). Classifies every governed doc as
orphan, false-done, stale, or clean, and verifies acceptance criteria against
the actual code ("verify <DOC-ID>"). Also provides the offline close gate
(`--gate <DOC-ID>`) and body lint (`--lint-body`, `--lint-body-file`) used by
the pre-commit hook (`close_gate` / `body_lint` config keys, report-only by
default). The audit reports; the operator decides — docs are edited only in
the operator-approved remediation/verify modes.

```bash
# Claude
/aai-docs-audit

# Codex
codex "Read .aai/SKILL_DOCS_AUDIT.prompt.md and follow it"
```

### aai-docs-canon

Docs canonicalization (RFC-0003). Consolidates layered intake/specs/RFCs into
one canonical, function-categorized doc per domain in `docs/canonical/`,
preserving and back-linking originals in `docs/_archive/`. Two phases:
Phase 1 analyzes and proposes an AI domain map gated by human approval;
Phase 2 auto-synthesizes the canonical docs, archives originals, and reports
drift on re-run.

```bash
# Claude
/aai-docs-canon

# Codex
codex "Read .aai/SKILL_DOCS_CANON.prompt.md and follow it"
```

### aai-test-canon

Test canonicalization (RFC-0006). Consolidates fragmented per-change/issue
tests into a canonical per-domain layer in `tests/canonical/` (anchored on the
canonical docs domain map), preserving and back-linking originals in
`tests/_archive/`. Phase 1 builds a traceability matrix and coverage-gap
report gated by human approval; Phase 2 consolidates the tests, scaffolds
failing/pending RED stubs for uncovered acceptance criteria (handing off to
`aai-tdd`), and reports drift on re-run.

```bash
# Claude
/aai-test-canon

# Codex
codex "Read .aai/SKILL_TEST_CANON.prompt.md and follow it"
```

### aai-pr

PR ceremony for a validated, review-passed scope. Derives the scope file-list
from STATE/spec, stages ONLY in-scope paths, audits staged-vs-scope, commits
with project conventions, pushes, and opens the PR via `gh pr create`.
It never merges — merging is an operator action.

```bash
# Claude
/aai-pr

# Codex
codex "Read .aai/SKILL_PR.prompt.md and follow it"
```

### aai-feedback-triage

Step 1 of the sanctioned channel to report AAI-layer problems/friction upstream
to the canonical repo (RFC-0012). Runs the deterministic offline engine
`.aai/scripts/aai-feedback-triage.mjs` over the local friction spool
(`docs/ai/friction/observations.jsonl`): gates, scores, and clusters the
observations and writes a LOCAL triage report
(`docs/ai/friction/triage-report.json`). No GitHub token, no network, no issue
writes — nothing leaves your machine.

```bash
# Claude
/aai-feedback-triage

# Codex
codex "Read .aai/SKILL_FEEDBACK_TRIAGE.prompt.md and follow it"
```

### aai-feedback-upsert

Step 2 to report AAI-layer problems/bugs upstream to the canonical repo (the
`upsert.destination` pinned in `.aai/feedback.yaml`). Runs
`.aai/scripts/aai-feedback-upsert.mjs`, which turns the triage report's
`review_candidate` clusters into transmit-redacted, deduplicated, budget-capped
GitHub issue DRAFTS under `docs/ai/friction/pending-issues/`. THE DEFAULT RUN
WRITES NOTHING TO GITHUB — an issue is filed only via the explicit,
human-confirmed `--publish <fingerprint> --confirm` step, which re-runs the
redaction and budget check immediately before the single mutating call.

```bash
# Claude
/aai-feedback-upsert

# Codex
codex "Read .aai/SKILL_FEEDBACK_UPSERT.prompt.md and follow it"
```

## Agent-Specific Invocation

| Agent | How to invoke skills |
|-------|---------------------|
| **Claude** | Use slash commands directly: `/aai-bootstrap`, `/aai-tdd`, etc. |
| **Codex** | Start with a prompt that names the file: `codex "Read .aai/SKILL_<NAME>.prompt.md and follow it"` |
| **Gemini** | Start with a prompt that names the file: `gemini "Read .aai/SKILL_<NAME>.prompt.md and follow it"` |
| **Copilot** | Reference the prompt file in chat: `Follow .aai/SKILL_*.prompt.md` |

## Project-Specific Skills

After running `/aai-bootstrap`, additional skills are generated based on your project's architecture.
These live in `.claude/skills/` and use the `aai-` prefix (e.g., `aai-test-e2e`, `aai-build`).

Dynamic skill indexes are written to:
- `.codex/skills.local/README.md`
- `.gemini/skills.local/README.md`

## Typical Workflow

```
/aai-replay          # Surface relevant past learnings
/aai-session-journal # Create or resume named discussion thread
/aai-intake          # Start new work
/aai-loop            # Run autonomous cycles (supports checkpoint_mode=staged)
/aai-hitl            # Resolve human decision (if loop pauses)
/aai-validate-report # Generate evidence report
/aai-flush           # Flush metrics & clean state (if loop didn't)
/aai-share report.md # Share report publicly
/aai-wrap-up         # Capture session learnings
```
