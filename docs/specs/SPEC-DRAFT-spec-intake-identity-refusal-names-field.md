---
id: spec-intake-identity-refusal-names-field
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: bc444771a86529232e7bf5446df7c16b8c3f5b0b2eb4694dccfa9ee98198fa15
ceremony_level: 2
user_visible: false
product_doc: skip — internal intake helper behaviour (refusal text, no stranded marker for a malformed header, an idempotent re-run); the intake records user_visible false
links:
  requirement: intake-identity-refusal-names-field
  intake: docs/issues/ISSUE-0162-intake-identity-refusal-names-field.md
  rfc: null
  pr: []
  commits: []
---

# Intake submit names the failing frontmatter field, leaves no marker for a malformed header, and recognizes an intake already on main

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0162-intake-identity-refusal-names-field.md` (id `intake-identity-refusal-names-field`), including the scope extension confirmed 2026-12-17 (Codex review finding on PR #734).
- Prior specs: `docs/specs/SPEC-0344-spec-intake-documentation-pr.md` (helper, receipts), `docs/specs/SPEC-0377-spec-intake-lands-on-main.md` (pending marker), `docs/specs/SPEC-0386-spec-intake-push-to-main.md` (push to main, `INTAKE PUSHED`, the aai-live `pushed` state). Their contracts stay; this spec changes only what is named below.
- Code: `.aai/scripts/lib/intake-doc.mjs` (`documentIdentity`, lines 59-67), `.aai/scripts/intake-doc-submit.mjs` (`main`, the `pendingId` catch, the no-branch path before `build`, the `--recover` branch), `.aai/scripts/lib/live-project-submit.mjs` (`helperOutcome`).
- Marker readers (unchanged, crossed by tests): `.aai/scripts/intake-stranded.mjs`, `.aai/scripts/lib/stranded-intakes.mjs`, aai-live (`readProjectSubmissions`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only; Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about the identity refusal text, the header-refusal marker or a re-run of an intake already on main. Adjacent open items stay open: `fu-intake-push-timeout-duplicate` (a push that lands after the in-run landed check sends that same run to the PR fallback; a different run phase from the re-run handled here) and `fu-live-recover-pr-state` (`--recover` does not say whether a recovered PR is open or merged).

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-17

### Will do
- Split the combined identity refusal into per-field messages with the expected value.
- No pending marker for a refusal of the draft's own header before allocation.
- Tests.
- Scope extension, confirmed by the orchestrator under the owner's standing grant 2026-12-13, on 2026-12-17: After a direct push to main has landed but the caller lost the result (crash, aai-live stopped), re-running intake-doc-submit for the same draft currently exits 3 with "isolated checkout has unexpected changes: docs/issues/<numbered copy>" and aai-live shows an error (Codex review finding on PR #734, intake-doc-submit.mjs ~line 490). Fix: before allocating again, recognize an intake already on fetched main that matches this draft (same id/type and identical body apart from the allocated number) and report it as success (exit 0, "already on main" with the path), clearing any pending marker; never allocate a second number, never push again. Also make the aai-live submission row recover from this (reuse the existing --recover path if possible). Tests against local bare-origin fixtures (bare origin with symbolic-ref HEAD; fixtures set user.email/name); never real GitHub.

### Won't do
- Relaxing any check (a draft without `number: null` is still refused).
- Changing the allocator, the submit flow or exit codes (the scope extension changes only the re-run of an intake already on main).
- Extension: relax checks, change exit codes for other cases, change the allocator.

### Behaviour changes
- Clearer refusal text; no stranded-intake report for a malformed draft header.
- Re-running intake-doc-submit (or aai-live recovery) for a draft already on main now exits 0 with "already on main" and the path, clearing the pending marker, instead of exit 3 "isolated checkout has unexpected changes".

## Implementation strategy

- Strategy: tdd
- Rationale: every behaviour is a deterministic outcome of the helper against a local bare origin (exit code, one stdout or stderr line, the marker file, the origin's refs). Each case is written first and observed failing on the pre-change tree (generic message; a marker written; exit 3 `isolated checkout has unexpected changes`; exit 3 `No PR creation attempt was recorded.`; an aai-live row in `error`), and each Test Plan row carries a mutation that must turn it red. Tests reuse the suite's stubbed `gh` and git transport; none reaches GitHub.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/intake-refusal-fields` on branch `fix/intake-identity-refusal-names-field`; no protected L3 path is touched.
- User decision: worktree (recorded by the orchestrator before Planning)
- Base ref: origin/main
- Worktree branch/path: `fix/intake-identity-refusal-names-field` at `/Users/ales/Projects/aai-worktrees/intake-refusal-fields`
- Inline review scope: `.aai/scripts/lib/intake-doc.mjs`, `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/lib/live-project-submit.mjs`, `tests/skills/lib/intake-doc-pr.test.mjs`, `tests/skills/test-aai-intake-doc-pr.sh`, `CHANGELOG.md`, the intake and this spec, against origin/main.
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

