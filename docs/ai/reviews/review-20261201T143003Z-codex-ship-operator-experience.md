```yaml
review:
  scope: "4973cfefc99556dfcae617c7326902db14cd4ff1..22045726e28dd94ea7153aaf84b0a91bd63ef4f9 (all 31 changed paths)"
  spec: docs/specs/SPEC-0327-spec-codex-ship-operator-experience.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: cannot-verify, citation: ".aai/ROLE_COMMON.md:118-125; tests/skills/lib/ride-status.test.mjs:614-629; docs/decisions/DECISION-codex-ship-operator-experience.md:10-23; live Codex choice application remains unobserved by this reviewer" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/ride-status.mjs:283-322; .aai/SKILL_SHIP.prompt.md:12-22,110-117; tests/skills/lib/ride-status.test.mjs:630-685 (TEST-5103/5104)" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/SKILL_MERGE.prompt.md:9-28; tests/skills/test-aai-merge-cleanup.sh:4835-4854 (TEST-5105/5106)" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/ROLE_COMMON.md:127-133; .aai/SKILL_SHIP.prompt.md:116-147; tests/skills/lib/ride-status.test.mjs:686-703 (TEST-5107)" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/codex-hook.mjs:1-87; .aai/scripts/ride-status.mjs:332-352; tests/skills/lib/ride-status.test.mjs:704-759 (TEST-5108); docs/USER_GUIDE.md:3172-3217" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/VALIDATION.prompt.md:199-215; tests/skills/lib/ride-status.test.mjs:760-791 (TEST-5109/5110); docs/ai/reports/VALIDATION-20261201T142849Z-codex-ship-operator-experience-pass.md" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Native Codex menu rendering, exact options shown, and once-only application in the live client", closes_with: "A captured trusted Codex Default session showing the offered menu, selected answer, ride-bound artifact and one target application" }
    - { claim: "Project hook trust, installation and live Stop delivery by a supported Codex desktop client", closes_with: "A trusted client session with the documented project hook installed and delivered UserPromptSubmit, Interrupt and Stop events" }
    - { claim: "Hosted GitHub or Azure pending merge completion and same-head cleanup after one submitted write", closes_with: "A supported provider session or provider-backed fixture covering pending to merged and pending to head change" }
    - { claim: "Hermes suite behavior in the full Linux run", closes_with: "Run the Hermes suite in an environment that supports it" }
  overall: pass
```

security_relevant: false

# Final independent code review: codex-ship-operator-experience

Review started 2026-12-01T14:30:03Z. I inspected the clean immutable proof checkout and the complete 31-path diff from `4973cfefc99556dfcae617c7326902db14cd4ff1` to `22045726e28dd94ea7153aaf84b0a91bd63ef4f9`. The shipping clone is used only for this report. The dispatched STATE chooses inline review and lists the same 31 paths. No scope exclusion or finding coaching appeared in the dispatch.

## Spec compliance

