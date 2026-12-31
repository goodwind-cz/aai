---
id: spec-pr-ceremony-errors-and-stamp
type: spec
number: 432
status: done
mutation_gate: v1
frozen_sha256: 53904bcd1e507a3b11c6f925bbaf905baf0908b9a325f4fc2e89330072cdf226
ceremony_level: 3
user_visible: true
product_doc: docs/product/pr-ceremony-errors-and-stamp.md
links:
  requirement: pr-ceremony-errors-and-stamp
  rfc: downstream-pr-ceremony-reliability
  pr:
    - 843
  commits: []
---

# Clear reservation failures and a PR stamp that works on the first run

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `pr-ceremony-errors-and-stamp` in `docs/issues/`.
- Umbrella: `docs/rfc/RFC-0016-downstream-pr-ceremony-reliability.md`, phases B and E.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `fu-azure-live-proof-on-adoption` stays open by the Confirmed Scope. `fu-docnum-inflight-race-not-collision` and `fu-azure-docnum-release-orphan` are about collision handling, which this scope does not change.

## Confirmed Scope
Confirmed by: owner, in chat, 2026-12-31 (resolve all open intakes)

### Will do
- When a document number reservation push fails, the message names the attempted operation and tells an unsupported server capability, a permission refusal and a connection failure (or timeout) apart, each with a next step that can actually help. A cause that cannot be recognised is reported as unknown with Git's own text. Git's message language is fixed for the calls whose text is classified.
- The PR-stamp step accepts the empty PR field the close step leaves, so rides no longer have to run the close twice. A field that already holds another PR number is still never overwritten silently.
- `RFC-0016`: record phase B as done and the first measured baseline of step times for phase E, saying plainly that no before/after comparison is possible, then close the RFC and its roadmap entry. The live Azure proof stays an open separate follow-up (`fu-azure-live-proof-on-adoption`).

### Won't do
- Change exit codes, retries or collision handling of the reservation.
- Test against live Azure.
- Promise a speedup.

### Behaviour changes
- Clearer warnings when a reservation fails.
- The stamp works on the first run.

## Implementation strategy