D3 (an intake already on main). In a submission (not `--recover`, not `--await-merge`, not `--local`), after the fetch of `main`, when no remote `codex/intake/<id>` branch exists and no prepared or attempted receipt exists (the path that calls `build` today), the helper first looks at the fetched `refs/remotes/origin/main` for numbered intakes in the draft's directory whose path identity (`intakePath`) has the draft's id AND type. A candidate matches when `normalize(<its blob on origin main>) === normalize(<draft content with the draft basename replaced by the candidate basename>)`, the same comparison the prepared-receipt and remote-branch paths already use (CRLF and the `number:` line normalized, self-links rewritten).
- A match: remove the pending marker, print exactly `INTAKE ALREADY on main <numbered path>` (for example `INTAKE ALREADY on main docs/issues/CHANGE-0001-example.md`) and exit 0. No allocator run (no new `refs/aai/docnums/*` reservation), no push of any ref, no `gh` call after the identity checks.
- One or more candidates, none matching: refuse with exit 3 and `INTAKE SUBMIT REFUSE intake <id> is already on main at <candidate paths joined by ', '> with different content; nothing was submitted`, before any allocation or push. As a refusal after the header check it keeps today's marker behaviour (D2).
- No candidate: today's path, unchanged. A same-id intake of another type is not a candidate.
The following exact lines are a contract (indentation free):
- `const onMain = landedIntake(cwd, base, rel, content, identity);`
- the matching line of `landedIntake` ends with `=== normalize(expected)) return candidate;`

D4 (`--recover` recognizes it too). In `--recover`, when no PR creation attempt was recorded (the case that refuses today with `No PR creation attempt was recorded.`), the helper fetches `main` and, when the draft at `--path` is a regular file that is not a symlink, applies the D3 lookup with that draft's content: a match removes the marker, prints `INTAKE ALREADY on main <numbered path>` and exits 0; candidates with different content refuse with the D3 message (exit 3); no candidate, or no readable draft, keeps the existing refusal `No PR creation attempt was recorded.` (exit 3). A recorded attempt keeps today's `recoverPR` path unchanged. `--recover` still never writes a marker.
The following exact line prefix is a contract (indentation free):
- `const landedPath = recoverLanded(`

D5 (aai-live). `helperOutcome` maps a run without error whose stdout holds the line `INTAKE ALREADY on main <path>` to `{ state: 'pushed', url: null, error: null }`, so a fresh submission is not followed by a `--recover` run and a recovery run (`finish` with `recover`) stores `pushed`; the panel's existing `pushed` label applies. The line `INTAKE ALREADY on main` without a path is not success.
The following exact lines are a contract (indentation free):
- `const already = /^INTAKE ALREADY on main \S+$/m.test(stdout);`
- `if (!error && already) return { state: 'pushed', url: null, error: null };`

D6 (companions). The cases live in `tests/skills/lib/intake-doc-pr.test.mjs`, registered as selectors `test_8401` to `test_8406` in `tests/skills/test-aai-intake-doc-pr.sh` (header comment, selector functions, `main`, and the `--test-skip-pattern` of the remaining-cases run extended to `840[1-6]`). One CHANGELOG heading `## [unreleased] — fix: intake submit names the failing frontmatter field and recognizes an intake already on main`. No prompt-corpus bytes and no new `.aai/**` file, so neither companion obligation applies. Product doc: skipped (frontmatter), see Residual risks.

