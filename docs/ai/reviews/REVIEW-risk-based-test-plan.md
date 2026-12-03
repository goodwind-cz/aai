```yaml
review:
  scope: risk-based-test-plan
  spec: docs/specs/SPEC-0336-spec-risk-based-test-plan.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "Intake TEST-013 and two frozen Planning smoke specifications" }
      - { ac: Spec-AC-02, call: compliant, citation: "Intake TEST-001/003 and zero, fractional, and single-error mutants" }
      - { ac: Spec-AC-03, call: compliant, citation: "Intake TEST-101/102/103 and a silent-overwrite mutant" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Equivalent model output in every project or storage semantics in production applications", closes_with: "Downstream application tests under the project's own contract" }
  overall: pass
```

# Risk-based test planning review

security_relevant: false

Independent validation and dual-verdict review passed for all three criteria.
The final executable source and prompts were reviewed in
`8b4fb22f46d72036b0d2c3ca136e01262900a0fb`. The indexed proof
`c5637983c6c0c7ada7ee222e18296e99be50ce99` adds the regenerated docs index.

## Case selection and evidence

- The Planning role chooses representatives by input class and effect.
  Validation checks the outcome and persisted state when applicable. TEST-013
  passed on the updated workflows and failed with the earlier prompts.
- The CSV fixture uses the actual rule from the intake draft. Both batch
  policies run the valid batch, the batch with exactly one invalid quantity,
  and the batch with two different invalid quantities. The assertions cover
  exact rejected lines and stored inventory.
- The form fixture uses the actual draft rule and checks both repeat responses.
  The changed payload under the same key leaves the original intact. The same
  payload with a new key creates another record. An independent SQLite read
  checks what was stored.
- Separate fixture mutations accepted zero, accepted a fraction, changed the
  partial policy only for one rejected row, or silently overwrote a conflicting
  form submission. Each mutation failed the intended assertion.
- Both actual Planning smoke specs passed freeze and lint. Codex selected
  separate zero, one, and multiple-rejection CSV cases. Claude Code chose
  three form cases and required closing and reopening a SQLite file to check
  the original payload after a conflict.

The exact targeted intake and crash-check run passed all 18 tests. Spec tools,
prompt-diet, and merge-cleanup accounting checks also passed.

## Framework sweep notes

The full sweep recorded a failure in `aai-unattended` TEST-007. The test
compares two live `follow-ups list --json` outputs. An existing item crossed
an age boundary during the comparison. With the clock pinned to the same
second, appending the test records produced byte-identical output. Advancing
the clock across 13:48:44 UTC changed only that item's age from 7 to 8. This
reproduced on `main` and on the candidate. A separate framework rerun and a
direct rerun of `aai-unattended` passed.

The full sweep skipped `aai-state` without an initialized local state file. A
separate run with state initialized passed. Native Hermes remained skipped
because its prepared runtime was unavailable.
