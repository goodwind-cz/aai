---
id: feedback-upsert-agent-drafted-description
type: product
capability: feedback-upsert-agent-drafted-description
status: current
delivered_by:
  - feedback-upsert-agent-drafted-description
  - close-feedback-and-node-rfcs
spec: docs/specs/SPEC-0372-spec-feedback-upsert-agent-drafted-description.md
updated: 2026-12-31
---

# The agent drafts a friction issue's description; the owner approves it

## What it does

A friction issue filed upstream carries one certified line describing the problem. Before this change the owner had to type that line by hand, within the redactor's ASCII-only character set. Now the agent drafts it from the cluster's own fields and hands it to the engine, which certifies it with the same fail-closed redactor, stores it next to the pending draft and shows it verbatim with the exact command that files it. The owner approves by running that command, edits the stored line first, or deletes it to reject it. Nothing is published without the owner's `--confirm`, and the redactor and its allow-list are unchanged.

## How to use it

1. Prepare drafts as before: `node .aai/scripts/aai-feedback-upsert.mjs`. A cluster whose record carries no description is reported as `blocked_no_description`.
2. The agent writes one plain English sentence (what was expected, what was observed, where) to a scratch file and runs:

   ```bash
   node .aai/scripts/aai-feedback-upsert.mjs --propose <fingerprint> --description agent-line.txt
   ```

   The engine prints the certified line and the approve command. A line the redactor refuses prints only its reason class (for example `unsafe_char` or `secret_aws`); the record stays blocked and nothing is stored.
3. The owner reads the line and approves it by running the printed command:

   ```bash
   node .aai/scripts/aai-feedback-upsert.mjs --publish <fingerprint> --confirm --description docs/ai/friction/pending-issues/<draft>.description.txt
   ```

   To change the line, edit that file first (it is certified again at publish). To reject it, delete the file. A later plain prepare run lists a stored proposal as `awaiting_approval` with the same approval block.

## Data model

- `docs/ai/friction/pending-issues/<draft>.description.txt`: the certified proposal, one line plus a newline, next to the pending draft `<draft>.md`. Local and gitignored, like the rest of `docs/ai/friction/`.
- The pending draft's header names the provenance: `description: agent-drafted, awaiting owner approval` for a proposal, `description: owner-written` for the record's own summary. A proposal turns a `blocked_no_description` draft into `awaiting_approval`.
- `docs/ai/friction/upsert-ledger.jsonl` gains a `description_proposed` event (`fingerprint`, `ts_ms`, `destination`, `provenance: agent-drafted`, `sha256` of the certified line). The `issue_created` event gains `description_provenance`: `agent-drafted-owner-approved` when the filed line equals a proposed line for that fingerprint, `owner-written` otherwise (a hand-written file, an edited proposal, or the record's own summary). Proposals do not count against the 7-day new-issue budget.

## Interfaces and contracts

- `aai-feedback-upsert.mjs --propose <fingerprint> --description <file>`: offline, no `gh` call. Exit 0 with the approval block on stdout; exit 2 for a usage error (`--propose` with `--publish` or `--confirm`, or without `--description`), a mode other than `review`, an unknown or invalid fingerprint, a record that already carries its own description, an unreadable file, or a line the redactor refuses (stderr names the reason class and `blocked_no_description`, never the line); exit 1 when the ledger cannot be written.
- `--publish <fingerprint> --confirm --description <file>` is unchanged in its gates and order; its stdout adds one line `description_provenance: <value>`.
- `.aai/SKILL_FEEDBACK_UPSERT.prompt.md`: the agent may draft the line with `--propose`; only the human approves it, through `--confirm`.

## Limits and non-goals

- The redactor and its ASCII allow-list are not relaxed, and non-ASCII text is not transliterated: the agent drafts in English within the charset.
- There is no `auto` mode and no publish without `--confirm`; sending without a confirmation is not planned.
- A report never shows a local document path, because the file name can tell what your project is about. When a record points to a document by path, the report leaves the line out. An AAI document number stays. The path remains in your local record.
- A description that contains `/` or `\` is refused. The check cannot recognise a file name without a folder, or a document name written as plain words. The same holds for the skill, phase and version fields. Read the draft before you approve it.
- Analysis comments (mechanism, reproduction, quoted output) stay a hand-written follow-up. A comment written by hand is not checked and is public: do not name documents of your project in it.
- The quality of the agent's sentence is the owner's call at approval; the engine only certifies that it is safe to transmit.

## Links

- Request: docs/issues/CHANGE-0301-feedback-upsert-agent-drafted-description.md
- Spec: docs/specs/SPEC-0372-spec-feedback-upsert-agent-drafted-description.md
- Validation evidence: docs/ai/reports/ (the ride's VALIDATION report)