Non-goals: the allocator; exit codes of any other case; the attempted-receipt refusal `PR create previously attempted and branch is absent` (a merged PR fallback whose branch was deleted) and the second build after a non-fast-forward (`rebuild`), both of which can also meet an intake already on main; `finish` in `live-project-submit.mjs` (an initial run that ends in error keeps its error even when a later recover run reports `pushed`; a new submit click re-runs and reports `pushed`).

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Intake AC-001, Will do 1 | Spec-AC-01 | `bash tests/skills/test-aai-intake-doc-pr.sh test_8401` | Exit 0; each single-failure draft gives its exact refusal line and exit 3; the numbered-number guard case gives its exact line and exit 3. RED: the generic message. |
| Intake AC-002, Will do 2 | Spec-AC-02 | `bash tests/skills/test-aai-intake-doc-pr.sh test_8402` | Exit 0; no marker and no `INTAKE PENDING` after a header refusal, an existing marker byte-identical, intake-stranded lists nothing. RED: a marker is written. |
| Intake AC-003 | Spec-AC-01 and Verification | `bash tests/skills/test-aai-intake-doc-pr.sh` (whole suite) | Exit 0 with TEST-008, TEST-7333, TEST-7335, TEST-6420 and TEST-8301..8310 unchanged; message changes pinned by TEST-8401. |
| Intake AC-004, Will do 4 (extension) | Spec-AC-03 | `bash tests/skills/test-aai-intake-doc-pr.sh test_8403` | Exit 0; the re-run prints `INTAKE ALREADY on main <path>`, exit 0, no marker, origin refs unchanged, no push, no PR call. RED: exit 3 unexpected changes. |
| Intake AC-004, Will do 4 (extension) | Spec-AC-04 | `bash tests/skills/test-aai-intake-doc-pr.sh test_8404` | Exit 0; a different body on main is refused (exit 3, the D3 message), origin refs unchanged; another type is never reported as already on main. |
| Intake AC-004, Will do 4 (extension) | Spec-AC-05 | `bash tests/skills/test-aai-intake-doc-pr.sh test_8405` | Exit 0; `--recover` after a landed push prints the line and exits 0; without a draft the old refusal stays. RED: exit 3 `No PR creation attempt was recorded.` |
| Intake AC-004, Will do 4 (extension) | Spec-AC-06 | `bash tests/skills/test-aai-intake-doc-pr.sh test_8406` | Exit 0; `helperOutcome` gives `pushed`; a real aai-live server recovers a stale running row to `pushed`. RED: the row ends in `error`. |

Will do 3 (Tests) maps to every row above.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a saved draft fails exactly one identity check (no frontmatter, id, type, status, draft number missing, draft number not null, number_reserved false) THEN `intake-doc-submit.mjs --path <draft>` SHALL exit 3 with the one stderr line `INTAKE SUBMIT REFUSE <D1 message>` for that check, before any fetch, push or `gh` call; WHEN two checks fail THEN the line SHALL hold both messages in D1 order joined by `; `; WHEN a numbered intake declares another number THEN `intake-doc-guard.mjs` SHALL exit 3 with `INTAKE GUARD REFUSE intake must declare number: 1 matching its file name (found number: 2)`. | planned | — | — | D1 |
| Spec-AC-02 | WHEN the saved draft's header check refuses (submission or `--local`) THEN the helper SHALL exit 3, print no `INTAKE PENDING` line, write no marker file, leave an already present marker byte-identical, and `intake-stranded.mjs --json` SHALL list no pending marker for that id; a refusal after the header check SHALL still write the marker. | planned | — | — | D2 |
| Spec-AC-03 | WHEN a draft whose intake already landed on the origin main by a direct push is submitted again (also with CRLF line endings and a self-link in the body) THEN the helper SHALL print `INTAKE ALREADY on main docs/issues/CHANGE-0001-example.md`, exit 0, remove the pending marker, leave every origin ref (main, `refs/aai/docnums/*`, `codex/intake/*`) unchanged, run no git push and make no `gh pr` call. | planned | — | — | D3 |
| Spec-AC-04 | WHEN the origin main holds an intake with the draft's id and type but a different body THEN the submission SHALL exit 3 with `INTAKE SUBMIT REFUSE intake example is already on main at docs/issues/CHANGE-0001-example.md with different content; nothing was submitted`, leave every origin ref unchanged and run no git push; WHEN the origin main holds the same id with another type THEN no `INTAKE ALREADY` line SHALL be printed. | planned | — | — | D3 |
| Spec-AC-05 | WHEN `--recover --path <draft>` runs with no recorded PR creation attempt after the draft's intake landed on the origin main THEN it SHALL print `INTAKE ALREADY on main docs/issues/CHANGE-0001-example.md`, exit 0, remove the marker, push nothing and make no `gh pr` call; WHEN the draft file is absent THEN it SHALL exit 3 with `INTAKE SUBMIT REFUSE No PR creation attempt was recorded.` and write no marker; WHEN the draft body differs THEN it SHALL exit 3 with the D3 different-content message. | planned | — | — | D4 |
| Spec-AC-06 | `helperOutcome` SHALL map a run without error whose stdout holds `INTAKE ALREADY on main <path>` to state `pushed` with no URL and no error, and SHALL NOT map the line without a path to success; WHEN aai-live starts and finds a `running` submission row for the intake whose owner process is dead after the intake landed on the origin main THEN the row SHALL become `pushed` with no error, and the recovery run SHALL push nothing and make no `gh pr` call. | planned | — | — | D5 |

