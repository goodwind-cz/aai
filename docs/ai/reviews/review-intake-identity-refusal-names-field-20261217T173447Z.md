# Code Review — intake-identity-refusal-names-field

```yaml
review:
  scope: "git diff origin/main...HEAD (HEAD 61049015) -- .aai/scripts/lib/intake-doc.mjs .aai/scripts/intake-doc-submit.mjs tests/skills/lib/intake-doc-pr.test.mjs tests/skills/test-aai-intake-doc-pr.sh docs/issues/ISSUE-0162-intake-identity-refusal-names-field.md docs/specs/SPEC-0388-spec-intake-identity-refusal-names-field.md"
  spec: docs/specs/SPEC-0388-spec-intake-identity-refusal-names-field.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/lib/intake-doc.mjs:64-74; TEST-8401 (tests/skills/lib/intake-doc-pr.test.mjs:1517-1543) green, re-run by reviewer rc 0" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/intake-doc-submit.mjs:385-387; TEST-8402 (tests/skills/lib/intake-doc-pr.test.mjs:1545-1570) green, re-run by reviewer rc 0; reviewer probe over all three throw sites" }
      - { ac: confirmed-scope, call: compliant,
          citation: "every changed path maps to a Will do item (table below); no unannounced extra" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/lib/intake-doc-pr.test.mjs, line: 1545,
          issue: "TEST-8402's name claims 'a refused draft header leaves no pending marker' (any header refusal) but every arm uses one header defect (the number: null line removed); the duplicate-key and no-frontmatter throw sites are not asserted for the marker",
          failure_scenario: "a later edit moves the duplicate-key loop or the no-frontmatter throw out of documentIdentity (or ahead of the try) so that refusal writes a marker again; TEST-8402 stays green because its only header defect still goes through the wrapped problems throw" }
  cannot_verify:
    - { claim: "The PR body will carry a 'no-notes:' line (user_visible false, no CHANGELOG heading per D3)",
        closes_with: "the PR body at PR creation, checked by the release-notes gate" }
    - { claim: "Downstream renderings of the refusal text (aai-live project submit row via helperOutcome) display the now value-bearing message safely and within the 1000-char cap",
        closes_with: "an aai-live UI check with a draft whose frontmatter value carries HTML/control characters" }
    - { claim: "The post-freeze narrowing amendment is acceptable to the owner (owner_signoff false)",
        closes_with: "owner sign-off closing fu-amend-intake-identity-refusal-b6e54c" }
  overall: pass
```

security_relevant: true

(Carried forward: an earlier report of this ref says true. `documentIdentity` is the identity guard behind `intake-doc-guard.mjs` and the REF-GUARD intake exception.)

## Scope and spec

