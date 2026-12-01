```yaml
review:
  scope: "6f008526da3a26140b9a0374aabba183608b0310..03d695eedbc9fde8a28d6f1627bed0cae835df16 (PR #608 detached proof)"
  spec: docs/specs/SPEC-0327-spec-codex-ship-operator-experience.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/ROLE_COMMON.md:118; TEST-5101/5102; two recorded native Codex Default choices" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/ride-status.mjs:247; .aai/SKILL_PR.prompt.md:298; TEST-5103/5104 and TEST-3162" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/SKILL_MERGE.prompt.md:9; TEST-5105/5106" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/SKILL_SHIP.prompt.md:115; .aai/SKILL_MERGE.prompt.md:75; both TEST-5107 suites" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/codex-hook.mjs:37; TEST-5108 and docs/USER_GUIDE.md:3193" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/SUBAGENT_PROTOCOL.md:340; .aai/scripts/check-role-output.mjs:796; both TEST-5109 suites, TEST-5110 and the actual publication checker" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Project trust and live Codex desktop Stop delivery", closes_with: "A trusted Codex session showing project registration and delivery of UserPromptSubmit, Stop, and Interrupt" }
    - { claim: "A hosted merge entering and completing a provider queue", closes_with: "A provider-backed run observing one submission, bounded reads, and cleanup at the same judged head" }
    - { claim: "Hermes suite execution", closes_with: "A Hermes runtime executing the explicitly skipped suite" }
    - { claim: "Detached handoff compatibility with downstream non-regular Git inputs", closes_with: "A downstream fixture exercising a checked-out Git submodule or sparse checkout through the guarded handoff" }
  overall: pass
```

security_relevant: false

# Independent re-review of PR #608

The reviewed detached proof is `03d695eedbc9fde8a28d6f1627bed0cae835df16`, tree `4064c6d5a6187ffaed14df5705d643e083ad034a`. The publication checkout remained at common base `7d97af54dd8487b9d5a025dfa58e7d0bb2170aed`. The full candidate spans 49 paths from upstream `6f008526da3a26140b9a0374aabba183608b0310`. The targeted round spans 21 paths from the publication base. The committed proof range controls this review. The only tracked difference in the live detached proof was the appended sweep event. `git diff --check` passed and the numbered intake and spec are byte-identical to their publication-base versions.

## Acceptance criteria

| Criterion | Verdict | Evidence |
|---|---|---|
| Spec-AC-01 | Compliant | The shared choice contract and TEST-5101/5102 establish 2–3 recommended-first options, identical fallback, and refusal of missing or ambiguous answers. The native Codex Default choices for the index overlap and targeted round were observed and recorded for this ride. |
| Spec-AC-02 | Compliant | TEST-5103/5104 cover an unresolved same-branch lookup, a later known-existing PR, known absence and persistently unknown results with the remote current or behind. The generic GitLab fixture resumes without a provider call. The GitHub and Azure controls keep the publication guard active on unknown. TEST-3162 checks the retry clause and its position. |
| Spec-AC-03 | Compliant | TEST-5105/5106 cross the ready and refusal engine fixtures. The prompt pins the named PR and 40-hex head, bounds retries within 60 seconds, and preserves the exact merge command and separate authority for a new head. The queued path is read-only after the first write. |
| Spec-AC-04 | Compliant | The operator suite checks Ship's concrete three-line checkpoint and the PR evidence. The merge-cleanup suite emits a retained-item result with more than three raw detail lines and verifies the explicit three-line operator checkpoint. The full command output preserves the retained reasons. |
| Spec-AC-05 | Compliant | TEST-5108 verifies local opt-in behavior, same-session and same-turn readiness, exclusive continuation, and yielding for inactive, disarmed, parked, invalid, interrupted, repeated and expired events. Usage advertises the required Stop context. The user guide documents the project-local trust requirement. |
| Spec-AC-06 | Compliant | The actual checker accepted the recorded proof from the publication cwd before any returned commands. The standard fixture pairs that positive case with ordinary ancestry refusal, stale publication inputs, changed proof state, report and evidence drift, and a rewritten ledger prefix. Operator TEST-5109 preserves the ordinary close-only reuse and changed-input checks. TEST-5110 and prompt diet verify the measured credit. |

## Resolved findings

- R1. The dispatch records the isolated proof root, exact SHA, common base and frozen source paths. From the publication cwd the checker verifies the detached commit, corresponding input paths, bytes and modes, Git state, append-only ledger prefix and the two copies of the report and hashed evidence. It verifies the exact successful sweep in the proof. Only the sole writer applies returned commands in publication. I reran the actual fenced result with `--proof-root`, `--proof-head`, `--proof-base`, `--outcome-intake` and `--outcome-spec` from publication and observed exit 0. I separately ran `test-aai-role-output.sh TEST-5109` through the canonical wrapper and observed exit 0. The ordinary `round-budget.mjs sweep-plan` still reports `not-ancestor` in publication. The checked handoff and ordinary future reuse retain distinct predicates.
- R2. The legacy resolver token now skips the guessed provider lookup on an unrecorded generic host. The generic adapter handles explicitly recorded generic platforms. Both still reach the generic PR ceremony. I ran `test-aai-ride-status.sh` through the wrapper and observed exit 0, including TEST-5103/5104 with GitLab, GitHub and Azure controls.
- R3. Directed merge now keeps engine stdout as evidence and gives the operator `Verified`, `Now`, and `Operator needed` lines. I ran `test-aai-merge-cleanup.sh TEST-5107` through the wrapper and observed exit 0 with a real multi-item cleanup result.

The four external threads remain fixed. `4755813719` is covered by the same-branch supported-provider guard in TEST-5103/5104. `4755813731` is covered by the isolated proof commit and the canonical checker handoff in TEST-5109. `4755845552` is covered by the five ordered resume clauses and TEST-3162. `4755845658` is covered by the `stop --context <path>` usage assertion in TEST-5108.

## Validation read-back

The independent `VALIDATION-20261201-172238Z-codex-ship-operator-experience-handoff-pass.md` report records full Linux run `test-20261201-171226` on Node 24.22.3 and PowerShell 7.6.3. All 145 executed suites passed with clean per-suite tripwires. Hermes was the single explicit skip. The mutation replay reports 10 RED, zero inconclusive and zero re-stamped on the preceding proof, with unchanged mutation inputs on the final proof. The measured prompt growth for this round is 859 bytes. The prompt-diet check passed.

## Cannot verify

- Trust and desktop delivery for the optional Codex Stop hook. The fixture verifies the JSON command protocol and eligibility.
- Hosted progression of a genuinely queued merge and the subsequent same-head cleanup. The local preflight and cleanup cases executed.
- The skipped Hermes suite. The runtime was unavailable.
- Downstream handoffs involving checked-out Git submodules or sparse Git layouts. The reviewed repository uses regular checkouts. The checker refuses input kinds it cannot compare as regular files or symbolic links.

Both verdicts pass for the judged range. The previously disclosed frozen-spec re-anchor remains recorded under `fu-amend-codex-ship-operator-experience`. Its approval and the explicit merge direction belong to the existing owner gate.
