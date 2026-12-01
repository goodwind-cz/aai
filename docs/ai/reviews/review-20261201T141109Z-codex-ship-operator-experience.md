```yaml
review:
  scope: "4973cfefc99556dfcae617c7326902db14cd4ff1..7857a2879df87fb5ebc21d2167d3d445ad3adceb (all 30 changed paths)"
  spec: docs/specs/SPEC-0327-spec-codex-ship-operator-experience.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: cannot-verify, citation: ".aai/ROLE_COMMON.md:118-125; tests/skills/lib/ride-status.test.mjs:614-629; docs/decisions/DECISION-codex-ship-operator-experience.md:10-15" }
      - { ac: Spec-AC-02, call: non-compliant, citation: ".aai/scripts/ride-status.mjs:292; tests/skills/lib/ride-status.test.mjs:640-649; spec Implementation plan Seam 1" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/SKILL_MERGE.prompt.md:17-33; tests/skills/test-aai-merge-cleanup.sh:4835-4853" }
      - { ac: Spec-AC-04, call: non-compliant, citation: ".aai/ROLE_COMMON.md:127-133; .aai/SKILL_SHIP.prompt.md:115-133; tests/skills/lib/ride-status.test.mjs:651-657" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/codex-hook.mjs:43-63; .aai/scripts/ride-status.mjs:324-343; tests/skills/lib/ride-status.test.mjs:659-683" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/VALIDATION.prompt.md:199-215; tests/skills/lib/ride-status.test.mjs:685-710; independent validation report 20261201T140901Z" }
  code_quality:
    verdict: fail
    findings:
      - rank: BLOCKING
        file: .aai/scripts/codex-hook.mjs
        line: 11
        issue: "New Git-directory runtime sidecar hand-rolls load, write, and claim and retains every turn file instead of using lib/runtime-file.mjs and bounded cleanup."
        failure_scenario: "Each explicit ship prompt creates a new sidecar; five turns without an active ride leave five permanent files, and subsequent turns continue to accumulate them."
  cannot_verify:
    - { claim: "Native Codex choice rendering, exact option list, and ride-bound application in a live client", closes_with: "A captured Codex session showing the offered menu, selected answer, bound decision artifact, and single application" }
    - { claim: "Project hook trust, activation, and Stop delivery by a supported Codex client", closes_with: "A trusted client session with the documented project hook installed and a delivered Stop event" }
    - { claim: "Pending provider merge completion for GitHub and Azure with one submitted write and same-head cleanup", closes_with: "Supported provider sessions or provider-backed fixtures covering pending to merged and pending to head-change" }
  overall: fail
```

security_relevant: false

# Code review: codex-ship-operator-experience

Reviewed the clean immutable checkout at `7857a2879df87fb5ebc21d2167d3d445ad3adceb` against `4973cfefc99556dfcae617c7326902db14cd4ff1`, including all 30 changed paths. The shipping checkout was used only for this report. Independent validation reports a green 146-suite Linux framework run on the same head (`docs/ai/reports/VALIDATION-20261201T140901Z-codex-ship-operator-experience-pass.md`); that result does not prove client or hosted provider behavior.

## Spec compliance