- Checkout `/Users/ales/Projects/aai-worktrees/intake-refusal-fields`, branch `fix/intake-identity-refusal-names-field`, HEAD `61049015`, base `origin/main` (three-dot diff).
- Spec: `docs/specs/SPEC-0388-spec-intake-identity-refusal-names-field.md` (frozen, ceremony 2, tdd, amended post-freeze to drop the PR #736 extension). Intake: `docs/issues/ISSUE-0162-intake-identity-refusal-names-field.md`.
- Out of review scope (not judged): `docs/INDEX.md` (generated), append-only ledgers `docs/ai/EVENTS.jsonl`, `docs/ai/tests/test-runs.jsonl`, `docs/ai/decisions.jsonl` (two appended lines: the amendment record and its follow-up), and the uncommitted ledger appends in the checkout.
- Anti-gaming: the dispatch did not characterize expected findings or pre-rate severity. It listed project rules to check; that adds scope, it does not exclude any. Full scope reviewed.

## AC table walk (spec_compliance)

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | `lib/intake-doc.mjs:64-74`: early no-frontmatter throw with the D1 item-1 text (`number: null` for a draft, the number for a numbered path); then one `problems.push` per D1 items 2-7 in D1 order, joined by `; `. The predicates are the old ones split: `fm.id !== shape.id`, `fm.type !== shape.type`, `fm.status !== 'draft'`, `draft ? fm.number !== null : Number(fm.number) !== shape.number` (now two guarded lines with identical predicates), `String(fm.number_reserved) === 'false'`. The duplicate-key loop is unchanged and still runs before the no-frontmatter check, as before. The contract line prefixes `if (fm.status !== 'draft') problems.push(` and `if (String(fm.number_reserved) === 'false') problems.push(` are present. `found()` renders `<key>: <value>` (null renders `null`) or `no <key> line` via `Object.hasOwn` (probed: `function` on Node v22.23.1; TECHNOLOGY.md baseline Node 22). TEST-8401 covers all seven single-failure drafts, the two-failure join, the absence of fetch/push/ls-remote and `gh` calls, and the numbered `intake-doc-guard.mjs` arm with its exact line. |
| Spec-AC-02 | compliant | `intake-doc-submit.mjs:385-387`: only the draft's own `documentIdentity(content, rel, true)` is wrapped in the contract line `catch (error) { pendingId = null; throw error; }`. `pendingId` is still set at line 374 before the `intake.merge` settings refusal (earlier refusals keep their marker) and is untouched for every later throw (docs-audit, platform, auth, push, PR). The top-level catch (line 597-600) prints no `INTAKE PENDING` and writes nothing when `pendingId` is null, so an existing marker stays byte-identical. TEST-8402 arms a-d (no marker, existing marker untouched, `--local`, later AUTH_FAIL refusal keeps the marker, real `intake-stranded.mjs --json` reader). |
| confirmed-scope | compliant | `lib/intake-doc.mjs` -> Will do 1; `intake-doc-submit.mjs` -> Will do 2; the test file and suite registration -> Will do 3; the spec -> the spec of Will do 1-3; the ISSUE-0162 edit -> Will do 4 (the record that the extension was delivered by PR #736); `docs/INDEX.md` generated; ledgers append-only. Behaviour changes line ("Clearer refusal text; no stranded-intake report for a malformed draft header") matches the diff. |

Test evidence checked: TEST-8401 and TEST-8402 exist, are registered (`test_8401`, `test_8402` in `tests/skills/test-aai-intake-doc-pr.sh`, wired into `main`, and excluded from the remaining-cases run by `840[12]` in `--test-skip-pattern`). Reviewer re-runs: `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh test_8401` rc 0 and `... test_8402` rc 0. `spec-lint.mjs --path <spec>` rc 0, no findings. `mutation-gate.mjs --spec <spec>` rc 0, GATE PASS 2 rows, degraded 0. RED logs present under `docs/ai/tdd/intake-identity-refusal-names-field/red/`.

Deviations from the frozen spec, listed even though reasonable:
- The spec was narrowed after freeze (Spec-AC-03..06, TEST-8403..8406, D3..D5 removed; D6 renumbered D3) with `owner_signoff: false`, disclosed in `## Amendments` and tracked by `fu-amend-intake-identity-refusal-b6e54c`. The removed behaviour is on main via PR #736; the remaining ACs are untouched.
- The Acceptance Criteria Status rows still read `planned`; the flip is deferred to the close ceremony (the validator recorded the step 8a deferral). Not a code deviation.

Project rules checked:
- No relaxed identity check: predicates byte-equivalent in logic (read line by line); the validator's 12004-case matrix and 3006-evaluation corpus sweep agree, and the status mutation reddens TEST-8401.
- Exit codes unchanged: every refusal still exits 3 through the same top-level catch; no other exit touched.
- No pipes in AC table cells: none (spec-lint clean; the mutation column uses `\(`/`\{`, no `|`).
- Tests use local bare-origin fixtures only: the cases reuse `fixture()`/`host()` (stubbed `gh`, git wrapper rewriting the origin to the local bare repo).
- Bash under `set -euo pipefail`: the suite change adds two one-line selector functions and two calls in `main`; no new pipeline, no bare `$?`.
- product_doc skip: justified in frontmatter (internal helper behaviour, user_visible false).
- Release notes: user_visible false and no CHANGELOG change in the diff; the PR-body `no-notes:` line cannot be checked before the PR exists (cannot_verify).

## Findings (code_quality)

No BLOCKING finding.

NON-BLOCKING-1 — `tests/skills/lib/intake-doc-pr.test.mjs:1545` (TEST-8402 name vs. arms). The name reads as a claim over every header refusal, but all four arms use one header defect (missing `number: null`). The duplicate-key throw and the no-frontmatter throw also flow through the wrapped call, yet no suite case asserts their marker behaviour. Failure scenario: a refactor moves the duplicate-key loop or the no-frontmatter throw ahead of the `try` (or out of `documentIdentity`); that refusal writes a marker again and TEST-8402 stays green.
Reviewer probe (scratch copy, `git archive HEAD` with one added case, `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/review/tree/tests/skills/lib/intake-doc-pr.test.mjs`, `REVIEW-PROBE`): no frontmatter, duplicate `status:`, and a wrong `id`, each with and without `--local`, all exit 3 with no `INTAKE PENDING` and no marker (node --test pass 1/1). The behaviour holds today; only the assurance is narrower than the name. The validator's PROBE-1 observed the duplicate-key arm too.
Recommended disposition: remediate-in-tree (add the no-frontmatter and duplicate-key drafts to arm (a), a few lines) — or, if the orchestrator prefers not to reopen the round, (d) `accepted residual: P3 assurance-strength; all three header throw sites run inside the one wrapped call, and a reviewer probe over the three of them (with and without --local) observed no marker; no observed bite and no false record.`

INFO (no failure mode, never gates):
- An empty frontmatter block (`---` then `---`) is reported as "intake has no frontmatter block" because `parseFrontmatter` returns null for it; an empty value renders as `found number: ` with nothing after it. Decisions are unchanged.
- The refusal text now echoes frontmatter values. On the guard path (`intake-doc-guard.mjs`, directed merge of a PR), those values come from the commit under review, so a control-character sequence in a contributor's `id:` would reach the operator's terminal verbatim. The exit code stays 3 and the merge is still refused; no decision is affected. No codebase convention sanitizes these messages today.
- The ISSUE-0162 Will do list now carries an item that this ride explicitly does not do (delivered by PR #736); a note under Confirmed Scope would read more clearly (the validator raised the same point).

## cannot_verify

1. The PR body's `no-notes:` line — closes with the PR body at creation and the release-notes gate.
2. The aai-live rendering of the now value-bearing refusal text (`lib/live-project-submit.mjs` `helperOutcome` caps at 1000 chars; I did not trace the UI render to an escape) — closes with a UI check using a draft whose value carries HTML or control characters.
3. Owner acceptance of the unsigned post-freeze narrowing — closes with the owner sign-off on `fu-amend-intake-identity-refusal-b6e54c`.

## Warning dispositions (H6)

- NON-BLOCKING-1: recommended remediate-in-tree; acceptable alternative (d) accepted residual (P3 assurance-strength, behaviour proven by the reviewer probe, no bite, no false record). The orchestrator records the chosen one in `code_review.notes`.

## Next steps

- Orchestrator: choose the NON-BLOCKING-1 disposition, then proceed to the PR with a `no-notes:` line in the body; the close ceremony flips Spec-AC-01/02.
