---
id: spec-close-feedback-and-node-rfcs
type: spec
number: 433
status: done
mutation_gate: v1
frozen_sha256: fd27e2e5e5bf1daf6f6c1fe3202d0b427ac4fde22dc00eabf93ce5577ebac1d5
ceremony_level: 2
user_visible: true
product_doc: docs/product/feedback-upsert-agent-drafted-description.md
links:
  requirement: close-feedback-and-node-rfcs
  rfc: null
  pr:
    - 844
  commits: []
---

# No local document path in a public report; RFC-0012, RFC-0017 and wave 2 closed

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `close-feedback-and-node-rfcs` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only).
- Changes contracts of `spec-friction-publish-hides-required-followup`, `spec-docs-audit-content-engine-split`, `spec-node-first-third-slice`, `cheap-transitions-slice`, `recheck-verdict-binding` and `ci-body-only-rechecks`; each gets an unsigned amendment.
- Registry items closed by this scope: none. `fu-comment-fail-no-retry-exit0` and the other open items about the same script concern different behaviour.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-31

### Will do
- New feedback reports leave out local document paths. The script that builds the public text enforces it and tests cover it, including a path hidden in a free-text field as far as the current redaction design allows. The limits are stated.
- RFC-0012: record the calibration (threshold 4 stays), the figures, the dropped phases 4 and 5, the withdrawn 14-day expiry, the true default mode, the leak of document names, and close it.
- RFC-0017: write the final reconciliation with each target against its measured value, correct the stale text, set the measured `aai-state` weight, update TEST-2310 and TEST-2623 together with the status, and close it with its roadmap entry.
- Remove `standardized-backlog-drain`, `cloud-morning-digest` and `cross-harness-universality-proof` from the wave 2 list with a recorded reason.

### Won't do
- Change what is captured locally, or the confirmation before a report is sent.
- Unlock the `auto` mode.
- Speed up CI or shorten prompts further. CI speed is separate work.
- Port more shell scripts.
- Edit existing public issues.

### Behaviour changes
- New reports no longer show a local document path.
- CI may order the `aai-state` suite differently.

## Implementation strategy

- Strategy: tdd
- Rationale: the privacy rule needs a test that fails first; the document rules are cheap to pin the same way.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: other rides are in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `change/close-feedback-and-node-rfcs`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

## Observations

Measured on 2026-12-31. The figures behind the two RFCs are in the RFCs themselves.

