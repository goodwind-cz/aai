---
id: open-work-age
type: product
capability: open-work-age
status: current
delivered_by:
  - open-work-age
spec: docs/specs/SPEC-0381-spec-open-work-age.md
updated: 2026-12-14
---

# How long open work has been open

## What it does

The project overview now shows, for every open draft and document, when it was created and for how many whole days it has been open, and for every realized item when it was created, when it was realized and how many days that took. The dates come from git history only, so they cannot drift from what actually happened. Every new intake also records a creation event, and each closed work item's metrics record carries its lead time, split into waiting, work and merge wait.

## How to use it

- `node .aai/scripts/generate-overview.mjs` (or `/aai-overview`): each card in `docs/ai/overview.html` reads `created 2026-12-10 · open for 3 days` for open work and `created 2026-12-01 · realized 2026-12-05 (4 days)` for delivered work; a date git cannot tell reads `unknown`.
- `node .aai/scripts/generate-docs-index.mjs`: the local, git-ignored `docs/INDEX.audit.md` gains a `Work age` section with an Open table and a Realized table for every indexed document. The committed `docs/INDEX.md` does not change.
- Nothing to configure. An intake submitted with `intake-doc-submit.mjs` (or kept local with `--local`) records its creation event by itself; `metrics-flush.mjs` writes the lead time by itself.

## Data model

- `created`: the date of the first commit that added the document; a rename (for example the numbering of a draft) keeps the original date.
- `realized`: for a document with status `done`, the earlier of the first commit whose frontmatter reads `status: done` (a `status: done` line in the body does not count) and the merge commit of a pull request listed in its `links.pr` (a bare number, or a pull-request URL of this repository's `origin`).
- `open for`: whole days from `created` to the date of the HEAD commit (UTC), not the day the page is generated, so the same commit always gives the same numbers.
- `docs/ai/overview-data.json`: every item gains `age: { created, realized, open_for_days, days_to_realize }` (null when unknown); the page gains `age_basis: { available, reference, head_date, note }`.
- `docs/ai/EVENTS.jsonl`: one `doc_lifecycle` event `none` to `draft` per new intake, with the intake's id as ref.
- `docs/ai/METRICS.jsonl`: each new record gains `lead_time: { created_utc, planning_started_utc, pr_opened_utc, merged_utc, waiting, work, merge_wait }`; a phase is whole seconds, or `unknown` when a boundary is not recorded.

## Interfaces and contracts

- `generate-overview.mjs` and `generate-docs-index.mjs`: a `NOTE` line on stderr when git history is unavailable (not a git work tree, shallow clone, no commit); ages are then unknown and the exit code is unchanged.
- `intake-doc-submit.mjs`: the intake commit may now hold `docs/ai/EVENTS.jsonl`; the intake guard (`intake-doc-guard.mjs`, the directed merge and the auto-merge check) accepts that file only when it gains exactly the intake's one creation event, and refuses anything else with `out-of-scope EVENTS change`.
- METRICS ledger: `lead_time` is a new key on new records; existing records are unchanged.

## Limits and non-goals

- The dates are not in the committed `docs/INDEX.md`: that page must stay identical before and after the commit that carries it, and a git date of a document added or closed in that same commit cannot be. They live in the overview and the local `docs/INDEX.audit.md`.
- A shallow clone or a checkout without git shows every date as unknown.
- In a fork clone, pull-request URLs that point at the upstream repository do not count; `realized` then comes from the done commit.
- A document done, reopened and done again keeps its first done date.
- A project that git-ignores `docs/ai/EVENTS.jsonl` records no creation event, and its `lead_time.waiting` stays `unknown`.
- A draft rewritten heavily in the same commit as its rename is seen by git as a new file and gets the later date.
- No ledger records when a pull request was opened or merged before the metrics flush, so `work` and `merge_wait` read `unknown` until such a record exists.
- An intake pull request now appends a line to `docs/ai/EVENTS.jsonl`; when another pull request appends to it before the intake merges, the host reports a conflict and the intake waits for a human, as any other unmergeable intake does.
- No age on the aai-live dashboard; no dates written by hand.

## Links

- Request: docs/issues/CHANGE-0291-open-work-age.md
- Spec: docs/specs/SPEC-0381-spec-open-work-age.md
- Validation evidence: docs/ai/reports/validation-open-work-age.md
- Code review: docs/ai/reviews/review-open-work-age-20261214T064500Z.md, docs/ai/reviews/review-open-work-age-r2-20261214T080000Z.md
