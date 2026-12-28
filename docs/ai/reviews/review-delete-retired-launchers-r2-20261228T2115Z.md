# Code review (independent, round 2): delete-retired-launchers

```yaml
review:
  scope: origin/main...HEAD (HEAD 1a42021d)
  spec: docs/specs/SPEC-DRAFT-spec-delete-retired-launchers.md
  reviewer_model: claude-sonnet-5-5
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "git ls-files shows none of the seven scripts, the prompt or the four wrapper dirs; own grep of tracked files outside tests, CHANGELOG and docs/{specs,rfc,issues,ai,research,validation,product,project-sessions} finds no name; TEST-3392 PASS (test-aai-legacy-migrations.sh:~330)" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-9871 PASS: installs a71abf9f (v2026.12.26), updates in core and extended, exit 0, no aai-canonicalize wrapper, no dangling wrapper; CI checkouts use fetch-depth 0" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-9871 asserts the target-only PRESERVE line per retired script and that a fresh install holds none" }
      - { ac: Spec-AC-04, call: compliant, citation: "PASS own runs: unattended (TEST-3408), harness-shims (3133, 4130, 44 count), hook-gate (3511), prompt-diet, round-budget (3614, 3631), model-effort (3648), expert-fetch, validate-skills, phase5-closeout, live-status, check-state, layer-profiles, sync-upgrade and validate-skills node tests, pre-commit-checks 3456-3461" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to a Will do item (deletions, reference removals, test narrowing, catalogue/ledger/suite-map/weights, RFC-0017 inventory rows, product pages, CHANGELOG) or is ride evidence; nothing in Won't do changed (auto-trigger, migrate-state-to-local, pre-commit-checks.sh untouched); Changed contracts now lists SPEC-0286/0287/0288" }
  code_quality:
    verdict: pass
    findings:
      - id: NB-1
        rank: NON-BLOCKING
        file: tests/skills/lib/sync-upgrade.test.mjs
        line: 180
        issue: "expectedDeleted now skips any .codex/.gemini wrapper the new source lacks, for every skill, not only aai-canonicalize."
        failure_scenario: "A later change drops a skill from the source but the sync fails to delete its .codex wrapper from a target; this test no longer expects the deletion item, so the miss goes unseen. TEST-9871 covers only aai-canonicalize."
        disposition: "promote-to-follow-up-ref (low priority): narrow the skip to the replaced-as-a-whole case or assert the wrapper is gone"
      - id: INFO-1
        rank: INFO
        file: tests/skills/test-aai-harness-shims.sh
        line: 1018
        issue: "The 'aai-canonicalize' baseline branch is now dead: a row would already fail the earlier check."
        failure_scenario: "none, does not gate"
        disposition: "no action"
      - id: INFO-2
        rank: INFO
        file: tests/skills/test-aai-legacy-migrations.sh
        line: 288
        issue: "TEST-3392 skips docs/ except five named files; docs/analysis (two files) still names deleted scripts. Historical, within spec Won't do."
        failure_scenario: "none, does not gate"
        disposition: "no action"
  cannot_verify:
    - { claim: "Full sweep on 1a42021d is green", closes_with: "full sweep or CI on the final head; I ran only the suites above" }
    - { claim: "test-aai-pre-commit-checks.sh whole suite passes", closes_with: "full run; my whole-suite run hit my own 280 s timeout (rc 124), the six touched cases pass individually" }
    - { claim: "Windows PowerShell 5.1 / pwsh Pester and update behaviour", closes_with: "ps1-quality CI run of the PR" }
    - { claim: "No downstream project calls a deleted script from cron or CI", closes_with: "none in this repo; accepted residual risk in the spec" }
  overall: pass
```

security_relevant: false

## Process notes

- Findings were formed from the diff and the suites before the earlier review report was read. The earlier report (reviewer model claude-opus-5-6, HEAD 4800e9f4) raised a product-page leftover and three missing changed contracts; both are fixed at 1a42021d (docs/product/precise-suite-evidence-reuse.md, Changed contracts).
- No coaching by the dispatch prompt.
- Side effect of my run: `docs-audit.mjs --check --strict` (CLEAN) appended one docs_audit event to docs/ai/EVENTS.jsonl, and a suite regenerated docs/ai/overview-data.json and overview.html. These three tracked files are now modified in the checkout and were not reverted (no restore allowed; EVENTS must not be restored). The orchestrator should discard or commit them deliberately.
- Follow-ups fu-delete-retired-* and fu-test3410-live-size-compare are closed (no open item, five follow_up_status records in the diff).
