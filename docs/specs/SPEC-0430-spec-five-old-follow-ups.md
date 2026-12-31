---
id: spec-five-old-follow-ups
type: spec
number: 430
status: done
frozen_sha256: eb6f31355625ccbe34334c2a8d18e4fcb48b04a9bb8bc2cc8bdd9bc2df8702f5
mutation_gate: v1
ceremony_level: 2
user_visible: true
product_doc: docs/product/telemetry.md
links:
  requirement: five-old-follow-ups
  rfc: null
  pr:
    - 840
  commits: []
---

# Five small defects from the follow-up registry

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `five-old-follow-ups` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md`.
- Changes one clause each of `spec-false-open-metrics-and-supersession` (D2), `spec-done-work-item-stays-in-current-focus` (the item-absent arm of rule 4b), `spec-autonomy-setting-auto-picks-recommended` (D4) and `spec-tests-audit-with-remediation` (D3). Each gets an amendment section and an unsigned record.
- Registry items closed by this scope: `fu-follow-ups-verify-closures-argv`, `fu-falseopen-rearms-on-disclosure`, `fu-4b-item-absent-with-runs-wedge`, `fu-reask-inside-own-worktree`, `fu-tests-audit-non-shell-units`.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-30

### Will do
- `tests/skills/test-aai-follow-ups.sh` passes large payloads by file or standard input, everywhere in that suite.
- A commit that only talks about a reopened document does not raise the probable-false-open finding again. A document that is really delivered but still open is still found.
- `lane-gate.mjs --sweep-check` and the CI job that runs it print only what is true.
- When nothing can act on a closed focus, the loop names the clear-focus remedy instead of dispatching Metrics Flush again and again.
- `autonomy: high` does not replace a recorded worktree decision with inline.
- Non-shell test files (`.test.mjs`, `.Tests.ps1` and the other kinds without per-function tracing) are always kept as suspect and never proposed for removal.
- Registry bookkeeping: ten named follow-ups are closed with their reason, and the owner's signature is recorded on the three amendments of PR #828.

### Won't do
- GitHub Enterprise support.
- Per-test parsing of Node or Pester files.
- New gates. What the sweep check allows or denies does not change.
- The missing re-confirm step for a ride inside its own worktree; it stays open as a P3 follow-up.
- Any other item of the triage.

### Behaviour changes
- The text of the sweep check and of its CI job.
- The five corrected behaviours listed under Expected Behavior.

## Implementation strategy

- Strategy: tdd
- Rationale: every item is a defect with a reproduction, which gives the first failing test.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: two other rides are in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/five-old-follow-ups`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3`.

## Decisions

### D1: payloads of the follow-ups suite go by standard input

Every JSON payload that a test hands to `node` goes by standard input. No size limit of a command argument applies then, on any system. Paths and short names stay arguments. The checks of TEST-029 and their thresholds do not change.

### D2: a commit that changed only records does not deliver a reopened document

After the latest whole-document reopen (a `doc_lifecycle` event from a terminal to an open status), a commit that names the document counts as delivery only when it changed something besides records. Records are the governed documents (`docs/issues`, `docs/specs`, `docs/requirements`, `docs/rfc`, `docs/releases`), everything under `docs/ai/` except its `.yaml` files, and `docs/INDEX*.md`. A commit without any change is a record too. When git cannot say what a commit changed, it counts as delivery.

Everything else keeps its rule: a document that was never reopened, a commit before the reopen, `ac_evidence`, `work_item_closed`, the flush record and the acceptance table.

Known limit: a delivery after a reopen that writes only a governed document (an RFC whose product is a spec) is no longer found by its commit. The close ceremony writes a `work_item_closed` event for it, which is.

### D3: the sweep check says what it did

Without a `pr_sweep` record the first line reads `SWEEP-CHECK allowed pr=<n> lane=<lane> outcome=no-record`, and a second line says that nothing was looked up and open review threads are not judged. Exit code, the `allowed` token and every denial stay as they are. The CI job prints one of four texts: a consistent record, no record, a refused record, no verdict. It stays report-only.

### D4: rule 4b asks the flush before it dispatches the flush

Only for a closed focus that has recorded runs and no entry in `active_work_items`, the dispatcher runs `metrics-flush.mjs --ref <ref> --dry-run`. When the plan skips the ref, the verdict is `needs_llm` with the reason `closed_focus_item_absent_no_flushable_metrics`, the reason of the flush, and the `clear-focus` command. The runs stay in STATE. When the plan would flush or resume the ref, or gives no answer, the Metrics Flush is dispatched as before. The flush owns the rule; the dispatcher holds no copy of it.

### D5: autonomy keeps a recorded worktree

When `autonomy.mjs decide --stop l3_worktree` would pick `inline` and STATE records `user_decision: worktree` for this ride or for no ride, it does not replace it.
- The decision names this ride, or it names no ride and its `path` is the checkout itself: the decision stays, a missing ride name is added, one line `KEPT l3_worktree for <ref>: ...` is printed, exit 0, nothing is logged, because nothing was picked.
- It names no ride and its `path` is elsewhere or missing: exit 3, nothing is written. It can be a leftover of a finished ride, so the question goes to the owner.

A decision of another ride is replaced as before.

### D6: a non-shell test file is never proposed for removal

The audit traces single tests in shell files only. A finding on any other test file with a traced criterion is `suspect` and says why. `untraced` stays `untraced`. Shell files keep their rule, also those without `test_*` functions.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a payload larger than any system's argument limit reaches the closure checks of the follow-ups suite THEN they SHALL give the right answer; no test of the suite SHALL pass a JSON payload as an argument. | done | TEST-3378 green; docs/ai/tdd/spec-five-old-follow-ups/green-TEST-3378.txt; commit 252a81c9 | — | D1 |
| Spec-AC-02 | WHEN a commit after the reopen of a document names it and changes only records THEN docs-audit SHALL NOT report probable-false-open for it. | done | TEST-3379 green; docs/ai/tdd/spec-five-old-follow-ups/green-TEST-3379.txt; commit 252a81c9 | — | D2 |
| Spec-AC-03 | WHEN a commit after the reopen changes anything else, or the document was never reopened, or other delivery evidence is newer than the reopen, THEN docs-audit SHALL report probable-false-open. | done | TEST-3380 green; docs/ai/tdd/spec-five-old-follow-ups/green-TEST-3380.txt; commit 252a81c9 | — | D2 |
| Spec-AC-04 | WHEN no pr_sweep record exists THEN the sweep check SHALL exit 0, print outcome=no-record and say that nothing was looked up; every other verdict SHALL stay as it is. | done | TEST-3381 green; docs/ai/tdd/spec-five-old-follow-ups/green-TEST-3381.txt; commit 252a81c9 | — | D3 |
| Spec-AC-05 | The CI job SHALL claim a consistent record only when one was found, and SHALL exit 0 in every case. | done | TEST-3382 green; docs/ai/tdd/spec-five-old-follow-ups/green-TEST-3382.txt; commit 252a81c9 | — | D3 |
| Spec-AC-06 | WHEN a closed focus has recorded runs, no work item, and the flush refuses it THEN the dispatcher SHALL name a clear-focus command that succeeds and keeps the runs; WHEN the flush can act THEN it SHALL dispatch Metrics Flush. | done | TEST-3383 green; docs/ai/tdd/spec-five-old-follow-ups/green-TEST-3383.txt; commit 252a81c9 | — | D4 |
| Spec-AC-07 | WHEN autonomy is high and STATE records a worktree decision for this ride or for no ride THEN decide SHALL NOT write inline over it. | done | TEST-3384 green; docs/ai/tdd/spec-five-old-follow-ups/green-TEST-3384.txt; commit 252a81c9 | — | D5 |
| Spec-AC-08 | WHEN a finding is on a non-shell test file THEN its disposition SHALL never be remove-candidate and the propose step SHALL refuse it. | done | TEST-3385 green; docs/ai/tdd/spec-five-old-follow-ups/green-TEST-3385.txt; commit 252a81c9 | — | D6 |
| Spec-AC-09 | The product docs and the user guide SHALL state the new behaviour of D2, D4, D5 and D6; the changelog SHALL hold the entry. | done | TEST-3386 green; docs/ai/tdd/spec-five-old-follow-ups/green-TEST-3386.txt; commit 252a81c9 | — | D2 to D6 |
| Spec-AC-10 | The ledger SHALL hold the closure of each of the ten named old items with its reason, as done only where the triage found it resolved, and the owner signature on exactly the three amendments of PR #828. | done | TEST-3387 green; docs/ai/tdd/spec-five-old-follow-ups/green-TEST-3387.txt; commit 252a81c9 | — | Bookkeeping |

Spec-AC-01 maps to Will do 1, Spec-AC-02 and 03 to 2, Spec-AC-04 and 05 to 3, Spec-AC-06 to 4, Spec-AC-07 to 5, Spec-AC-08 to 6, Spec-AC-09 to the behaviour changes. Spec-AC-10 maps to Will do 7.

## Implementation plan

- `tests/skills/test-aai-follow-ups.sh` (D1, a commit of its own)
- `.aai/scripts/lib/docs-audit-core.mjs` (D2)
- `.aai/scripts/lane-gate.mjs`, `.github/workflows/docs-numbering.yml` (D3)
- `.aai/scripts/orchestration-dispatch.mjs` (D4)
- `.aai/scripts/autonomy.mjs` (D5)
- `.aai/scripts/lib/tests-audit-core.mjs` (D6)
- `docs/product/telemetry.md`, `docs/product/autonomy-setting.md`, `docs/product/tests-audit.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`
- the suites of the Test Plan, `tests/skills/test-aai-merge-cleanup.sh` (the old token), `tests/skills/suite-map.yaml`
- the four amended specs, `docs/ai/decisions.jsonl`

Bookkeeping, by `follow-ups.mjs` and `spec-amend.mjs classify`: close `fu-empty-sweep-unrecordable`, `fu-ceremony-postpush-ac-circular`, `fu-codex-thread-id-unverified`, `fu-sweep-check-not-a-required-check`, `fu-sweep-denial-did-not-stop-merge`, `fu-comment-fail-no-retry-exit0`, `fu-sync-seed-cache-no-ci-gain`, `fu-claims-report-drops-root-annotation`, `fu-backlog-is-not-queryable` and `fu-sweep-queue-child-sigkilled` with the reason of the triage; an item that was not fixed gets the status dropped. File the missing re-confirm step as a P3 item. Record the owner's signature on the amendments of `spec-layer-profiles`, `spec-sync-on-node` and `spec-provider-adapter-surfaces-closing-slice` of 2026-12-30.

## Test Plan

Command: `bash <suite> <function>`, where the function name starts with `test_<number>`. Every test is seen failing on the code before the change, except TEST-3380, which pins what must not move.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-3378 | Spec-AC-01 | integration | tests/skills/test-aai-follow-ups.sh | The floor and miss checks read a payload of 1.5 MB; no JSON payload of the suite is an argument | sed:s/for \(const c of j\.claims\) if/for (const c of j.claims.slice(0, 9)) if/ in tests/skills/test-aai-follow-ups.sh loses the tail of a large payload | green |
| TEST-3379 | Spec-AC-02 | integration | tests/skills/test-aai-docs-audit.sh | Reopened document plus later commits that change only its text and ledgers, or nothing: no finding | sed:s/commits\.delete\(hash\)/void hash/ in .aai/scripts/lib/docs-audit-core.mjs counts the talk again | green |
| TEST-3380 | Spec-AC-03 | integration | tests/skills/test-aai-docs-audit.sh | Reopened, then a commit with code, with a product doc, with code next to records, with a docs/ai yaml file, a later close event, an acceptance table, and never reopened: each is found | sed:s/every\(p => RECORD_PATH_RE\.test\(p\)\)/some(p => RECORD_PATH_RE.test(p))/ in .aai/scripts/lib/docs-audit-core.mjs takes a mixed commit for talk | green |
| TEST-3381 | Spec-AC-04 | integration | tests/skills/test-aai-lightweight-lane.sh | No record: exit 0, no-record, the second line; a record keeps its outcome; a stale one is still denied | sed:s/outcome=no-record/outcome=live/ in .aai/scripts/lane-gate.mjs brings the old claim back | green |
| TEST-3382 | Spec-AC-05 | integration | tests/skills/test-aai-lightweight-lane.sh | The run block of the CI job executed against no record, a good record, a refused record and an unreadable ledger | sed:s/ outcome=no-record/ outcome=live/ in .github/workflows/docs-numbering.yml misses the no-record case | green |
| TEST-3383 | Spec-AC-06 | integration | tests/skills/test-aai-orchestration-dispatch.sh | Item absent with a run and no verdict: the printed command works, the run stays, the next tick is not 4b; with a pass verdict, and with a work item, the flush is dispatched | sed:s/if \(s\.work_item == null && s\.focus_flush_refusal\)/if (false)/ in .aai/scripts/orchestration-dispatch.mjs drops the arm | green |
| TEST-3384 | Spec-AC-07 | integration | tests/skills/test-aai-autonomy.sh | Recorded worktree for this ride, for no ride in this checkout, for no ride elsewhere, for another ride | sed:s/rec\.picked === 'inline' && was\.recorded === 'worktree'/false/ in .aai/scripts/autonomy.mjs overwrites again | green |
| TEST-3385 | Spec-AC-08 | integration | tests/skills/test-aai-test-canon.sh | Node and Pester files with full proof are suspect, a proposal refuses them; a shell file with the same proof is a remove-candidate | sed:s/if \(!f\.file\.endsWith\('\.sh'\)\)/if (false)/ in .aai/scripts/lib/tests-audit-core.mjs drops the rule | green |
| TEST-3386 | Spec-AC-09 | integration | tests/skills/test-aai-docs-audit.sh | Product docs, user guide and changelog text | sed:s/changes only records/changes things/ in docs/USER_GUIDE.md drops the rule | green |
| TEST-3387 | Spec-AC-10 | inspection | tests/skills/test-aai-follow-ups.sh | The ledger records themselves: ten closures with status and reason, three signatures and no fourth for PR #828 | sed:s/"id":"fu-sweep-queue-child-sigkilled","status":"dropped"/"id":"fu-sweep-queue-child-sigkilled","status":"done"/ in docs/ai/decisions.jsonl calls an unfixed item done | green |

Seams: TEST-3383 runs the real flush and the real `state.mjs clear-focus` behind the dispatcher; TEST-3382 runs the text of the workflow file with the real lane-gate; TEST-3384 runs the real `state.mjs`.

Residual risk: the argument limit of Linux is proved by a payload above both limits, not by a run on Linux before CI. The workflow text runs in a local bash, not on a hosted runner, until the pull request.

## Verification

- `bash tests/skills/test-framework.sh --skill aai-follow-ups --skill aai-docs-audit --skill aai-lightweight-lane --skill aai-merge-cleanup --skill aai-merge-policy --skill aai-hooks-overlay --skill aai-orchestration-dispatch --skill aai-autonomy --skill aai-test-canon`
- One full sweep before close.
- PASS: every TEST-xxx green and every Spec-AC in a terminal status.

## Amendment (Spec-AC-10)

Additive, post-freeze (2026-12-31), not signed. Validation found that Will do 7 of the
intake, the bookkeeping the owner chose, had no acceptance criterion. Spec-AC-10 and
TEST-3387 state it. The scope is unchanged.