| AC | Call | Evidence and limit |
|---|---|---|
| Spec-AC-01 | cannot-verify | The shared contract specifies 2–3 choices, native tool selection, identical numbered fallback, ride/question binding, and one explicit application (`.aai/ROLE_COMMON.md:118-125`). TEST-5101/5102 check the real prompt wiring, and the saved Codex decision note records two offered options and one selection (`docs/decisions/DECISION-codex-ship-operator-experience.md:10-23`). This reviewer cannot observe the client rendering or once-only target application. The local contract has no observed deviation. |
| Spec-AC-02 | compliant | `resumeVerdict` retains a closed pushed ref when PR state is unknown, and `probe --retry-unknown` makes one more read on the same branch (`.aai/scripts/ride-status.mjs:283-322`). Ship stops on continued unknown before roadmap selection or PR create (`.aai/SKILL_SHIP.prompt.md:12-22,110-117`). TEST-5103/5104 execute the probe against ordered provider responses, including a continued unknown, and check unchanged refs and STATE (`tests/skills/lib/ride-status.test.mjs:630-685`). |
| Spec-AC-03 | compliant | Directed merge stays bound to the named PR and expected head; the prompt caps preflight retries at two in 60 seconds and forbids a second merge write after a submitted pending result (`.aai/SKILL_MERGE.prompt.md:9-28`). TEST-5105/5106 check the prompt and exercise real ready/refusal preflight fixtures (`tests/skills/test-aai-merge-cleanup.sh:4835-4854`). Hosted pending completion remains a named gap below. |
| Spec-AC-04 | compliant | The shared boundary rule has the three requested fields (`.aai/ROLE_COMMON.md:127-133`). Ship now gives a concrete three-line final checkpoint, with detail assigned to the PR body (`.aai/SKILL_SHIP.prompt.md:116-147`); TEST-5107 checks that actual template and retained detail fields (`tests/skills/lib/ride-status.test.mjs:686-703`). |
| Spec-AC-05 | compliant | The hook is project-local, requires an explicit ship prompt and positive readiness, claims a turn once, then defers eligibility to the read-only status command (`.aai/scripts/codex-hook.mjs:1-87`, `.aai/scripts/ride-status.mjs:332-352`). TEST-5108 covers inactive, duplicate, interrupted, parked, invalid, stale, corrupt, and portable-claim cases (`tests/skills/lib/ride-status.test.mjs:704-759`). The user guide states opt-in and live-client limits (`docs/USER_GUIDE.md:3172-3217`). |
| Spec-AC-06 | compliant | Validation instructs a scoped clean commit before the full sweep and records the exact SHA (`.aai/VALIDATION.prompt.md:199-215`). TEST-5109 exercises the real event and tested-input readers with a close-only commit and a changed suite input; TEST-5110 checks the prompt ledger (`tests/skills/lib/ride-status.test.mjs:760-791`). Independent validation reports the full Linux sweep on the judged immutable head. |

All named TEST-5101 through TEST-5110 entries are registered and reported green by the independent validation. Its full Linux run reports 145 passes and one environment skip across 146 discovered suites on this head. That execution evidence supports the local paths; it does not convert the client and hosted-provider gaps into observed behavior. I found no deviation from the frozen spec in the diff.

## Code quality

No BLOCKING or NON-BLOCKING defect found. The prior review's sidecar finding is closed: `codex-hook.mjs` now uses `loadOrDegrade`, `atomicWrite`, `claimExclusive`, `isStale`, and `reapAsides` from the shared runtime library (`.aai/scripts/codex-hook.mjs:7-35,70-85`). TEST-5108 exercises no idle-turn accumulation and stale owned-file cleanup. The earlier PR retry and checkpoint evidence gaps are likewise closed by TEST-5104 and TEST-5107. No warning disposition is required.

## Cannot verify

1. Live native Codex menu display and once-only application. Close with a captured client run showing the offered choices, selected answer, bound decision and one target application.
2. Project hook trust and live Stop delivery. Close with a trusted desktop session delivering the documented events.
3. Hosted pending merge completion and cleanup for GitHub or Azure. Close with a supported provider session or provider-backed transition fixture.
4. Hermes suite behavior. The full Linux run skipped it; close in a supported Hermes environment.

These are disclosed assurance limits, not observed defects. The report's PASS is for the judged diff and cited local validation. Proposed sole-writer STATE update:

```bash
node .aai/scripts/state.mjs set-code-review --required true --status pass --scope "4973cfefc99556dfcae617c7326902db14cd4ff1..22045726e28dd94ea7153aaf84b0a91bd63ef4f9" --base-ref 4973cfefc99556dfcae617c7326902db14cd4ff1 --report docs/ai/reviews/review-20261201T143003Z-codex-ship-operator-experience.md --notes "Both verdicts pass; no findings; live Codex UI/Stop and hosted pending merge remain cannot_verify."
```
