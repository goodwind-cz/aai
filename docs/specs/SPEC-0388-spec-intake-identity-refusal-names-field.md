---
id: spec-intake-identity-refusal-names-field
type: spec
number: 388
status: done
mutation_gate: v1
frozen_sha256: ba6a6d980baa0c235c85637739440ecd5d7a848bb6820dd337cc1ac156de9ad7
ceremony_level: 2
user_visible: false
product_doc: skip — internal intake helper behaviour (refusal text, no stranded marker for a malformed header); the intake records user_visible false
links:
  requirement: intake-identity-refusal-names-field
  intake: docs/issues/ISSUE-0162-intake-identity-refusal-names-field.md
  rfc: null
  pr: []
  commits: []
---

# Intake submit names the failing frontmatter field and leaves no marker for a malformed header

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0162-intake-identity-refusal-names-field.md` (id `intake-identity-refusal-names-field`). The scope extension confirmed 2026-12-17 (a retry or `--recover` after a landed direct push reports the intake already on main; aai-live recovers) was delivered by PR #736 (`2b4a1a37`) and is not part of this spec (amended 2026-12-17, see Amendments).
- Prior specs: `docs/specs/SPEC-0344-spec-intake-documentation-pr.md` (helper, receipts), `docs/specs/SPEC-0377-spec-intake-lands-on-main.md` (pending marker), `docs/specs/SPEC-0386-spec-intake-push-to-main.md` (push to main, `INTAKE PUSHED`, the aai-live `pushed` state). Their contracts stay; this spec changes only what is named below.
- Code: `.aai/scripts/lib/intake-doc.mjs` (`documentIdentity`, lines 59-67), `.aai/scripts/intake-doc-submit.mjs` (`main`, the `pendingId` catch).
- Marker readers (unchanged, crossed by tests): `.aai/scripts/intake-stranded.mjs`, `.aai/scripts/lib/stranded-intakes.mjs`.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only; Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about the identity refusal text or the header-refusal marker.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-17

### Will do
- Split the combined identity refusal into per-field messages with the expected value.
- No pending marker for a refusal of the draft's own header before allocation.
- Tests.
- Scope extension (retry after a landed direct push reports the intake already on main; aai-live recovers): delivered by PR #736, not by this ride.

### Won't do
- Relaxing any check (a draft without `number: null` is still refused).
- Changing the allocator, the submit flow or exit codes.

### Behaviour changes
- Clearer refusal text; no stranded-intake report for a malformed draft header.

## Implementation strategy

- Strategy: tdd
- Rationale: every behaviour is a deterministic outcome of the helper against a local bare origin (exit code, one stdout or stderr line, the marker file, the origin's refs). Each case is written first and observed failing on the pre-change tree (generic message; a marker written), and each Test Plan row carries a mutation that must turn it red. Tests reuse the suite's stubbed `gh` and git transport; none reaches GitHub.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/intake-refusal-fields` on branch `fix/intake-identity-refusal-names-field`; no protected L3 path is touched.
- User decision: worktree (recorded by the orchestrator before Planning)
- Base ref: origin/main
- Worktree branch/path: `fix/intake-identity-refusal-names-field` at `/Users/ales/Projects/aai-worktrees/intake-refusal-fields`
- Inline review scope: `.aai/scripts/lib/intake-doc.mjs`, `.aai/scripts/intake-doc-submit.mjs`, `tests/skills/lib/intake-doc-pr.test.mjs`, `tests/skills/test-aai-intake-doc-pr.sh`, the intake and this spec, against origin/main.
- Code review required: true

## Scope

D1 (one message per failing identity check). `documentIdentity(content, rel, draft)` keeps every existing condition expression unchanged (the duplicate-key refusal included) and replaces the one combined refusal by one message per failing condition. It collects every failing condition in the fixed order below and throws one Error whose message is those messages joined by `; `. `<found>` renders the frontmatter value as `<key>: <value>` (a YAML null renders `null`), or `no <key> line` when the key is absent. The messages, with the values of the draft `docs/issues/CHANGE-DRAFT-example.md` or the numbered `docs/issues/CHANGE-0001-example.md`:
1. no frontmatter: `intake has no frontmatter block; expected id: example, type: change, number: null and status: draft` (a numbered path names its number instead of `null`). When it applies no other message is added.
2. id: `intake must declare id: example matching its file name (found <found>)`.
3. type: `intake must declare type: change matching its path (found <found>)`.
4. status: `intake must declare status: draft (found <found>)`.
5. draft number: `draft must declare number: null (found <found>)`.
6. numbered number: `intake must declare number: 1 matching its file name (found <found>)`.
7. number_reserved false: `intake must not declare number_reserved: false (expected true or no number_reserved line)`.
The submit helper prints it as today, `INTAKE SUBMIT REFUSE <message>` with exit 3; `intake-doc-guard.mjs` prints `INTAKE GUARD REFUSE <message>` with exit 3. No caller parses the old text (searched: `.aai`, `tests`, `docs/product`).
The following exact line prefixes are a contract with the mutation column (indentation free):
- `if (fm.status !== 'draft') problems.push(`
- `if (String(fm.number_reserved) === 'false') problems.push(`

