---
id: pr-ceremony-errors-and-stamp
type: product
capability: pr-ceremony-errors-and-stamp
status: current
delivered_by:
  - pr-ceremony-errors-and-stamp
spec: docs/specs/SPEC-DRAFT-spec-pr-ceremony-errors-and-stamp.md
updated: 2026-12-31
---

# Clear errors and one close per pull request

## What it does

When AAI cannot reserve a document number on the server, the warning says what
it tried, why it failed and what to do next. It tells four causes apart:
unsupported by the server, permission, connection (or no answer in time), and
unknown. Before, every failure gave the same advice to run the command again.
Recording the number of a new pull request also works on the first run now, so
the close no longer runs twice.

## How to use it

Nothing to configure. A failed reservation prints:

```text
WARNING: reservation push failed for CHANGE-0042 — allocating provisionally with number_reserved: false
  operation: create refs/aai/docnums/CHANGE-0042 on origin
  cause: permission — the server did not accept this account or sign-in
  Git's text: remote: TF401027: You need the Git 'CreateBranch' permission ...
  next step: sign in to origin with an account that may create refs/aai/docnums/*, ...
```

The pull request ceremony records the number itself. By hand:

```bash
node .aai/scripts/close-work-item.mjs --ref <slug> --spec <spec-slug> --stamp-pr <N>
```

## Data model

None.

## Interfaces and contracts

- `allocate-doc-number.mjs`, allocation and `--reserve`: the warning on stderr
  has the lines `operation:`, `cause:`, `Git's text:` and `next step:`. Exit
  codes, retries and the provisional marker are unchanged.
- Causes: `unsupported` (the server cannot create several refs together, needed
  only for `coupled_families`), `permission`, `connection`, `unknown`.
- Every `git push` of the allocator runs with `LC_ALL=C`, so Git answers in
  English. A local pre-push hook sees the same setting.
- `close-work-item.mjs --stamp-pr <N>`: fills `links.pr` of a closed document
  when it is empty or `TBD`. Any other content, or a missing field, is refused
  with exit 2, the message names it, and no document changes.

## Limits and non-goals

- A cause is named only when Git's text is certain. A server rule that declines
  the push with its own words is `unknown`; its text is shown.
- Tested with local servers, not with a live Azure, GitHub or ssh refusal.
- The separate warning about a failed `git fetch origin` is unchanged.

## Links

- Request: docs/issues/ISSUE-0193-pr-ceremony-errors-and-stamp.md
- Spec: docs/specs/SPEC-DRAFT-spec-pr-ceremony-errors-and-stamp.md