- Strategy: tdd
- Rationale: both defects have a reproduction, which gives the first failing test for each.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: protected allocator, and two other rides are in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/pr-ceremony-errors-and-stamp`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

Ceremony level 3: `.aai/scripts/allocate-doc-number.mjs` is in `protected_paths_l3`.

## Observations

Reproduced on 2026-12-31 on main `9616057a` with local fixtures, Git 2.x in English.

- [O1] A hook that answers `TF401027 ... permission`, a closed port, an unknown host and a coupled pair on a server without atomic push all exit 0, keep the number provisionally and print the same `reservation push failed` warning with "Complete later: ... --reserve".
- [O2] `pushReservation` finds a collision by the English words `stale info`. The Git calls inherit the caller's language.
- [O3] A document closed with `--review none` keeps `pr: []`. `--stamp-pr 77` then exits 2 with "has no TBD placeholder".
- [O4] The clone of this repository holds 252 recorded step attempts of 21 rides from 2026-12-25 to 2026-12-30. The stamp failed in 20 of 22 of them.

## Decisions

### D1: four causes, whole lines only

`classifyPushFailure` in the allocator reads the output of the failed push. It returns `unsupported`, `permission`, `connection`, `timeout` or `unknown`. `timeout` is the allocator's own deadline and is shown as a connection failure.

- Each pattern matches from the start of a line that Git, curl or ssh writes itself. A `remote:` line is free text of the server. It counts only with the Azure code `TF401027`, GitHub's `Permission to ... denied to`, or the `insufficient permission for adding an object` error of Git on the server.
- No match, or matches of two causes, is `unknown`. A bare `pre-receive hook declined`, `Could not read from remote repository` and "repository not found" are unknown, because they have several causes.

### D2: the warning

Both warnings (allocation and `--reserve`) print the operation with the refs it tried to create, the cause, Git's text and one next step. Git's text stays as `describePushFailure` returns it, with credentials masked.

| Cause | Next step |
|---|---|
| unsupported | Only a coupled pair needs it. For Azure DevOps set `platform: azure`; otherwise take the pair out of `coupled_families`. Then `--reserve`. |
| permission | Sign in with an account that may create `refs/aai/docnums/*`, or ask for that permission. Then `--reserve`. |
| connection | Check the network and the address of `origin`. After a timeout, also raise `AAI_DOCNUM_NETWORK_TIMEOUT_MS`. Then `--reserve`. |
| unknown | Fix what Git's text names. Then `--reserve`. |

### D3: the language

Every `git push` of the allocator runs with `LC_ALL=C`. Fetches and lookups are not classified and keep the caller's language. A local pre-push hook sees the same variable.

### D4: when a PR field is empty

`--stamp-pr` fills `links.pr` on a `done` document when the field exists and its value is `[]`, `null`, `~` or nothing, with no list item and no second `pr` field after it. Every other shape without `TBD` is refused with exit 2 as before, and the message names what the field holds. A missing field is refused too. The close itself, its events and its rollback do not change.

### D5: the RFC

Phase B becomes done. Phase E records the baseline of [O4] and states that no comparison is possible. The RFC and its roadmap entry close with this change.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a coupled pair is reserved on a server without atomic push, THEN the warning SHALL name both refs, the cause `unsupported` and a next step other than repeating the command. | done | TEST-9971, docs/ai/reports/VALIDATION-pr-ceremony-errors-and-stamp.md | — | Will do 1, D1, D2 |
| Spec-AC-02 | WHEN the server refuses the account, THEN the warning SHALL name the ref, the cause `permission` and the needed right. | done | TEST-9972, docs/ai/reports/VALIDATION-pr-ceremony-errors-and-stamp.md | — | Will do 1, D1, D2 |
| Spec-AC-03 | WHEN `origin` cannot be reached or does not answer in time, THEN the warning SHALL name the cause `connection`, and after a timeout the variable that raises the limit. | done | TEST-9973, docs/ai/reports/VALIDATION-pr-ceremony-errors-and-stamp.md | — | Will do 1, D1, D2 |
| Spec-AC-04 | WHEN the output is not recognised, holds two causes, or only free server text resembles a cause, THEN the warning SHALL say `unknown` and show Git's text; `--reserve` SHALL print the same parts. | done | TEST-9974, docs/ai/reports/VALIDATION-pr-ceremony-errors-and-stamp.md | — | Will do 1, D1, D2 |
| Spec-AC-05 | WHEN Git speaks another language, THEN a collision SHALL still be found and a cause still be named. | done | TEST-9975, docs/ai/reports/VALIDATION-pr-ceremony-errors-and-stamp.md | — | Will do 1, D3 |
| Spec-AC-06 | WHEN a closed document has an empty PR field, THEN `--stamp-pr N` SHALL write N on the first run, for the document and its spec, and a second run SHALL change nothing. | done | TEST-9976, docs/ai/reports/VALIDATION-pr-ceremony-errors-and-stamp.md | — | Will do 2, D4 |
| Spec-AC-07 | WHEN any of the documents holds another PR number, or a field that is not certainly empty, THEN `--stamp-pr` SHALL exit 2, name the value and change no document. | done | TEST-9977, docs/ai/reports/VALIDATION-pr-ceremony-errors-and-stamp.md | — | Will do 2, D4 |
| Spec-AC-08 | RFC-0016 SHALL be done with phase B delivered, the baseline and the sentence that no comparison is possible; `SKILL_PR` SHALL stamp an empty field; product doc and changelog SHALL state both changes. | done | TEST-9978, docs/ai/reports/VALIDATION-pr-ceremony-errors-and-stamp.md | — | Will do 2 and 3, D5 |

## Implementation plan

- `.aai/scripts/allocate-doc-number.mjs`, `.aai/scripts/close-work-item.mjs`, `.aai/SKILL_PR.prompt.md`.
- `docs/rfc/RFC-0016-downstream-pr-ceremony-reliability.md`, `docs/ai/roadmap.yaml`, `docs/product/pr-ceremony-errors-and-stamp.md`, `CHANGELOG.md`.
- Tests: `tests/skills/test-aai-doc-number-reservation.sh`, `tests/skills/test-aai-close-work-item.sh`, `tests/skills/lib/close-work-item-pin.sh`, `tests/skills/lib/typed-writes.test.mjs` (it pins phase B as open), `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`.

## Test Plan

Command: `bash <file> <function>`, where the function name starts with `test_<number>`. All servers are local fixtures.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9971 | Spec-AC-01 | integration | tests/skills/test-aai-doc-number-reservation.sh | A pair on a bare repository with atomic push switched off | sed:s/does not support --atomic push\$/does not support --atomic pushes$/ in .aai/scripts/allocate-doc-number.mjs misses the refusal | green |
| TEST-9972 | Spec-AC-02 | integration | tests/skills/test-aai-doc-number-reservation.sh | A hook with the Azure code, plus a table of refusals | sed:s/TF401027/TF401999/ in .aai/scripts/allocate-doc-number.mjs misses the Azure code | green |
| TEST-9973 | Spec-AC-03 | integration | tests/skills/test-aai-doc-number-reservation.sh | A closed port, a push that never answers, plus a table | sed:s/if \(r\.timedOut\) return 'timeout';// in .aai/scripts/allocate-doc-number.mjs loses the timeout | green |
| TEST-9974 | Spec-AC-04 | integration | tests/skills/test-aai-doc-number-reservation.sh | A hook whose text resembles causes, a missing repository, two causes, `--reserve` | sed:s/causes\.length === 1/causes.length >= 1/ in .aai/scripts/allocate-doc-number.mjs guesses between two causes | green |
| TEST-9975 | Spec-AC-05 | integration | tests/skills/test-aai-doc-number-reservation.sh | A Git that translates unless `LC_ALL=C`: collision and permission | sed:s/LC_ALL: 'C'/LC_ALL: 'cs_CZ.UTF-8'/ in .aai/scripts/allocate-doc-number.mjs keeps the translation | green |
| TEST-9976 | Spec-AC-06 | integration | tests/skills/test-aai-close-work-item.sh | Close, stamp and stamp again for a document and its spec, each empty form | sed:s/hasEmptyLink\(d\.content, 'pr'\)/false/ in .aai/scripts/close-work-item.mjs accepts only TBD | green |
| TEST-9977 | Spec-AC-07 | integration | tests/skills/test-aai-close-work-item.sh | Another number, a scalar, an odd indent, a missing field, one of two documents | sed:s/held !== undefined && .*$/held !== undefined;/m in .aai/scripts/close-work-item.mjs takes every field for empty | green |
| TEST-9978 | Spec-AC-08 | static | tests/skills/test-aai-doc-number-reservation.sh | RFC rows and status, prompt, product doc, changelog | sed:s/No before\/after comparison is possible/A comparison follows/ in docs/rfc/RFC-0016-downstream-pr-ceremony-reliability.md drops the limit | green |

Residual risk: the texts of GitHub, Azure and ssh come from their documentation and earlier reports, not from a live refusal in this ride. An unknown text falls to `unknown`, which still shows it.

## Verification

- `bash tests/skills/test-framework.sh --skill aai-doc-number-reservation --skill aai-close-work-item --skill aai-typed-writes --skill aai-prompt-diet --skill aai-merge-cleanup --skill aai-doc-numbering`
- One full sweep before close.
- PASS: every TEST-xxx green and every Spec-AC in a terminal status.
