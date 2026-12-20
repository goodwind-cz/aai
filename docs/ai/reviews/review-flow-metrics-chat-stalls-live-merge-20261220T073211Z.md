---
ref: flow-metrics-chat-stalls-live-merge
reviewed_head: afda9836b0b95cd28143534aba6c2475352c3e0e
base: origin/main
---

# Code review: flow-metrics-chat-stalls-live-merge (round 1)

```yaml
review:
  scope: "git diff origin/main...HEAD (HEAD afda9836) on .aai/scripts/ride-stall.mjs, .aai/scripts/lib/flow-metrics.mjs, .aai/scripts/state.mjs, .aai/SUBAGENT_PROTOCOL.md, .aai/scripts/lib/live-project-platform.mjs, .aai/system/PROFILES.yaml, tests/skills/test-aai-metrics.sh, tests/skills/live-project-platform.test.mjs, tests/skills/suite-map.yaml; the bookkeeping paths were also read for the confirmed-scope row"
  spec: docs/specs/SPEC-DRAFT-spec-flow-metrics-chat-stalls-live-merge.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/ride-stall.mjs:58-81; TEST-8510 PASS (test-aai-metrics.sh); mutation gate row PASS" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/state.mjs:1815-1831,1917,1936; TEST-8511 PASS; reviewer probes: focus switch gives closed, same-ref set-focus gives resumed" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/flow-metrics.mjs:55-56 (D1 refusals), ride-stall.mjs:60-64; TEST-8512 PASS; probe: second record prints already open" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/lib/live-project-platform.mjs:120-133,220,245; TEST-8513 and TEST-8514 PASS; node --test live-project-platform.test.mjs 8/8" }
      - { ac: Spec-AC-05, call: compliant, citation: "ride-stall.mjs:47-50,69-73; TEST-8515 PASS (unended stall unknown, exit 1 with one NOTE, no gh gives four unknown values)" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps: 5 code surfaces and PROFILES.yaml to Will do 1/2; 3 test files and suite-map to 1/2; spec, decisions.jsonl, EVENTS.jsonl, test-runs.jsonl, roadmap.yaml, INDEX.md, overview-data.json, overview.html to the ride-records row (Will do 3)" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/state.mjs, line: 1819,
          issue: "endOpenStall swallows every read error of EVENTS.jsonl, not just a missing file, and returns without the WARNING line D3 asks for",
          failure_scenario: "EVENTS.jsonl unreadable (mode 000, EISDIR, EACCES) with a stall open: set-phase exits 0, prints no WARNING, the stall stays open and the flush later shows stalled_seconds unknown with no trace of why (reproduced in a scratch ride)" }
      - { rank: NON-BLOCKING, file: .aai/SUBAGENT_PROTOCOL.md, line: 41,
          issue: "the canon line orders report, then record, then resume; D2 says the coordinator records the stall before it reports and resumes",
          failure_scenario: "a coordinator whose report to the owner ends its turn (or is long) records the stall late or not at all, so the stall start moves later or is never written" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/live-project-platform.mjs, line: 250,
          issue: "a merge that GitHub confirms only on a later read (the queued awaitingMerge path) never starts ci-metrics record; the later call takes the idempotent re-read return",
          failure_scenario: "owner clicks merge, gh pr merge returns 0 while the PR still reads OPEN; the next mergeProjectPr/readProjectPr sees MERGED and starts no recorder: no pr_ci record for that Live merge (same as validator F1)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/state.mjs, line: 1936,
          issue: "every MUTATOR ends an open stall, including bookkeeping writes (append-run, amend-run) that are not a resume of the ride",
          failure_scenario: "coordinator runs ride-stall record, then books the child's usage with state.mjs append-run on the same ride STATE: the stall ends within seconds and flow.stalled_seconds is a near-zero number, not unknown (same as validator F4)" }
  cannot_verify:
    - { claim: "an LLM coordinator actually runs ride-stall.mjs record when a ride returns finished with no PR and no question", closes_with: "an EVENTS.jsonl ride_stalled with source coordinator from a real nested-dispatch ride" }
    - { claim: "the recorder completes under the real execute against real gh after a real Live merge, while the Live server stays up", closes_with: "a pr_ci line in the project's METRICS.jsonl after one real AAI Live merge" }
    - { claim: "no duplicate open stall under concurrent writers: appendFlowEvent reads then appends without a lock", closes_with: "a concurrency test with AAI Live and ride-stall.mjs writing the same ledger at once" }
    - { claim: "the recorder's METRICS.jsonl append in the origin checkout does not race a merge-cleanup apply sync started right after the Live merge", closes_with: "a probe running merge-cleanup apply while ci-metrics record appends" }
    - { claim: "full sweep green at HEAD afda9836", closes_with: "the pre-close full sweep the validation report lists as owed" }
  overall: pass
```