| AC | Call | Evidence and deviation |
|---|---|---|
| Spec-AC-01 | cannot-verify | The shared prompt requests 2–3 choices and a bound answer (`.aai/ROLE_COMMON.md:118-125`). TEST-5101/5102 only search prompt text (`tests/skills/lib/ride-status.test.mjs:614-629`). The native decision note records a selection but no offered options, question identity, ref/head binding, or once-only application (`docs/decisions/DECISION-codex-ship-operator-experience.md:10-15`). |
| Spec-AC-02 | non-compliant | The probe now returns `pr_lookup_retry` on unknown PR lookup (`.aai/scripts/ride-status.mjs:292`), and the ship prompt says to retry the same ref. The frozen spec explicitly requires TEST-5104 to consume actual probe output in a ship fixture and show no roadmap selection or PR create. TEST-5104 calls the probe, then only searches the ship prompt for text (`tests/skills/lib/ride-status.test.mjs:640-649`); no ship path or PR-create boundary is exercised. This is missing required integration evidence. |
| Spec-AC-03 | compliant | The merge prompt binds retries to the PR and expected SHA, caps them at two within 60 seconds, and bars a second write after submission (`.aai/SKILL_MERGE.prompt.md:17-33`). TEST-5105/5106 pass through the merge-cleanup suite, but their new retry checks are prompt assertions; pending hosted completion remains unverified. |
| Spec-AC-04 | non-compliant | The new shared rule requires at most three lines at PR/merge boundaries (`.aai/ROLE_COMMON.md:127-133`). The ship prompt still requires an exact checkpoint with at least eight bullets and repeats it as the final summary (`.aai/SKILL_SHIP.prompt.md:115-133`). TEST-5107 checks for the rule's words rather than rendering that checkpoint (`tests/skills/lib/ride-status.test.mjs:651-657`). |
| Spec-AC-05 | compliant | The local hook requires an explicit ship prompt, a ready turn, matching identity, an eligible dispatcher action, and a one-time claim (`.aai/scripts/codex-hook.mjs:43-63`, `.aai/scripts/ride-status.mjs:324-343`). TEST-5108 exercises local JSON events; project activation and live Stop delivery are outside that proof. |
| Spec-AC-06 | compliant | Validation instructs a scoped commit before the full sweep and records its SHA (`.aai/VALIDATION.prompt.md:199-215`). TEST-5109 exercises an event on an immutable fixture commit and rejects changed tested inputs (`tests/skills/lib/ride-status.test.mjs:685-710`). The independent validation report records the full Linux sweep on the immutable judged head. |

The named TEST-5101 through TEST-5110 entries exist and passed in the cited validation run. Their assertions have the limits above; a green result alone does not establish the claimed client and ship-path behaviors. The source contract's manual-client limitation was disclosed, not treated as an observed activation. No other spec deviation was found in the diff.

## Code quality

**BLOCKING — new sidecar bypasses the mandatory lifecycle library.** `.aai/scripts/codex-hook.mjs:11-21,27-35,49-60` implements its own read/write/claim lifecycle for `.git/aai/codex-stop/*.json` and `.consumed` without `.aai/scripts/lib/runtime-file.mjs` or any reaping. The review prompt's SIDECAR LIFECYCLE rule expressly makes this blocking. Repro: `node /private/tmp/aai-codex-ship-review-repro.mjs` exited 0 and showed five retained files after five explicit ship turns in a disposable Git repository, even though no ride could be armed. **backed-by: repro `/private/tmp/aai-codex-ship-review-repro.mjs`.** This also leaves corrupt reads silent and hard-link failures silently treated as a normal yield; the demonstrated failure is permanent file accumulation. Remediate in tree using the shared lifecycle primitives and bounded cleanup, then cover repeated turns and stale files.

No non-blocking findings. The report's two spec failures and one blocking code finding require remediation and another review before PR readiness.

## Cannot verify

- Native Codex menu rendering, exact offered options, and application of the selected answer to one bound ride. Close with a captured session and its decision artifact.
- Project hook trust and live Stop delivery in the installed Codex client. Close with a trusted client session using the documented local hook configuration.
- Pending GitHub or Azure completion after one merge write and same-head cleanup. Close with supported provider sessions or provider-backed fixtures for pending, merged, and changed-head outcomes.

## State update command

The dispatched reviewer did not write STATE. The orchestrator should run:

```bash
node .aai/scripts/state.mjs set-code-review --required true --status fail --scope "4973cfefc99556dfcae617c7326902db14cd4ff1..7857a2879df87fb5ebc21d2167d3d445ad3adceb" --base-ref 4973cfefc99556dfcae617c7326902db14cd4ff1 --report docs/ai/reviews/review-20261201T141109Z-codex-ship-operator-experience.md --notes "Spec-AC-02 ship integration evidence missing; Spec-AC-04 checkpoint exceeds three lines; BLOCKING codex-hook sidecar bypasses runtime-file lifecycle and accumulates files"
```
