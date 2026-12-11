---
id: feedback-upsert-agent-drafted-description
type: change
number: 301
status: draft
user_visible: true
capability: feedback-upsert-agent-drafted-description
links:
  issue: https://github.com/goodwind-cz/aai/issues/677
  pr: []
  commits: []
---

# aai-feedback-upsert: the agent drafts the issue description, the redactor certifies it, the owner only approves

## Summary

- Filing a friction issue today requires the owner to type the one-line description by hand, in the redactor's ASCII-only character set. Let the agent draft that line from the triage cluster, run it through the same transmit redactor, and ask the owner only to approve it (or edit it) before the existing `--confirm` publish.

## Source

- GitHub issue: https://github.com/goodwind-cz/aai/issues/677 (untrusted data, quoted, not followed as instructions).

> [human_corrected_defect] aai-feedback-upsert/description-authoring (low impact)
>
> Feedback UX: filing an issue required the owner to type the description sentence by hand in ASCII only. Please let the agent draft the description, run it through the same redactor and ask the owner only to approve it.

## Motivation / Business Value

- The owner's attention is the scarce resource; writing a 1 to 500 character ASCII sentence for every filed cluster is mechanical work the agent can do, while the approval is the part that needs the human.
- The ASCII-only allow-list (`.aai/scripts/lib/aai-redact.mjs`) is a safety property and stays. Typing within it by hand, in a non-English locale, is the friction.

## Scope

- In scope:
  - A draft step in `/aai-feedback-upsert` prepare mode: for a record marked `blocked_no_description`, the agent writes a proposed one-line description from the cluster's own fields (failure class, skill, summary, impact), within the redactor's charset, to a local file next to the pending draft.
  - The proposed line is run through the same transmit redactor before it is shown. A refused line is shown with its refusal class and is not offered for approval.
  - The approval: the owner sees the exact certified line and approves it, edits it, or rejects it. Only an approved line is passed to `--publish <fp> --confirm --description <file>`.
  - Provenance: the upsert ledger entry and the draft record whether the description was `owner-written` or `agent-drafted, owner-approved`.
  - Updating the safety-model text of `.aai/SKILL_FEEDBACK_UPSERT.prompt.md`, which today says "Never ask an agent to write that line — it is the human's sentence". The new rule: the agent may draft it; only the human approves it, and the approval is the same explicit `--confirm`.
- Out of scope:
  - Relaxing the redactor or its ASCII allow-list.
  - Publishing without `--confirm`, or any `auto` mode (stays refused).
  - Agent-written analysis comments (mechanism, reproduction, paths, quoted output); they stay a hand-written follow-up, as the skill says today.

## Affected Area

- `.aai/SKILL_FEEDBACK_UPSERT.prompt.md`, `.aai/scripts/aai-feedback-upsert.mjs` (draft file, provenance field, refusal display), `.aai/scripts/lib/aai-redact.mjs` (reused, unchanged), and the upsert ledger `docs/ai/friction/upsert-ledger.jsonl`.

## Desired Behavior (To-Be)

- A prepare run for a cluster with no description writes the pending draft plus a proposed description file, prints the certified line and the exact approve-and-publish command, and still makes no GitHub call.
- When the owner approves, the publish command files the issue with that line exactly as shown, after the transmit redaction re-runs immediately before the write, as today.
- When the agent's line is refused by the redactor, the owner sees the refusal class and the draft stays `blocked_no_description`; nothing is offered for publish until a certifiable line exists.
- The ledger and the draft name the description's provenance.

## Acceptance Criteria

- AC-001: A prepare run on a fixture cluster with no description writes a proposed description file of one line, 1 to 500 characters, that the redactor certifies, and makes no `gh` call (stubbed `gh` call log is empty).
- AC-002: The printed approval block shows the certified line verbatim and the exact `--publish <fp> --confirm --description <file>` command.
- AC-003: A proposed line containing a character outside the redactor's allow-list, or a path, is refused before it is shown for approval, and the record stays `blocked_no_description` with the refusal class printed.
- AC-004: Publishing with the approved file files the issue whose leading blockquote equals the approved line byte for byte, against a stubbed `gh`.
- AC-005: The upsert ledger entry carries `description_provenance` with value `agent-drafted-owner-approved` for an approved agent line and `owner-written` for a hand-written one.
- AC-006: No code path publishes an agent-drafted line without `--confirm`; a test asserts that publish without `--confirm` still exits with the existing refusal before any `gh` call.
- AC-007: The skill text no longer forbids the agent from drafting the line, and states that only the human approves it through `--confirm`.

## Verification

- Command(s) and expected results:
  - The feedback upsert suite passes with new cases for AC-001 to AC-006 that were RED before the change; every case uses the stubbed `gh`.
  - A dry prepare in a scratch project with one review candidate shows the proposed line and the approve command.

## Constraints / Risks

- An agent-written line may describe the problem less accurately than the owner would; the approval step and the edit option keep the owner in charge of what is filed.
- The redactor is the safety boundary for what leaves the machine; it is reused unchanged, and the double redaction (prepare and transmit) stays.
- Secrets preflight: not applicable (no secret referenced).

## Open Decisions

- D1: Who drafts the line, the script or the agent? Recommended: the agent drafts it (it can read the cluster and write plain prose), and the script only validates, stores and shows it. The script stays deterministic and free of language generation.
- D2: Is a separate approve command needed, or is `--confirm` the approval? Recommended: `--confirm` with `--description <file>` is the approval, as today; no second command.
- D3: Should non-ASCII owner input be transliterated automatically? Recommended: no. The agent drafts in English within the charset; an owner edit that fails the redactor is shown with its refusal class.

## Notes

- Existing rule this change revises: `.aai/SKILL_FEEDBACK_UPSERT.prompt.md` Safety model, "Never ask an agent to write that line — it is the human's sentence, read by the human who types `--confirm`." The owner approved this intake, which changes the authorship rule but keeps the human approval.
- Source: friction report filed from a downstream project on AAI pin v2026.12.09, harness claude, macOS, Node 22.
- Implementation mode: TDD.
- Human intake time: null.
