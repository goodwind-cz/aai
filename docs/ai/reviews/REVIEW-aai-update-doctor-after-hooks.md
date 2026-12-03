# Code review: install update hooks before Doctor

```yaml
review:
  scope: "inline working tree against main: .aai/scripts/aai-update.mjs, .aai/SKILL_UPDATE.prompt.md, tests/skills/test-aai-update-node.sh, tests/skills/lib/aai-update.test.mjs, docs/product/aai-update.md, CHANGELOG.md, and ride artifacts"
  spec: docs/specs/SPEC-0340-spec-aai-update-doctor-after-hooks.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/aai-update.mjs:458,616-618; TEST-5301; independent-live-readback.log" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/aai-update.mjs:459-470; TEST-5302" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/aai-update.mjs:598-618; TEST-5303" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/SKILL_UPDATE.prompt.md:35,49-52; TEST-5304" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Native Windows hook behavior in the shipped PowerShell launcher", closes_with: "Passing hosted Windows ci-full on the PR" }
  overall: pass
```

security_relevant: true

## Scope and evidence

Reviewed the explicit inline working-tree scope against `main`. The checkout has only the declared updater, test, documentation and ride changes. The installer used by the updater is the target's newly synced Node module, launched without `--force` and awaited before Doctor. Its foreign-hook and ref-guard-decline policy remains in the existing installer. The signal gate after installation prevents Doctor from running after a caught signal.

| Criterion | Verdict | Evidence |
|---|---|---|
| Spec-AC-01 | Compliant | `.aai/scripts/aai-update.mjs:458-466,616-618`; TEST-5301; anonymous HTTPS `independent-live-readback.log` confirms three hook files and CAT-12/17/18 PASS in the first report. |
| Spec-AC-02 | Compliant | `.aai/scripts/aai-update.mjs:459-470`; TEST-5302 verifies foreign hook bytes unchanged, declined ref guard absent, missing installer advisory and Doctor run. |
| Spec-AC-03 | Compliant | `.aai/scripts/aai-update.mjs:598-618`; TEST-5303 verifies dry-run and failed sync skip both steps, and two successful updates retain hook bytes. |
| Spec-AC-04 | Compliant | `.aai/SKILL_UPDATE.prompt.md:35,49-52`; TEST-5304 verifies one updater-owned stage and no separate shell install instruction. |

The focused four tests passed in `docs/ai/reports/aai-update-doctor-after-hooks/independent-focused-final.log`. The complete updater shell suite and docs suite passed in `docs/ai/reports/aai-update-doctor-after-hooks/shell-final.log` and `docs/ai/reports/aai-update-doctor-after-hooks/docs-suite.log`. `git diff --check` and `node --check .aai/scripts/aai-update.mjs` exited 0.

## Findings and gaps

No blocking or non-blocking findings. Native Windows behavior remains unverified locally; hosted `ci-full` on the PR closes that gap. No warning disposition is required.