D2 (no marker for a header refusal). In `intake-doc-submit.mjs` a throw from the identity check of the saved draft (the `documentIdentity(content, rel, true)` call before the docs-audit helpers, the duplicate-key refusal included, with or without `--local`) leaves `pendingId` unset, so the top-level catch writes no marker, prints no `INTAKE PENDING` line and removes no marker that already exists. Every other refusal keeps today's marker behaviour, including those that come earlier in `main` (an invalid `intake.merge` setting) and every later one (docs-audit, platform, authentication, network, allocation, push, PR).
The following exact line is a contract (indentation free):
- `catch (error) { pendingId = null; throw error; }`

D3 (companions). The cases live in `tests/skills/lib/intake-doc-pr.test.mjs`, registered as selectors `test_8401` and `test_8402` in `tests/skills/test-aai-intake-doc-pr.sh` (header comment, selector functions, `main`, and the `--test-skip-pattern` of the remaining-cases run extended to `840[12]`). No CHANGELOG heading: the change is internal (user_visible false); the PR body carries a `no-notes:` line. No prompt-corpus bytes and no new `.aai/**` file, so neither companion obligation applies. Product doc: skipped (frontmatter), see Residual risks.

Non-goals: the allocator; exit codes of any other case; the retry after a landed direct push (delivered by PR #736).

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Intake AC-001, Will do 1 | Spec-AC-01 | `bash tests/skills/test-aai-intake-doc-pr.sh test_8401` | Exit 0; each single-failure draft gives its exact refusal line and exit 3; the numbered-number guard case gives its exact line and exit 3. RED: the generic message. |
| Intake AC-002, Will do 2 | Spec-AC-02 | `bash tests/skills/test-aai-intake-doc-pr.sh test_8402` | Exit 0; no marker and no `INTAKE PENDING` after a header refusal, an existing marker byte-identical, intake-stranded lists nothing. RED: a marker is written. |
| Intake AC-003 | Spec-AC-01 and Verification | `bash tests/skills/test-aai-intake-doc-pr.sh` (whole suite) | Exit 0 with TEST-008, TEST-7333, TEST-7335, TEST-6420, TEST-8301..8310 and the PR #736 cases unchanged; message changes pinned by TEST-8401. |

Will do 3 (Tests) maps to every row above.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a saved draft fails exactly one identity check (no frontmatter, id, type, status, draft number missing, draft number not null, number_reserved false) THEN `intake-doc-submit.mjs --path <draft>` SHALL exit 3 with the one stderr line `INTAKE SUBMIT REFUSE <D1 message>` for that check, before any fetch, push or `gh` call; WHEN two checks fail THEN the line SHALL hold both messages in D1 order joined by `; `; WHEN a numbered intake declares another number THEN `intake-doc-guard.mjs` SHALL exit 3 with `INTAKE GUARD REFUSE intake must declare number: 1 matching its file name (found number: 2)`. | done | TEST-8401 green, base-tree RED, mutation reddens; corpus and matrix sweep 0 accept/refuse mismatches; full sweep test-20261217-170431 rc 0; `docs/ai/reports/VALIDATION-20261217T165205Z-intake-identity-refusal-names-field.md` | — | D1 |
| Spec-AC-02 | WHEN the saved draft's header check refuses (submission or `--local`) THEN the helper SHALL exit 3, print no `INTAKE PENDING` line, write no marker file, leave an already present marker byte-identical, and `intake-stranded.mjs --json` SHALL list no pending marker for that id; a refusal after the header check SHALL still write the marker. | done | TEST-8402 arms a-d green with the real intake-stranded reader, base-tree RED, mutation reddens; full sweep test-20261217-170431 rc 0; `docs/ai/reports/VALIDATION-20261217T165205Z-intake-identity-refusal-names-field.md` | — | D2 |

## Implementation plan

- `lib/intake-doc.mjs` `documentIdentity`: keep `shape`, `fm` and the duplicate-key loop; throw the no-frontmatter message when `fm` is null; build `problems` with one `if (<unchanged condition>) problems.push(...)` per D1 item 2 to 7; throw `problems.join('; ')` when non-empty. The `found` renderer is a local arrow function.
- `intake-doc-submit.mjs`: wrap the draft's `documentIdentity(content, rel, true)` in `try { ... } catch (error) { pendingId = null; throw error; }`.
- Tests and suite registration per D3.
- Edge cases: a marker left by an earlier lost run (left byte-identical); `--local` with a malformed header; two failing header checks (joined, in order).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-8401 | Spec-AC-01 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8401`: the suite fixture with the stubbed host, one draft variant per D1 check (no frontmatter, `id: other`, `type: issue`, `status: accepted`, the `number: null` line removed, `number: 5`, an added `number_reserved: false`) and one with status and number both wrong. Each exits 3 with its exact `INTAKE SUBMIT REFUSE` line, and the git and host logs hold no fetch, push, ls-remote or `gh` call. A numbered commit of `CHANGE-0001-example.md` declaring `number: 2` run through `intake-doc-guard.mjs` exits 3 with its exact `INTAKE GUARD REFUSE` line. RED pre-change: every case prints the generic message. | target .aai/scripts/lib/intake-doc.mjs; `sed:s/if \(fm\.status !== 'draft'\) problems\.push\(/if (false) problems.push(/` drops the status check and the status case must fail | green |
| TEST-8402 | Spec-AC-02 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8402`: (a) a draft without the `number: null` line, no marker present: exit 3, no `INTAKE PENDING` line, no marker file, and `intake-stranded.mjs --json` names no pending marker for `example`; (b) a pre-seeded marker with fixed bytes: after the header refusal its bytes are identical; (c) `--local` with the same draft: exit 3, no marker; (d) the same fixture with a valid draft and `AUTH_FAIL`: exit 3 and a marker (a later refusal keeps it). RED pre-change: (a) writes a marker. | target .aai/scripts/intake-doc-submit.mjs; `sed:s/catch \(error\) \{ pendingId = null; throw error; \}/catch (error) { throw error; }/` writes the marker again and arm (a) must fail | green |
Seams crossed: the draft header to the marker that `intake-stranded.mjs` reads (TEST-8402 runs the real reader); the identity check to the guard CLI used by the directed merge and the REF-GUARD exception (TEST-8401 numbered arm).

Residual risks and why the cases suffice:
- One fixture per D1 condition is the representative of its class; the condition expressions are kept byte-identical, so the mutation on the status check plus the existing TEST-008 (guard refuses `status: done`) cover the "no check relaxed" claim; a relaxed id or type check would also change the exact line of its own case.

## Verification

- RED: each Test Plan selector exits non-zero on the pre-change tree; logs under `docs/ai/tdd/intake-identity-refusal-names-field/red/`.
- GREEN: each selector exits 0 (`bash tests/skills/test-aai-intake-doc-pr.sh test_8401` and `test_8402`), logs under `docs/ai/tdd/intake-identity-refusal-names-field/green/`.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh` exits 0 (the whole suite, existing cases unchanged).
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-intake-doc-pr --skill aai-attribution` exits 0.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, and no command of the ride reached real GitHub except the ride's own PR.

## Evidence contract

Per artifact: ref_id `intake-identity-refusal-names-field`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/intake-identity-refusal-names-field/` (RED and GREEN logs) and the mutation records, and the commit SHA once committed. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block. Code review: one dual-verdict review over the inline review scope.

### Evidence by strategy

| Strategy     | Evidence this spec may demand                                   |
|--------------|-----------------------------------------------------------------|
| tdd / hybrid | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the full verification matrix — unchanged |
| loop         | per-TEST-xxx green runs; RED-proof observed, storage optional    |
| direct       | targeted regression tests green (exit codes) plus the scoped diff — NO stored RED artifact, NO matrix beyond the declared versions |
| untested     | the recorded strategy rationale plus the scoped diff — no test suites demanded for the scope itself |

## Amendments

- 2026-12-17 (post-freeze, `--signoff none`): Spec-AC-03..06, TEST-8403..8406 and decisions D3..D5 removed; D6 renumbered D3; no CHANGELOG heading. Reason: the coordinator dropped the scope extension because PR #736 (`2b4a1a37`) delivered it on main; the branch merged origin/main and keeps only the original ISSUE-0162 scope. Recorded in docs/ai/decisions.jsonl via spec-amend.
