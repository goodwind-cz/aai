# Agent Guide (Canonical)

This repository uses a reusable AAI.

## Canonical sources
- Project constitution (ratified principles, checked at spec freeze): docs/CONSTITUTION.md
- Workflow (single source): .aai/workflow/WORKFLOW.md
- Semantic roles: .aai/roles/ROLES.md
- Technology contract: docs/TECHNOLOGY.md (created by .aai/TECH_EXTRACT.prompt.md)
- Fact memory: docs/knowledge/FACTS.md
- Pattern library (project): docs/knowledge/PATTERNS.md
- Pattern library (universal, sync-managed): .aai/knowledge/PATTERNS_UNIVERSAL.md
- UI map: docs/knowledge/UI_MAP.md
- Prompts: .aai/*.prompt.md
- Subagent protocol: .aai/SUBAGENT_PROTOCOL.md
- Human playbook: .aai/PLAYBOOK.md
- Runtime state writer: .aai/scripts/state.mjs (transactional STATE.yaml CLI — never hand-edit docs/ai/STATE.yaml)
- Coordination locks (optional): .aai/system/LOCKS.md
- Metrics ledger: docs/ai/METRICS.jsonl
- Model pricing: .aai/system/PRICING.yaml
- Loop tick log: docs/ai/LOOP_TICKS.jsonl
- Learned rules: docs/knowledge/LEARNED.md
- Decision log: docs/ai/decisions.jsonl
- Project session journal index: docs/project-sessions/INDEX.md

To update the AAI layer from a template worktree, see .aai/scripts/aai-sync.(sh|ps1) and .aai/system/AAI_PIN.md.

## How to run (recommended)
1) Decide next action:
   - Run .aai/ORCHESTRATION.prompt.md (single)
   - Or .aai/ORCHESTRATION_PARALLEL.prompt.md (parallel, resource-sensitive)
   - Or .aai/ORCHESTRATION_HITL.prompt.md (human decision gating)

2) Execute the dispatched role:
   - Planning / Implementation Preparation / Implementation or TDD / Validation / Code Review / Remediation
   - Planning: .aai/PLANNING.prompt.md
   - Implementation Preparation: .aai/SKILL_WORKTREE.prompt.md (recommendation gate)
   - Implementation: .aai/IMPLEMENTATION.prompt.md
   - TDD Implementation: .aai/SKILL_TDD.prompt.md
   - Validation: .aai/VALIDATION.prompt.md
   - Code Review: .aai/SKILL_CODE_REVIEW.prompt.md
   - Remediation: .aai/REMEDIATION.prompt.md
   - Follow the referenced prompt file exactly.

3) Closeout: when Validation and Code Review PASS, open the PR via /aai-pr
   (.aai/SKILL_PR.prompt.md). The agent merges only when
   `node .aai/scripts/merge-policy.mjs --check --pr <n>` allows a lane under
   the owner-signed docs/ai/merge-policy.yaml, as scoped in SKILL_PR step 6;
   otherwise merging is operator-only. One sanctioned exception: every intake
   lands on main at once: `intake-doc-submit.mjs` pushes the intake-only commit straight to main, else
   the intake-only documentation PR merges by auto-merge or after checks
   (SKILL_INTAKE STEP 2.65; `intake.merge: wait` leaves it to a human, `local` or `--local` opts out); it refuses any other path.
   A delegated brief carries the product-doc obligation: `user_visible`/`product_doc`, `product-doc-check.mjs`.

### Canonical test invocation

- Windows: `powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 <command...>`
- POSIX: `bash .aai/scripts/aai-run-tests.sh <command...>`

Run it from the repository root; when elsewhere, cd to the repo root first - never rewrite the script path relative to the current directory.
Never invoke bash.exe, sh, or wsl directly for test runs, and never via CWD-relative paths from a subdirectory - the dispatcher owns interpreter routing.

### Entry points (low-token)

```
Follow .aai/INTAKE_PRD.prompt.md
Follow .aai/INTAKE_CHANGE.prompt.md
Follow .aai/INTAKE_ISSUE.prompt.md
Follow .aai/INTAKE_RESEARCH.prompt.md
Follow .aai/INTAKE_HOTFIX.prompt.md
Follow .aai/INTAKE_TECHDEBT.prompt.md
Follow .aai/INTAKE_RFC.prompt.md
Follow .aai/INTAKE_RELEASE.prompt.md
Follow .aai/ORCHESTRATION.prompt.md
Follow .aai/ORCHESTRATION_PARALLEL.prompt.md
Follow .aai/ORCHESTRATION_HITL.prompt.md
Follow .aai/BOOTSTRAP_DIFF.prompt.md
Follow .aai/GENERATE_README.prompt.md
Follow .aai/METRICS_FLUSH.prompt.md
Follow .aai/METRICS_REPORT.prompt.md
Follow .aai/MEMORY_REVIEW.prompt.md
```

### Skills (agent-invocable, session-scoped)

Skills are higher-level entry points that compose multiple steps within a single agent session.
Use them when the agent supports subagent spawning or sequential tool use.

#### Universal Skills (AAI Template)
```text
Follow .aai/SKILL_SHIP.prompt.md         # End-to-end autopilot: need -> intake -> loop -> product docs -> PR -> ONE checkpoint at the merge (never merges)
Follow .aai/SKILL_LOOP.prompt.md         # Full autonomous multi-tick loop (replaces shell loop runner)
Follow .aai/SKILL_INTAKE.prompt.md       # Universal intake router — auto-detects type from description
Follow .aai/SKILL_HITL.prompt.md         # Human-in-the-loop resolver — surfaces blocked question, unblocks state
Follow .aai/SKILL_CHECK_STATE.prompt.md  # STATE.yaml health check — validates all invariants
Follow .aai/SKILL_BOOTSTRAP.prompt.md    # Generate project-specific optimized skills
Follow .aai/SKILL_VALIDATE_REPORT.prompt.md # Validation report with screenshot evidence for chat review
Follow .aai/SKILL_CANONICALIZE.prompt.md # RETIRED: deprecation notice only, deleted in the next release
Follow .aai/SKILL_TDD.prompt.md          # Enforced RED-GREEN-REFACTOR test-driven development (Superpowers pattern)
Follow .aai/SKILL_WORKTREE.prompt.md     # Git worktree management for parallel development (Superpowers pattern)
Follow .aai/SKILL_CODE_REVIEW.prompt.md  # Single dual-verdict review: spec_compliance + code_quality in one pass, mandatory cannot_verify list
Follow .aai/SKILL_SHARE.prompt.md        # Publish reports to Cloudflare Pages with shareable URL
Follow .aai/SKILL_FLUSH.prompt.md        # Manual metrics flush & state cleanup (when loop doesn't complete it)
Follow .aai/SKILL_DOCTOR.prompt.md       # Environment health check — validates files, skills, knowledge, git (pro-workflow)
Follow .aai/SKILL_DOCS_AUDIT.prompt.md   # Docs hygiene & drift audit — orphan/false-done/stale detection (RFC-0002)
Follow .aai/SKILL_DOCS_CANON.prompt.md   # Docs canonicalization — consolidate layered intake/specs/RFCs into a canonical per-domain layer in docs/canonical/, archive originals (RFC-0003)
Follow .aai/SKILL_TEST_CANON.prompt.md   # Test canonicalization — consolidate fragmented tests into tests/canonical/, archive originals, scaffold RED stubs (RFC-0006)
Follow .aai/SKILL_PR.prompt.md           # PR ceremony — scope-only staging, staged-vs-scope audit, commit, push, gh pr create; NEVER merges (operator merges)
Follow .aai/SKILL_TEST_SKILLS.prompt.md  # Run the AAI skill test framework and suites
Follow .aai/SKILL_DOCS_HUB.prompt.md     # Generate the searchable HTML skill catalog / docs hub
Follow .aai/SKILL_AUTO_TRIGGER.prompt.md # DEPRECATED — triggers.json has no runtime consumer; the notice points to wrapper-description trigger phrases (SPEC-0014)
Follow .aai/SKILL_DASHBOARD.prompt.md    # Metrics dashboard from telemetry (publishable via /aai-share)
Follow .aai/SKILL_PROFILE.prompt.md      # Token/time/cache profiling with optimization suggestions
Follow .aai/SKILL_UPDATE.prompt.md       # Re-sync the vendored AAI layer from canonical main
Follow .aai/SKILL_REPLAY.prompt.md       # Contextual learning replay — surfaces relevant past learnings (pro-workflow)
Follow .aai/SKILL_SESSION_JOURNAL.prompt.md # Named project session journal — human-readable cross-agent discussion trail
Follow .aai/SKILL_WRAP_UP.prompt.md      # Session wrap-up — capture learnings, propose rules, prepare next session (pro-workflow)
Follow .aai/SKILL_VERIFY.prompt.md       # Verification-before-completion gate — IDENTIFY-RUN-READ-VERIFY-CLAIM (Superpowers pattern)
Follow .aai/SKILL_DEBUG.prompt.md        # Systematic-debugging root-cause gate — READ-REPRODUCE-ISOLATE-FIX-AT-CAUSE (Superpowers pattern)
Follow .aai/SKILL_SCOUT.prompt.md        # OPTIONAL advisory: pre-implementation readiness score 0-100, GO/HOLD at 70, never blocks (pro-workflow)
Follow .aai/SKILL_DESLOP.prompt.md       # OPTIONAL advisory: AI-slop removal before review, --diff or --all scope (ask-and-stop if neither given), behavior unchanged, never blocks (pro-workflow)
Follow .aai/SKILL_INTERROGATE.prompt.md  # OPTIONAL advisory: plan decision-walk, one pre-answered question at a time, ledger to decisions.jsonl, never blocks (pro-workflow)
```

#### Project-Specific Skills (Auto-Generated)

After running `/aai-bootstrap`, the following skills are auto-generated in `.claude/skills/`:

```text
/aai-test-e2e    # Run E2E tests (Playwright/Cypress) - auto-detects MCP server
/aai-test-unit   # Run unit tests (Jest/Vitest/Pytest) - incremental mode
/aai-build       # Build commands (Vite/Webpack/tsc) - optimized for quick validation
/aai-lint        # Lint and format (ESLint/Prettier/Ruff) - targeted file mode
/aai-deploy      # Deployment shortcuts (if CI/CD detected)
```

**Benefits:**
- 90% token reduction for common tasks
- MCP server integration when available
- Preserved during `aai-sync` updates

See [.aai/system/DYNAMIC_SKILLS.md](.aai/system/DYNAMIC_SKILLS.md) for details.

Skill selection guide:

- Use SKILL_LOOP to run the autonomous loop; the shell loop runner is retired.
- Use SKILL_INTAKE instead of picking a specific INTAKE_*.prompt.md manually.
- Use SKILL_HITL after SKILL_LOOP pauses with "LOOP PAUSED — Human decision required".
- Use SKILL_CHECK_STATE before any role dispatch to catch state drift or corruption.
- Use SKILL_BOOTSTRAP on first use or after architecture changes to generate project-specific skills.
- Use SKILL_VALIDATE_REPORT when validation must include screenshot evidence and a chat-readable report.
- **NEW:** Use SKILL_TDD for test-driven development with mandatory RED-GREEN-REFACTOR cycles.
- **NEW:** Use SKILL_WORKTREE for parallel development using git worktrees (isolates features/tasks).
- **NEW:** Use SKILL_WORKTREE recommendation gate before implementation when Planning marks worktree as recommended or required.
- **NEW:** Use SKILL_CODE_REVIEW after validation for merge/PR readiness. Review works on a clean diff and does not require a worktree.
- **NEW:** Use SKILL_DOCTOR to diagnose the full AAI environment (broader than CHECK_STATE).
- **NEW:** Use SKILL_DOCS_AUDIT for docs hygiene: per-doc classification, drift verdicts, and operator-approved remediation (RFC-0002). The audit reports; the operator decides.
- **NEW:** Use SKILL_DOCS_CANON when layered docs have no single "current state" view per feature: Phase 1 proposes an AI domain map gated by human approval; Phase 2 auto-synthesizes one canonical doc per domain in docs/canonical/, archives originals to docs/_archive/ with back-links, and reports drift on re-run (RFC-0003).
- **NEW:** Use SKILL_REPLAY to surface relevant past learnings before starting work.
- **NEW:** Use SKILL_SESSION_JOURNAL to create or resume a named project discussion thread in the user's language.
- **NEW:** Use SKILL_WRAP_UP at the end of a session to capture learnings and prepare next session.
- **NEW:** SKILL_LOOP now supports checkpoint_mode (none/staged/paranoid) for phase-gated approval.

Implementation strategy guide:

- Planning must set `implementation_strategy.selected` to `loop`, `tdd`, or `hybrid` before freezing a spec.
- `loop` uses .aai/IMPLEMENTATION.prompt.md for a focused implementation pass over the Test Plan.
- `tdd` uses .aai/SKILL_TDD.prompt.md and enforces RED-GREEN-REFACTOR per TEST-xxx.
- `hybrid` splits the spec explicitly: risky behavior through TDD, simple glue through Implementation.
- If a user invokes TDD before setup is complete, SKILL_TDD runs orchestration preflight until a frozen spec and Test Plan exist, or until human input is required.

Worktree and review policy:

- Planning recommends worktree isolation as `not_needed`, `optional`, `recommended`, or `required`.
- `recommended` and `required` are human decision gates. The agent must ask before creating a worktree,
  unless /aai-ship's defaults or `autonomy: high` (owner-set) record it.
- The user may choose inline mode even when worktree is required; record the override and rationale.
- Code review does not require a worktree. It requires an explicit clean diff scope.
- Inline mode must establish `worktree.inline_review_scope` before implementation and before review.
- If inline diff scope contains unrelated changes, block and ask for exact paths or a diff range.
- Merge/PR readiness requires Validation PASS and Code Review PASS, unless the user explicitly waives review.

One branch per work item:

- Every work item is developed on a dedicated branch whose name contains its `current_focus.ref_id` (the existing `<type>/<ref-id>` convention, e.g. `fix/branch-per-work-item-hygiene`). Never pile a new work item onto a stale or shared branch.
- SKILL_PR's "0. BRANCH HYGIENE" precondition (`.aai/scripts/branch-guard.mjs`) fails closed before any push if the current branch is the base branch, is detached, or does not correspond to the current ref_id. It is read-only and never rewrites history — an already-committed wrong branch is reported with remediation, not auto-fixed.
- `node .aai/scripts/branch-guard.mjs --suggest` prints the canonical `<type-token>/<ref-id>` branch name so implementation can cut the branch up front.

### Friction capture (shadow)

Every universal skill shares one seam: `.aai/system/FRICTION_PROTOCOL.md` →
"Skill wiring (shadow capture)". When you hit an AAI-owned failure (per that
doc's taxonomy, honoring its exclusions), record one observation via
`node .aai/scripts/aai-friction.mjs record --input <path|->`. Capture is
best-effort, local-only, and never masks the skill's own result — swallow any
capture error and continue. Do not restate the protocol here; follow the seam.

### Reporting AAI-layer problems upstream

Captured friction has a sanctioned outbound channel: `/aai-feedback-triage`
(offline — scores/clusters the local spool into a LOCAL report, no network)
followed by `/aai-feedback-upsert` (redacted, deduplicated, budget-capped GitHub
issue drafts; prepare-only by default — an issue is filed ONLY via the explicit,
human-confirmed `--publish <fingerprint> --confirm` step). The destination repo is
pinned in `.aai/feedback.yaml` (`upsert.destination`). For a one-off report that
should not wait for triage, the ad-hoc fallback is
`gh issue create --repo <upsert.destination value>` — always pass `--repo` with
the destination pinned in `.aai/feedback.yaml`, NEVER file it against the
current project repo (in a downstream project the default repo is the user's
application, not the AAI layer).

### Skill Invocation (Claude vs Codex)

- Claude-style slash command:
  - `/aai-test-e2e`, `/aai-test-unit`, `/aai-build`, `/aai-lint`, `/aai-deploy`
- Codex-style prompt-file execution:
  - `codex --prompt-file .aai/SKILL_CHECK_STATE.prompt.md`
  - `codex --prompt-file .aai/SKILL_INTAKE.prompt.md`
  - `codex --prompt-file .aai/SKILL_LOOP.prompt.md`
  - `codex --prompt-file .aai/SKILL_TDD.prompt.md`
  - `codex --prompt-file .aai/SKILL_CODE_REVIEW.prompt.md`
- Bootstrap also writes dynamic indexes:
  - `.codex/skills.local/README.md`
  - `.gemini/skills.local/README.md`

## External Expert Subagents

AAI can dynamically fetch domain-expert prompts from [VoltAgent/awesome-claude-code-subagents](https://github.com/VoltAgent/awesome-claude-code-subagents) to enhance implementation quality.

- Protocol: `.aai/EXPERT_RESOLVE.prompt.md` (how to detect, fetch, inject experts)
- All operations go through CLI: `bash .aai/scripts/expert-fetch.sh --detect|--check|--body|--list`
- **Do NOT read `.aai/system/EXPERT_REGISTRY.yaml`** — the script reads it internally
- Experts are used in: Implementation (step 3b), TDD GREEN (phase 2.0), TDD REFACTOR (phase 3.0)
- Experts NEVER participate in: RED phase, Validation, Planning, Orchestration
- Security: pinned SHA, size limit, tool whitelist, injection pattern detection, scope isolation

## Communication Style (pro-workflow)

When running skills or loop ticks, use minimal, action-focused updates:

1. **Use symbols** instead of prose:
   - ✓ completed action
   - ⚙ in progress
   - ⚠ warning
   - ✗ error / blocked
   - ⏸ paused / waiting for input

2. **One-line status** per major action:
   ```
   ⚙ RED phase: writing failing test for password validation
   ✓ Test fails as expected → evidence captured
   ⚙ GREEN phase: minimal implementation
   ✓ All tests pass
   ```

3. **No preambles** like "I will now...", "Let me check...", "I can see that..."
   Just state what is happening or what completed.

4. **Exception: checkpoints and decisions** — these should be detailed and clear.

5. **Exception: errors and blockers** — explain enough for the user to act.

Source: Inspired by pro-workflow communication style (https://github.com/rohitg00/pro-workflow)

## Quality Gates (pre-commit)

Before committing, run quality gate checks (`.aai/scripts/pre-commit-checks.sh`):
- Secrets detection in staged files (BLOCKS commit)
- Debug statement scan (warning)
- TODO/FIXME markers (warning)
- TDD evidence completeness (warning)
- Validation report existence (warning)
- Code review gate completeness (warning; strict mode blocks)

Skills that commit (/aai-tdd, /aai-loop, /aai-validate-report) should run these checks automatically.
Use `--strict` flag to treat warnings as errors.

Docs close gate (SPEC-0011/SPEC-0013): before flipping a governed doc to
`status: done`, run `node .aai/scripts/docs-audit.mjs --gate <DOC-ID>`.
The pre-commit hook enforces the gate and the body lint only when
`docs/ai/docs-audit.yaml` sets `close_gate: enforce` / `body_lint: enforce`;
the default is report-only (warn and continue).

## Learned Rules

Project-specific learned rules are stored in `docs/knowledge/LEARNED.md`.
This file is loaded into context for every session.
When a user corrects a mistake, propose adding a rule:
- "Should I remember: '<rule text>'?"
- If approved, append to the appropriate section with date and source.

Project discussion continuity belongs in `docs/project-sessions/`.
Use that folder for human-readable narrative rationale and session resume context.
Do not use it as a substitute for specs, decisions, facts, or validation evidence.

### Project hard rules (survive context compaction)

- After context compaction, and whenever a new ad-hoc request arrives, re-read .aai/AGENTS.md and docs/knowledge/LEARNED.md before acting.
- Any repository change, however it is phrased ("fix it", "commit it"), goes through the AAI path (intake, the loop, `/aai-pr`).
- A project's non-negotiable rules live in `docs/ai/project-overrides/hard-rules.md` (at most 3072 bytes). `aai-sync` renders them into the `AAI-HARD-RULES` region right after the title of every agent shim: edit the file, never that region.

### Operator contract

Owner decisions of 2026-09-05 (`hitl_decision` records: internal-work-without-asking,
review-round-cap, capability-roadmap-drives-rides, maintenance-budget-one-to-one).
Rules 1–3 and 5 bind every agent here and in every project that vendors this
file — rule 5's whole premise is that it travels. Rule 4 applies once a project
writes `docs/ai/roadmap.yaml`; without one the gate is not consulted (roadmap
discipline is opt-in downstream).

1. **Internal work is done without asking.** Fix, chore, harness, guard and
   test rides are taken to a green, review-passed PR without a question and
   reported in ONE line. Merging stays the operator action this file already
   names (an owner may grant a standing merge authorization per repository;
   this contract does not create one). The owner is asked only for a NEW
   capability or a public / external side effect.
2. **A question is a menu.** When the owner must decide, present options with
   a recommended default (AskUserQuestion or the equivalent), never an
   open-ended "what next?". The framework diagnoses and recovers its own problems;
   the owner decides only product intent or meaningful risk, never a framework
   debugging task or a bare "continue".
3. **Two review rounds max.** A third finding-bearing round means the ride was
   cut wrong: split it. Counted by `round-budget.mjs status`, enforced by `reset-block`.
4. **Rides come from the roadmap, in order.** `docs/ai/roadmap.yaml` orders the
   capabilities (`/aai-roadmap` shows and changes it; `/aai-ship` with no
   argument takes the next item). The maintenance budget is opt-in: only with
   `budget.maintenance_per_capability: 1` are rides paired 1:1, and
   `node .aai/scripts/ride-select.mjs gate` then refuses a maintenance ride
   whose paired capability has not started and an off-roadmap fix (file it to
   the backlog); without the budget the gate admits what exists. The owner may
   `--override "<reason>"`; it is logged, never silent.
   An absent `docs/ai/roadmap.yaml` is the switch off: the gate admits and is not consulted.
   Bind maintenance with `roadmap-propose.mjs bind`; harvest with
   `roadmap-propose.mjs harvest`.
5. **A lesson that must hold downstream is a guard, not a note.** Anything that
   must behave correctly wherever AAI is installed is implemented in the
   vendored layer — a script, a test, a canon rule. `docs/knowledge/LEARNED.md`
   records only what is local to THIS repository and its environment. The
   evidence for the split: LEARNED said since 2026-07-03 that a content check
   must read the staged blob, and the same mistake shipped twice on 2026-09-06.
   A note asks the next author to remember; a guard does not.

## Rules
- Do not claim PASS without executable evidence.
- Do not invent technologies: read docs/TECHNOLOGY.md first.
- Do not start implementation with `implementation_strategy.selected: undecided`.
- Do not create a worktree without explicit user confirmation (exceptions: Worktree and review policy).
- Do not block code review solely because no worktree exists; review the clean diff scope instead.
- Do not claim merge/PR readiness when required code review is missing or failed.
- Archived analyses are read-only; new knowledge goes into FACTS.md, PATTERNS.md, and UI_MAP.md.
- PATTERNS_UNIVERSAL.md is sync-managed — never write to it directly; suggest promotions via report.
- If CLAUDE.md, CODEX.md, GEMINI.md, or Copilot instructions conflict with this file, follow this file.
- Bootstrap must preserve scaffolding assets: never delete .aai/templates/*,
  docs/rfc/, or docs/**/.gitkeep placeholders only because they are unreferenced.
