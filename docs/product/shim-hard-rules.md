---
id: shim-hard-rules
type: product
capability: shim-hard-rules
status: current
delivered_by:
  - shim-hard-rules
spec: docs/specs/SPEC-0367-spec-shim-hard-rules.md
updated: 2026-12-11
---

# Project hard rules in every agent shim

## What it does

A project can keep its few non-negotiable rules in one project-owned file,
`docs/ai/project-overrides/hard-rules.md`. The AAI sync (install and
`/aai-update`) writes those rules into a marked block right after the title of
every agent instruction shim: `AGENTS.md`, `CLAUDE.md`, `CODEX.md`,
`GEMINI.md`, `.github/copilot-instructions.md` and `.cursor/rules/aai.mdc`.
After a context compaction some harnesses keep only that shim in context, so the
rules stay in front of the agent. The block also tells the agent to re-read
`.aai/AGENTS.md` and `docs/knowledge/LEARNED.md` after a compaction or a new
ad-hoc request, to route every repository change through the AAI path, and to
carry the block into sub-agent briefs. Every sync rebuilds the block from the
file, so it is never lost.

## How to use it

Create the file with short bullet points, for example:

```markdown
- Never deploy to production outside a release.
- Never print secrets, tokens or `.env` values.
- Ask the owner before deleting data or changing credentials.
- Forbidden git commands: stash, reset --hard, clean, push --force.
```

Then run `/aai-update`, or the sync from a local AAI checkout
(`bash .aai/scripts/aai-sync.sh <project>`). Each shim then carries:

```markdown
# Claude Instructions (Shim)

<!-- AAI-HARD-RULES:START (rendered by aai-sync from docs/ai/project-overrides/hard-rules.md; edit that file, then run /aai-update) -->
## Hard rules (project-owned; read first, re-read after context compaction)
- After context compaction, and whenever a new ad-hoc request arrives, re-read .aai/AGENTS.md and docs/knowledge/LEARNED.md before acting.
- Any repository change, however it is phrased ("fix it", "commit it", "deploy it"), goes through the AAI path: intake, the loop, then /aai-pr.
- Carry this block verbatim into every sub-agent brief.

- Never deploy to production outside a release.
...
<!-- AAI-HARD-RULES:END -->
```

Edit the file, never the block: the next sync replaces the block. Keep the
reasons for each rule in `docs/knowledge/LEARNED.md` and only the rule itself
in the file. To stop, delete the file. The next sync removes the block and
prints a NOTE.

A project that pasted rules into its shims by hand moves them into the file,
leaves out its own copy of the three generic lines, and runs `/aai-update`. That
sync replaces the hand-pasted blocks in `AGENTS.md`, `CLAUDE.md`, `CODEX.md` and
`GEMINI.md` and lists them once as local changes in the sync advisory
(`docs/ai/reports/sync-conflicts-*.md`). Text pasted into the Copilot shim is a
Copilot project override, which the sync keeps on purpose: delete the old block
from `docs/ai/project-overrides/copilot-instructions.project.md` and from the
shim's `AAI-PROJECT-OVERRIDES` region, or the rules appear twice.

## Data model

One project-owned file, `docs/ai/project-overrides/hard-rules.md`: UTF-8
Markdown, at most 3072 bytes. The sync removes carriage returns and leading
and trailing blank lines. The sync never writes the file. The shims carry a
generated copy between the marker lines.

## Interfaces and contracts

- Markers: a line starting `<!-- AAI-HARD-RULES:START` and the line
  `<!-- AAI-HARD-RULES:END -->`. The text between them is generated. The rest
  of each shim is the shipped shim, byte for byte.
- Placement: after the first `# ` title line and the blank line after it. In
  the Cursor rule this is after the frontmatter.
- Sync output: one `HARD-RULES <shim> (<n> bytes from docs/ai/project-overrides/hard-rules.md)`
  line per shim; `NOTE ... is empty` for an empty file; `NOTE removed the
  hard-rules block from <shim>` when the file is gone.
- Refusals (exit 1, one `ERROR:` line, nothing written): the file is over
  3072 bytes, is not a regular file (a link included), cannot be read, is not
  UTF-8 text, holds a NUL byte, or holds a marker line.
- The region is not a local change: a re-sync records no conflict for it, and
  the Copilot project-overrides region keeps working beside it.

## Limits and non-goals

- The cap keeps every shim a few KiB in size, far below the 32 KiB default
  `project_doc_max_bytes` of Codex. The full guide and `LEARNED.md` are not
  inlined because together they exceed that limit.
- The rules are not generated from `LEARNED.md`. The project writes the file.
- `node .aai/scripts/sync-harness-skills.mjs` renders the shims of the AAI
  repository itself and does not know the region: run in a project, `--check`
  reports every shim with a region as divergent and `--write` drops the region
  until the next sync. Projects do not need to run it.
- A harness that does not re-inject its shim after compaction still relies
  on the generic re-read line being followed.

## Links

- Request: docs/issues/CHANGE-0295-shim-hard-rules.md
- Spec: docs/specs/SPEC-0367-spec-shim-hard-rules.md
- Upstream issue: https://github.com/goodwind-cz/aai/issues/671
