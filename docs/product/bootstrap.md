---
id: bootstrap
type: product
capability: bootstrap
status: current
delivered_by:
  - bootstrap-partial-and-tech
spec: docs/specs/SPEC-DRAFT-spec-bootstrap-partial-and-tech.md
updated: 2026-12-17
---

# Bootstrap writes what it can, and points to a one-command technology contract

## What it does

`/aai-bootstrap` looks at a project and writes the project's own dynamic
skills (unit tests, build, lint and so on), the skill indexes for Codex and
Gemini, and the `.gitignore` entries. Two things changed.

A file bootstrap would replace but did not write itself (it has no AAI
marker, for example a hand-written `aai-test-unit` skill) no longer stops
the whole run. Bootstrap writes every other file, leaves that one exactly as
it is, and lists it under `Not written (unmarked files kept)` with the two
choices you have: keep it, or rerun with `--force` to replace exactly those
files. The run still exits 1, so an agent or a script notices the kept file.
A dry run (`--dry-run`) shows the same split and writes nothing.

The Codex and Gemini skill indexes, `.codex/skills.local/README.md` and
`.gemini/skills.local/README.md`, are bootstrap's own output. They are now
regenerated without `--force` even when they carry no marker, as long as
their content is exactly the older `<Agent> local skills index` layout that
an agent-run bootstrap used to write. If you edited such an older index by
hand (added a line, changed a sentence), it is kept and listed like any
other unmarked file. An index that carries the AAI heading
(`# AAI Dynamic Skills (<Agent>)`) or marker is bootstrap's managed output
and is always rewritten, as before: hand edits in it are replaced, without a
warning.

When `docs/TECHNOLOGY.md` is still the template seed, the summary ends with a
`Technology contract:` block that now recommends `/aai-tech`, and the
`/aai-bootstrap` skill ends with one question: run `/aai-tech` now
(recommended) or later. `/aai-tech` is a new skill that fills the technology
contract by following `.aai/TECH_EXTRACT.prompt.md`; before, you had to ask
an agent to read that prompt by its path.

## How to use it

- Ask the agent for `/aai-bootstrap`, or run
  `bash .aai/scripts/aai-bootstrap.sh [target-root] [--dry-run] [--force]`
  (PowerShell: `powershell -NoProfile -File .aai/scripts/aai-bootstrap.ps1 ...`).
- If the summary lists `Not written` files, decide per file: keep them (no
  action), or rerun with `--force` once you are sure those files may be
  replaced. `--force` only ever touches the files bootstrap plans to write;
  a hand-written skill under another name is never read or written.
- Run `/aai-tech` (Claude Code, Codex, Gemini, or any harness that reads
  `.agents/skills`) to fill `docs/TECHNOLOGY.md`.

## Data model

None. The generated files keep their shape. The summary gains the
`Not written (unmarked files kept):` block and a second line in the
`Technology contract:` block.

## Interfaces and contracts

- Exit codes: 0 success; 1 at least one unmarked file was kept (the other
  files were still written), target not found, or Node missing; 2 usage
  error; 3 an explicitly requested hooks overlay could not be installed and
  nothing was kept.
- stderr on a kept file: one `ERROR:` line, one line per kept path, one line
  with the two choices.
- An index counts as bootstrap's output when, after reading CRLF as LF and
  ignoring trailing newlines, it equals a bootstrap rendering whose only
  variable parts are the UTC timestamp and the list of skill rows.
- `/aai-tech` runs `.aai/TECH_EXTRACT.prompt.md` unchanged; it never fills
  `docs/TECHNOLOGY.md` without being asked.

## Limits and non-goals

- Hand-written skills are never changed without `--force`.
- An agent-written index in a wording other than the two known layouts stays
  a conflict (kept and listed, never overwritten).
- TECH_EXTRACT's own logic did not change; `/aai-doctor` keeps its own
  template-seed hint.

## Links

- Request: docs/issues/CHANGE-0309-bootstrap-partial-and-tech.md
- Spec: docs/specs/SPEC-DRAFT-spec-bootstrap-partial-and-tech.md
- Earlier bootstrap change: docs/product/bootstrap-on-node.md