## Implementation plan

- `lib/intake-doc.mjs` `documentIdentity`: keep `shape`, `fm` and the duplicate-key loop; throw the no-frontmatter message when `fm` is null; build `problems` with one `if (<unchanged condition>) problems.push(...)` per D1 item 2 to 7; throw `problems.join('; ')` when non-empty. The `found` renderer is a local arrow function.
- `intake-doc-submit.mjs`: wrap the draft's `documentIdentity(content, rel, true)` in `try { ... } catch (error) { pendingId = null; throw error; }`. Add `landedIntake(cwd, rev, rel, content, identity)` beside `normalize` (lists `git ls-tree --name-only <rev> -- <draft dir>/`, filters by `intakePath` id and type, compares, returns the matching path or null, throws the D3 refusal when candidates exist and none matches). Call it at the start of the `else` branch that calls `build` today. In the `--recover` branch, before `recoverPR`, `const landedPath = recoverLanded(...)`: returns null when the attempted receipt exists or the draft is not a regular non-symlink file; otherwise fetches `main` and returns `landedIntake(...)` for `refs/remotes/origin/main`. On a path: `clearPending`, the line, return.
- `lib/live-project-submit.mjs` `helperOutcome`: the two D5 lines after the `pushed` lines.
- Tests and suite registration per D6; CHANGELOG heading.
- Edge cases: CRLF draft and a self-link (normalize and basename replacement); a marker left by an earlier lost run; a draft removed after the push (recover keeps the old refusal); a same-id intake of another type on main (not a candidate); two failing header checks (joined, in order).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-8401 | Spec-AC-01 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8401`: the suite fixture with the stubbed host, one draft variant per D1 check (no frontmatter, `id: other`, `type: issue`, `status: accepted`, the `number: null` line removed, `number: 5`, an added `number_reserved: false`) and one with status and number both wrong. Each exits 3 with its exact `INTAKE SUBMIT REFUSE` line, and the git and host logs hold no fetch, push, ls-remote or `gh` call. A numbered commit of `CHANGE-0001-example.md` declaring `number: 2` run through `intake-doc-guard.mjs` exits 3 with its exact `INTAKE GUARD REFUSE` line. RED pre-change: every case prints the generic message. | target .aai/scripts/lib/intake-doc.mjs; `sed:s/if \(fm\.status !== 'draft'\) problems\.push\(/if (false) problems.push(/` drops the status check and the status case must fail | green |
| TEST-8402 | Spec-AC-02 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8402`: (a) a draft without the `number: null` line, no marker present: exit 3, no `INTAKE PENDING` line, no marker file, and `intake-stranded.mjs --json` names no pending marker for `example`; (b) a pre-seeded marker with fixed bytes: after the header refusal its bytes are identical; (c) `--local` with the same draft: exit 3, no marker; (d) the same fixture with a valid draft and `AUTH_FAIL`: exit 3 and a marker (a later refusal keeps it). RED pre-change: (a) writes a marker. | target .aai/scripts/intake-doc-submit.mjs; `sed:s/catch \(error\) \{ pendingId = null; throw error; \}/catch (error) { throw error; }/` writes the marker again and arm (a) must fail | green |
| TEST-8403 | Spec-AC-03 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8403`: `pushFixture`; the first run prints `INTAKE PUSHED main <sha> docs/issues/CHANGE-0001-example.md`; a marker is seeded; the origin's `for-each-ref` output and the git log length are recorded; the re-run exits 0 with exactly one `INTAKE ALREADY on main docs/issues/CHANGE-0001-example.md` line, no `INTAKE PUSHED` line, no marker, an identical origin `for-each-ref` output, no `push` argv in the re-run's git log entries and no `pr` call. A second fixture repeats it with a CRLF draft whose body names `CHANGE-DRAFT-example.md`. RED pre-change: the re-run exits 3 with `isolated checkout has unexpected changes`. | target .aai/scripts/intake-doc-submit.mjs; `sed:s/const onMain = landedIntake\(cwd, base, rel, content, identity\);/const onMain = null;/` allocates again and the case must fail | green |
| TEST-8404 | Spec-AC-04 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8404`: (a) `pushFixture`; first run pushed; the draft gains one body line; the re-run exits 3 with the exact D3 different-content line, the origin `for-each-ref` output is identical, no `push` argv in the re-run's git log entries, no `pr` call; (b) a fixture whose origin main already holds `docs/issues/ISSUE-0001-example.md` (id `example`, type `issue`): the submission of `CHANGE-DRAFT-example` prints no `INTAKE ALREADY` line. RED pre-change: (a) prints `isolated checkout has unexpected changes`. | target .aai/scripts/intake-doc-submit.mjs; `sed:s/=== normalize\(expected\)\) return candidate;/!== undefined) return candidate;/` accepts any body and arm (a) must fail | green |
| TEST-8405 | Spec-AC-05 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8405`: `pushFixture`; first run pushed; a marker is seeded; `--recover --path <draft>` exits 0 with exactly `INTAKE ALREADY on main docs/issues/CHANGE-0001-example.md`, no marker, identical origin refs, no `push` argv and no `pr` call in its log entries; with the draft moved away it exits 3 with `INTAKE SUBMIT REFUSE No PR creation attempt was recorded.` and writes no marker; with an edited draft it exits 3 with the D3 different-content line. TEST-6420 keeps the recorded-attempt path. RED pre-change: the first arm exits 3 with `No PR creation attempt was recorded.` | target .aai/scripts/intake-doc-submit.mjs; `sed:s/const landedPath = recoverLanded\(/const landedPath = null && recoverLanded(/` never recognizes main and the first arm must fail | green |
| TEST-8406 | Spec-AC-06 | integration | tests/skills/test-aai-intake-doc-pr.sh | `test_8406`: (a) `helperOutcome(null, <the TEST-8403 re-run stdout>, <its stderr>)` deep-equals `{ state: 'pushed', url: null, error: null }`, and `helperOutcome(null, 'INTAKE ALREADY on main' + LF, '')` has state `error`; (b) `pushFixture` with `.aai/scripts` copied into the fixture checkout (as TEST-6420); first run pushed; the submissions table in `docs/ai/live/project-submissions/decisions.sqlite` is seeded with the row `example`, the draft path, the pid of an exited process as owner and state `running`; the existing `live()` helper starts aai-live; within the helper's 15 s poll the task's submission state is `pushed` with null error, and the git and host logs gained no push and no `pr` call. RED pre-change: the row ends in `error` with `No PR creation attempt was recorded.` | target .aai/scripts/lib/live-project-submit.mjs; `sed:s/if \(!error && already\) return/if (false) return/` reports the recognized intake as an error and arm (a) must fail | green |

Seams crossed: the draft header to the marker that `intake-stranded.mjs` reads (TEST-8402 runs the real reader); the helper to a real bare origin (real push, then a real fetch of the moved `main`; origin refs compared, TEST-8403..8405); the helper to the allocator's reservation refs (an unchanged `refs/aai/docnums/*` proves no second allocation, TEST-8403, TEST-8404); the helper's stdout to aai-live (`helperOutcome` on real output, and a real aai-live server driving `--recover` into the submissions database, TEST-8406); the identity check to the guard CLI used by the directed merge and the REF-GUARD exception (TEST-8401 numbered arm).

Residual risks and why the cases suffice:
- One fixture per D1 condition is the representative of its class; the condition expressions are kept byte-identical, so the mutation on the status check plus the existing TEST-008 (guard refuses `status: done`) cover the "no check relaxed" claim; a relaxed id or type check would also change the exact line of its own case.
- The attempted-receipt refusal and the `rebuild` path after a non-fast-forward can also meet an intake already on main and are not changed (Won't do: other exit codes); a merged PR fallback whose branch was deleted still refuses a re-run. Suggested follow-up, not filed.
- `finish` in aai-live keeps an initial run's error when only the following recover run reports `pushed`; this arises only when the initial run itself fails after its push landed (for example killed by Live's timeout). A new submit click re-runs and reports `pushed`.
- The product doc `docs/product/intake-documentation-pr.md` lists the helper's output lines and will not name `INTAKE ALREADY on main` (product_doc skipped because the intake records user_visible false). Suggested follow-up, not filed.
- The D3 lookup reads only the draft's own directory on origin main; an intake of the same id moved to another directory is not recognized and takes today's path.

## Verification

- RED: each Test Plan selector exits non-zero on the pre-change tree; logs under `docs/ai/tdd/intake-identity-refusal-names-field/red/`.
- GREEN: each selector exits 0 (`bash tests/skills/test-aai-intake-doc-pr.sh test_840N`), logs under `docs/ai/tdd/intake-identity-refusal-names-field/green/`.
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
