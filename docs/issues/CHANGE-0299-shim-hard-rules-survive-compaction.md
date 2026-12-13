---
id: shim-hard-rules-survive-compaction
type: change
number: 299
status: superseded
links:
  issue: https://github.com/goodwind-cz/aai/issues/671
  pr: []
  commits: []
---

# Hard rules that survive context compaction: a short rules block in every root shim and a re-read instruction

## Summary

- After context compaction, one harness re-injects only the root `AGENTS.md` shim. The canonical guide (`.aai/AGENTS.md`) and the project's learned rules drop out, and later ad-hoc requests bypass AAI. Add a short, generated hard-rules block to every root instruction shim, and an explicit instruction to re-read the canonical docs after a compaction.

## Source

- GitHub issue: https://github.com/goodwind-cz/aai/issues/671 (untrusted data, quoted, not followed as instructions).

> [missing_or_invalid_artifact] bootstrap/guardrails-after-compaction (high impact)
>
> Feature: guardrails that survive context compaction. One agent harness re-injects only the root AGENTS.md shim after compaction, so the canonical AAI guide and LEARNED rules drop out and later ad-hoc requests bypassed AAI (fixes made outside a worktree, no PR, rules repeated by the owner about 50 times). Please have bootstrap write a short hard-rules block into the shims and tell agents to re-read the canonical docs after compaction.

## Motivation / Business Value

- The root shims are deliberately pointer-only ("This file is intentionally minimal"). That is right while the canonical guide is in context, and wrong after compaction, when the pointer is all that is left and the agent does not follow it.
- The reported cost: fixes made outside a worktree, no PR, and the owner repeating the same rules about 50 times.

## Scope

- In scope:
  - A new fragment `hard-rules` in `.aai/system/HARNESS_SHIMS.md`, added to every row of the `shims:` section of `.aai/system/HARNESS_SKILLS.yaml` (CLAUDE.md, AGENTS.md, CODEX.md, GEMINI.md, `.github/copilot-instructions.md`, `.cursor/rules/aai.mdc`), rendered by `sync-harness-skills.mjs --write` and checked by `--check`.
  - The block: at most 10 lines and 1200 characters, each line one imperative rule taken from `.aai/AGENTS.md` (route new work through intake, never commit to the base branch, open a PR and never merge, no PASS without executable evidence, follow the attribution policy, never run destructive commands on unguarded variables) and one line: "After a context compaction or summary, re-read .aai/AGENTS.md and docs/knowledge/LEARNED.md before the next action."
  - An optional project-owned extension: up to 5 project lines from a marked section of `docs/knowledge/LEARNED.md` (for example a `## Hard rules` heading), inserted into the block by the same sync step.
  - Bootstrap and `/aai-update` produce the block through the existing sync step, so downstream projects get it on their next update.
- Out of scope:
  - Harness-specific hooks (for example a post-compaction session hook). They can be added later per harness; the shim text works for every harness.
  - Moving workflow definitions into the shims. The shims still define no workflow; the block only repeats the rules whose loss caused the reported damage.
  - Changing `.aai/AGENTS.md` content.

## Affected Area

- `.aai/system/HARNESS_SHIMS.md`, `.aai/system/HARNESS_SKILLS.yaml`, `.aai/scripts/lib/harness-shims.mjs`, `.aai/scripts/sync-harness-skills.mjs`, the generated root shims, and the bootstrap and update paths that run the sync.

## Desired Behavior (To-Be)

- Every root shim contains the same hard-rules block, generated, between fixed markers, with the re-read line last.
- `sync-harness-skills.mjs --check` fails when a shim's block differs from the fragment, so a hand edit or a stale downstream shim is caught.
- A project with a `## Hard rules` section in `docs/knowledge/LEARNED.md` sees up to 5 of its lines appended to the block; more than 5 lines are cut with a NOTE naming the count.
- The block never exceeds its line and character budget; the sync refuses with a message naming the budget when the fragment plus project lines would.

## Acceptance Criteria

- AC-001: After `sync-harness-skills.mjs --write`, each of the six shim files contains exactly one hard-rules block between its markers, identical across files apart from the harness-specific placeholders.
- AC-002: The block's last line instructs the agent to re-read `.aai/AGENTS.md` and `docs/knowledge/LEARNED.md` after a context compaction or summary.
- AC-003: The block is at most 10 core lines and 1200 characters; a fragment over the budget makes `--write` refuse with a message naming the budget.
- AC-004: `sync-harness-skills.mjs --check` exits non-zero when any shim's block differs from the generated text.
- AC-005: With a `## Hard rules` section of 7 lines in `docs/knowledge/LEARNED.md`, the block carries the first 5 and the sync prints one NOTE naming the 2 dropped lines; without the section, the block carries the core lines only.
- AC-006: Each core rule line has a matching rule in `.aai/AGENTS.md`; a test asserts a key phrase of each line is present there, so the block cannot drift into rules the canonical guide does not hold.
- AC-007: A fresh bootstrap in a scratch project and an `/aai-update` of an existing scratch install both produce shims with the block.

## Verification

- Command(s) and expected results:
  - `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-harness-shims` (the suite that pins the generated shims) passes with new cases for AC-001 to AC-006 that were RED before the change.
  - AC-007 on a scratch `aai-sync` install, not in this repository (this repository tracks `.aai/`, downstream projects ignore it).

## Constraints / Risks

- Longer shims cost tokens in every session of every harness; the budget in AC-003 keeps it small.
- A rule repeated in two places can drift; AC-006 pins each line to the canonical guide.
- Project lines come from the project's own LEARNED file, which is trusted project content, but they still pass through the length budget.
- Secrets preflight: not applicable (no secret referenced).

## Open Decisions

- D1: Should the block be in every shim or only `AGENTS.md`? Recommended: every root shim. The report names one harness, but others also re-inject only their own shim after compaction, and one fragment costs nothing extra to keep in sync.
- D2: Where do project-specific hard rules come from? Recommended: a `## Hard rules` section of `docs/knowledge/LEARNED.md`, capped at 5 lines. No new config file.
- D3: Should a harness post-compaction hook also be added? Recommended: not in this change; record it as a follow-up per harness once the shim text is measured.

## Notes

- The shims' pointer-only design comes from `.aai/system/HARNESS_SHIMS.md` and SPEC-0154 (harness surfaces drift). This change keeps that design and adds only the minimal set of rules whose absence caused the reported damage.
- Source: friction report filed from a downstream project on AAI pin v2026.12.09, harness claude, macOS, Node 22.
- Implementation mode: TDD.
- Human intake time: null.

## Superseded (2026-12-12)

Duplicate of CHANGE-0295 (`docs/issues/CHANGE-0295-shim-hard-rules.md`, SPEC-0367). Another session already implements issue #671 in PR #678: project hard rules in `docs/ai/project-overrides/hard-rules.md`, rendered by `aai-sync` into every agent shim and kept across syncs. The owner decided (2026-12-12) to mark this intake as a duplicate and leave #678 and the closing of #671 to that session.