security_relevant: false

## Scope and spec

- Scope: `git diff origin/main...HEAD`, HEAD `afda9836`, branch `feat/flow-metrics-chat-stalls-live-merge`, worktree `/Users/ales/Projects/aai-worktrees/flow-metrics-gaps`. STATE `worktree.user_decision: worktree`, base `origin/main`. Working tree: only `docs/ai/EVENTS.jsonl` modified (runtime telemetry, outside the reviewed range).
- Spec: `docs/specs/SPEC-DRAFT-spec-flow-metrics-chat-stalls-live-merge.md` (frozen, D1 to D4), intake `docs/issues/CHANGE-0311-flow-metrics-chat-stalls-live-merge.md`, prior art SPEC-0392.
- Dispatch note: the brief named the paths to review and called the ledger lines bookkeeping, and said not to review the absence of the product doc, USER_GUIDE and CHANGELOG. The path list matches the spec's Inline review scope, and those docs are written after the loop by canon. I still read the bookkeeping diff (decisions.jsonl, roadmap.yaml, INDEX, overview) for the confirmed-scope row. I formed my view before reading the validation report.

## AC table walk

| AC | Call | Evidence |
|----|------|----------|
| Spec-AC-01 | compliant | `ride-stall.mjs` reads `ride-status.mjs --json --root`, uses the D2 predicate (contract line present at :63), and writes through `appendFlowEvent`. TEST-8510 PASS. |
| Spec-AC-02 | compliant | `endOpenStall` runs after `writeState` on both the MUTATORS and reset-block paths. `closed` covers clear-focus and a focus switch, `resumed` covers the focus after. D3 contract line present at :1826. TEST-8511 PASS (3600 s fold). My probes: A->B switch gives one `closed` for A, same-ref set-focus gives `resumed`, a no-op reset-block ends nothing (no STATE write). |
| Spec-AC-03 | compliant | D1 contract line at flow-metrics.mjs:55. End refusal at :56. TEST-8512 four arms PASS. |
| Spec-AC-04 | compliant | `recordMergedPrCi(root, target, pr, run);` at :220 and :245 (contract line). Not awaited. `--repo` is `target.slug` (owner/name), `GH_REPO` is `target.repo`. `headRefName` is in `PR_FIELDS` (platform-adapter.mjs:242). TEST-8513 and TEST-8514 PASS. The re-read path starts nothing (separate node case). |
| Spec-AC-05 | compliant | No STATE file gives one NOTE and exit 1. Unparsable ride-status output gives one NOTE and exit 1. TEST-8515 PASS. |
| confirmed-scope | compliant | Every changed path maps to a Will do item (see YAML). `tests/skills/test-aai-state.sh` is listed in the Surface list but unchanged, which is allowed. |

TEST evidence I re-ran (wrapper, `AAI_ROLE` unset):
- `test-aai-metrics.sh`: exit 0. TEST-8510 to TEST-8515 each PASS.
- `test-aai-state.sh`: exit 0 (91 PASS).
- `node --test tests/skills/live-project-platform.test.mjs`: 8/8.
- `mutation-gate.mjs --spec <spec>`: GATE PASS, 6 rows, degraded=0.
- `spec-amend.mjs list --strict`: exit 0.

Deviations from the frozen spec. These are listed because the prompt asks for every one. None of them breaks an AC row.
1. D2 orders the coordinator rule as "record before it reports and resumes". `SUBAGENT_PROTOCOL.md:41-43` orders it as report, record, resume. See NB-2.
2. D3 says "a failure prints one WARNING line". A non-ENOENT read failure of the ledger in `endOpenStall` is silent. See NB-1. A read-only ledger (an append failure) does warn, per validator P8.
3. TEST-8514 description: "with the real `run`". The suite uses a copy of `execute`, which the module does not export (validator F2). INFO: the copy matches the module's shape except for `maxBuffer` and `operator`, and neither matters for the recorder.
4. The second amendment (measurement class, the Links "NOT CLOSED" relabel) has a ledger record but no `Amendment (...)` paragraph in the spec body (validator F6). `spec-amend list --strict` accepts it.

