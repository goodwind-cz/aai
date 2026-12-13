---
id: spec-intake-confirmed-scope
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: ce204807253fbd21e8ac54babf43d92105181562168b04a8cd394a3af64f4e96
ceremony_level: 2
links:
  requirement: intake-confirmed-scope
  intake: docs/issues/CHANGE-DRAFT-intake-confirmed-scope.md
  rfc: null
  pr: []
  commits: []
---

# Every intake ends with a scope the user confirms, and delivery is held to it

SPEC-FROZEN: true

## Links

- Intake: docs/issues/CHANGE-DRAFT-intake-confirmed-scope.md (ref `intake-confirmed-scope`). Its `## Confirmed Scope` is owner-confirmed (owner, 2026-12-13) and is copied below unchanged.
- Canon read: `.aai/SKILL_INTAKE.prompt.md` (STEP 2.5 to STEP 3), `.aai/INTAKE_COMMON.md` (all blocks, incl. the supported decision flow's `next:planning` dispatch), `.aai/INTAKE_CHANGE.prompt.md` (the SHARED POLICY line shape all eight intake prompts share), `.aai/SKILL_SHIP.prompt.md` (INPUT, AUTOPILOT DEFAULTS 1, 3 and 5, STRICT RULES), `.aai/PLANNING.prompt.md` (THE ORDERED TAIL), `.aai/IMPLEMENTATION.prompt.md` (INVARIANT RULES), `.aai/REMEDIATION.prompt.md` (RULES), `.aai/VALIDATION.prompt.md` (PROCESS steps 2 and 3), `.aai/SKILL_CODE_REVIEW.prompt.md` (Verdict 1, report block), `.aai/ROLE_COMMON.md` (POST-FREEZE SPEC AMENDMENT), `.aai/system/AUTONOMOUS_LOOP.md` (section 6a), `.aai/ORCHESTRATION_HITL.prompt.md` (`[HITL-1]`), `.aai/scripts/unattended-gate.mjs` (`HITL-1` is class `scope`, decision `park`), `.aai/templates/*_TEMPLATE.md`, `.aai/workflow/WORKFLOW.md` (Ceremony levels), `protected_paths_l3` in `docs/ai/docs-audit.yaml`.
- Technology contract: `docs/TECHNOLOGY.md` (Bash 3.2 compatible suites, Node stdlib only).
- Registry items closed by this scope: none.

## Confirmed Scope

Copied unchanged from the intake (practising the rule this scope introduces).

Confirmed by: owner, 2026-12-13 (the need was stated with this exact scope and approved as written).

### Will do

1. Every intake type (all `.aai/INTAKE_*.prompt.md`, routed by `.aai/SKILL_INTAKE.prompt.md`) ends with a scope block of three lists, shown to the user in plain language in the user's language: Will do (every deliverable), Won't do (explicit exclusions), Behaviour changes (new files or surfaces, changed defaults, CI or workflow changes, effects on other parts).
2. The intake is not finalized and no ride starts until the user confirms that scope. The confirmed scope is stored in the intake doc and carried into the spec.
3. Validation and code review compare what was delivered against the confirmed scope. Anything delivered beyond it and not announced is a finding that blocks the PR.
4. A ride that discovers mid-work that something extra is needed stops and asks the user (HITL); it never adds it on its own.
5. Canon updates for 1 to 4: `SKILL_INTAKE`, the intake templates, the relevant validation and review prompt wording (and the other canon prompts whose current text contradicts 1 to 4), the user docs, a `## [unreleased] — <title>` CHANGELOG heading, and the governance entries those prompt edits require (prompt diet ledger entry, TEST-012 bump, PROFILES classification for any new `.aai` file), with tests that pin the new wording.

### Won't do

- Rewrite or backfill any existing intake or spec. Docs without the block keep passing (grandfathered).
- Change who merges.
- Add a deterministic script gate (for example a docs-audit check for the block); that is recorded as a follow-up, not built here.
- Any other refactor noticed along the way; each is recorded as a follow-up.

### Behaviour changes

- `/aai-intake` and `/aai-ship` ask one confirmation question at the end of every intake (today `/aai-ship` intake asks none). An unconfirmed intake stays a draft and no ride starts from it.
- New intake docs and new specs carry a Confirmed Scope section.
- Validation and Code Review gain one more blocking check: unannounced delivery beyond the confirmed scope.
- Implementation and remediation roles park on a HITL question instead of adding unplanned scope.
- No script, CI workflow or default configuration changes, except the one below.
- Added 2026-12-13, owner (resolves HITL-1; the only addition): `.github/workflows/skill-suite.yml` job `skills-selected-sharded` `timeout-minutes` 31 -> 32, because the new suite's fallback scheduling weight (512 s) lifts the worst modelled shard to 1574 s and TEST-4039 needs shard + 300 s within the bound.

## Surface list (every path this scope may change, mapped to the owner points)

Anything outside this list is an unannounced extra under this scope's own rule.

| Path | Owner point | What changes |
|------|-------------|--------------|
| `.aai/INTAKE_COMMON.md` | 1, 2 | New block `## SCOPE CONFIRMATION (end of every intake, every type)` placed immediately before `## METRICS (after saving the document)`. |
| `.aai/SKILL_INTAKE.prompt.md` | 1, 2 | New `STEP 2.55 — SCOPE CONFIRMATION` between STEP 2.5 and STEP 2.6. |
| `.aai/templates/CHANGE_TEMPLATE.md`, `ISSUE_TEMPLATE.md`, `REQUIREMENT_TEMPLATE.md`, `RFC_TEMPLATE.md`, `RESEARCH_TEMPLATE.md`, `RELEASE_TEMPLATE.md`, `TECHDEBT_TEMPLATE.md` | 1, 5 | One `## Confirmed Scope` section each (D3). These seven cover all eight intake types (hotfix uses ISSUE_TEMPLATE). |
| The eight `.aai/INTAKE_*.prompt.md` files | 1, 5 | Amendment 2026-12-13 (additive, after merging main f5242b5d, intake-lands-on-main): each SHARED POLICY list names `scope confirmation` (+20 B each); INTAKE_COMMON's block says `run no submission` instead of `run no --submit`, because submission is now the default STEP 2.65. |
| `.aai/SKILL_SHIP.prompt.md` | 2, 4 | One continuation line under AUTOPILOT DEFAULT 1, one under DEFAULT 5. |
| `.aai/PLANNING.prompt.md` | 2, 4 | One paragraph after the first line of THE ORDERED TAIL. |
| `.aai/templates/SPEC_TEMPLATE.md` | 2, 5 | One `## Confirmed Scope` section after `## Links`. |
| `.aai/VALIDATION.prompt.md` | 3 | New PROCESS step `3b)`. |
| `.aai/SKILL_CODE_REVIEW.prompt.md` | 3 | Two sentences in Verdict 1. |
| `.aai/ROLE_COMMON.md` | 4 | Sentences appended to POST-FREEZE SPEC AMENDMENT. |
| `.aai/IMPLEMENTATION.prompt.md` | 4 | One INVARIANT RULES bullet. |
| `.aai/REMEDIATION.prompt.md` | 3, 4 | One RULES bullet. |
| `.aai/system/AUTONOMOUS_LOOP.md` | 4 | One sentence at the end of section 6a's first paragraph (its text today says the owner is never asked mid-ride, which contradicts point 4 for an extra deliverable). |
| `docs/USER_GUIDE.md`, `README.md` | 5 | The `/aai-intake` and `/aai-ship` descriptions say the intake ends with a scope to confirm and the delivery is held to it. |
| `CHANGELOG.md` | 5 | One heading `## [unreleased] — feat: every intake ends with a scope you confirm, and delivery is held to it` with a short body. |
| `tests/skills/test-aai-intake-confirmed-scope.sh` (new) | 5 | The pin suite (TEST-7700 to TEST-7709). |
| `tests/skills/suite-map.yaml` | 5 | One `aai-intake-confirmed-scope` row (the hygiene pin requires a row for every suite). |
| `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh` | 5 | One `JUSTIFIED_ADDITIONS` entry, the TEST-012 `want_growth` bump with its comment line, and a `separately credits` term in each per-file credit sum the growth reaches (TEST-3837 sums VALIDATION). |
| `tests/skills/test-aai-hygiene-pack.sh`, `tests/skills/suite-weights.tsv`, `tests/skills/test-aai-suite-select.sh`, `tests/skills/test-aai-merge-cleanup.sh` | 5 | Amendment 2026-12-13 (additive): the bookkeeping pins the new suite-map row and the credited prompt growth move (suite-map row count, a weight row for the new suite, the select fallback list, the TEST-2923 glob-growth term). Governance entries under Will do item 5; no behaviour change. |
| `.github/workflows/skill-suite.yml` | 5 | Owner-approved addition 2026-12-13 (resolves HITL-1): `skills-selected-sharded` `timeout-minutes` 31 -> 32 with its two-line history comment; listed under Behaviour changes. |
| `docs/ai/roadmap.yaml` | — | Disclosed addition 2026-12-13: the standard `/aai-ship` step 1a `roadmap-edit.mjs ship-append` entry for this ref. |
| `docs/product/intake-confirmed-scope.md` (new) | 5 | Product doc written by `/aai-ship` step 4 after the loop, not by Implementation (the intake is `user_visible: true`). |
| This spec and the intake doc | — | Lifecycle only (AC table, close flip). |

Not touched: `.aai/scripts/**` (incl. `intake-doc-submit.mjs`), the eight `.aai/INTAKE_*.prompt.md` files apart from the one SHARED POLICY phrase above, `.aai/ORCHESTRATION.prompt.md`, `.aai/SKILL_LOOP.prompt.md`, `.aai/SKILL_HITL.prompt.md`, `.aai/system/PROFILES.yaml` (no new `.aai/**` file), CI workflows other than the one owner-approved timeout line above, the harness skill wrappers (`.claude/`, `.codex/`, `.gemini/`, `.agents/` skill descriptions) and the generated skill catalog.

## Implementation strategy

- Strategy: tdd
- Rationale: the deliverable is canon wording whose only executable observable is a pin plus three real seams (strict intake audit, the unattended gate's HITL-1 class, the prompt-diet ledger). Write the suite first, observe all ten rows RED on the pre-change tree in one run, then apply the wording. Each row carries a mutation so a pin that cannot fail is caught.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/intake-confirmed-scope` on branch `change/intake-confirmed-scope`, cut from origin/main (a8f4b65c); the decision `worktree` is recorded.
- User decision: worktree
- Base ref: origin/main
- Inline review scope: every path in the Surface list above, against origin/main.
- Code review required: true

## Design

D1 (the shared block). Insert into `.aai/INTAKE_COMMON.md`, immediately before `## METRICS (after saving the document)`, this block (wording may be tightened; every literal named in Spec-AC-01 stays on one line):

```text
## SCOPE CONFIRMATION (end of every intake, every type)
Every intake ends with a `## Confirmed Scope` section of three lists, saved in
English: `### Will do` (every deliverable), `### Won't do` (explicit
exclusions), `### Behaviour changes` (new files or surfaces, changed defaults,
CI or workflow changes, effects on other parts). Save it with the line
`Confirmed by: pending`, then show the three lists to the user in plain language,
in their language, and ask one question: confirm, or change them.
Write `Confirmed by: <who>, <YYYY-MM-DD>` only after an explicit confirmation;
re-ask after any change. Never infer it from silence; never auto-answer it
(autopilot and `autonomy: high` included). Until it is confirmed the intake is
not final: print no INTAKE COMPLETE, run no `--submit`, dispatch nothing (the
supported decision flow's `next:planning` included). A saved doc that reads
`Confirmed by: pending` is confirmed by re-running this block.
```

D2 (the router). Insert into `.aai/SKILL_INTAKE.prompt.md` between STEP 2.5 and STEP 2.6:

```text
STEP 2.55 — SCOPE CONFIRMATION
Apply "SCOPE CONFIRMATION" in .aai/INTAKE_COMMON.md.
Do not run STEP 2.65 or STEP 3 until the user confirms the scope.
```

The eight `INTAKE_*.prompt.md` files are not edited: each already tells the agent to read `.aai/INTAKE_COMMON.md` and apply its shared blocks, and the block's heading says it applies to every type (residual risk 1).

D3 (intake templates). Each of the seven intake templates gains, immediately before its `## Notes` section (at the end when it has none):

```text
## Confirmed Scope
Confirmed by: pending
<!-- .aai/INTAKE_COMMON.md SCOPE CONFIRMATION: replace `pending` with `<who>, <YYYY-MM-DD>` only after the user explicitly confirms the three lists. -->

### Will do
- Every deliverable.

### Won't do
- Explicit exclusions.

### Behaviour changes
- New files or surfaces, changed defaults, CI or workflow changes, effects on other parts.
```

D4 (ship). Under AUTOPILOT DEFAULT 1 of `.aai/SKILL_SHIP.prompt.md` add one continuation line carrying: `The scope confirmation of .aai/INTAKE_COMMON.md is still asked: it is the intake's one question, before the ride starts, so the merge stays the ride's one checkpoint. An --intake path whose doc reads \`Confirmed by: pending\` gets that question first; unattended refuses it.` Under DEFAULT 5 add: `A deliverable beyond the confirmed scope is not an amendment: it parks as a scope question (.aai/ROLE_COMMON.md).` Existing lines stay byte-identical.

D5 (planning). After the line `Create or update docs/specs/SPEC-<id>.md from .aai/templates/SPEC_TEMPLATE.md. Extend an existing intake draft in place, retaining its resolved intake rule and citations through freeze.` in `.aai/PLANNING.prompt.md` add: ``Copy the intake's `## Confirmed Scope` into the spec verbatim and map every Spec-AC to a Will do item. An intake reading `Confirmed by: pending` is not final, and a needed deliverable beyond Will do is never planned: return BLOCKED with the question for the user. An intake without the section predates the rule (grandfathered): plan from its Scope.`` `.aai/templates/SPEC_TEMPLATE.md` gains after `## Links`: a `## Confirmed Scope` heading and the comment `<!-- Copied verbatim from the intake's Confirmed Scope by Planning (.aai/PLANNING.prompt.md); Validation and Code Review hold the delivery to it. Omit this section when the intake has none (grandfathered). -->`.

D6 (validation and review). `.aai/VALIDATION.prompt.md` gains after PROCESS step 3: ``3b) CONFIRMED SCOPE: when the spec carries `## Confirmed Scope`, map every changed path to a Will do item (a test, evidence or generated file maps to the item it supports) or to a Behaviour changes line. Each unmapped path is an unannounced extra: a BLOCKING finding `backed-by: repro <that path, or the spec for a removal>`, and no PASS. No section: grandfathered, say so.`` `.aai/SKILL_CODE_REVIEW.prompt.md` Verdict 1 gains: ``When the spec carries `## Confirmed Scope`, add one ac_walk row `confirmed-scope`: map every changed path to a Will do item or a Behaviour changes line. An unmapped path is an unannounced extra: the row is non-compliant citing that path, so the verdict fails and blocks the PR. No section: grandfathered, say so.`` SKILL_CODE_REVIEW stays at most 250 lines (hygiene-pack pin).

D7 (mid-ride extra). Append to `.aai/ROLE_COMMON.md` POST-FREEZE SPEC AMENDMENT: ``A deliverable beyond the spec's `## Confirmed Scope` (no Will do item, no Behaviour changes line) is not an amendment: stop and park with `node .aai/scripts/state.mjs set-human-input --required true --reason "[HITL-1] scope beyond the confirmed scope" --question "<the extra and why>" --option add --option skip` (dispatched: return it, status BLOCKED); never add it on your own. On `add`, append it to Will do as `(added <YYYY-MM-DD>, <who>)` and record the amendment with `--signoff owner --authority` naming that decision.`` `.aai/IMPLEMENTATION.prompt.md` INVARIANT RULES gains `- Deliver only the spec's Confirmed Scope. A needed extra beyond it stops the ride with a HITL question (.aai/ROLE_COMMON.md POST-FREEZE SPEC AMENDMENT); never add it.` `.aai/REMEDIATION.prompt.md` RULES gains `- A fix that needs a deliverable beyond the spec's Confirmed Scope stops with a HITL question (.aai/ROLE_COMMON.md POST-FREEZE SPEC AMENDMENT); never add it. An unannounced-extra finding is fixed by removing the extra, or by that question.` `.aai/system/AUTONOMOUS_LOOP.md` section 6a's first paragraph ends with: `This convention never covers a deliverable beyond the intake's Confirmed Scope: that is a scope question the ride parks on (.aai/ROLE_COMMON.md POST-FREEZE SPEC AMENDMENT).` `[HITL-1]` is reused deliberately: `unattended-gate.mjs` already classifies it as `scope` and parks, so no unattended ride auto-answers it.

D8 (user docs and changelog). `docs/USER_GUIDE.md` `/aai-intake` section gains one paragraph: the intake ends by showing what it will do, what it won't do and what will behave differently, waits until you confirm that scope, and the delivery is checked against it (an unannounced extra blocks the PR; a ride that needs more asks you). Both `/aai-ship` descriptions (the skill section and the autopilot section) add that before the ride starts the intake asks you to confirm its scope. `README.md` "Shape the request" paragraph gains one sentence to the same effect. `CHANGELOG.md` gains the heading named in the Surface list directly under the bare `## [unreleased]` scaffold, with a body of at most five lines.

D9 (governance). The measured byte growth of the prompt corpus as TEST-012 counts it (`.aai/*.prompt.md` plus `.aai/INTAKE_COMMON.md` and `.aai/ROLE_COMMON.md`) is credited 1:1 in one `JUSTIFIED_ADDITIONS` entry whose ref field is `intake-confirmed-scope`, naming per-file deltas and the base commit `a8f4b65c`; TEST-012's `want_growth` moves by exactly that amount with one `# Then <old> -> <new>: intake-confirmed-scope (...)` comment line; any per-file credit check that sums a touched file (TEST-3837 for VALIDATION) gets a `separately credits` term. Ceiling: total growth at most 4000 B. No new `.aai/**` file, so no PROFILES entry. `.aai/ORCHESTRATION.prompt.md` is not touched.

Out of scope (recorded, not built): a deterministic gate that checks the block (owner's Won't do; suggested follow-up), rewriting the harness skill descriptions that say `/aai-ship` pauses only at one checkpoint at the merge (they remain true of the ride after confirmation; suggested follow-up), and edits to the eight `INTAKE_*.prompt.md` SHARED POLICY lines (parallel ride `change/intake-lands-on-main`).

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Owner point | Verification | Observable and evidence |
|-------------|---------|-------------|--------------|-------------------------|
| AC-001 | Spec-AC-01 | 1, 2 | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7700_common_block` | Exit 0; every D1 literal present in INTAKE_COMMON. RED pre-change. |
| AC-001 | Spec-AC-02 | 1, 2 | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7701_router_step` | Exit 0; STEP 2.55 present and ordered between STEP 2.5 and STEP 2.65. RED pre-change. |
| AC-005 | Spec-AC-03 | 1, 5 | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7702_intake_templates` | Exit 0; seven templates carry the section in order. RED pre-change. |
| AC-002 | Spec-AC-04 | 1, 2 | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7703_strict_audit_seam` | Exit 0; a pending doc, a confirmed doc and a doc without the section each pass the strict post-save check. RED pre-change. |
| AC-002 | Spec-AC-05 | 2, 4 | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7704_ship_defaults` | Exit 0; D4 literals present, DEFAULT 1 and 5 lines unchanged. RED pre-change. |
| AC-002 | Spec-AC-06 | 2, 4 | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7705_planning_carries_scope` | Exit 0; D5 literals in PLANNING and SPEC_TEMPLATE. RED pre-change. |
| AC-003 | Spec-AC-07 | 3 | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7706_validation_review_compare` | Exit 0; D6 literals in VALIDATION and SKILL_CODE_REVIEW, review prompt at most 250 lines. RED pre-change. |
| AC-004 | Spec-AC-08 | 4 | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7707_mid_ride_extra_parks` | Exit 0; D7 literals in four files, and the real unattended gate parks `HITL-1` as `scope`. RED pre-change. |
| AC-005 | Spec-AC-09 | 5 | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7708_user_docs_changelog` | Exit 0; D8 literals in USER_GUIDE, README and CHANGELOG. RED pre-change. |
| AC-005 | Spec-AC-10 | 5 | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7709_governance` | Exit 0; exactly one ledger entry for the ref within the ceiling, TEST-012 comment present, suite-map row present. RED pre-change. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | `.aai/INTAKE_COMMON.md` SHALL contain, each on one line, the heading `## SCOPE CONFIRMATION (end of every intake, every type)`, the literals `### Will do`, `### Won't do`, `### Behaviour changes`, `Confirmed by: pending`, `plain language`, `never auto-answer it`, `dispatch nothing` and `next:planning` inside that block, AND the block SHALL sit before `## METRICS (after saving the document)`. | done | docs/ai/tdd/intake-confirmed-scope/green-suite.log; docs/ai/tdd/spec-intake-confirmed-scope/mutation-TEST-7700.txt | — | Owner points 1, 2. |
| Spec-AC-02 | `.aai/SKILL_INTAKE.prompt.md` SHALL contain the line `STEP 2.55 — SCOPE CONFIRMATION` and the line `Do not run STEP 2.65 or STEP 3 until the user confirms the scope.`, AND the STEP 2.55 line SHALL come after the `STEP 2.5 —` line and before the `STEP 2.65 —` and `STEP 3 —` lines. | done | docs/ai/tdd/intake-confirmed-scope/green-suite.log; docs/ai/tdd/spec-intake-confirmed-scope/mutation-TEST-7701.txt | — | Owner points 1, 2. |
| Spec-AC-03 | Each of the seven intake templates (CHANGE, ISSUE, REQUIREMENT, RFC, RESEARCH, RELEASE, TECHDEBT) SHALL contain the lines `## Confirmed Scope`, `Confirmed by: pending`, `### Will do`, `### Won't do` and `### Behaviour changes` in that order. | done | docs/ai/tdd/intake-confirmed-scope/green-suite.log; docs/ai/tdd/spec-intake-confirmed-scope/mutation-TEST-7702.txt | — | Owner points 1, 5. |
| Spec-AC-04 | WHEN three CHANGE intake fixtures, one with a `## Confirmed Scope` reading `Confirmed by: pending`, one reading `Confirmed by: owner, 2026-12-13`, and one without the section, are checked in a throwaway root THEN `docs-audit.mjs --check --strict --no-event --path <f>` and `docs-audit.mjs --intake-file <f>` SHALL each exit 0 for all three. | done | docs/ai/tdd/intake-confirmed-scope/green-suite.log; docs/ai/tdd/spec-intake-confirmed-scope/mutation-TEST-7703.txt | — | Owner points 1, 2; grandfathering seam. |
| Spec-AC-05 | `.aai/SKILL_SHIP.prompt.md` SHALL contain `The scope confirmation of .aai/INTAKE_COMMON.md is still asked`, `unattended refuses it` and `A deliverable beyond the confirmed scope is not an amendment`, AND the lines `1. Intake metrics question: do not ask; record human_time_minutes null.` and `5. Post-freeze spec amendment: ` SHALL still be present unchanged. | done | docs/ai/tdd/intake-confirmed-scope/green-suite.log; docs/ai/tdd/spec-intake-confirmed-scope/mutation-TEST-7704.txt | — | Owner points 2, 4. |
| Spec-AC-06 | `.aai/PLANNING.prompt.md` SHALL contain ``Copy the intake's `## Confirmed Scope` into the spec verbatim``, `return BLOCKED with the question for the user` and `(grandfathered)`, AND `.aai/templates/SPEC_TEMPLATE.md` SHALL contain the line `## Confirmed Scope` and `Omit this section when the intake has none (grandfathered).` | done | docs/ai/tdd/intake-confirmed-scope/green-suite.log; docs/ai/tdd/spec-intake-confirmed-scope/mutation-TEST-7705.txt | — | Owner points 2, 4. |
| Spec-AC-07 | `.aai/VALIDATION.prompt.md` SHALL contain `3b) CONFIRMED SCOPE:`, `unannounced extra` and `backed-by: repro`, AND `.aai/SKILL_CODE_REVIEW.prompt.md` SHALL contain `ac_walk row` with `confirmed-scope` and `blocks the PR`, AND both SHALL contain `grandfathered`, AND SKILL_CODE_REVIEW SHALL be at most 250 lines. | done | docs/ai/tdd/intake-confirmed-scope/green-suite.log; docs/ai/tdd/spec-intake-confirmed-scope/mutation-TEST-7706.txt | — | Owner point 3. |
| Spec-AC-08 | `.aai/ROLE_COMMON.md` SHALL contain `[HITL-1] scope beyond the confirmed scope` and `never add it on your own`, `.aai/IMPLEMENTATION.prompt.md` SHALL contain ``- Deliver only the spec's Confirmed Scope.``, `.aai/REMEDIATION.prompt.md` SHALL contain ``beyond the spec's Confirmed Scope``, `.aai/system/AUTONOMOUS_LOOP.md` SHALL contain `never covers a deliverable beyond the intake's Confirmed Scope`, AND WHEN `unattended-gate.mjs classify --trigger HITL-1 --ref <r> --ledger <tmp>` runs THEN it SHALL exit 3 printing `decision=park class=scope` and write only to the temporary ledger. | done | docs/ai/tdd/intake-confirmed-scope/green-suite.log; docs/ai/tdd/spec-intake-confirmed-scope/mutation-TEST-7707.txt | — | Owner point 4; HITL seam. |
| Spec-AC-09 | `docs/USER_GUIDE.md` SHALL contain `confirm its scope` at least twice (the `/aai-intake` and an `/aai-ship` section) and `unannounced`, `README.md` SHALL contain `confirm its scope`, AND `CHANGELOG.md` SHALL contain exactly one line `## [unreleased] — feat: every intake ends with a scope you confirm, and delivery is held to it`. | done | docs/ai/tdd/intake-confirmed-scope/green-suite.log; docs/ai/tdd/spec-intake-confirmed-scope/mutation-TEST-7708.txt | — | Owner point 5. |
| Spec-AC-10 | `tests/skills/lib/prompt-diet-ledger.sh` SHALL hold exactly one `JUSTIFIED_ADDITIONS` entry whose ref field is `intake-confirmed-scope`, with a leading byte count from 1 to 4000, `tests/skills/test-aai-prompt-diet.sh` SHALL contain a TEST-012 comment line naming `intake-confirmed-scope`, AND `tests/skills/suite-map.yaml` SHALL contain the row `  aai-intake-confirmed-scope:`. | done | docs/ai/tdd/intake-confirmed-scope/green-suite.log; docs/ai/tdd/spec-intake-confirmed-scope/mutation-TEST-7709.txt | — | Owner point 5; the arithmetic itself is TEST-012's (selected suite). |

## Implementation plan

Order: write `tests/skills/test-aai-intake-confirmed-scope.sh` (ten functions, single-function dispatch as in `tests/skills/test-aai-stale-work-items.sh`, `set -uo pipefail`, pins with `grep -qF`, line order with `grep -nF` line numbers), add its suite-map row, run it on the untouched tree and store the RED log; then apply D1 to D8; then measure and record D9; then GREEN.

Seams crossed: (S1) the intake template and the shared block produce a doc that the post-save check (`docs-audit.mjs --check --strict` and `--intake-file`) consumes; TEST-7703 runs the real audit over pending, confirmed and section-less docs, so neither the new section nor its absence fails an intake. (S2) the role wording parks on `[HITL-1]`, which the unattended gate classifies; TEST-7707 runs the real `unattended-gate.mjs classify` with `--ledger` pointing into a temporary directory (never the default `docs/ai/decisions.jsonl`, which the gate resolves from its own script location). (S3) prompt growth to the diet ledger; TEST-7709 pins the entry and the real TEST-012 in `aai-prompt-diet` checks the arithmetic. (S4) Planning's copied section to Validation and Review is prose-to-prose; no automated test can cross it (residual risk 2).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-7700 | Spec-AC-01 | unit | tests/skills/test-aai-intake-confirmed-scope.sh | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7700_common_block`: grep -qF each D1 literal in `.aai/INTAKE_COMMON.md`; the block's line number is below the METRICS heading's. RED pre-change: the block is absent. | sed:s/never auto-answer it/may auto-answer it/ in .aai/INTAKE_COMMON.md drops the no-auto-answer pin | green |
| TEST-7701 | Spec-AC-02 | unit | tests/skills/test-aai-intake-confirmed-scope.sh | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7701_router_step`: both D2 lines present; line numbers ordered STEP 2.5 < STEP 2.55 < STEP 2.65 < STEP 3. RED pre-change. | sed:s/Do not run STEP 2.65 or STEP 3 until/Run STEP 2.65 and STEP 3 before/ in .aai/SKILL_INTAKE.prompt.md removes the wait | green |
| TEST-7702 | Spec-AC-03 | unit | tests/skills/test-aai-intake-confirmed-scope.sh | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7702_intake_templates`: for each of the seven templates, the five lines exist and their line numbers increase. RED pre-change. | sed:s/^### Behaviour changes$/### Effects/m in .aai/templates/RELEASE_TEMPLATE.md breaks one template's list | green |
| TEST-7703 | Spec-AC-04 | integration | tests/skills/test-aai-intake-confirmed-scope.sh | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7703_strict_audit_seam`: copies `.aai/scripts/docs-audit.mjs`, `.aai/scripts/lib`, `.aai/INTAKE_COMMON.md`, `docs/ai/docs-audit.yaml`, `.aai/system/DOCS_AI_CANON.list` and the real `.aai/templates/CHANGE_TEMPLATE.md` into a mktemp root; builds three `docs/issues/CHANGE-DRAFT-<slug>.md` fixtures whose headings are the template's (pending, confirmed, section removed) and runs both audit commands per fixture. RED pre-change: the template has no section, so the pending fixture's section-presence precondition fails. | sed:s/^## Confirmed Scope$/## Scope Notes/m in .aai/templates/CHANGE_TEMPLATE.md removes the section the pending and confirmed fixtures are built from | green |
| TEST-7704 | Spec-AC-05 | unit | tests/skills/test-aai-intake-confirmed-scope.sh | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7704_ship_defaults`: the three D4 literals and the two unchanged default lines. RED pre-change. | sed:s/unattended refuses it/unattended asks it/ in .aai/SKILL_SHIP.prompt.md | green |
| TEST-7705 | Spec-AC-06 | unit | tests/skills/test-aai-intake-confirmed-scope.sh | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7705_planning_carries_scope`: D5 literals in PLANNING and SPEC_TEMPLATE. RED pre-change. | sed:s/into the spec verbatim/into the spec as a summary/ in .aai/PLANNING.prompt.md | green |
| TEST-7706 | Spec-AC-07 | unit | tests/skills/test-aai-intake-confirmed-scope.sh | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7706_validation_review_compare`: D6 literals in both prompts, `wc -l` of SKILL_CODE_REVIEW at most 250. RED pre-change. | sed:s/so the verdict fails and blocks the PR/as a note/ in .aai/SKILL_CODE_REVIEW.prompt.md | green |
| TEST-7707 | Spec-AC-08 | integration | tests/skills/test-aai-intake-confirmed-scope.sh | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7707_mid_ride_extra_parks`: D7 literals in ROLE_COMMON, IMPLEMENTATION, REMEDIATION and AUTONOMOUS_LOOP; then the real `node .aai/scripts/unattended-gate.mjs classify --trigger HITL-1 --ref t7707 --ledger <mktemp>/decisions.jsonl` exits 3 with `decision=park class=scope`, the temporary ledger gains one line, and `docs/ai/decisions.jsonl` is byte-identical before and after. RED pre-change: the literals are absent. | sed:s/never add it on your own/add it if small/ in .aai/ROLE_COMMON.md | green |
| TEST-7708 | Spec-AC-09 | unit | tests/skills/test-aai-intake-confirmed-scope.sh | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7708_user_docs_changelog`: `grep -cF 'confirm its scope' docs/USER_GUIDE.md` at least 2, `unannounced` present, README literal, `grep -cxF` of the CHANGELOG heading equals 1. RED pre-change. | sed:s/confirm its scope/review it/g in README.md | green |
| TEST-7709 | Spec-AC-10 | unit | tests/skills/test-aai-intake-confirmed-scope.sh | `bash tests/skills/test-aai-intake-confirmed-scope.sh test_7709_governance`: sources the ledger library, counts entries whose second field is `intake-confirmed-scope` (exactly 1) and checks the lead is 1..4000; the TEST-012 comment line; the suite-map row. RED pre-change. | sed:s/ intake-confirmed-scope / intake-confirmed-scope-x / in tests/skills/lib/prompt-diet-ledger.sh orphans the entry | green |

Representative inputs and why they suffice: wording pins are one per required literal, chosen so that dropping the rule's operative clause (no auto-answer, the wait, verbatim copy, blocks the PR, never add) reddens a row; line-order checks cover the two placements where position is the rule (the step before INTAKE COMPLETE, the block before the optional closing questions). The audit seam uses three fixtures, one per state the corpus can now hold (pending, confirmed, grandfathered). The HITL seam uses the one trigger the wording names.

Selected suites (enumerated with `/usr/bin/grep -l <file> tests/skills/*.sh` per edited file and `node .aai/scripts/select-suites.mjs --files-from` over the Surface list): aai-intake-confirmed-scope (new), aai-prompt-diet, aai-verify-gate, aai-hygiene-pack, aai-layer-profiles, aai-intake, aai-intake-doc-pr, aai-doc-numbering, aai-docs-audit, aai-implementation-mode, aai-secrets-preflight, aai-autonomy, aai-validate-skills, aai-state, aai-merge-cleanup, aai-attribution, aai-downstream-autopilot, aai-harness-shims, aai-live-serve, aai-merge-policy, aai-model-effort, aai-ride-handoff, aai-ride-select, aai-ride-status, aai-roadmap, aai-unattended, aai-ceremony-levels, aai-constitution, aai-delta-stage2, aai-doctor, aai-learned-routing, aai-planning-probes, aai-spec-lint, aai-spec-tools, aai-token-capture, aai-check-state, aai-friction-wiring, aai-debug-gate, aai-round-budget, aai-canon, aai-close-work-item, aai-orchestration-dispatch, aai-mutation-gate, aai-outcome-backcheck, aai-suite-reuse, aai-suite-select, aai-tdd, aai-tdd-evidence, aai-run-tests, aai-spec-amend, aai-sync-docs, aai-retired-loop-runner, aai-userguide-drift, aai-userguide-rollup, aai-hermes-skills, aai-hook-installer-docs, aai-release, plus the selector's CORE set. Run as `env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill <name>`; mid-rounds run selected plus CORE, one full sweep before close (max two sweeps on the machine).

Residual risk: (1) An intake prompt opened directly (not through SKILL_INTAKE) reaches the block only through its existing "apply its shared blocks" line, whose parenthetical list does not name it; the eight prompts are left untouched to stay clear of the parallel ride. (2) Planning copying the section, and Validation and Review comparing against it, are prose rules no test can execute; the pins prove the text exists, not that an agent obeys it (the owner put a deterministic gate out of scope). (3) "Changed path maps to a Will do item" is a judgement; the rule makes the reviewer name the path, so a miss is visible in the report. (4) The harness skill descriptions still say `/aai-ship` pauses only at the merge; after this change the scope question comes before the ride, which the descriptions do not mention.

## Verification

- RED: `bash tests/skills/test-aai-intake-confirmed-scope.sh` exits non-zero on the pre-change tree with all ten rows failing; logs under `docs/ai/tdd/intake-confirmed-scope/`.
- GREEN: every Test Plan command exits 0, and the selected suites above plus CORE pass.
- `node .aai/scripts/spec-lint.mjs --path docs/specs/SPEC-DRAFT-intake-confirmed-scope.md` exits 0.
- `node .aai/scripts/docs-audit.mjs --check --strict --no-event --path docs/issues/CHANGE-DRAFT-intake-confirmed-scope.md` exits 0.
- Scope check (this spec's own rule): `git diff --name-only origin/main...HEAD` lists only paths in the Surface list.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/intake-confirmed-scope/`, one mutation record per Test Plan row, one independent `VALIDATION-*.md` report that includes the step 3b confirmed-scope mapping, and one code review over the inline review scope with the `confirmed-scope` ac_walk row.