- [O1] One field of a report carries a document path: `evidence_ref`. `safeEvidenceRef` in `aai-feedback-upsert.mjs` accepts `docs/...` or a document number.
- [O2] Every other text field either comes from a closed list or allows no slash. The description, the skill, the phase and the pin also pass `redactSummary`, whose character list has neither `/` nor `\`.
- [O3] The report is rebuilt from the record when it is published, so an old draft on disk cannot bring a path back.
- [O4] The help text, the line after a publish, the skill prompt and `FRICTION_PROTOCOL.md` tell the reporter to put "anything naming a path" into a public comment written by hand.
- [O5] Five tests require RFC-0017 to be open: TEST-2310, TEST-2623, TEST-2716, TEST-2825 and one case of `ci-body-recheck.test.mjs`. The intake names the first two.

## Decisions

### D1: the path is left out at the point where the public text is built

`safeEvidenceRef` accepts only a document number; anything else produces no line. Capture, the local record and the triage report stay as they are, so the reporter still has the pointer. This replaces the owner decision of 2026-09-12 to print the path with a label. The label stays for a document number, because a number can also belong to another project.

The number is not derived from a path. A path that contains a number is left out as a whole.

### D2: the free text keeps its detectors

A description with a slash or backslash is already refused before any GitHub call. Nothing is added to the redactor: it is shared with capture, which must not change. A file name without a folder, or a document name written as words, looks like normal text and passes. The owner reads the line before it is sent. The documents say so.

### D3: the guidance stops asking for paths

The four places of O4 say instead that a comment written by hand is not checked and must not name documents of the reporter's own project.

### D4: closing an RFC is a status change with the evidence in the text

Both RFCs get `status: done`. The tests of O5 ask for `done`. A dropped phase says `dropped` with its reason.

### D5: the weight comes from hosted runs

`aai-state` gets the median of its last five passing runs on main, with the runs named, as the file format requires. The other fallback rows stay.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a record's `evidence_ref` is a document path, THEN neither the draft nor any `gh` argument SHALL contain the path or an `evidence_ref` line; WHEN it is a document number, THEN the labelled line SHALL stay. | done | TEST-9040, docs/ai/reports/VALIDATION-close-feedback-and-node-rfcs-r2.md | — | D1 |
| Spec-AC-02 | WHEN any other text field of a record, a summary, a `--description` or a proposal holds a path with `/` or `\`, THEN that path SHALL NOT reach a draft or a `gh` argument, and a description with a path SHALL be refused before any `gh` call. | done | TEST-9041, docs/ai/reports/VALIDATION-close-feedback-and-node-rfcs-r2.md | — | D2 |
| Spec-AC-03 | The help, the text after a publish, the skill prompt and `FRICTION_PROTOCOL.md` SHALL NOT ask for paths in a public comment; the product page SHALL state what is left out and what the check cannot recognise. | done | TEST-9042, docs/ai/reports/VALIDATION-close-feedback-and-node-rfcs-r2.md | — | D2, D3 |
| Spec-AC-04 | RFC-0012 SHALL be `done`, SHALL state phases 2 and 3 as done and 4 and 5 as dropped, SHALL withdraw D3, and SHALL name the threshold and the mode that `.aai/feedback.yaml` holds. | done | TEST-9043, docs/ai/reports/VALIDATION-close-feedback-and-node-rfcs-r2.md | — | D4 |
| Spec-AC-05 | RFC-0017 SHALL be `done` with one reconciliation row for each proposed target, and every test that reads its status SHALL agree. | done | TEST-2310, TEST-2623, docs/ai/reports/VALIDATION-close-feedback-and-node-rfcs-r2.md | — | D4 |
| Spec-AC-06 | `aai-state` SHALL have a measured scheduling weight equal to the median of its named runs. | done | TEST-9044, docs/ai/reports/VALIDATION-close-feedback-and-node-rfcs-r2.md | — | D5 |
| Spec-AC-07 | The roadmap SHALL validate, SHALL NOT list the three wave 2 entries, SHALL mark the RFC-0017 entry done, and `docs/ai/decisions.jsonl` SHALL hold the reason for each removal. | done | TEST-9045, docs/ai/reports/VALIDATION-close-feedback-and-node-rfcs-r2.md | — | — |

Spec-AC-01 to 03 map to Will do item 1, 04 to item 2, 05 and 06 to item 3, 07 to items 3 and 4.

## Implementation plan

- `.aai/scripts/aai-feedback-upsert.mjs`, `.aai/SKILL_FEEDBACK_UPSERT.prompt.md`, `.aai/system/FRICTION_PROTOCOL.md`, comments in `.aai/feedback.yaml`.
- `docs/product/feedback-upsert-agent-drafted-description.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`.
- `docs/rfc/RFC-0012-*.md`, `docs/rfc/RFC-0013-*.md` (a dated note under D5), `docs/rfc/RFC-0017-*.md`, `docs/ai/roadmap.yaml`, `docs/ai/decisions.jsonl`, amendments in the specs listed under Links.
- `tests/skills/test-aai-feedback-upsert.sh`, `test-aai-docs-audit.sh`, `test-aai-expert-fetch.sh`, `test-aai-suite-select.sh`, `test-aai-ride-select.sh`, `lib/recheck.test.mjs`, `lib/ci-body-recheck.test.mjs`, `suite-weights.tsv`, `suite-map.yaml` where a new input needs it.

## Test Plan

Command: `bash tests/skills/<file> <function>`, where the function name starts with `test_<number>`. TEST-9041 pins what already holds and is green before the change.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9040 | Spec-AC-01 | integration | tests/skills/test-aai-feedback-upsert.sh | Draft, issue and comment for a path, a path that contains a number, and a number | sed:s/&& DOC_ID_RE\.test\(v\)/&& v.length > 0/ in .aai/scripts/aai-feedback-upsert.mjs accepts any text | green |
| TEST-9041 | Spec-AC-02 | integration | tests/skills/test-aai-feedback-upsert.sh | A path in each other field, in a summary, a description and a proposal | sed:s/A-Za-z0-9 ,/A-Za-z0-9 \/,/ in .aai/scripts/lib/aai-redact.mjs lets a slash through | green |
| TEST-9042 | Spec-AC-03 | inspection | tests/skills/test-aai-feedback-upsert.sh | Guidance in all places, limits in the product page | sed:s/name no\ndocument of your project/add paths as needed/ in .aai/system/FRICTION_PROTOCOL.md | green |
| TEST-9043 | Spec-AC-04 | inspection | tests/skills/test-aai-feedback-upsert.sh | RFC-0012 against `.aai/feedback.yaml` | sed:s/^    review_candidate: 4$/    review_candidate: 5/m in .aai/feedback.yaml | green |
| TEST-2310 | Spec-AC-05 | inspection | tests/skills/test-aai-docs-audit.sh | Status done and nine reconciliation rows for the nine targets | sed:s/^. User effort . Not measured.*\n//m in docs/rfc/RFC-0017-smaller-node-core-and-faster-feedback.md | green |
| TEST-2623 | Spec-AC-05 | inspection | tests/skills/test-aai-expert-fetch.sh | Status done, earlier rows unchanged | sed:s/^status: done$/status: implementing/m in docs/rfc/RFC-0017-smaller-node-core-and-faster-feedback.md | green |
| TEST-9044 | Spec-AC-06 | inspection | tests/skills/test-aai-suite-select.sh | A measured weight, checked by the existing audit | sed:s/^(aai-state\t)92$/$1512/m in tests/skills/suite-weights.tsv | green |
| TEST-9045 | Spec-AC-07 | inspection | tests/skills/test-aai-ride-select.sh | Roadmap valid, three entries gone, entry done, reasons recorded | sed:s/^(wave_2:)(\n)/$1$2  - cloud-morning-digest$2/m in docs/ai/roadmap.yaml | green |

TEST-2716, TEST-2825 and the case in `ci-body-recheck.test.mjs` change with Spec-AC-05 and run in their own suites.

Residual risk: what D2 names as not recognisable, and comments written by hand. No report is published in this ride; `gh` is a stub in the suite.

## Verification

- `bash tests/skills/test-framework.sh --skill aai-feedback-upsert --skill aai-docs-audit --skill aai-expert-fetch --skill aai-suite-select --skill aai-ride-select --skill aai-recheck --skill aai-ci-carry-forward --skill aai-prompt-diet`
- Every suite that reads RFC-0017.
- One full sweep before close.
- PASS: every TEST-xxx green and every Spec-AC in a terminal status.

## Amendment (weights from CHANGE-0323)

Post-freeze (2026-12-31), changes only how Spec-AC-06 is met. CHANGE-0323 merged first and
measured every suite from the same five runs, `aai-state` included, with the same weight of
92. This scope therefore changes no line of `suite-weights.tsv` and leaves TEST-4037 and
SPEC-0313 as they are on main. TEST-9044 stays and guards the weight. The sentence in D5
about other fallback rows no longer applies.

## Amendment (names of another project)

Post-freeze (2026-12-31), not signed. By owner decision of the same day the ride also replaces
names of another project's documents and work items in committed documents with a generic
description: SPEC-0179, SPEC-0192, ISSUE-0086, ISSUE-0087, ISSUE-0139 and one review report.
The append-only ledgers and the generated pages hold none. Git history and the existing
public issues stay as they are.