## Findings

No BLOCKING findings.

- NB-1 `.aai/scripts/state.mjs:1819`. `try { text = fs.readFileSync(eventsPath, 'utf8'); } catch { return; }` treats every read error as "no ledger". Scenario: EVENTS.jsonl at mode 000 with a stall open. I reproduced it in a mktemp ride: `set-phase` exited 0 with no WARNING and the stall stayed open. P3. Recommended disposition: remediate in tree. Return quietly only on `ENOENT` and let other errors reach the existing WARNING catch.
- NB-2 `.aai/SUBAGENT_PROTOCOL.md:41-43`. The record step comes after "reports it", while D2 puts it before the report. Scenario: a coordinator whose report ends its turn never records the stall, or records it late. P3. Recommended disposition: remediate in tree. Move "runs `ride-stall.mjs record ...`" before "reports it". This is a one-clause wording change. Re-run the prompt-corpus checks (TEST-030 class in test-aai-state.sh) after the edit.
- NB-3 `.aai/scripts/lib/live-project-platform.mjs:250` (and the early MERGED return at :195). A queued merge confirmed on a later read starts no recorder. This is spec-consistent: D4 names only the two confirmed-in-call returns and says the re-read starts nothing. But it is a gap against intake AC-003 ("a successful merge from the AAI Live panel appends one pr_ci record") that the spec's residual risks do not list. P3. Recommended disposition: promote to a follow-up (suggested: `fu-live-queued-merge-no-pr-ci`) and name it in the product doc's limits. The fix would start the recorder on the re-read when `awaitingMerge` held the head, and ci-metrics already dedupes ("already recorded", exit 0).
- NB-4 `.aai/scripts/state.mjs:1936` (`endOpenStall` for every MUTATOR). Bookkeeping writes such as `append-run` and `amend-run` end a stall as `resumed`. Scenario: record, then `append-run` of the finished child on the same ride STATE, gives a near-zero `stalled_seconds`. That number is wrong, not `unknown`. D3 requires this behavior ("every successful STATE write by a mutating subcommand"), so it is a measurement-accuracy residual, not a code defect. P3. Recommended disposition: promote to a follow-up (suggested: `fu-stall-end-on-bookkeeping-write`). Exclude `append-run`/`amend-run` from ending a stall, or disclose it in the product doc's residual risks. Same as validator F4.

INFO (no gate):
- The spec's residual risks name `fu-stall-top-level-chat-turn`, but `decisions.jsonl` has 0 lines for it (validator F5). The orchestrator should file it before the PR (nothing-left-behind).
- `stallOpen` breaks ties by ledger order at one-second `nowIso` resolution. I verified it is correct for record, end and record within the same second.
- `appendFlowEvent` reads the ledger before each stall event, and `endOpenStall` reads it twice more once a `ride_stalled` line exists. The spec discloses this, and the validator measured 6 ms.

## cannot_verify

See the YAML block above: whether the coordinator follows the canon; real Live merge plus real gh recorder completion; concurrent-writer races on the unlocked read-then-append; a ci-metrics append racing a merge-cleanup apply sync; the full sweep at HEAD.

## Warning dispositions (H6). The orchestrator records these.

| Finding | Severity | Recommended disposition |
|---------|----------|-------------------------|
| NB-1 | P3 | (a) remediate in tree |
| NB-2 | P3 | (a) remediate in tree |
| NB-3 | P3 | (b) follow-up, suggested `fu-live-queued-merge-no-pr-ci`, plus a product doc limit |
| NB-4 | P3 | (b) follow-up, suggested `fu-stall-end-on-bookkeeping-write`, or disclosure in the product doc |

## Next steps

1. Orchestrator: record the NB dispositions. Remediating NB-1 and NB-2 in tree is small (state.mjs is L3, so the re-pin and re-validation rules apply). File the NB-3 and NB-4 follow-ups and `fu-stall-top-level-chat-turn`.
2. Run the owed pre-close full sweep (`AAI_TEST_TIMEOUT=3600`, sweep slot) at the final HEAD.
3. Write the product doc, USER_GUIDE and CHANGELOG after LOOP COMPLETE, then run the PR.
