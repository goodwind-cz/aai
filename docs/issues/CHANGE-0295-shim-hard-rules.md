---
id: shim-hard-rules
type: change
capability: shim-hard-rules
user_visible: true
number: 295
status: done
links:
  pr: []
  commits: []
---

# Project hard rules rendered into every agent shim, kept across syncs

## Summary

- A project keeps its few non-negotiable rules in one project-owned file, `docs/ai/project-overrides/hard-rules.md`. `aai-sync` (install and `/aai-update`) renders it into a marked region near the top of every agent instruction shim and rebuilds that region on every sync, so the rules survive a context compaction that keeps only the shim.

## Motivation / Business Value

- Upstream issue #671. One harness re-injects only the root `AGENTS.md` shim after a context compaction. The shim only points at `.aai/AGENTS.md` (about 24 KB) and `docs/knowledge/LEARNED.md`, and both drop out of context. In one measured downstream thread (9 days, 37 compactions, 110 sub-agents) later ad-hoc requests ("fix it", "commit it") bypassed the workflow, and the owner repeated the same constraints in about 50 messages. Sub-agent briefs did not carry the constraints either.
- Inlining the guide and LEARNED into the shim is not an option: together they exceed the 32 KiB default `project_doc_max_bytes` of Codex.
- Downstream projects pasted their rules into the shims by hand, and every `/aai-update` overwrote them (`stepRootShims` copy-replaces the shims). Owner decision of 2026-12-11: the rules in the shims are managed by AAI itself, not by hand downstream.

## Scope

- In scope:
  - The project-owned file `docs/ai/project-overrides/hard-rules.md`, next to the existing `copilot-instructions.project.md` override.
  - Rendering in `.aai/scripts/aai-sync.mjs` into `AGENTS.md`, `CLAUDE.md`, `CODEX.md`, `GEMINI.md`, `.github/copilot-instructions.md` and `.cursor/rules/aai.mdc`, between `AAI-HARD-RULES` START and END markers, right after the shim title.
  - Three generic lines rendered above the project text: re-read `.aai/AGENTS.md` and LEARNED after compaction or a new ad-hoc request; any repository change goes through the AAI path; carry the block into sub-agent briefs.
  - A 3072-byte cap on the file, checked before any write.
  - The same two generic rules in `.aai/AGENTS.md`, and one paragraph in `.aai/SUBAGENT_PROTOCOL.md` that puts the hard rules at the top of every sub-agent brief.
  - Product doc, README sync bullet, CHANGELOG entry, tests.
- Out of scope:
  - Generating the rules from `LEARNED.md` entries tagged `hard: true` (the issue's first idea). A project-owned file is simpler and keeps LEARNED as the place for the reasons.
  - Automatic injection of the rules by `canon.mjs build` into dispatch payloads.
  - A separate render or check command; `/aai-update` re-renders.

## Affected Area

- `.aai/scripts/aai-sync.mjs` (`stepRootShims`, `stepCopilot`, the Cursor rule step, the refusals before any write), `.aai/AGENTS.md`, `.aai/SUBAGENT_PROTOCOL.md`, `README.md`, `docs/product/shim-hard-rules.md`, `CHANGELOG.md`, `tests/skills/`.

## Desired Behavior (To-Be)

- Without the file, every shim is written exactly as today, and no new output line appears. A region left from an earlier sync is removed, and a NOTE names it.
- With the file, each of the six shims is the shipped shim plus one region (START line, three generic lines, a blank line, the file text, END line) and one blank line, inserted after the first `# ` title line and its blank line. In the Cursor rule the title comes after the frontmatter. One `HARD-RULES` line per shim is printed.
- A re-sync with the same file changes no byte and records no conflict for the region. An edited file replaces the region. The Copilot project-overrides region and override file keep working, and neither picks up the hard rules.
- A file over 3072 bytes, not a regular file, not UTF-8 text, or holding a marker line stops the sync with exit 1 and one `ERROR:` line that ends "nothing was written", before any write. An empty file renders nothing and prints a NOTE.

## Acceptance Criteria

- AC-001: Without the file, all six shims equal the source bytes and no `HARD-RULES` output appears; a stale region is removed with a NOTE and is not recorded as a conflict.
- AC-002: With the file, every shim carries exactly one region right after its title, holding the three generic lines and the file text, and outside the region (and the blank line after it) equals the source shim.
- AC-003: A re-sync is byte-stable and records no conflict for the six shims; an edit to the file replaces the region; the Copilot overrides region and override file are kept and hold no hard rules; a shipped Copilot shim with a region is not taken for project overrides.
- AC-004: A file of 3073 bytes stops the sync with exit 1, an error that names the file, its size and the 3072 cap, and an unchanged target; exactly 3072 bytes is accepted; a marker line in the file is refused; an empty file renders nothing with a NOTE.
- AC-005: With a file at the cap, every rendered shim stays under 8192 bytes (Codex default limit 32768).
- AC-006: The render, strip and insert helpers handle a title, a frontmatter title, no title, CRLF text, two regions, an unterminated START and UTF-8 text, and insert is idempotent.
- AC-007: `.aai/AGENTS.md` states the re-read rule and the AAI-path rule and names the file; `.aai/SUBAGENT_PROTOCOL.md` tells dispatchers to carry the file verbatim into briefs.

## Verification

- Command(s) and expected results:
  - `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-shim-hard-rules --skill aai-sync-node --skill aai-harness-shims` passes, and every new case was RED before the change.

## Constraints / Risks

- `aai-sync.mjs` is compared against frozen copies of the old bash and PowerShell twins. The new behaviour applies only when the file or a region exists, and no twin fixture has either, so the parity cases are unaffected.
- The hand-pasted blocks of a downstream project use other markers. The first sync after the upgrade replaces them and records them once as local changes in the advisory. The CHANGELOG states the migration.
- Secrets preflight: not applicable (no secret referenced).

## Notes

- Source: upstream issue #671 and its analysis comment; owner decision of 2026-12-11.
- Project rule: `.aai/AGENTS.md` operator contract rule 5, "a lesson that must hold downstream is a guard, not a note".
- Implementation mode: TDD.
- Human intake time: null (autopilot default).