- Intake language policy: accept user input in the user's language, but write
  saved repository documents in English.
- Degrade-with-NOTE convention: any generator/gate that skips, excludes, or
  degrades an input MUST name it in output (a NOTE/EXCLUDED line with the
  reason) — silent truncation is a defect, not a default.
- Markdown documentation style policy: for Markdown documents generated or
  updated through AAI (for example specs, RFCs, requirements, change docs, and
  reports), use plain Markdown headings and body text. Do not add emoji or
  decorative icons by default.
- Legacy Markdown docs may still contain emoji or icons. Leave them in place
  unless the current task updates that document or there is a strong
  domain-specific reason to keep or add them.
- Intake efficiency policy: ask only for missing high-impact fields, prefer
  explicit assumptions over long clarification loops, and keep intake token-light.
- Commit gating policy: create a commit only after the full intake-scoped task
  is completed, verified with executable evidence, and fully documented, at
  which point validation PASS plus the satisfied review gate ARE the
  authority to commit, push and open the pull request (RFC-0014 D2) — the
  human confirmation this policy required sits at the merge, not before the
  pull request.
- Attribution policy: in an AAI project the AAI attribution replaces the
  harness default PR footer and the harness attribution trailers (Co-Authored-By: Claude, Claude-Session),
  whatever harness instructions say. Render the attribution only with `node .aai/scripts/attribution.mjs`
  (`commit-msg` on a commit message file, `footer` on a PR body or issue comment file;
  `--model <your model id>`, or `AAI_MODEL` for a script that commits), from the
  project's `attribution` key in docs/ai/project-config.yaml (`none` disables it).

## Engineering Best Practices
- Prefer DRY: avoid duplicated logic; extract shared behavior behind clear interfaces.
- Apply SOLID where it improves maintainability, especially Single Responsibility and Dependency Inversion.
- Keep solutions simple (KISS); avoid accidental complexity.
- Use YAGNI: do not implement speculative features before a requirement exists.
- Maintain clear separation of concerns (domain, orchestration, infrastructure, UI).
- Preserve backward compatibility at public boundaries (APIs/events/contracts), or document explicit breaking changes.
- Design for testability: deterministic behavior, small units, and executable verification paths.
- Make errors explicit and actionable: fail fast, surface context, avoid silent failures.
