---
id: bootstrap-partial-and-tech
type: change
number: 309
status: draft
user_visible: true
capability: bootstrap
links:
  pr: []
  commits: []
---

# Bootstrap writes what it can, and points to a one-command technology contract

## Summary
- A conflict on one dynamic file no longer stops the whole bootstrap: the non-conflicting files are generated, the conflicting ones are skipped and listed.
- The generated Codex/Gemini skill indexes (`skills.local/README.md`) are regenerated without `--force` unless they hold a manual edit.
- A new `/aai-tech` skill wraps `.aai/TECH_EXTRACT.prompt.md`; bootstrap recommends it when `docs/TECHNOLOGY.md` is still the template seed, and the bootstrap skill offers to run it.

## Motivation / Business Value
- Owner, 2026-12-17, from a downstream bootstrap after `/aai-update` (GitLab CI monorepo, Azure host): the dry run refused on three unmarked files (one hand-written `aai-test-unit` skill and the two `skills.local/README.md` indexes) and generated nothing. The indexes are bootstrap's own output; the refusal was noise, and the one real conflict blocked everything else.
- The same summary said `docs/TECHNOLOGY.md is still the template seed; run TECH_EXTRACT (.aai/TECH_EXTRACT.prompt.md)`. There is no command for it, so the user has to ask an agent to read a prompt file by path. Without a filled technology contract, Planning, Validation and Review have nothing to check the stack against.

## Scope
- In scope: per-file conflict handling in `aai-bootstrap.mjs`, regeneration of the skill indexes, the `/aai-tech` wrapper for all supported harnesses, the bootstrap summary line and skill menu, docs, CHANGELOG, tests.
- Out of scope: filling `docs/TECHNOLOGY.md` without asking; touching hand-written (unmarked) skills; changing TECH_EXTRACT's own logic.

## Affected Area
- `.aai/scripts/aai-bootstrap.mjs` (`preflight`, `writeOutputs`, `OUTPUT_PATHS`, `TECH_SEED_HINT`, `EXIT_CONFLICT`) and its `.sh`/`.ps1` launchers.
- `.aai/SKILL_BOOTSTRAP.prompt.md` (conflict handling, Technology contract step).
- New `.aai/SKILL_TECH.prompt.md` (or equivalent) and the per-harness wrappers (`.claude/skills/aai-tech`, Codex, Gemini), plus the skill catalog/registration.
- Bootstrap and skill-suite tests; product docs for bootstrap.

## Project rules (context, PROJECT RULES FIRST)
- The generator refuses to replace unmarked files unless `--force` is passed; `--force` only after explicit user confirmation and only for the listed conflict paths: `.aai/SKILL_BOOTSTRAP.prompt.md:73-75`. This intake keeps that rule per file and only stops one conflict from blocking the other files.
- `docs/TECHNOLOGY.md` is created by `.aai/TECH_EXTRACT.prompt.md`: `.aai/AGENTS.md:9`; bootstrap only reports the template seed (#588): `.aai/scripts/aai-bootstrap.mjs:587-625`.
- New or edited `.aai` prompts follow the prompt-corpus governance (diet ledger, TEST-012, PROFILES classification).

## Desired Behavior (To-Be)
- Bootstrap with conflicts: writes every non-conflicting planned file, skips each conflicting path, lists the skipped paths with the two choices (`--force` for exactly those paths, or keep them), and still exits non-zero (`EXIT_CONFLICT`) so an agent notices. Dry run reports the same split.
- `.codex/skills.local/README.md` and `.gemini/skills.local/README.md`: bootstrap's own output; regenerated without `--force` even without the marker, unless the file contains content bootstrap would not have produced (a manual edit), in which case it is a conflict as today.
- `docs/TECHNOLOGY.md` still the template seed: the summary line recommends `/aai-tech`; `SKILL_BOOTSTRAP` ends with a menu "Run /aai-tech now (Recommended)" / "Later".
- `/aai-tech`: runs `.aai/TECH_EXTRACT.prompt.md` unchanged, available in every harness AAI installs skills for.

## Acceptance Criteria
- AC-001: With one unmarked conflicting skill and other planned files absent, a real run writes the other files, leaves the conflicting file byte-identical, lists it as skipped with both choices, and exits with `EXIT_CONFLICT`; dry run reports the same split and writes nothing.
- AC-002: `--force` still replaces only the listed conflict paths; without `--force` no unmarked skill is ever modified.
- AC-003: An unmarked `skills.local/README.md` whose content matches what bootstrap generates (an older generator's output without the marker) is regenerated without `--force`; one with a manual addition is reported as a conflict and left untouched.
- AC-004: `/aai-tech` exists for every supported harness, points at `.aai/TECH_EXTRACT.prompt.md`, and is registered wherever skills are catalogued; prompt-governance checks pass.
- AC-005: With `docs/TECHNOLOGY.md` as the template seed, the bootstrap summary names `/aai-tech`; `SKILL_BOOTSTRAP` offers the "now / later" menu with "now" recommended; with a filled contract neither appears.
- AC-006: Product docs and CHANGELOG `[unreleased]` describe the partial write, the index regeneration and `/aai-tech`.

## Verification
- Bootstrap suites against scratch target trees (never the real repo); skill-suite and prompt-governance suites; `docs-audit --check --strict`.

## Constraints / Risks
- A partial write changes the all-or-nothing contract; the non-zero exit must stay so callers do not treat it as clean.
- "Matches what bootstrap generates" must be decided deterministically (byte comparison against the renderer, possibly ignoring only documented volatile lines), not by heuristics.
- No secret is referenced.

## Confirmed Scope
Confirmed by: owner, 2026-12-17

### Will do
- A conflict no longer stops the whole bootstrap: non-conflicting files are generated, conflicting ones skipped and listed with guidance (`--force` for just those, or keep them); exit code stays non-zero.
- `.codex/.gemini skills.local/README.md` indexes are regenerated without the marker and without `--force`; a manual edit is detected from content and not overwritten.
- New `/aai-tech` wrapper for TECH_EXTRACT (Claude, Codex, Gemini); with an empty `docs/TECHNOLOGY.md` the bootstrap summary recommends `/aai-tech`, and the aai-bootstrap skill offers a menu "run /aai-tech now" (recommended) / "later".
- Docs, CHANGELOG, tests.

### Won't do
- Filling `docs/TECHNOLOGY.md` automatically without asking.
- Changing hand-written skills (they stay protected).
- Changing TECH_EXTRACT's logic (only a new entry point).

### Behaviour changes
- Bootstrap with a conflict now writes the non-conflicting files (previously it wrote nothing).
- A new `/aai-tech` skill.
