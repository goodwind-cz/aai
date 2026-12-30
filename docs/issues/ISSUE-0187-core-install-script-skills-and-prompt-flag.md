---
id: core-install-script-skills-and-prompt-flag
type: issue
number: 187
status: done
user_visible: true
capability: aai-update
links:
  pr:
    - 828
  commits: []
---

# ISSUE DRAFT: a core install offers two skills that cannot run, and six places name a flag that does not exist

## Summary

- Two leftovers of `first-impression-after-install`: the core profile installs two skills without the script they run, and the `--prompt-file` flag is still shown where the first fix did not look.

## Type

- bug

## Impact

- Everybody with a core-profile install, and everybody who starts a prompt with Codex, Gemini or Claude from the documentation or from an emitted routine. Nothing is lost; the call fails.
- Severity: P2.

## Current Behavior

Observed on origin/main at c25c7a7a.

1. `fu-core-script-wrappers-no-script`: a core install has `aai-overview` and `aai-factory-report`. They run `generate-overview.mjs` and `generate-factory-report.mjs`, which are in the `extended:` list. `planUnavailable` in `.aai/scripts/aai-sync.mjs` looks only at wrappers that read a prompt file. A check of all 44 wrappers against `PROFILES.yaml` finds these two and no other.
2. `fu-prompt-file-flag-other-places`: `--prompt-file` is named in `.aai/AGENTS.md`, `.aai/SUBAGENT_PROTOCOL.md`, `SKILLS.md`, `.aai/scripts/lib/skills-catalog.mjs`, `.aai/scripts/routine-emit.mjs` (gemini and generic) and `docs/product/issues-skill.md`. codex-cli 0.172.0, Gemini CLI 0.64.0 and Claude Code do not list it.

## Expected Behavior

- A core install has no skill whose script it does not install. Every shown start command exists.

## Steps to Reproduce

1) Sync into a disposable repository with `--profile core`; look up the script of `aai-overview` and `aai-factory-report`.
2) Run `node .aai/scripts/routine-emit.mjs` for gemini and compare its command with `gemini --help`.

## Verification

- For each point a test that fails on origin/main and passes after the fix.
- The affected suites, one full sweep and CI are green.

## Constraints / Risks

- The sync deletes files in a user's project. It may remove only what is byte for byte a text AAI shipped (line ends aside).
- Rule in force: `.aai/system/PROFILES.yaml`, contract comment on non-.aai surfaces: the core profile installs no wrapper whose prompt is not in `core:`. This work extends it to scripts.
- The frozen bash and PowerShell references of the sync differ by design; each new difference needs a reviewed row.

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

## Notes
- Origin: ISSUE-0182 and its spec, which cite the vendors' command references.
